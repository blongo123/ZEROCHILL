import Foundation

/// LeakGallery (leakgallery.com) adapter. The site renders its data into a
/// `ng-state` JSON block on every page, so listings, creator profiles and post
/// pages are read from that block. Creator search uses the public search endpoint.
final class LeakGallerySource: SourceAdapter {
    let id = "leakgallery"
    let displayName = "LeakGallery"
    let shortLabel = "LEAKGALLERY"

    private let config: SourceConfig.LeakGallery
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let maxItems = 120

    init(
        config: SourceConfig.LeakGallery,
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
        SourceCapabilities(creatorSearch: true, mediaSearch: false, feeds: true, galleries: true, links: false)
    }

    // MARK: - Request helpers

    private var timeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var baseURL: URL {
        URL(string: config.baseUrl) ?? URL(string: "https://leakgallery.com/")!
    }

    private var cdnBase: String {
        config.cdnBaseUrl.hasSuffix("/") ? config.cdnBaseUrl : config.cdnBaseUrl + "/"
    }

    private var pageHeaders: [String: String] {
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        headers["Accept"] = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        if !config.refererOverride.isEmpty { headers["Referer"] = config.refererOverride }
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

    private func pageURL(_ path: String) -> URL? {
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        guard let baseURL = URL(string: base) else { return nil }
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.isEmpty { return baseURL }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
    }

    // MARK: - State parsing

    /// Extracts the `ng-state` JSON object from a LeakGallery page.
    private func state(from html: String) -> [String: Any]? {
        guard let raw = Regex.firstMatch(
            "(?is)<script[^>]+id=[\"']ng-state[\"'][^>]*>(.*?)</script>",
            in: html,
            options: [.caseInsensitive, .dotMatchesLineSeparators],
            group: 1
        ) else {
            return nil
        }
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
            return nil
        }
        return object
    }

    private func stateValue(_ state: [String: Any], keyPrefix: String) -> Any? {
        if let exact = state[keyPrefix] { return exact }
        for (key, value) in state where key.hasPrefix(keyPrefix) {
            return value
        }
        return nil
    }

    private func mediaItems(from rows: [[String: Any]], fallbackCreator: String?, creatorPage: String?) -> [MediaItem] {
        var items: [MediaItem] = []
        var seen = Set<String>()
        for row in rows {
            if items.count >= maxItems { break }
            guard let item = mediaItem(from: row, fallbackCreator: fallbackCreator, creatorPage: creatorPage) else { continue }
            guard seen.insert(item.id).inserted else { continue }
            items.append(item)
        }
        return items
    }

    private func mediaItem(from row: [String: Any], fallbackCreator: String?, creatorPage: String?) -> MediaItem? {
        guard let mediaID = intString(row["id"]) else { return nil }
        let filePath = cleanPath(string(row, "file_path"))
        guard !filePath.isEmpty else { return nil }
        let profile = row["profile"] as? [String: Any]
        let username = string(profile ?? [:], "username")
        let creator = fallbackCreator ?? (username.isEmpty ? nil : username)
        let title = firstNonEmpty([
            string(row, "caption_title"),
            string(row, "title"),
            creator.map { $0 + " #" + mediaID } ?? "LeakGallery #" + mediaID
        ])
        let isVideo = bool(row["is_video"])
        let lower = filePath.lowercased()
        let kind: MediaKind = isVideo ? .video : (lower.contains(".gif") ? .animated : .image)
        let thumbPath = cleanPath(string(row, "thumbnail_path"))
        let creatorURL: String?
        if let creator = creator, !creator.isEmpty {
            let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
            creatorURL = creatorPage ?? base + creator
        } else {
            creatorURL = creatorPage
        }
        return MediaItem(
            id: "leakgallery|" + mediaID,
            title: title,
            thumbnailURL: thumbPath.isEmpty ? nil : cdnURL(thumbPath),
            pageURL: creatorURL ?? config.baseUrl,
            mediaURL: cdnURL(filePath),
            kind: kind,
            sourceID: id,
            sourceName: displayName,
            creator: creator,
            creatorID: creatorURL,
            durationSeconds: double(row["duration"])
        )
    }

    // MARK: - Listings

    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        guard max(1, page) == 1 else { return SourcePage.empty() }
        let path: String
        let keyPrefix: String
        switch kind {
        case .latest:
            path = ""
            keyPrefix = "httpGet:popular/media/"
        case .hot:
            path = "most-liked"
            keyPrefix = "httpGet:most-liked"
        case .popular:
            path = "trending"
            keyPrefix = "httpGet:profile/trending"
        }
        guard let target = pageURL(path) else { throw SourceError.parsing("LeakGallery listing route") }
        let result = try await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount)
        guard let state = state(from: result.text) else {
            throw SourceError.parsing("LeakGallery page state")
        }
        let value = stateValue(state, keyPrefix: keyPrefix)
        var rows: [[String: Any]] = []
        if let list = value as? [[String: Any]] {
            rows = list
        } else if let object = value as? [String: Any], let medias = object["medias"] as? [[String: Any]] {
            rows = medias
        } else if kind == .popular {
            rows = []
        }
        let items = mediaItems(from: rows, fallbackCreator: nil, creatorPage: nil)
        return SourcePage(items: items, hasMore: false, nextPage: nil)
    }

    // MARK: - Creator search

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, max(1, page) == 1 else { return SourcePage.empty() }
        let apiBase = config.apiBaseUrl.hasSuffix("/") ? config.apiBaseUrl : config.apiBaseUrl + "/"
        let needle = trimmed.lowercased()
        if let target = URL(string: "search?q=" + trimmed.urlEncoded, relativeTo: URL(string: apiBase))?.absoluteURL {
            var headers = config.requestHeaders
            headers["User-Agent"] = config.userAgent
            headers["Accept"] = "application/json"
            headers["Referer"] = config.baseUrl
            if let result = try? await client.fetch(target, headers: headers, timeout: timeout, retries: config.retryCount),
               let rows = result.jsonObject as? [[String: Any]] {
                let creators = creators(from: rows, matching: needle)
                if !creators.isEmpty {
                    return SourcePage(items: creators, hasMore: false, nextPage: nil)
                }
            }
        }
        // Exact profile lookup: the public search endpoint does not always list
        // every uploader, so try the username page directly when it is valid.
        let lower = trimmed.lowercased()
        let reserved: Set<String> = ["search", "most-liked", "trending", "tag", "tags", "login", "signup", "upload", "models", "videos", "photos"]
        if trimmed.range(of: "^[A-Za-z0-9_.-]{2,80}$", options: .regularExpression) != nil, !reserved.contains(lower),
           let target = pageURL(trimmed) {
            if let result = try? await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount),
               let state = state(from: result.text) {
                for (key, value) in state where key.hasPrefix("httpGet:profile/") {
                    if let object = value as? [String: Any], let profile = object["profile"] as? [String: Any] {
                        let found = profileCreator(from: profile, fallbackName: trimmed)
                        return SourcePage(items: found.map { [$0] } ?? [], hasMore: false, nextPage: nil)
                    }
                }
            }
        }
        // Fallback: the SSR search page stores its matches in the page state.
        if let target = pageURL("search?q=" + trimmed.urlEncoded) {
            let result = try? await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount)
            if let text = result?.text, let state = state(from: text), let rows = stateValue(state, keyPrefix: "httpGet:search") as? [[String: Any]] {
                let creators = self.creators(from: rows, matching: needle)
                if !creators.isEmpty {
                    return SourcePage(items: creators, hasMore: false, nextPage: nil)
                }
            }
        }
        return SourcePage.empty()
    }

    private func profileCreator(from profile: [String: Any], fallbackName: String) -> CreatorItem? {
        let username = string(profile, "username")
        let name = username.isEmpty ? fallbackName : username
        guard name.range(of: "^[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil else { return nil }
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        return CreatorItem(
            id: "leakgallery|creator|" + name.lowercased(),
            name: name,
            avatarURL: normalizeURL(string(profile, "profile_pic"), base: baseURL),
            pageURL: base + name,
            sourceID: id,
            sourceName: displayName
        )
    }

    private func creators(from rows: [[String: Any]], matching needle: String? = nil) -> [CreatorItem] {
        var items: [CreatorItem] = []
        var seen = Set<String>()
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        for row in rows {
            guard items.count < 40 else { break }
            let username = string(row, "username")
            guard !username.isEmpty, username.range(of: "^[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil else { continue }
            if let needle = needle, !needle.isEmpty, !username.lowercased().contains(needle) { continue }
            let profileURL = base + username
            guard seen.insert(profileURL.lowercased()).inserted else { continue }
            let avatar = normalizeURL(string(row, "profile_pic"), base: baseURL)
            items.append(CreatorItem(
                id: "leakgallery|creator|" + username.lowercased(),
                name: username,
                avatarURL: avatar,
                pageURL: profileURL,
                sourceID: id,
                sourceName: displayName
            ))
        }
        return items
    }

    // MARK: - Creator galleries

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        guard max(1, page) == 1 else { return SourcePage.empty() }
        let username = username(from: creator.pageURL) ?? creator.name
        guard username.range(of: "^[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil else {
            throw SourceError.parsing("LeakGallery creator link")
        }
        guard let target = pageURL(username) else { throw SourceError.parsing("LeakGallery creator route") }
        let result = try await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount)
        guard let state = state(from: result.text) else {
            throw SourceError.parsing("LeakGallery creator page")
        }
        var profileObject: [String: Any]?
        for (key, value) in state where key.hasPrefix("httpGet:profile/") {
            if let object = value as? [String: Any], object["medias"] != nil {
                profileObject = object
                break
            }
        }
        guard let profile = profileObject, let medias = profile["medias"] as? [[String: Any]] else {
            throw SourceError.empty("This creator has no loaded media on LeakGallery.")
        }
        let items = mediaItems(from: medias, fallbackCreator: username, creatorPage: creator.pageURL)
        return SourcePage(items: items, hasMore: false, nextPage: nil)
    }

    private func username(from pageURL: String) -> String? {
        guard let url = URL(string: pageURL) else { return nil }
        return url.pathComponents.first { $0 != "/" && !$0.isEmpty }
    }

    // MARK: - Playback resolution

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        guard let direct = item.mediaURL, !direct.isEmpty else {
            throw SourceError.unsupported
        }
        let referer = item.pageURL ?? config.baseUrl
        let kind: MediaKind = item.kind
        return [
            ResolvedMedia(
                url: direct,
                kind: kind,
                headers: mediaHeaders(referer: referer),
                referer: referer,
                label: nil
            )
        ]
    }

    // MARK: - Helpers

    private func string(_ object: [String: Any], _ key: String) -> String {
        if let value = object[key] as? String {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let number = object[key] as? NSNumber {
            return number.stringValue
        }
        return ""
    }

    private func intString(_ value: Any?) -> String? {
        if let number = value as? NSNumber { return number.stringValue }
        if let text = value as? String, !text.isEmpty { return text }
        return nil
    }

    private func bool(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String { return text == "1" || text.lowercased() == "true" }
        return false
    }

    private func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String, let parsed = Double(text) { return parsed }
        return nil
    }

    private func cdnURL(_ path: String) -> String {
        let lower = path.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return path }
        return cdnBase + path
    }

    private func cleanPath(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("/") { value.removeFirst() }
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            return value
        }
        return value
    }

    private func firstNonEmpty(_ values: [String]) -> String {
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return "Untitled"
    }
}
