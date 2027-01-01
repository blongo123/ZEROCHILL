import Foundation
import SwiftSoup

/// CoomerFans (coomerfans.com) adapter: creator search, paged creator posts and
/// post media, read from the public HTML pages.
///
/// URL shapes:
/// - Search:  /?q=<query>&page=<n>
/// - Creator: /u/<service>/<creatorID>/<username>?page=<n> (30 posts per page)
/// - Post:    /p/<postID>/<creatorID>/<service>
final class CoomerFansSource: SourceAdapter {
    let id = "coomerfans"
    let displayName = "CoomerFans"
    let shortLabel = "COOMERFANS"

    private let config: SourceConfig.CoomerFans
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let resultPageSize = 30
    private let detailBatchSize = 6

    init(
        config: SourceConfig.CoomerFans,
        global: SourceConfig.GlobalSettings,
        client: HTTPClient = .shared
    ) {
        self.config = config
        self.global = global
        self.client = client
    }

    var isEnabled: Bool {
        global.sourceKillSwitchesEnabled ? config.enabled : true
    }

    var capabilities: SourceCapabilities {
        SourceCapabilities(creatorSearch: true, mediaSearch: false, feeds: false, galleries: true, links: true)
    }

    var imageHeaders: [String: String] {
        var headers: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "image/*,video/*,*/*;q=0.8"
        ]
        headers["Referer"] = config.baseUrl
        return headers
    }

    var postsPerPage: Int { resultPageSize }
    // Each page reads every post page for its media, so keep the profile short.
    var creatorPageLimit: Int { 2 }

    // MARK: - Request helpers

    private var baseURL: URL {
        URL(string: config.baseUrl) ?? URL(string: "https://coomerfans.com/")!
    }

    private var timeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var pageHeaders: [String: String] {
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        if headers["Accept"] == nil {
            headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        }
        let referer = config.refererOverride.isEmpty ? config.baseUrl : config.refererOverride
        if headers["Referer"] == nil { headers["Referer"] = referer }
        return headers
    }

    private func mediaHeaders(referer: String) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "video/*,image/*,*/*;q=0.8"
        ]
        let ref = config.refererOverride.isEmpty ? referer : config.refererOverride
        if !ref.isEmpty { headers["Referer"] = ref }
        return headers
    }

    private func ensureEnabled() throws {
        if !isEnabled { throw SourceError.disabled(displayName) }
    }

    // MARK: - Creator search

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SourcePage.empty() }
        let safePage = max(1, page)
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.parsing("CoomerFans search route")
        }
        var queryItems = [URLQueryItem(name: "q", value: trimmed)]
        if safePage > 1 {
            queryItems.append(URLQueryItem(name: "page", value: String(safePage)))
        }
        components.queryItems = queryItems
        guard let target = components.url else {
            throw SourceError.parsing("CoomerFans search route")
        }
        let result = try await client.fetchText(
            target,
            headers: pageHeaders,
            timeout: timeout,
            retries: config.retryCount,
            minimumInterval: 0.2
        )
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("CoomerFans search page")
        }
        let creators = parseCreators(document, base: result.finalURL)
        let hasNext = hasNextPage(document, currentPage: safePage) || creators.count >= resultPageSize
        return SourcePage(
            items: creators,
            hasMore: hasNext && !creators.isEmpty,
            nextPage: creators.isEmpty ? nil : safePage + 1
        )
    }

    private func parseCreators(_ document: Document, base: URL) -> [CreatorItem] {
        var creators: [CreatorItem] = []
        var seen = Set<String>()
        for thumb in HTML.select(document, "div.thumb") {
            guard creators.count < 40 else { break }
            let anchors = HTML.select(thumb, "a[href]")
            guard let link = anchors.first(where: { HTML.attr($0, "href").hasPrefix("/u/") }) else { continue }
            let href = HTML.attr(link, "href")
            guard let resolved = normalizeURL(href, base: base),
                  let url = URL(string: resolved) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            // /u/<service>/<creatorID>/<username>
            guard parts.count >= 4, parts[0].lowercased() == "u",
                  isValidSegment(parts[1]), isValidSegment(parts[2]) else { continue }
            let decodedName = parts[3].removingPercentEncoding ?? parts[3]
            let name = firstNonEmpty([
                HTML.attr(link, "title"),
                HTML.text(HTML.first(link, "p")),
                decodedName
            ])
            guard !name.isEmpty else { continue }
            let pageURL = canonicalURL(url)
            guard seen.insert(pageURL.lowercased()).inserted else { continue }
            let avatar = HTML.absURL(HTML.first(thumb, "img"), "src", base: base)
            let platform = HTML.text(HTML.first(thumb, "a.th-tag"))
            creators.append(CreatorItem(
                id: "coomerfans|creator|" + parts[1].lowercased() + "/" + parts[2],
                name: name,
                handle: decodedName,
                avatarURL: avatar,
                pageURL: pageURL,
                sourceID: id,
                sourceName: displayName,
                category: platform.isEmpty ? nil : platform.lowercased()
            ))
        }
        return creators
    }

    // MARK: - Creator posts (one page of posts, with text, dates and tags)

    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage {
        try ensureEnabled()
        guard let creatorURL = URL(string: creator.pageURL),
              let host = creatorURL.host?.lowercased(),
              host == baseHost || host == "www." + baseHost else {
            throw SourceError.parsing("CoomerFans creator link")
        }
        let safePage = max(1, request.page)
        guard var components = URLComponents(url: creatorURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.parsing("CoomerFans creator route")
        }
        components.queryItems = safePage > 1 ? [URLQueryItem(name: "page", value: String(safePage))] : nil
        guard let target = components.url else {
            throw SourceError.parsing("CoomerFans creator route")
        }
        let result = try await client.fetchText(
            target,
            headers: pageHeaders,
            timeout: timeout,
            retries: config.retryCount,
            minimumInterval: 0.2
        )
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("CoomerFans creator page")
        }
        let cards = parsePostCards(document, base: result.finalURL)
        guard !cards.isEmpty else { return MediaPostPage.empty() }
        let hasNext = hasNextPage(document, currentPage: safePage) || cards.count >= resultPageSize
        let posts = await fetchPosts(cards: cards, creator: creator)
        return MediaPostPage(
            posts: posts,
            hasMore: hasNext && !posts.isEmpty,
            total: nil
        )
    }

    func searchPosts(query: String, page: Int, request: PostRequest) async throws -> MediaPostPage {
        MediaPostPage.empty()
    }

    func postDetail(for post: MediaPost) async throws -> MediaPost {
        // Creator pages already read every post page, so the post is complete.
        if !post.media.isEmpty || !post.text.isEmpty { return post }
        try ensureEnabled()
        guard let raw = post.pageURL, let url = URL(string: raw),
              let host = url.host?.lowercased(),
              host == baseHost || host == "www." + baseHost else {
            return post
        }
        return try await fetchPost(
            at: url,
            fallbackTitle: post.title,
            fallbackCreator: post.creator,
            fallbackCreatorPage: post.creatorID,
            fallbackThumb: post.thumbnailURL
        ) ?? post
    }

    private struct PostCard {
        let url: URL
        let title: String
        let thumbnail: String?
    }

    private func fetchPosts(cards: [PostCard], creator: CreatorItem) async -> [MediaPost] {
        var posts: [MediaPost] = []
        var seen = Set<String>()
        var cursor = 0
        while cursor < cards.count {
            let end = min(cursor + detailBatchSize, cards.count)
            let batch = Array(cards[cursor..<end])
            let batchStart = cursor
            cursor = end
            await withTaskGroup(of: (Int, MediaPost?).self) { group in
                for (offset, card) in batch.enumerated() {
                    let index = batchStart + offset
                    group.addTask { [weak self] in
                        guard let self = self else { return (index, nil) }
                        let post = try? await self.fetchPost(
                            at: card.url,
                            fallbackTitle: card.title,
                            fallbackCreator: creator.name,
                            fallbackCreatorPage: creator.pageURL,
                            fallbackThumb: card.thumbnail
                        )
                        return (index, post)
                    }
                }
                var batchResults: [(Int, MediaPost?)] = []
                for await entry in group { batchResults.append(entry) }
                batchResults.sort { $0.0 < $1.0 }
                for entry in batchResults {
                    guard let post = entry.1 else { continue }
                    if seen.insert(post.id).inserted { posts.append(post) }
                }
            }
        }
        return posts
    }

    private func parsePostCards(_ document: Document, base: URL) -> [PostCard] {
        var cards: [PostCard] = []
        var seen = Set<String>()
        for post in HTML.select(document, "div.post") {
            let anchors = HTML.select(post, "a[href]")
            guard let link = anchors.first(where: { isPostPath(HTML.attr($0, "href")) }) else { continue }
            guard let resolved = normalizeURL(HTML.attr(link, "href"), base: base),
                  let url = URL(string: canonicalURL(URL(string: resolved) ?? base)) else { continue }
            guard seen.insert(url.absoluteString.lowercased()).inserted else { continue }
            let postID = postID(from: url)
            let heading = HTML.text(HTML.first(post, "h3"))
            let caption = HTML.text(HTML.first(post, "p"))
            let title = shortTitle(heading.isEmpty ? caption : heading, fallback: "CoomerFans #" + postID)
            var thumbnail = HTML.absURL(HTML.first(post, "img[src]"), "src", base: base)
            if let raw = thumbnail?.lowercased(), raw.contains("istorage") { thumbnail = nil }
            cards.append(PostCard(url: url, title: title, thumbnail: thumbnail))
        }
        return cards
    }

    // MARK: - Post media

    /// Fetches one post page and builds a full post with text, date, tags and media.
    private func fetchPost(
        at postURL: URL,
        fallbackTitle: String,
        fallbackCreator: String?,
        fallbackCreatorPage: String?,
        fallbackThumb: String?
    ) async throws -> MediaPost? {
        let result = try await client.fetchText(
            postURL,
            headers: pageHeaders,
            timeout: timeout,
            retries: config.retryCount,
            minimumInterval: 0.15
        )
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("CoomerFans post page")
        }
        let pageID = postID(from: postURL)
        let postPage = canonicalURL(result.finalURL)
        let heading = HTML.text(HTML.first(document, "div.post-wrap h1"))
            .isEmpty ? HTML.text(HTML.first(document, "h1")) : HTML.text(HTML.first(document, "div.post-wrap h1"))
        let title = shortTitle(heading.isEmpty ? fallbackTitle : heading, fallback: "CoomerFans #" + pageID)

        // Author name and creator link.
        let authorName = HTML.text(HTML.first(document, "span.model-name"))
        var authorURL: String?
        for anchor in HTML.select(document, "a[href]") {
            let href = HTML.attr(anchor, "href")
            if href.hasPrefix("/u/") || href.contains("coomerfans.com/u/") {
                if let normalized = normalizeURL(href, base: result.finalURL) {
                    authorURL = canonicalURL(URL(string: normalized) ?? result.finalURL)
                    break
                }
            }
        }
        let creator = authorName.isEmpty ? fallbackCreator : authorName
        let creatorPage = authorURL ?? fallbackCreatorPage

        // Post caption text.
        var text = ""
        let textSelectors = ["div.post-content", "div.post-caption", "div.post-description", "div.post-text", "p.post-caption"]
        for selector in textSelectors {
            guard let element = HTML.first(document, selector) else { continue }
            let inner = (try? element.html()) ?? ""
            var value = PostText.plain(fromHTML: inner, baseURL: result.finalURL.absoluteString)
            if value.isEmpty { value = HTML.text(element) }
            if !value.isEmpty {
                text = value
                break
            }
        }
        if text.isEmpty {
            let meta = HTML.attr(HTML.first(document, "meta[name=description]"), "content")
            let decoded = PostText.decodeEntities(meta)
            if !decoded.isEmpty, decoded.count <= 2000 { text = decoded }
        }

        // Post date.
        var dateText = HTML.text(HTML.first(document, "div.post-date"))
        if dateText.isEmpty { dateText = HTML.text(HTML.first(document, "span.post-date")) }
        var published = PostText.parseDate(dateText)
        if published == nil {
            let datetime = HTML.attr(HTML.first(document, "time"), "datetime")
            published = PostText.parseDate(datetime)
        }

        // Tags from tag links and hashtags in the caption.
        var tagList: [String] = []
        for anchor in HTML.select(document, "a[href]") {
            let href = HTML.attr(anchor, "href").lowercased()
            let label = HTML.text(anchor)
            guard !label.isEmpty, label.count <= 40 else { continue }
            if href.contains("/tag/") || href.contains("/tags/") || href.contains("tag=") {
                tagList.append(label)
            } else if label.hasPrefix("#") {
                tagList.append(String(label.dropFirst()))
            }
        }
        let tags = PostText.normalizedTags(tagList + PostText.hashtags(in: title + " " + PostText.displayText(text)))
        let popularity = parsePopularity(document)

        // Media inside the post body.
        var entries: [(url: String, kind: MediaKind)] = []
        var seenURLs = Set<String>()
        if let body = HTML.first(document, "div.post-body") {
            for element in HTML.select(body, "img, source, video") {
                var raw = HTML.attr(element, "src")
                if raw.isEmpty { raw = HTML.attr(element, "data-src") }
                guard !raw.isEmpty,
                      let resolved = normalizeURL(raw, base: result.finalURL) else { continue }
                let lower = resolved.lowercased()
                if lower.contains("istorage") || lower.contains("avatar") || lower.contains("logo") || lower.contains("icon") {
                    continue
                }
                let tag = element.tagName().lowercased()
                let kind: MediaKind
                if tag == "source" || tag == "video" || isDirectVideoURL(resolved) {
                    kind = .video
                } else if lower.contains(".gif") {
                    kind = .animated
                } else {
                    kind = .image
                }
                guard kind == .video || isDirectImageURL(resolved) || lower.contains("coomerfans") else { continue }
                guard seenURLs.insert(resolved).inserted else { continue }
                entries.append((resolved, kind))
            }
        }

        let poster = HTML.absURL(HTML.first(document, "video[poster]"), "poster", base: result.finalURL)
        let firstImage = entries.first(where: { $0.kind != .video })?.url
        let postRecordID = "coomerfans|post|" + pageID
        var media: [MediaItem] = []
        var duration: Double?
        for (index, entry) in entries.enumerated() {
            let thumb: String?
            if entry.kind == .video {
                thumb = poster ?? fallbackThumb ?? firstImage
            } else {
                thumb = entry.url
            }
            let itemID = "coomerfans|post|" + pageID + "|" + String(index) + "|" + entry.url
            var item = MediaItem(
                id: itemID,
                title: title,
                thumbnailURL: thumb,
                pageURL: postPage,
                mediaURL: entry.url,
                kind: entry.kind,
                sourceID: id,
                sourceName: displayName,
                creator: creator,
                creatorID: creatorPage,
                postID: postRecordID,
                postText: text,
                publishedAt: published,
                addedAt: published,
                tags: tags,
                isAudio: PostText.isAudioURL(entry.url) ? true : nil,
                popularity: popularity
            )
            if PostText.isAudioURL(entry.url) { item.isAudio = true; duration = duration ?? 0 }
            media.append(item)
        }
        return MediaPost(
            id: postRecordID,
            sourceID: id,
            sourceName: displayName,
            creator: creator,
            creatorID: creatorPage,
            title: title,
            text: text,
            pageURL: postPage,
            publishedAt: published,
            addedAt: published,
            tags: tags,
            media: media,
            durationSeconds: duration,
            popularity: popularity
        )
    }

    /// Reads like, view and favorite counters from the post page when the site
    /// shows them. CoomerFans has no JSON post API.
    private func parsePopularity(_ document: Document) -> Int? {
        var likes: Int?
        var views: Int?
        var favorites: Int?
        for selector in ["span, div, button, a, li, p, strong, small"] {
            for element in HTML.select(document, selector) {
                let marker = (HTML.attr(element, "class") + " " + HTML.attr(element, "id")).lowercased()
                guard marker.contains("like") || marker.contains("view") || marker.contains("favorite") || marker.contains("bookmark") else {
                    continue
                }
                let value = PostText.compactIntValue(HTML.text(element))
                    ?? PostText.compactIntValue(HTML.attr(element, "data-count"))
                    ?? PostText.compactIntValue(HTML.attr(element, "data-likes"))
                    ?? PostText.compactIntValue(HTML.attr(element, "data-views"))
                guard let value = value, value >= 0 else { continue }
                if marker.contains("like") && !marker.contains("dislike") {
                    likes = max(likes ?? 0, value)
                } else if marker.contains("view") {
                    views = max(views ?? 0, value)
                } else if marker.contains("favorite") || marker.contains("bookmark") {
                    favorites = max(favorites ?? 0, value)
                }
            }
        }
        if let likes = likes, likes > 0 { return likes }
        if let favorites = favorites, favorites > 0 { return favorites }
        if let views = views, views > 0 { return views / 20 }
        return nil
    }

    // MARK: - Pasted links

    func fetchLink(_ url: String, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = URL(string: trimmed),
              let host = target.host?.lowercased(),
              host == baseHost || host == "www." + baseHost else {
            throw SourceError.notFound
        }
        let parts = target.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = parts.first?.lowercased() else { throw SourceError.notFound }
        if first == "p" {
            guard let post = try await fetchPost(
                at: target,
                fallbackTitle: "CoomerFans #" + (parts.count > 1 ? parts[1] : ""),
                fallbackCreator: nil,
                fallbackCreatorPage: nil,
                fallbackThumb: nil
            ), !post.media.isEmpty else {
                throw SourceError.empty("This CoomerFans post has no media.")
            }
            return SourcePage(items: post.media, hasMore: false, nextPage: nil)
        }
        if first == "u", parts.count >= 4 {
            let decoded = parts[3].removingPercentEncoding ?? parts[3]
            let name = decoded.isEmpty ? parts[2] : decoded
            let creator = CreatorItem(
                name: name,
                pageURL: canonicalURL(target),
                sourceID: id,
                sourceName: displayName
            )
            return try await creatorMedia(creator: creator, page: page)
        }
        throw SourceError.notFound
    }

    /// Flat media for older callers (Spotlight links, feeds).
    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        let result = try await creatorPosts(creator: creator, request: PostRequest(page: page))
        let items = result.posts.flatMap { $0.media }
        return SourcePage(
            items: items,
            hasMore: result.hasMore,
            nextPage: result.hasMore ? page + 1 : nil
        )
    }

    // MARK: - Playback resolution

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, !direct.isEmpty {
            let referer = item.pageURL ?? config.baseUrl
            return [
                ResolvedMedia(
                    url: direct,
                    kind: item.kind,
                    headers: mediaHeaders(referer: referer),
                    referer: referer,
                    label: nil
                )
            ]
        }
        guard let pageRaw = item.pageURL,
              let postURL = URL(string: pageRaw),
              postURL.host?.lowercased() == baseHost || postURL.host?.lowercased() == "www." + baseHost else {
            throw SourceError.parsing("CoomerFans post link")
        }
        guard let post = try await fetchPost(
            at: postURL,
            fallbackTitle: item.title,
            fallbackCreator: item.creator,
            fallbackCreatorPage: item.creatorID,
            fallbackThumb: item.thumbnailURL
        ) else {
            throw SourceError.empty("This CoomerFans post has no media.")
        }
        let media = post.media.map { entry -> ResolvedMedia in
            let referer = entry.pageURL ?? config.baseUrl
            return ResolvedMedia(
                url: entry.mediaURL ?? "",
                kind: entry.kind,
                headers: mediaHeaders(referer: referer),
                referer: referer,
                label: nil
            )
        }
        guard !media.isEmpty else { throw SourceError.empty("This CoomerFans post has no media.") }
        return media
    }

    // MARK: - Helpers

    private var baseHost: String {
        baseURL.host?.lowercased() ?? "coomerfans.com"
    }

    private func hasNextPage(_ document: Document, currentPage: Int) -> Bool {
        let wanted = String(currentPage + 1)
        for anchor in HTML.select(document, "a[href]") {
            let href = HTML.attr(anchor, "href")
            if let components = URLComponents(string: href),
               let pageItem = components.queryItems?.first(where: { $0.name == "page" }),
               pageItem.value == wanted {
                return true
            }
            if HTML.text(anchor).lowercased() == "next" {
                return true
            }
        }
        return false
    }

    private func isPostPath(_ href: String) -> Bool {
        guard let url = URL(string: href, relativeTo: baseURL) else { return false }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        return parts.count >= 4 && parts[0].lowercased() == "p"
    }

    private func postID(from url: URL) -> String {
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if parts.count > 1, parts[0].lowercased() == "p" {
            return parts[1]
        }
        return parts.last ?? "post"
    }

    private func canonicalURL(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.query = nil
        components.fragment = nil
        return components.url?.absoluteString ?? url.absoluteString
    }

    private func isValidSegment(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 80 && value.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
    }

    private func shortTitle(_ raw: String, fallback: String) -> String {
        let line = raw
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
        let collapsed = line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.isEmpty { return fallback }
        return collapsed.count > 100 ? String(collapsed.prefix(100)) + "…" : collapsed
    }

    private func firstNonEmpty(_ values: [String]) -> String {
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
}
