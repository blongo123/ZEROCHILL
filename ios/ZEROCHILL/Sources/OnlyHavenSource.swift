import Foundation

/// OnlyHaven (cum.st) adapter: creator search, category creators, creator posts
/// (JSON API) and direct media resolution.
final class OnlyHavenSource: SourceAdapter {
    let id = "onlyhaven"
    let displayName = "OnlyHaven"
    let shortLabel = "ONLYHAVEN"

    private let config: SourceConfig.OnlyHaven
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient
    private let pageSize = 50

    private static let defaultCategoryValues: [String: String] = [
        "women": "woman",
        "men": "man",
        "trans_women": "trans_woman",
        "trans_men": "trans_man",
        "non_binary": "nonbinary",
        "groups": "group"
    ]

    init(
        config: SourceConfig.OnlyHaven,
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
        SourceCapabilities(creatorSearch: true, mediaSearch: false, feeds: false, galleries: true, links: false)
    }

    // MARK: - Request helpers

    private var baseURL: URL {
        URL(string: config.baseUrl) ?? URL(string: "https://cum.st/")!
    }

    private var timeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var requestHeaders: [String: String] {
        var headers = config.requestHeaders
        headers["User-Agent"] = config.userAgent
        headers["Accept"] = headers["Accept"] ?? "application/json,text/html,*/*;q=0.8"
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

    private func endpoint(_ route: String) -> URL? {
        URL(string: route, relativeTo: baseURL)?.absoluteURL
    }

    private func ensureEnabled() throws {
        if !isEnabled { throw SourceError.disabled(displayName) }
    }

    // MARK: - Capabilities

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SourcePage.empty() }
        let safePage = max(1, page)
        let offset = (safePage - 1) * pageSize
        let route = fillRoute(config.routes.creatorSearchApi, [
            "query": trimmed.urlEncoded,
            "limit": String(pageSize),
            "offset": String(offset)
        ])
        guard let target = endpoint(route) else { throw SourceError.parsing("creator search route") }
        let result = try await client.fetch(target, headers: requestHeaders, timeout: timeout, retries: config.retryCount)
        let creators = parseCreatorsJSON(result.data, query: trimmed, requiredGender: nil)
        let hasMore = creators.count >= pageSize
        return SourcePage(items: creators, hasMore: hasMore && !creators.isEmpty, nextPage: creators.isEmpty ? nil : safePage + 1)
    }

    func categoryCreators(category: String, page: Int) async throws -> SourcePage<CreatorItem> {
        try ensureEnabled()
        let values = config.categoryValues ?? Self.defaultCategoryValues
        let token = values[category] ?? category
        let safePage = max(1, page)
        let offset = (safePage - 1) * pageSize
        let template = config.routes.creatorCategoryApi
            ?? "api/v1/creators?gender={category}&content=imported&n={limit}&o={offset}"
        let route = fillRoute(template, [
            "category": token.urlEncoded,
            "limit": String(pageSize),
            "offset": String(offset)
        ])
        guard let target = endpoint(route) else { throw SourceError.parsing("category creators route") }
        let result = try await client.fetch(target, headers: requestHeaders, timeout: timeout, retries: config.retryCount)
        var creators = parseCreatorsJSON(result.data, query: nil, requiredGender: token)
        creators = creators.map { creator in
            var updated = creator
            updated.category = category
            return updated
        }
        let hasMore = creators.count >= pageSize
        return SourcePage(items: creators, hasMore: hasMore && !creators.isEmpty, nextPage: creators.isEmpty ? nil : safePage + 1)
    }

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        guard let parts = creatorParts(from: creator.pageURL) else {
            throw SourceError.parsing("creator link")
        }
        let safePage = max(1, page)
        let offset = (safePage - 1) * pageSize
        let route = fillRoute(config.routes.creatorPostsApi, [
            "service": parts.service.urlEncoded,
            "id": parts.id.urlEncoded,
            "offset": String(offset),
            "limit": String(pageSize)
        ])
        guard let target = endpoint(route) else { throw SourceError.parsing("creator posts route") }
        let result = try await client.fetch(target, headers: requestHeaders, timeout: timeout, retries: config.retryCount)
        let parsed = parsePostsJSON(result.data, creator: creator)
        let hasMore: Bool
        if let total = parsed.total {
            hasMore = offset + parsed.posts < total && !parsed.items.isEmpty
        } else {
            hasMore = parsed.posts >= pageSize && !parsed.items.isEmpty
        }
        return SourcePage(items: parsed.items, hasMore: hasMore, nextPage: parsed.items.isEmpty ? nil : safePage + 1)
    }

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        guard let direct = item.mediaURL, !direct.isEmpty else {
            throw SourceError.parsing("OnlyHaven items need a direct media URL")
        }
        let referer = item.pageURL ?? config.baseUrl
        let kind: MediaKind = item.kind
        return [ResolvedMedia(url: direct, kind: kind, headers: mediaHeaders(referer: referer), referer: referer, label: nil)]
    }

    // MARK: - JSON parsing

    private func parseCreatorsJSON(_ data: Data, query: String?, requiredGender: String?) -> [CreatorItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return []
        }
        var rows: [Any] = []
        if let array = root as? [Any] {
            rows = array
        } else if let object = root as? [String: Any] {
            for key in ["creators", "items", "results", "data"] {
                if let array = object[key] as? [Any] {
                    rows = array
                    break
                }
            }
        }
        var result: [CreatorItem] = []
        var seen = Set<String>()
        let needle = query?.lowercased() ?? ""
        for raw in rows {
            guard result.count < pageSize, let row = raw as? [String: Any] else { continue }
            let gender = firstString(row, ["gender"])
            if let required = requiredGender, !gender.isEmpty, gender.lowercased() != required.lowercased() {
                continue
            }
            let service = firstString(row, ["service"])
            let creatorID = firstString(row, ["id", "creatorId", "creator_id", "user"])
            guard service.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
                  creatorID.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
                continue
            }
            let display = firstString(row, ["displayName", "display_name"])
            let username = firstString(row, ["username", "handle"])
            var name = display.isEmpty ? firstString(row, ["name", "username"]) : display
            if name.isEmpty { name = creatorID }
            if !needle.isEmpty {
                let haystacks = [name.lowercased(), username.lowercased(), creatorID.lowercased()]
                if !haystacks.contains(where: { $0.contains(needle) }) { continue }
            }
            let avatarRaw = firstString(row, [
                "avatar", "avatarUrl", "avatar_url", "avatarPath", "avatar_path",
                "image", "imageUrl", "image_url", "picture", "thumb", "thumbnail", "photo"
            ])
            let pageURL = baseURL.absoluteString + "creators/" + service + "/" + creatorID
            guard seen.insert(pageURL).inserted else { continue }
            result.append(CreatorItem(
                name: name,
                avatarURL: normalizeURL(avatarRaw, base: baseURL) ?? avatarURL(service: service, id: creatorID),
                pageURL: pageURL,
                sourceID: id,
                sourceName: displayName,
                category: gender.isEmpty ? nil : gender
            ))
        }
        return result
    }

    private func parsePostsJSON(_ data: Data, creator: CreatorItem) -> (items: [MediaItem], posts: Int, total: Int?) {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return ([], 0, nil)
        }
        var rows: [Any] = []
        var total: Int?
        if let array = root as? [Any] {
            rows = array
        } else if let object = root as? [String: Any] {
            if let success = object["success"] as? Bool, success == false { return ([], 0, nil) }
            if let number = object["total"] as? NSNumber { total = number.intValue }
            for key in ["posts", "items", "results", "data"] {
                if let array = object[key] as? [Any] {
                    rows = array
                    break
                }
            }
        }
        var items: [MediaItem] = []
        var seen = Set<String>()
        for raw in rows {
            guard items.count < 400, let post = raw as? [String: Any] else { continue }
            var title = firstString(post, ["title", "captionText", "caption", "name"])
            if title.isEmpty { title = creator.name }
            var files: [[String: Any]] = []
            if let single = post["file"] as? [String: Any] { files.append(single) }
            for key in ["attachments", "files", "media"] {
                if let list = post[key] as? [Any] {
                    for element in list {
                        if let dict = element as? [String: Any] { files.append(dict) }
                    }
                }
            }
            for file in files {
                guard let mediaURL = mediaURL(from: file) else { continue }
                let lower = mediaURL.lowercased()
                let fileKind = firstString(file, ["kind"]).lowercased()
                let mime = firstString(file, ["mimeType", "mime_type", "mime"]).lowercased()
                let video = isDirectVideoURL(mediaURL)
                let audio = fileKind == "audio" || mime.hasPrefix("audio/") || isDirectAudioURL(mediaURL)
                let kind: MediaKind
                if audio {
                    // Audio files play through the same AVPlayer path as video.
                    kind = .video
                } else if video {
                    kind = .video
                } else if lower.contains(".gif") {
                    kind = .animated
                } else {
                    kind = .image
                }
                guard video || audio || isDirectImageURL(mediaURL) else { continue }
                guard seen.insert(mediaURL).inserted else { continue }
                let thumbnail = thumbnailURL(from: file)
                var duration: Double?
                if let number = file["durationMs"] as? NSNumber, number.doubleValue > 0 {
                    duration = number.doubleValue / 1000.0
                }
                items.append(MediaItem(
                    title: title,
                    thumbnailURL: thumbnail,
                    pageURL: creator.pageURL,
                    mediaURL: mediaURL,
                    kind: kind,
                    sourceID: id,
                    sourceName: displayName,
                    creator: creator.name,
                    creatorID: creator.pageURL,
                    durationSeconds: duration
                ))
                if items.count >= 400 { break }
            }
        }
        return (items, rows.count, total)
    }

    private func isDirectAudioURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        return [".mp3", ".m4a", ".wav", ".aac", ".ogg", ".opus", ".flac"].contains { path.hasSuffix($0) }
    }

    private func mediaURL(from file: [String: Any]) -> String? {
        let direct = firstString(file, ["url", "src"])
        let lowerDirect = direct.lowercased()
        if lowerDirect.hasPrefix("https://") || lowerDirect.hasPrefix("http://") {
            return direct
        }
        // Current OnlyHaven API: attachments identify media by storageKey/sha256
        // plus a list of variants such as "original.mp4" or "original.jpg".
        let key = storageKey(from: file)
        if !key.isEmpty {
            let variant = preferredVariant(from: file)
            let base = config.mediaBaseUrl.hasSuffix("/") ? config.mediaBaseUrl : config.mediaBaseUrl + "/"
            return base + key + "/" + variant
        }
        let raw = firstString(file, ["path", "file", "filename", "link", "source"])
        if let resolved = resolveMediaPath(raw) { return resolved }
        if let variants = file["variants"] as? [Any] {
            for variant in variants {
                guard let dict = variant as? [String: Any] else { continue }
                let value = firstString(dict, ["url", "src", "path", "link"])
                if let resolved = resolveMediaPath(value) { return resolved }
            }
        }
        return nil
    }

    private func thumbnailURL(from file: [String: Any]) -> String? {
        let raw = firstString(file, ["thumbnail", "thumb", "preview", "poster", "image", "screenshot", "thumbnailUrl", "thumbnail_url"])
        if !raw.isEmpty, let absolute = normalizeURL(raw, base: URL(string: config.imageBaseUrl)) { return absolute }
        let key = storageKey(from: file)
        guard !key.isEmpty else { return nil }
        let base = config.imageBaseUrl.hasSuffix("/") ? config.imageBaseUrl : config.imageBaseUrl + "/"
        return base + "thumbnail/" + key + "/preview.webp"
    }

    private func storageKey(from file: [String: Any]) -> String {
        var key = firstString(file, ["storageKey", "storage_key", "sha256", "id"])
        if key.isEmpty {
            let path = firstString(file, ["path"])
            if path.range(of: "^[0-9a-fA-F]{16,}$", options: .regularExpression) != nil { key = path }
        }
        while key.hasPrefix("/") { key.removeFirst() }
        while key.hasSuffix("/") { key.removeLast() }
        return key
    }

    private func preferredVariant(from file: [String: Any]) -> String {
        var first = ""
        if let variants = file["variants"] as? [Any] {
            for variant in variants {
                var name = ""
                if let dict = variant as? [String: Any] {
                    name = firstString(dict, ["name", "path", "filename", "url"])
                } else if let text = variant as? String {
                    name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard !name.isEmpty else { continue }
                let cleaned = name.split(separator: "/").last.map(String.init) ?? name
                if first.isEmpty { first = cleaned }
                if cleaned.lowercased().contains("original") { return cleaned }
            }
        }
        if !first.isEmpty { return first }
        let filename = firstString(file, ["name", "originalFilename", "filename"])
        let ext = fileExtension(of: filename)
        return "original." + (ext.isEmpty ? "jpg" : ext)
    }

    private func fileExtension(of name: String) -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let query = value.firstIndex(of: "?") { value = String(value[..<query]) }
        guard let dot = value.lastIndex(of: ".") else { return "" }
        let ext = value[value.index(after: dot)...].lowercased()
        return ["jpg", "jpeg", "png", "webp", "gif", "avif", "mp4", "webm", "m4v", "mov"].contains(ext) ? ext : ""
    }

    private func avatarURL(service: String, id: String) -> String? {
        let base = config.imageBaseUrl.hasSuffix("/") ? config.imageBaseUrl : config.imageBaseUrl + "/"
        return base + "creator/" + service + "/" + id + "/avatar.webp"
    }

    private func resolveMediaPath(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            return value
        }
        let trimmed = value.hasPrefix("/") ? String(value.dropFirst()) : value
        if isDirectVideoURL(trimmed) {
            let base = config.mediaBaseUrl.hasSuffix("/") ? config.mediaBaseUrl : config.mediaBaseUrl + "/"
            return base + trimmed
        }
        if isDirectImageURL(trimmed) {
            let base = config.imageBaseUrl.hasSuffix("/") ? config.imageBaseUrl : config.imageBaseUrl + "/"
            return base + trimmed
        }
        return normalizeURL(value, base: baseURL)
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

    private func creatorParts(from pageURL: String) -> (service: String, id: String)? {
        guard let url = URL(string: pageURL) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if let index = parts.firstIndex(of: "creators"), index + 2 < parts.count {
            return (parts[index + 1], parts[index + 2])
        }
        return nil
    }
}
