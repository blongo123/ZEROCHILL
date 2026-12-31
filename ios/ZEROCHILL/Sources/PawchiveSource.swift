import Foundation

/// Pawchive (pawchive.pw) adapter: public read-only metadata API for archived
/// Patreon, Fanbox and SubscribeStar posts. Creator search uses the paginated
/// creator catalog (cached in memory and on disk), media search uses post search,
/// and creator galleries load creator posts plus missing post details.
final class PawchiveSource: SourceAdapter {
    let id = "pawchive"
    let displayName = "Pawchive"
    let shortLabel = "PAWCHIVE"

    private let config: SourceConfig.Pawchive
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let catalog = PawchiveCatalog()
    private let shelfSize = 24
    private let maxItemsPerPage = 400

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "avif", "jfif"]
    private static let videoExtensions: Set<String> = ["mp4", "webm", "m4v", "mov", "mkv"]
    private static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "ogg", "opus", "flac"]

    init(
        config: SourceConfig.Pawchive,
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
        SourceCapabilities(creatorSearch: true, mediaSearch: true, feeds: false, galleries: true, links: false, featuredShelf: true)
    }

    // MARK: - Request helpers

    private var timeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var catalogTimeout: TimeInterval {
        max(timeout, 25)
    }

    private var jsonHeaders: [String: String] {
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        headers["Accept"] = "application/json"
        return headers
    }

    private func mediaHeaders(referer: String) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "video/*,image/*,*/*;q=0.8"
        ]
        if !referer.isEmpty { headers["Referer"] = referer }
        return headers
    }

    private func ensureEnabled() throws {
        if !isEnabled { throw SourceError.disabled(displayName) }
    }

    private func apiURL(_ route: String) -> URL? {
        let base = config.apiBaseUrl.hasSuffix("/") ? config.apiBaseUrl : config.apiBaseUrl + "/"
        return URL(string: route, relativeTo: URL(string: base))?.absoluteURL
    }

    private func pageURL(service: String, creatorID: String) -> String {
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        return base + service + "/user/" + creatorID
    }

    // MARK: - Creator search

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return SourcePage.empty() }
        let creators = try await catalog.creators(config: config, client: client, timeout: catalogTimeout)
        let needle = trimmed.lowercased()
        let matches = creators.filter { $0.name.lowercased().contains(needle) || $0.id.lowercased() == needle }
        let safePage = max(1, page)
        let start = (safePage - 1) * shelfSize
        guard start < matches.count else { return SourcePage.empty() }
        let slice = Array(matches[start..<min(start + shelfSize, matches.count)])
        let items = slice.map { creatorItem(from: $0) }
        let hasMore = start + shelfSize < matches.count
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: hasMore ? safePage + 1 : nil)
    }

    /// Top creators by favorites, used for the OnlyFap "Pawchive" shelf.
    func featuredCreators(page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let creators = try await catalog.creators(config: config, client: client, timeout: catalogTimeout)
        let safePage = max(1, page)
        let start = (safePage - 1) * shelfSize
        guard start < creators.count else { return SourcePage.empty() }
        let slice = Array(creators[start..<min(start + shelfSize, creators.count)])
        let items = slice.map { creatorItem(from: $0) }
        let hasMore = start + shelfSize < creators.count
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: hasMore ? safePage + 1 : nil)
    }

    private func creatorItem(from creator: PawchiveCreator) -> CreatorItem {
        let base = config.baseUrl.hasSuffix("/") ? config.baseUrl : config.baseUrl + "/"
        return CreatorItem(
            id: "pawchive|creator|\(creator.service)/\(creator.id)",
            name: creator.name,
            avatarURL: base + "icons/" + creator.service + "/" + creator.id,
            pageURL: pageURL(service: creator.service, creatorID: creator.id),
            sourceID: id,
            sourceName: displayName
        )
    }

    // MARK: - Media search

    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return SourcePage.empty() }
        let safePage = max(1, page)
        let offset = (safePage - 1) * config.pageSize
        let route = "posts?q=" + trimmed.urlEncoded + "&o=" + String(offset)
        guard let target = apiURL(route) else { throw SourceError.parsing("Pawchive search route") }
        let result = try await client.fetch(target, headers: jsonHeaders, timeout: timeout, retries: config.retryCount)
        let rawRows = rows(from: result.data)
        let items = await mediaItems(from: rawRows, creatorName: nil, creatorPage: nil, allowDetails: safePage == 1)
        let hasMore = rawRows.count >= config.pageSize
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: hasMore ? safePage + 1 : nil)
    }

    // MARK: - Creator galleries

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        guard let parts = creatorParts(from: creator.pageURL) else {
            throw SourceError.parsing("Pawchive creator link")
        }
        let safePage = max(1, page)
        let offset = (safePage - 1) * config.pageSize
        let route = parts.service + "/user/" + parts.id + "?o=" + String(offset)
        guard let target = apiURL(route) else { throw SourceError.parsing("Pawchive creator route") }
        let result = try await client.fetch(target, headers: jsonHeaders, timeout: timeout, retries: config.retryCount)
        let rawRows = rows(from: result.data)
        let items = await mediaItems(from: rawRows, creatorName: creator.name, creatorPage: creator.pageURL, allowDetails: true)
        let hasMore = rawRows.count >= config.pageSize
        return SourcePage(items: items, hasMore: hasMore && !items.isEmpty, nextPage: hasMore ? safePage + 1 : nil)
    }

    // MARK: - Post media

    private func rows(from data: Data) -> [[String: Any]] {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return []
        }
        if let array = root as? [[String: Any]] { return array }
        if let object = root as? [String: Any], let array = object["posts"] as? [[String: Any]] { return array }
        return []
    }

    private func files(in object: [String: Any]) -> [[String: Any]] {
        var result: [[String: Any]] = []
        if let file = object["file"] as? [String: Any], !file.isEmpty {
            result.append(file)
        }
        if let attachments = object["attachments"] as? [[String: Any]] {
            for attachment in attachments where !attachment.isEmpty {
                result.append(attachment)
            }
        }
        return result
    }

    private func mediaItems(
        from rows: [[String: Any]],
        creatorName: String?,
        creatorPage: String?,
        allowDetails: Bool
    ) async -> [MediaItem] {
        var items: [MediaItem] = []
        var seen = Set<String>()
        // Posts whose listing row has no files need their detail fetched.
        // Fetch all of them in small batches instead of skipping most posts.
        var detailFiles: [Int: [[String: Any]]] = [:]
        if allowDetails {
            var pending: [(Int, String, String, String)] = []
            for (index, row) in rows.enumerated() {
                if !files(in: row).isEmpty { continue }
                let service = string(row, "service")
                let user = string(row, "user")
                let postID = string(row, "id")
                guard isValidService(service), isValidID(user), isValidID(postID) else { continue }
                let state = string(row, "preview_state")
                if (row["has_full"] as? Bool) == true || state == "pending" || state == "scraped" {
                    pending.append((index, service, user, postID))
                }
            }
            var cursor = 0
            while cursor < pending.count {
                let batch = Array(pending[cursor..<min(cursor + 6, pending.count)])
                cursor += batch.count
                await withTaskGroup(of: (Int, [[String: Any]]).self) { group in
                    for entry in batch {
                        let index = entry.0
                        let service = entry.1
                        let user = entry.2
                        let postID = entry.3
                        group.addTask { [weak self] in
                            guard let self = self,
                                  let detail = await self.postDetail(service: service, user: user, postID: postID) else {
                                return (index, [])
                            }
                            return (index, self.files(in: detail))
                        }
                    }
                    for await (index, detailList) in group {
                        detailFiles[index] = detailList
                    }
                }
            }
        }
        for (index, row) in rows.enumerated() {
            if items.count >= maxItemsPerPage { break }
            let service = string(row, "service")
            let user = string(row, "user")
            let postID = string(row, "id")
            guard isValidService(service), isValidID(user), isValidID(postID) else { continue }
            let postTitle = string(row, "title")
            var rowFiles = files(in: row)
            if rowFiles.isEmpty, let detail = detailFiles[index], !detail.isEmpty {
                rowFiles = detail
            }
            let postPage = pageURL(service: service, creatorID: user) + "/post/" + postID
            for file in rowFiles {
                guard let item = mediaItem(
                    file: file,
                    service: service,
                    user: user,
                    postID: postID,
                    postTitle: postTitle,
                    postPage: postPage,
                    creatorName: creatorName,
                    creatorPage: creatorPage
                ) else { continue }
                guard seen.insert(item.id).inserted else { continue }
                items.append(item)
                if items.count >= maxItemsPerPage { break }
            }
        }
        return items
    }

    private func postDetail(service: String, user: String, postID: String) async -> [String: Any]? {
        let route = service + "/user/" + user + "/post/" + postID
        guard let target = apiURL(route) else { return nil }
        guard let result = try? await client.fetch(target, headers: jsonHeaders, timeout: timeout, retries: 0),
              let object = result.jsonObject as? [String: Any] else { return nil }
        if let post = object["post"] as? [String: Any] { return post }
        return object
    }

    private func mediaItem(
        file: [String: Any],
        service: String,
        user: String,
        postID: String,
        postTitle: String,
        postPage: String,
        creatorName: String?,
        creatorPage: String?
    ) -> MediaItem? {
        var path = string(file, "path")
        guard !path.isEmpty, path.hasPrefix("/"), !path.contains(".."), !path.contains("//") else { return nil }
        if path.hasPrefix("/data/") { path = String(path.dropFirst(5)) }
        let lower = path.lowercased()
        let ext = lower.split(separator: "/").last.map { part -> String in
            guard let dot = part.lastIndex(of: ".") else { return "" }
            return String(part[part.index(after: dot)...])
        } ?? ""
        let isVideo = Self.videoExtensions.contains(ext)
        let isAudio = Self.audioExtensions.contains(ext)
        guard isVideo || isAudio || Self.imageExtensions.contains(ext) else { return nil }

        let fileBase = config.fileBaseUrl.hasSuffix("/") ? String(config.fileBaseUrl.dropLast()) : config.fileBaseUrl
        let thumbBase = config.thumbnailBaseUrl.hasSuffix("/") ? String(config.thumbnailBaseUrl.dropLast()) : config.thumbnailBaseUrl
        let identity = fileBase + path
        var mediaURL = identity
        let server = string(file, "server").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if isVideo, Regex.matches("^https://n[1-9][0-9]{0,2}\\.pawchive\\.pw$", in: server, options: []) {
            mediaURL = server + "/data" + path
        }
        let name = string(file, "name")
        let fallbackName = path.split(separator: "/").last.map(String.init) ?? "Media"
        let title = postTitle.isEmpty ? (name.isEmpty ? fallbackName : name) : postTitle
        // Audio files play through the same AVPlayer path as video.
        let kind: MediaKind = (isVideo || isAudio) ? .video : (ext == "gif" ? .animated : .image)
        return MediaItem(
            id: "pawchive|" + service + "/" + user + "/" + postID + "|" + path,
            title: title,
            thumbnailURL: (isVideo || isAudio) ? nil : thumbBase + path,
            pageURL: postPage,
            mediaURL: mediaURL,
            kind: kind,
            sourceID: id,
            sourceName: displayName,
            creator: creatorName ?? name,
            creatorID: creatorPage ?? pageURL(service: service, creatorID: user)
        )
    }

    // MARK: - Playback resolution

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        guard let direct = item.mediaURL, !direct.isEmpty, let target = URL(string: direct) else {
            throw SourceError.unsupported
        }
        let referer = item.pageURL ?? config.baseUrl
        return [
            ResolvedMedia(
                url: target.absoluteString,
                kind: item.kind,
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

    private func isValidService(_ value: String) -> Bool {
        value.range(of: "^[a-z][a-z0-9_-]{0,31}$", options: .regularExpression) != nil
    }

    private func isValidID(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9_-]{1,160}$", options: .regularExpression) != nil
    }

    private func creatorParts(from pageURL: String) -> (service: String, id: String)? {
        guard let url = URL(string: pageURL) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard parts.count >= 3, parts[1] == "user" else { return nil }
        let service = parts[0]
        let creatorID = parts[2]
        guard isValidService(service), isValidID(creatorID) else { return nil }
        return (service, creatorID)
    }
}

// MARK: - Creator catalog cache

private struct PawchiveCreator: Codable, Hashable {
    let service: String
    let id: String
    let name: String
    let favorited: Int
}

private struct PawchiveCatalogDisk: Codable {
    let savedAt: Double
    let creators: [PawchiveCreator]
}

/// Caches the large Pawchive creator catalog in memory and on disk so creator
/// search does not download it again for every request.
private actor PawchiveCatalog {
    private var memory: [PawchiveCreator]?
    private var memorySavedAt: Date?

    private var diskURL: URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let folder = base?.appendingPathComponent("ZEROCHILL", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("pawchive-creators.json")
    }

    func creators(
        config: SourceConfig.Pawchive,
        client: HTTPClient,
        timeout: TimeInterval
    ) async throws -> [PawchiveCreator] {
        let maxAge = TimeInterval(config.catalogMaxAgeSeconds)
        if let cached = memory, let savedAt = memorySavedAt, Date().timeIntervalSince(savedAt) < maxAge {
            return cached
        }
        if let disk = readDisk(), Date().timeIntervalSince1970 - disk.savedAt < maxAge {
            memory = disk.creators
            memorySavedAt = Date(timeIntervalSince1970: disk.savedAt)
            return disk.creators
        }
        do {
            let fetched = try await download(config: config, client: client, timeout: timeout)
            memory = fetched
            memorySavedAt = Date()
            writeDisk(fetched)
            return fetched
        } catch {
            // Serve a stale disk copy instead of failing the search.
            if let disk = readDisk() {
                memory = disk.creators
                memorySavedAt = Date(timeIntervalSince1970: disk.savedAt)
                return disk.creators
            }
            throw error
        }
    }

    private func download(
        config: SourceConfig.Pawchive,
        client: HTTPClient,
        timeout: TimeInterval
    ) async throws -> [PawchiveCreator] {
        let base = config.apiBaseUrl.hasSuffix("/") ? config.apiBaseUrl : config.apiBaseUrl + "/"
        guard let target = URL(string: "creators", relativeTo: URL(string: base))?.absoluteURL else {
            throw SourceError.parsing("Pawchive catalog route")
        }
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        headers["Accept"] = "application/json"
        let result = try await client.fetch(target, headers: headers, timeout: timeout, retries: config.retryCount, minimumInterval: 0.5)
        guard let rows = result.jsonObject as? [[String: Any]] else {
            throw SourceError.parsing("Pawchive creator catalog")
        }
        var unique: [String: PawchiveCreator] = [:]
        for row in rows {
            let service = (row["service"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let id = (row["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (row["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !service.isEmpty, !id.isEmpty, !name.isEmpty else { continue }
            var favorited = 0
            if let number = row["favorited"] as? NSNumber { favorited = max(0, number.intValue) }
            else if let text = row["favorited"] as? String { favorited = max(0, Int(text) ?? 0) }
            let key = service + "/" + id
            if unique[key] == nil {
                unique[key] = PawchiveCreator(service: service, id: id, name: name, favorited: favorited)
            }
        }
        guard !unique.isEmpty || rows.isEmpty else {
            throw SourceError.parsing("Pawchive creator catalog")
        }
        return unique.values.sorted { lhs, rhs in
            if lhs.favorited != rhs.favorited { return lhs.favorited > rhs.favorited }
            return (lhs.service + "/" + lhs.id) < (rhs.service + "/" + rhs.id)
        }
    }

    private func readDisk() -> PawchiveCatalogDisk? {
        guard let url = diskURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PawchiveCatalogDisk.self, from: data)
    }

    private func writeDisk(_ creators: [PawchiveCreator]) {
        guard let url = diskURL else { return }
        let payload = PawchiveCatalogDisk(savedAt: Date().timeIntervalSince1970, creators: creators)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
