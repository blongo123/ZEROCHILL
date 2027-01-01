import Foundation

private struct LeakGalleryTagInfo: Hashable {
    let id: Int
    let slug: String
}

/// Extra details that only the single-media endpoint returns: tags, views,
/// likes and length. Listing rows do not include them.
private struct LeakGalleryMediaDetail: Sendable {
    let tags: [String]
    let duration: Double?
    let popularity: Int?
    let title: String
    let description: String
}

/// Holds the short-lived LeakGallery app token, tag list and media counts.
private actor LeakGalleryTokenStore {
    private var token: String?
    private var fetchedAt: Date?
    private var tags: [LeakGalleryTagInfo] = []
    private var mediaCounts: [String: Int] = [:]
    private var mediaDetails: [String: LeakGalleryMediaDetail] = [:]

    func currentToken(maxAge: TimeInterval) -> String? {
        guard let token = token, let fetchedAt = fetchedAt else { return nil }
        if Date().timeIntervalSince(fetchedAt) > maxAge { return nil }
        return token
    }

    func set(token: String, tags: [LeakGalleryTagInfo], username: String, mediaCount: Int?) {
        self.token = token
        self.fetchedAt = Date()
        if !tags.isEmpty { self.tags = tags }
        if let mediaCount = mediaCount {
            mediaCounts[username.lowercased()] = mediaCount
        }
    }

    func setMediaCount(_ count: Int, for username: String) {
        mediaCounts[username.lowercased()] = count
    }

    func allTags() -> [LeakGalleryTagInfo] {
        tags
    }

    func mediaCount(for username: String) -> Int? {
        mediaCounts[username.lowercased()]
    }

    func mediaDetail(for id: String) -> LeakGalleryMediaDetail? {
        mediaDetails[id]
    }

    func setMediaDetail(_ detail: LeakGalleryMediaDetail, for id: String) {
        mediaDetails[id] = detail
    }

    func invalidate() {
        token = nil
        fetchedAt = nil
    }
}

/// LeakGallery (leakgallery.com) adapter. The site renders its data into a
/// `ng-state` JSON block on every page, so listings, creator profiles and post
/// pages are read from that block. Creator galleries use the site's profile API
/// (`X-App-Token` from the page state) so numbered pagination works past the
/// first 40 items.
final class LeakGallerySource: SourceAdapter {
    let id = "leakgallery"
    let displayName = "LeakGallery"
    let shortLabel = "LEAKGALLERY"

    private let config: SourceConfig.LeakGallery
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let maxItems = 120
    private let pageSize = 40
    private let tokenStore = LeakGalleryTokenStore()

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

    var imageHeaders: [String: String] {
        var headers: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "image/*,video/*,*/*;q=0.8"
        ]
        let ref = config.refererOverride.isEmpty ? config.baseUrl : config.refererOverride
        if !ref.isEmpty { headers["Referer"] = ref }
        return headers
    }

    var postsPerPage: Int { pageSize }
    var handlesTagFilterServerSide: Bool { true }
    var pageLoadConcurrency: Int { 2 }
    var creatorPageLimit: Int { 8 }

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

    private var apiOrigin: String? {
        guard let url = URL(string: config.baseUrl), let scheme = url.scheme, let host = url.host else { return nil }
        return scheme + "://" + host
    }

    private var apiBase: String {
        config.apiBaseUrl.hasSuffix("/") ? config.apiBaseUrl : config.apiBaseUrl + "/"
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

    private func profileExtract(from state: [String: Any]) -> (profile: [String: Any], medias: [[String: Any]], mediaCount: Int?)? {
        for (key, value) in state where key.hasPrefix("httpGet:profile/") {
            guard let object = value as? [String: Any], let medias = object["medias"] as? [[String: Any]] else { continue }
            let profile = object["profile"] as? [String: Any] ?? [:]
            let count = PostText.intValue(object["mediaCount"]) ?? PostText.intValue(object["total"])
            return (profile, medias, count)
        }
        return nil
    }

    private func parseTagInfos(_ value: Any?) -> [LeakGalleryTagInfo] {
        guard let rows = value as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            let tagID = PostText.intValue(row["id"]) ?? 0
            let slug = string(row, "slug")
            guard tagID > 0, !slug.isEmpty else { return nil }
            return LeakGalleryTagInfo(id: tagID, slug: slug)
        }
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
            durationSeconds: double(row["duration"]),
            tags: leakTags(row["tags"]).isEmpty ? nil : leakTags(row["tags"]),
            popularity: engagement(
                likes: PostText.intValue(row["likes_count"] ?? row["likes"]),
                views: PostText.intValue(row["views_count"] ?? row["views"])
            )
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
            sourceName: displayName,
            mediaCount: PostText.intValue(profile["mediaCount"])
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

    // MARK: - Creator posts (paged through the profile API)

    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage {
        try ensureEnabled()
        let username = username(from: creator.pageURL) ?? creator.name
        guard username.range(of: "^[A-Za-z0-9_.-]{1,80}$", options: .regularExpression) != nil else {
            throw SourceError.parsing("LeakGallery creator link")
        }
        let page = max(1, request.page)
        let wantedTag = PostText.tagKey(request.tag ?? "")
        if !wantedTag.isEmpty {
            // The tag API only knows its own tag ids. A tag it does not know
            // matches no LeakGallery post, so never fall back to all posts.
            _ = try? await currentToken(username: username)
            let knownTags = await tokenStore.allTags()
            let isKnown = knownTags.contains { $0.slug.lowercased() == wantedTag } || Int(wantedTag) != nil
            if !isKnown {
                return MediaPostPage(posts: [], hasMore: false, total: 0)
            }
        }
        var rows: [[String: Any]]?

        if let token = try? await currentToken(username: username) {
            rows = try? await apiMedias(username: username, page: page, request: request, token: token)
            if rows == nil, let fresh = try? await refreshToken(username: username) {
                rows = try? await apiMedias(username: username, page: page, request: request, token: fresh)
            }
        }
        if rows == nil {
            let defaultRequest = page == 1
                && request.tag == nil
                && request.type == .all
                && (request.sort == .mostRecent || request.sort == .bestMatch)
            if defaultRequest {
                let fallback = try await firstPageFallback(username: username)
                rows = fallback.medias
                if let count = fallback.mediaCount {
                    await tokenStore.setMediaCount(count, for: username)
                }
            } else {
                throw SourceError.blocked("LeakGallery did not return this page.")
            }
        }
        let mediaRows = rows ?? []
        var posts: [MediaPost] = []
        var seen = Set<String>()
        for row in mediaRows {
            guard let post = makePost(from: row, username: username, creator: creator) else { continue }
            if seen.insert(post.id).inserted { posts.append(post) }
        }
        // The profile count covers all media, so it is only a valid total when
        // no type or tag filter is active.
        let unfiltered = (request.tag ?? "").isEmpty && request.type == .all
        let total: Int?
        if unfiltered {
            total = await tokenStore.mediaCount(for: username)
        } else {
            total = nil
        }
        let hasMore: Bool
        if let total = total {
            hasMore = page * pageSize < total && !posts.isEmpty
        } else {
            hasMore = mediaRows.count >= pageSize && !posts.isEmpty
        }
        return MediaPostPage(posts: posts, hasMore: hasMore, total: total)
    }

    func creatorTagOptions(creator: CreatorItem) async throws -> [String] {
        // Real per-post tags come from enrichPosts. The site tag list is global
        // and would add tags this creator never used.
        []
    }

    /// Fetches tags, views, likes and length for recent posts through the
    /// single-media JSON endpoint. A limited number of posts are enriched so a
    /// creator page stays fast.
    func enrichPosts(_ posts: [MediaPost]) async -> [MediaPost] {
        guard isEnabled, !posts.isEmpty else { return posts }
        let candidates = posts.filter { post in
            mediaID(from: post) != nil && (post.popularity == nil || post.tags.isEmpty)
        }
        guard !candidates.isEmpty else { return posts }
        let slice = Array(candidates.prefix(120))
        let user = slice.compactMap { username(from: $0.creatorID ?? $0.pageURL ?? "") }.first ?? ""
        guard !user.isEmpty, let token = try? await currentToken(username: user) else { return posts }
        var details: [String: LeakGalleryMediaDetail] = [:]
        var cursor = 0
        let batchSize = 6
        let deadline = Date().addingTimeInterval(15)
        while cursor < slice.count {
            if Task.isCancelled || Date() > deadline { break }
            let batch = Array(slice[cursor..<min(cursor + batchSize, slice.count)])
            cursor += batch.count
            await withTaskGroup(of: (String, LeakGalleryMediaDetail?).self) { group in
                for post in batch {
                    guard let id = mediaID(from: post) else { continue }
                    group.addTask {
                        let detail = await self.mediaDetail(id: id, username: user, token: token)
                        return (id, detail)
                    }
                }
                for await (id, detail) in group {
                    if let detail = detail { details[id] = detail }
                }
            }
        }
        guard !details.isEmpty else { return posts }
        return posts.map { post in
            guard let id = mediaID(from: post), let detail = details[id] else { return post }
            return applying(detail, to: post)
        }
    }

    func postDetail(for post: MediaPost) async throws -> MediaPost {
        try ensureEnabled()
        guard let id = mediaID(from: post) else { return post }
        let user = username(from: post.creatorID ?? post.pageURL ?? "") ?? post.creator ?? ""
        guard !user.isEmpty, let token = try? await currentToken(username: user) else { return post }
        guard let detail = await mediaDetail(id: id, username: user, token: token) else { return post }
        return applying(detail, to: post)
    }

    private func currentToken(username: String) async throws -> String {
        if let cached = await tokenStore.currentToken(maxAge: 600) { return cached }
        return try await refreshToken(username: username)
    }

    @discardableResult
    private func refreshToken(username: String) async throws -> String {
        await tokenStore.invalidate()
        guard let target = pageURL(username) else { throw SourceError.parsing("LeakGallery profile route") }
        let result = try await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount)
        guard let state = state(from: result.text),
              let token = state["APP_TOKEN"] as? String, !token.isEmpty else {
            throw SourceError.parsing("LeakGallery session token")
        }
        let tags = parseTagInfos(state["httpGet:tag"])
        let count = profileExtract(from: state)?.mediaCount
        await tokenStore.set(token: token, tags: tags, username: username, mediaCount: count)
        return token
    }

    private func apiMedias(username: String, page: Int, request: PostRequest, token: String) async throws -> [[String: Any]] {
        let apiBase = config.apiBaseUrl.hasSuffix("/") ? config.apiBaseUrl : config.apiBaseUrl + "/"
        guard var components = URLComponents(string: apiBase + "profile/" + username + "/" + String(max(1, page))) else {
            throw SourceError.parsing("LeakGallery profile route")
        }
        var typeValue = "All"
        switch request.type {
        case .photos: typeValue = "Photos"
        case .videos: typeValue = "Videos"
        default: typeValue = "All"
        }
        var sortValue = "MostRecent"
        switch request.sort {
        case .popular: sortValue = "MostLiked"
        case .duration: sortValue = "Longest"
        default: sortValue = "MostRecent"
        }
        var tagValue = "0"
        if let rawTag = request.tag, !PostText.tagKey(rawTag).isEmpty {
            let key = PostText.tagKey(rawTag)
            let tagList = await tokenStore.allTags()
            if let match = tagList.first(where: { $0.slug.lowercased() == key }) {
                tagValue = String(match.id)
            } else if let numeric = Int(key) {
                tagValue = String(numeric)
            }
        }
        components.queryItems = [
            URLQueryItem(name: "type", value: typeValue),
            URLQueryItem(name: "sort", value: sortValue),
            URLQueryItem(name: "tag", value: tagValue)
        ]
        guard let target = components.url else { throw SourceError.parsing("LeakGallery profile route") }
        var headers = pageHeaders
        headers["Accept"] = "application/json"
        headers["X-App-Token"] = token
        if let origin = apiOrigin { headers["Origin"] = origin }
        if headers["Referer"] == nil { headers["Referer"] = config.baseUrl }
        let result = try await client.fetch(target, headers: headers, timeout: timeout, retries: 0, minimumInterval: 0.05)
        guard let object = result.jsonObject as? [String: Any],
              let medias = object["medias"] as? [[String: Any]] else {
            throw SourceError.parsing("LeakGallery profile page")
        }
        return medias
    }

    private func firstPageFallback(username: String) async throws -> (medias: [[String: Any]], mediaCount: Int?) {
        guard let target = pageURL(username) else { throw SourceError.parsing("LeakGallery profile route") }
        let result = try await client.fetchText(target, headers: pageHeaders, timeout: timeout, retries: config.retryCount)
        guard let state = state(from: result.text), let extracted = profileExtract(from: state) else {
            throw SourceError.parsing("LeakGallery creator page")
        }
        return (extracted.medias, extracted.mediaCount)
    }

    private func makePost(from row: [String: Any], username: String, creator: CreatorItem) -> MediaPost? {
        guard let mediaID = intString(row["id"]) else { return nil }
        let filePath = cleanPath(string(row, "file_path"))
        guard !filePath.isEmpty else { return nil }
        let isVideo = bool(row["is_video"])
        let lower = filePath.lowercased()
        let kind: MediaKind = isVideo ? .video : (lower.contains(".gif") ? .animated : .image)
        let thumbPath = cleanPath(string(row, "thumbnail_path"))
        let caption = PostText.plain(fromHTML: string(row, "caption_title"), baseURL: config.baseUrl)
        let captionDisplay = PostText.displayText(caption)
        let title = captionDisplay.isEmpty ? "\(username) #\(mediaID)" : captionDisplay
        let added = PostText.parseDate(row["added"])
        let rawDuration = PostText.doubleValue(row["duration"])
        let duration = isVideo && (rawDuration ?? 0) > 0 ? rawDuration : nil
        let popularity = engagement(
            likes: PostText.intValue(row["likes_count"] ?? row["likes"]),
            views: PostText.intValue(row["views_count"] ?? row["views"])
        )
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        let slug = slugify(captionDisplay)
        let postSegments = slug.isEmpty ? "media-" + mediaID : slug + "-" + mediaID
        let postPage = base + username + "/" + postSegments
        let profilePage = creator.pageURL
        let tags = PostText.normalizedTags(leakTags(row["tags"]) + PostText.hashtags(in: title))
        let postRecordID = "leakgallery|post|" + mediaID
        let mediaURLString = cdnURL(filePath)
        let mediaItem = MediaItem(
            id: "leakgallery|" + mediaID,
            title: title,
            thumbnailURL: thumbPath.isEmpty ? nil : cdnURL(thumbPath),
            pageURL: postPage,
            mediaURL: mediaURLString,
            kind: kind,
            sourceID: id,
            sourceName: displayName,
            creator: creator.name,
            creatorID: profilePage,
            durationSeconds: duration,
            postID: postRecordID,
            postText: caption,
            publishedAt: added,
            addedAt: added,
            tags: tags,
            popularity: popularity
        )
        return MediaPost(
            id: postRecordID,
            sourceID: id,
            sourceName: displayName,
            creator: creator.name,
            creatorID: profilePage,
            title: title,
            text: caption,
            pageURL: postPage,
            publishedAt: added,
            addedAt: added,
            tags: tags,
            media: [mediaItem],
            durationSeconds: duration,
            popularity: popularity
        )
    }

    private func mediaID(from post: MediaPost) -> String? {
        let parts = post.id.split(separator: "|").map(String.init)
        guard parts.count >= 3, parts[0] == id, parts[1] == "post" else { return nil }
        let value = parts[2]
        return value.range(of: "^[0-9]{1,20}$", options: .regularExpression) != nil ? value : nil
    }

    private func leakTags(_ value: Any?) -> [String] {
        if let rows = value as? [[String: Any]] {
            return PostText.normalizedTags(rows.compactMap { row in
                let slug = string(row, "slug")
                return slug.isEmpty ? nil : slug
            })
        }
        if let list = value as? [String] {
            return PostText.normalizedTags(list)
        }
        if let single = value as? String {
            return PostText.normalizedTags([single])
        }
        return []
    }

    private func engagement(likes: Int?, views: Int?) -> Int? {
        let likeCount = max(0, likes ?? 0)
        let viewCount = max(0, views ?? 0)
        if likeCount == 0, viewCount == 0 { return nil }
        return likeCount * 3 + viewCount / 20
    }

    private func applying(_ detail: LeakGalleryMediaDetail, to post: MediaPost) -> MediaPost {
        var updated = post
        updated.tags = PostText.normalizedTags(post.tags + detail.tags)
        if let duration = detail.duration, duration > 0 {
            updated.durationSeconds = max(updated.durationSeconds ?? 0, duration)
        }
        if let popularity = detail.popularity {
            updated.popularity = max(updated.popularity ?? 0, popularity)
        }
        if updated.title.isEmpty, !detail.title.isEmpty { updated.title = detail.title }
        if updated.text.isEmpty, !detail.description.isEmpty { updated.text = detail.description }
        for index in updated.media.indices {
            if (updated.media[index].durationSeconds ?? 0) <= 0, let duration = detail.duration, duration > 0 {
                updated.media[index].durationSeconds = duration
            }
            if updated.media[index].popularity == nil {
                updated.media[index].popularity = updated.popularity
            }
            if updated.media[index].tags == nil || updated.media[index].tags?.isEmpty == true {
                updated.media[index].tags = updated.tags
            }
            if updated.media[index].postText == nil || updated.media[index].postText?.isEmpty == true {
                updated.media[index].postText = updated.text
            }
        }
        return updated
    }

    private func mediaDetail(id: String, username: String, token: String) async -> LeakGalleryMediaDetail? {
        if let cached = await tokenStore.mediaDetail(for: id) { return cached }
        if let fetched = await fetchMediaDetail(id: id, token: token) {
            await tokenStore.setMediaDetail(fetched, for: id)
            return fetched
        }
        if let fresh = try? await refreshToken(username: username), fresh != token,
           let fetched = await fetchMediaDetail(id: id, token: fresh) {
            await tokenStore.setMediaDetail(fetched, for: id)
            return fetched
        }
        return nil
    }

    private func fetchMediaDetail(id: String, token: String) async -> LeakGalleryMediaDetail? {
        guard let target = URL(string: apiBase + "media/" + id) else { return nil }
        var headers = pageHeaders
        headers["Accept"] = "application/json, text/plain, */*"
        headers["X-App-Token"] = token
        if let origin = apiOrigin { headers["Origin"] = origin }
        if headers["Referer"] == nil { headers["Referer"] = config.baseUrl }
        guard let result = try? await client.fetch(
            target,
            headers: headers,
            timeout: timeout,
            retries: 0,
            minimumInterval: 0.05
        ), let object = result.jsonObject as? [String: Any] else {
            return nil
        }
        let rawDuration = PostText.doubleValue(object["duration"])
        let duration = (rawDuration ?? 0) > 0 ? rawDuration : nil
        return LeakGalleryMediaDetail(
            tags: leakTags(object["tags"]),
            duration: duration,
            popularity: engagement(
                likes: PostText.intValue(object["likes_count"] ?? object["likes"]),
                views: PostText.intValue(object["views_count"] ?? object["views"])
            ),
            title: PostText.displayText(PostText.plain(fromHTML: string(object, "caption_title"), baseURL: config.baseUrl)),
            description: PostText.plain(fromHTML: string(object, "caption_description"), baseURL: config.baseUrl)
        )
    }

    private func slugify(_ raw: String) -> String {
        var out = ""
        var lastDash = false
        for scalar in raw.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastDash = false
            } else if !lastDash {
                out.append("-")
                lastDash = true
            }
        }
        var trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if trimmed.count > 60 { trimmed = String(trimmed.prefix(60)) }
        return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    // MARK: - Creator galleries (flat media for older callers)

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        let result = try await creatorPosts(creator: creator, request: PostRequest(page: page))
        let items = result.posts.flatMap { $0.media }
        return SourcePage(
            items: items,
            hasMore: result.hasMore,
            nextPage: result.hasMore ? page + 1 : nil
        )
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
