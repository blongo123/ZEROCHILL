import Foundation
import SwiftSoup

/// CoomerFans (coomerfans.com) adapter: creator search, creator galleries and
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
    private let maxItemsPerPage = 240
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
                avatarURL: avatar,
                pageURL: pageURL,
                sourceID: id,
                sourceName: displayName,
                category: platform.isEmpty ? nil : platform.lowercased()
            ))
        }
        return creators
    }

    // MARK: - Creator galleries

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        guard let creatorURL = URL(string: creator.pageURL),
              let host = creatorURL.host?.lowercased(),
              host == baseHost || host == "www." + baseHost else {
            throw SourceError.parsing("CoomerFans creator link")
        }
        let safePage = max(1, page)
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
        guard !cards.isEmpty else { return SourcePage.empty() }
        let hasNext = hasNextPage(document, currentPage: safePage) || cards.count >= resultPageSize

        var items: [MediaItem] = []
        var seen = Set<String>()
        var firstError: String?
        var cursor = 0
        while cursor < cards.count && items.count < maxItemsPerPage {
            let end = min(cursor + detailBatchSize, cards.count)
            let batch = Array(cards[cursor..<end])
            let batchStart = cursor
            cursor = end
            await withTaskGroup(of: (Int, [MediaItem], String?).self) { group in
                for (offset, card) in batch.enumerated() {
                    let index = batchStart + offset
                    group.addTask { [weak self] in
                        guard let self = self else { return (index, [], nil) }
                        do {
                            let media = try await self.fetchPostItems(
                                at: card.url,
                                fallbackTitle: card.title,
                                fallbackCreator: creator.name,
                                fallbackCreatorPage: creator.pageURL,
                                fallbackThumb: card.thumbnail
                            )
                            return (index, media, nil)
                        } catch {
                            return (index, [], error.localizedDescription)
                        }
                    }
                }
                var batchResults: [(Int, [MediaItem], String?)] = []
                for await entry in group { batchResults.append(entry) }
                batchResults.sort { $0.0 < $1.0 }
                for entry in batchResults {
                    if let error = entry.2 {
                        if firstError == nil { firstError = error }
                        continue
                    }
                    for item in entry.1 where items.count < maxItemsPerPage {
                        if seen.insert(item.id).inserted {
                            items.append(item)
                        }
                    }
                }
            }
        }
        if items.isEmpty, let error = firstError {
            throw SourceError.blocked("CoomerFans did not return media. \(error)")
        }
        return SourcePage(
            items: items,
            hasMore: hasNext && !items.isEmpty,
            nextPage: (hasNext && !items.isEmpty) ? safePage + 1 : nil
        )
    }

    private struct PostCard {
        let url: URL
        let title: String
        let thumbnail: String?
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

    /// Fetches one post page and returns one MediaItem per image or video.
    private func fetchPostItems(
        at postURL: URL,
        fallbackTitle: String,
        fallbackCreator: String?,
        fallbackCreatorPage: String?,
        fallbackThumb: String?
    ) async throws -> [MediaItem] {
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
        guard let body = HTML.first(document, "div.post-body") else {
            return []
        }
        let pageID = postID(from: postURL)
        let heading = HTML.text(HTML.first(document, "div.post-wrap h1"))
        let title = shortTitle(heading.isEmpty ? fallbackTitle : heading, fallback: "CoomerFans #" + pageID)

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

        var media: [(url: String, kind: MediaKind)] = []
        var seenURLs = Set<String>()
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
            media.append((resolved, kind))
        }
        guard !media.isEmpty else { return [] }

        let poster = HTML.absURL(HTML.first(document, "video[poster]"), "poster", base: result.finalURL)
        let firstImage = media.first(where: { $0.kind != .video })?.url
        let postPage = result.finalURL.absoluteString
        var items: [MediaItem] = []
        for (index, entry) in media.enumerated() {
            let thumb: String?
            if entry.kind == .video {
                thumb = poster ?? fallbackThumb ?? firstImage
            } else {
                thumb = entry.url
            }
            let itemID = "coomerfans|post|" + pageID + "|" + String(index) + "|" + entry.url
            items.append(MediaItem(
                id: itemID,
                title: title,
                thumbnailURL: thumb,
                pageURL: postPage,
                mediaURL: entry.url,
                kind: entry.kind,
                sourceID: id,
                sourceName: displayName,
                creator: creator,
                creatorID: creatorPage
            ))
        }
        return items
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
            let items = try await fetchPostItems(
                at: target,
                fallbackTitle: "CoomerFans #" + (parts.count > 1 ? parts[1] : ""),
                fallbackCreator: nil,
                fallbackCreatorPage: nil,
                fallbackThumb: nil
            )
            guard !items.isEmpty else { throw SourceError.empty("This CoomerFans post has no media.") }
            return SourcePage(items: items, hasMore: false, nextPage: nil)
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
        let expanded = try await fetchPostItems(
            at: postURL,
            fallbackTitle: item.title,
            fallbackCreator: item.creator,
            fallbackCreatorPage: item.creatorID,
            fallbackThumb: item.thumbnailURL
        )
        let media = expanded.map { entry -> ResolvedMedia in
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
