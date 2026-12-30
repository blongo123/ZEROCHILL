import Foundation
import SwiftSoup

/// Fapello adapter: creator search, media listings, creator galleries and post resolution.
/// All URLs, selectors and patterns come from SourceConfig.
final class FapelloSource: SourceAdapter {
    let id = "fapello"
    let displayName = "Fapello"
    let shortLabel = "FAPELLO"

    private let config: SourceConfig.Fapello
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let pageSize = 30

    private static let reservedSlugs: Set<String> = [
        "search", "search_v2", "s", "new", "hot", "videos", "trending", "popular", "ajax",
        "video", "welcome", "upload", "posts", "2257", "dmca", "terms", "privacy", "contact",
        "page", "tag", "tags", "category", "categories", "login", "signup", "register", "about",
        "help", "faq", "rss", "feed", "random", "live", "models", "model", "pornstars", "creator",
        "creators", "top", "latest", "best", "content", "legal", "support", "settings", "account",
        "notifications", "messages", "blog", "press", "advertise", "api", "popular_videos"
    ]

    init(
        config: SourceConfig.Fapello,
        global: SourceConfig.GlobalSettings,
        client: HTTPClient = .shared
    ) {
        self.config = config
        self.global = global
        self.client = client
    }

    var isEnabled: Bool {
        if global.sourceKillSwitchesEnabled {
            return config.enabled
        }
        return true
    }

    var capabilities: SourceCapabilities {
        SourceCapabilities(creatorSearch: true, mediaSearch: false, feeds: true, galleries: true, links: false)
    }

    // MARK: - Request helpers

    private var baseURL: URL {
        URL(string: config.baseUrl) ?? URL(string: "https://fapello.com/")!
    }

    private var baseHost: String {
        baseURL.host?.lowercased() ?? "fapello.com"
    }

    private var requestTimeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var ajaxTimeout: TimeInterval {
        Double(config.ajaxTimeoutMs) / 1000.0
    }

    private var pageHeaders: [String: String] {
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        if !config.refererOverride.isEmpty {
            headers["Referer"] = config.refererOverride
        }
        return headers
    }

    private var ajaxRequestHeaders: [String: String] {
        var headers = pageHeaders
        for (name, value) in config.ajaxHeaders {
            headers[name] = value
        }
        return headers
    }

    private func mediaHeaders(referer: String) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "video/*,image/*,*/*;q=0.8"
        ]
        headers["Referer"] = config.refererOverride.isEmpty ? referer : config.refererOverride
        return headers
    }

    private func endpoint(_ template: String, _ values: [String: String] = [:]) -> URL? {
        let route = fillRoute(template, values)
        return URL(string: route, relativeTo: baseURL)?.absoluteURL
    }

    private func ensureEnabled() throws {
        if !isEnabled {
            throw SourceError.disabled(displayName)
        }
    }

    // MARK: - Creator search

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SourcePage.empty() }
        let safePage = max(1, page)
        let offset = (safePage - 1) * pageSize
        let route = fillRoute(config.routes.search, [
            "query": trimmed.urlEncoded,
            "limit": String(pageSize),
            "offset": String(offset)
        ])
        guard let target = URL(string: route, relativeTo: baseURL)?.absoluteURL else {
            throw SourceError.parsing("search route")
        }
        let result = try await client.fetchText(
            target,
            headers: ajaxRequestHeaders,
            timeout: ajaxTimeout,
            retries: config.retryCount
        )
        if looksBlocked(result.text) {
            throw SourceError.blocked("Fapello search returned a verification page.")
        }
        let creators = parseCreatorsJSON(result.text, base: result.finalURL)
        let hasMore = creators.count >= pageSize || result.text.contains("\"has_more\":true") || result.text.contains("\"hasMore\":true")
        return SourcePage(items: creators, hasMore: hasMore && !creators.isEmpty, nextPage: creators.isEmpty ? nil : safePage + 1)
    }

    private func parseCreatorsJSON(_ body: String, base: URL) -> [CreatorItem] {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return []
        }
        var creators: [CreatorItem] = []
        var seen = Set<String>()

        func walk(_ value: Any, depth: Int) {
            if depth > 5 || creators.count >= 40 { return }
            if let array = value as? [Any] {
                for item in array { walk(item, depth: depth + 1) }
                return
            }
            guard let object = value as? [String: Any] else { return }
            let rawURL = firstString(object, ["url", "profile_url", "profileUrl", "href"])
            let name = firstString(object, ["displayName", "display_name", "name", "title", "username", "model"])
            if let resolved = normalizeURL(rawURL, base: base), isCreatorURL(resolved), !name.isEmpty {
                let key = canonicalKey(resolved)
                if seen.insert(key).inserted {
                    let avatarRaw = firstString(object, [
                        "image", "imageUrl", "image_url", "avatar", "avatarUrl", "avatar_url",
                        "thumb", "thumbnail", "poster"
                    ])
                    creators.append(CreatorItem(
                        name: name,
                        avatarURL: normalizeURL(avatarRaw, base: base),
                        pageURL: canonicalCreatorURL(resolved),
                        sourceID: id,
                        sourceName: displayName
                    ))
                }
            }
            for key in ["results", "models", "items", "data", "suggestions"] {
                if let nested = object[key] {
                    walk(nested, depth: depth + 1)
                }
            }
        }

        walk(root, depth: 0)
        return creators
    }

    private func firstString(_ object: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            if let value = object[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            } else if let number = object[key] as? NSNumber {
                return number.stringValue
            }
        }
        return ""
    }

    // MARK: - Listings

    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let safePage = max(1, page)
        let template: String
        switch kind {
        case .latest:
            template = safePage == 1 ? config.routes.listingNewFirst : config.routes.listingNewPage
        case .hot:
            template = safePage == 1 ? config.routes.listingHotFirst : config.routes.listingHotPage
        case .popular:
            template = safePage == 1 ? config.routes.popularVideosFirst : config.routes.popularVideosPage
        }
        guard let target = endpoint(template, ["page": String(safePage)]) else {
            throw SourceError.parsing("listing route")
        }
        let result = try await client.fetchText(
            target,
            headers: pageHeaders,
            timeout: requestTimeout,
            retries: config.retryCount
        )
        if looksBlocked(result.text) {
            throw SourceError.blocked("Fapello returned a verification page.")
        }
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("listing page")
        }
        let items = parseMediaCards(document, baseURL: result.finalURL.absoluteURL, creatorName: nil, creatorID: nil)
        let hasNext = hasNextPage(document, baseURL: result.finalURL.absoluteURL, currentPage: safePage)
        let hasMore = hasNext || items.count >= 16
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: items.isEmpty ? nil : safePage + 1)
    }

    // MARK: - Creator galleries

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let safePage = max(1, page)
        let slug = creatorSlug(from: creator.pageURL) ?? creator.name.lowercased()
        let template = safePage == 1 ? config.routes.creatorProfileFirst : config.routes.creatorProfilePage
        guard let target = endpoint(template, ["slug": slug.urlEncoded, "page": String(safePage)]) else {
            throw SourceError.parsing("creator route")
        }
        let result = try await client.fetchText(
            target,
            headers: pageHeaders,
            timeout: requestTimeout,
            retries: config.retryCount
        )
        if looksBlocked(result.text) {
            throw SourceError.blocked("Fapello returned a verification page.")
        }
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("creator page")
        }
        let items = parseMediaCards(
            document,
            baseURL: result.finalURL.absoluteURL,
            creatorName: creator.name,
            creatorID: creator.pageURL
        )
        let hasNext = hasNextPage(document, baseURL: result.finalURL.absoluteURL, currentPage: safePage)
        let hasMore = hasNext || items.count >= 16
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: items.isEmpty ? nil : safePage + 1)
    }

    // MARK: - Detail and playback resolution

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, !direct.isEmpty {
            let referer = item.pageURL ?? config.baseUrl
            let kind: MediaKind = isDirectVideoURL(direct) ? .video : (direct.lowercased().contains(".gif") ? .animated : .image)
            return [ResolvedMedia(url: direct, kind: kind, headers: mediaHeaders(referer: referer), referer: referer, label: nil)]
        }
        let detail = try await detail(for: item)
        return detail.media
    }

    func detail(for item: MediaItem) async throws -> SourceDetail {
        try ensureEnabled()
        guard let pageRaw = item.pageURL ?? item.mediaURL, let pageURL = URL(string: pageRaw) else {
            throw SourceError.notFound
        }
        let result = try await client.fetchText(
            pageURL,
            headers: pageHeaders,
            timeout: requestTimeout,
            retries: config.retryCount
        )
        if looksBlocked(result.text) {
            throw SourceError.blocked("Fapello returned a verification page.")
        }
        guard let document = HTML.document(result.text, baseURL: result.finalURL.absoluteString) else {
            throw SourceError.parsing("post page")
        }
        let finalURL = result.finalURL.absoluteURL
        let html = result.text

        let title = firstNonEmpty([
            metaContent(document, keys: ["property"], values: ["og:title", "twitter:title"]),
            HTML.text(HTML.first(document, "h1")),
            (try? document.title()) ?? "",
            item.title
        ])
        let description = firstNonEmpty([
            metaContent(document, keys: ["property"], values: ["og:description"]),
            metaContent(document, keys: ["name"], values: ["description"])
        ])

        var media: [ResolvedMedia] = []
        var seenURLs = Set<String>()
        var videos: [String] = []
        var images: [String] = []

        // Meta video/image tags
        let metaVideo = metaContent(document, keys: ["property", "name"], values: [
            "og:video", "og:video:url", "og:video:secure_url", "twitter:player:stream"
        ])
        if !metaVideo.isEmpty, let resolved = normalizeURL(metaVideo, base: finalURL) {
            videos.append(resolved)
        }
        let metaImage = metaContent(document, keys: ["property", "name"], values: ["og:image", "og:image:url", "twitter:image"])
        if !metaImage.isEmpty, let resolved = normalizeURL(metaImage, base: finalURL) {
            images.append(resolved)
        }

        // <video> and <source> tags
        for element in HTML.select(document, "video, source") {
            for attribute in ["src", "data-src", "data-url"] {
                let raw = HTML.attr(element, attribute)
                guard !raw.isEmpty, !raw.hasPrefix("data:") else { continue }
                if let resolved = normalizeURL(raw, base: finalURL), isDirectMediaURL(resolved) {
                    if isDirectVideoURL(resolved) {
                        videos.append(resolved)
                    } else {
                        images.append(resolved)
                    }
                }
            }
            if element.tagName().lowercased() == "video" {
                let poster = HTML.attr(element, "poster")
                if let resolved = normalizeURL(poster, base: finalURL), isDirectImageURL(resolved) {
                    images.append(resolved)
                }
            }
        }

        // JSON / inline script evidence
        for raw in Regex.allMatches(config.patterns.contentUrl, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators], group: 1).prefix(6) {
            let cleaned = unescapeSlashes(raw)
            if let resolved = normalizeURL(cleaned, base: finalURL) {
                if isDirectVideoURL(resolved) {
                    videos.append(resolved)
                } else if isDirectImageURL(resolved) {
                    images.append(resolved)
                }
            }
        }
        let scriptCandidates = Regex.allMatches(
            config.patterns.scriptMediaUrl,
            in: html,
            options: [.caseInsensitive, .dotMatchesLineSeparators],
            group: 0
        )
        var scriptVideos: [String] = []
        var scriptImages: [String] = []
        for raw in scriptCandidates.prefix(80) {
            let cleaned = unescapeSlashes(raw)
            guard let resolved = normalizeURL(cleaned, base: finalURL) else { continue }
            if isDirectVideoURL(resolved) {
                scriptVideos.append(resolved)
            } else if isDirectImageURL(resolved) {
                scriptImages.append(resolved)
            }
        }
        videos.append(contentsOf: preferredCDNFirst(scriptVideos, keepOnlyPreferred: true).prefix(4))
        images.append(contentsOf: preferredCDNFirst(scriptImages, keepOnlyPreferred: false).prefix(8))

        for url in videos {
            if seenURLs.insert(url).inserted {
                media.append(ResolvedMedia(
                    url: url,
                    kind: .video,
                    headers: mediaHeaders(referer: finalURL.absoluteString),
                    referer: finalURL.absoluteString,
                    label: nil
                ))
            }
        }
        for url in images {
            if seenURLs.insert(url).inserted {
                let kind: MediaKind = url.lowercased().contains(".gif") ? .animated : .image
                media.append(ResolvedMedia(
                    url: url,
                    kind: kind,
                    headers: mediaHeaders(referer: finalURL.absoluteString),
                    referer: finalURL.absoluteString,
                    label: nil
                ))
            }
        }

        guard !media.isEmpty else {
            throw SourceError.parsing("no playable media was found on this page")
        }

        var related: [MediaItem] = []
        let seenRelated = Set<String>([item.id])
        var relatedKeys = seenRelated
        let candidates = parseMediaCards(document, baseURL: finalURL, creatorName: item.creator, creatorID: item.creatorID)
        for candidate in candidates where candidate.pageURL != item.pageURL {
            if relatedKeys.insert(candidate.id).inserted {
                related.append(candidate)
            }
            if related.count >= 12 { break }
        }

        var updated = item
        updated.title = title
        updated.thumbnailURL = item.thumbnailURL ?? images.first
        if updated.mediaURL == nil, let firstVideo = videos.first {
            updated.mediaURL = nil // keep page-based unless the item was already direct
            _ = firstVideo
        }
        let primaryIsVideo = !videos.isEmpty
        updated.kind = primaryIsVideo ? .video : (images.first?.lowercased().contains(".gif") == true ? .animated : .image)

        return SourceDetail(item: updated, media: media, related: related, details: description.isEmpty ? nil : description)
    }

    private func preferredCDNFirst(_ urls: [String], keepOnlyPreferred: Bool) -> [String] {
        let hosts = Set(config.cdnHosts.map { $0.lowercased() })
        guard !hosts.isEmpty else { return urls }
        let matched = urls.filter { url in
            let host = host(of: url)
            return hosts.contains(host) || hosts.contains(where: { host.hasSuffix("." + $0) })
        }
        if matched.isEmpty { return keepOnlyPreferred ? [] : urls }
        let rest = urls.filter { !matched.contains($0) }
        return matched + (keepOnlyPreferred ? [] : rest)
    }

    private func metaContent(_ document: Document, keys: [String], values: [String]) -> String {
        let wanted = Set(values.map { $0.lowercased() })
        for meta in HTML.select(document, "meta") {
            for key in keys {
                let attribute = HTML.attr(meta, key).lowercased()
                if wanted.contains(attribute) {
                    let content = HTML.attr(meta, "content")
                    if !content.isEmpty { return content }
                }
            }
        }
        return ""
    }

    // MARK: - HTML parsing

    private func parseMediaCards(
        _ document: Document,
        baseURL: URL,
        creatorName: String?,
        creatorID: String?
    ) -> [MediaItem] {
        var items: [MediaItem] = []
        var seen = Set<String>()

        for anchor in HTML.select(document, config.selectors.mediaLinks) {
            var href = ""
            for attribute in ["href", "data-href", "data-url", "data-post", "data-permalink"] {
                let value = HTML.attr(anchor, attribute)
                if !value.isEmpty {
                    href = value
                    break
                }
            }
            guard let pageURL = normalizeURL(href, base: baseURL), isFapelloURL(pageURL) else { continue }
            let isPost = isPostURL(pageURL)
            let isDirect = isDirectMediaURL(pageURL)
            guard isPost || isDirect else { continue }
            if isPost && creatorSlug(from: pageURL) == nil && !pageURL.lowercased().contains("/video/") { continue }
            let key = canonicalKey(pageURL)
            guard seen.insert(key).inserted else { continue }

            var thumbnail = imageFrom(anchor, base: baseURL)
            if thumbnail == nil && isDirectImageURL(pageURL) {
                thumbnail = pageURL
            }
            let slug = creatorName ?? humanize(slug: creatorSlug(from: pageURL) ?? "")
            let title = cardTitle(anchor: anchor, fallback: titleFor(pageURL: pageURL, creator: slug))
            let video = isVideoCard(anchor: anchor, pageURL: pageURL)
            let kind: MediaKind
            if video {
                kind = .video
            } else if pageURL.lowercased().contains(".gif") {
                kind = .animated
            } else {
                kind = .image
            }
            let itemCreatorID: String?
            if let creatorID = creatorID {
                itemCreatorID = creatorID
            } else if let slugFromURL = creatorSlug(from: pageURL) {
                let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
                itemCreatorID = base + slugFromURL + "/"
            } else {
                itemCreatorID = nil
            }
            items.append(MediaItem(
                title: title,
                thumbnailURL: thumbnail,
                pageURL: isDirect ? nil : pageURL,
                mediaURL: isDirect ? pageURL : nil,
                kind: kind,
                sourceID: id,
                sourceName: displayName,
                creator: slug.isEmpty ? nil : slug,
                creatorID: itemCreatorID
            ))
            if items.count >= 60 { break }
        }
        return items
    }

    private func imageFrom(_ element: Element, base: URL) -> String? {
        var candidates: [Element] = []
        if element.tagName().lowercased() == "img" {
            candidates.append(element)
        }
        candidates.append(contentsOf: HTML.select(element, "img"))
        for image in candidates {
            for attribute in ["data-full", "data-original", "data-url", "data-src", "data-lazy-src", "src"] {
                let raw = HTML.attr(image, attribute)
                guard !raw.isEmpty, !raw.hasPrefix("data:") else { continue }
                if let url = normalizeURL(raw, base: base), isDirectImageURL(url) || url.contains("fapello") {
                    return url
                }
            }
            let srcset = HTML.attr(image, "srcset")
            if !srcset.isEmpty {
                let parts = srcset.split(separator: ",")
                for part in parts.reversed() {
                    let candidate = part.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
                    if let url = normalizeURL(candidate, base: base), isDirectImageURL(url) {
                        return url
                    }
                }
            }
        }
        return nil
    }

    private func cardTitle(anchor: Element, fallback: String) -> String {
        if let image = HTML.first(anchor, "img") {
            for attribute in ["alt", "title"] {
                let value = HTML.attr(image, attribute)
                if value.count >= 2 { return value }
            }
        }
        let text = HTML.text(anchor)
        if text.count >= 2, text.count <= 140 { return text }
        return fallback
    }

    private func isVideoCard(anchor: Element, pageURL: String) -> Bool {
        let html = ((try? anchor.outerHtml()) ?? "").lowercased()
        if html.contains("icon-play") || html.contains("fa-play") || html.contains("play-icon") || html.contains("video") {
            return true
        }
        return pageURL.lowercased().contains("/video/") || isDirectVideoURL(pageURL)
    }

    private func hasNextPage(_ document: Document, baseURL: URL, currentPage: Int) -> Bool {
        for link in HTML.select(document, config.selectors.nextPageLinks) {
            let rel = HTML.attr(link, "rel").lowercased()
            let href = HTML.attr(link, "href")
            if rel.contains("next") && !href.isEmpty {
                return true
            }
            if let resolved = normalizeURL(href, base: baseURL), resolved.contains("page-\(currentPage + 1)") {
                return true
            }
        }
        return false
    }

    private func looksBlocked(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("just a moment...") || lower.contains("cf-chl") || lower.contains("challenge-platform") {
            return true
        }
        return lower.contains("attention required") && lower.contains("cloudflare")
    }

    // MARK: - URL helpers

    private func isFapelloURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return false }
        if host == baseHost || host.hasSuffix("." + baseHost) { return true }
        for fallback in config.fallbackDomains {
            if let fallbackHost = URL(string: fallback)?.host?.lowercased(),
               host == fallbackHost || host.hasSuffix("." + fallbackHost) {
                return true
            }
        }
        return false
    }

    private func isCreatorURL(_ raw: String) -> Bool {
        guard isFapelloURL(raw), let url = URL(string: raw) else { return false }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard parts.count == 1, let slug = parts.first, !slug.isEmpty else { return false }
        let lowered = slug.lowercased()
        if Self.reservedSlugs.contains(lowered) { return false }
        return slug.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    }

    private func isPostURL(_ raw: String) -> Bool {
        guard isFapelloURL(raw), let url = URL(string: raw) else { return false }
        return Regex.matches(config.patterns.postPath, in: url.path)
    }

    private func canonicalCreatorURL(_ raw: String) -> String {
        guard let slug = creatorSlug(from: raw) else { return raw }
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        return base + slug + "/"
    }

    private func creatorSlug(from raw: String) -> String? {
        guard let url = URL(string: raw) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = parts.first else { return nil }
        let lowered = first.lowercased()
        if lowered == "video" || Self.reservedSlugs.contains(lowered) {
            return nil
        }
        return first
    }

    private func canonicalKey(_ raw: String) -> String {
        if let url = URL(string: raw) {
            let host = (url.host ?? "").lowercased()
            let path = url.path.hasSuffix("/") ? url.path : url.path + "/"
            return host + path.lowercased()
        }
        return raw.lowercased()
    }

    private func titleFor(pageURL: String, creator: String) -> String {
        let id = Regex.firstMatch("/([0-9]+)/?$", in: pageURL) ?? ""
        let base = creator.isEmpty ? "Post" : creator
        return id.isEmpty ? base : "\(base) #\(id)"
    }

    private func humanize(slug: String) -> String {
        slug.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private func unescapeSlashes(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\/", with: "/")
    }

    private func firstNonEmpty(_ values: [String]) -> String {
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
}
