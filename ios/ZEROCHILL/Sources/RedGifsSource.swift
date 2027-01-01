import Foundation

/// Sort choices shown on RedGifs for its Trending feed.
enum RedGifsOrder: String, CaseIterable, Identifiable {
    case trending = "trending"
    case topWeek = "top7"
    case topMonth = "top28"
    case latest = "latest"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trending: return "Trending"
        case .topWeek: return "Top This Week"
        case .topMonth: return "Top This Month"
        case .latest: return "Latest"
        }
    }

    var shortTitle: String {
        switch self {
        case .trending: return "Trending"
        case .topWeek: return "This Week"
        case .topMonth: return "This Month"
        case .latest: return "Latest"
        }
    }
}

/// One RedGifs creator from search or following results.
struct RedGifsUser: Identifiable, Hashable {
    let id: String
    let name: String
    let followers: Int?
    let gifs: Int?
    let avatarURL: String?
    let description: String?

    init?(json: [String: Any]) {
        let rawName = (json["username"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        guard !rawName.isEmpty else { return nil }
        name = rawName
        id = "redgifs|user|" + rawName.lowercased()
        followers = (json["followers"] as? NSNumber)?.intValue
        gifs = (json["gifs"] as? NSNumber)?.intValue
        avatarURL = (json["profileImageUrl"] as? String) ?? (json["profileImage"] as? String) ?? (json["avatar"] as? String)
        description = (json["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var creator: CreatorItem {
        CreatorItem(
            name: name,
            handle: name,
            avatarURL: avatarURL,
            pageURL: "https://www.redgifs.com/users/" + name,
            sourceID: "redgifs",
            sourceName: "RedGifs",
            mediaCount: gifs
        )
    }
}

/// One RedGifs niche (topic feed).
struct RedGifsNiche: Identifiable, Hashable {
    let id: String
    let name: String
    let gifs: Int?
    let subscribers: Int?
    let thumbnail: String?

    init?(json: [String: Any]) {
        let rawID = (json["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawID.isEmpty else { return nil }
        id = rawID
        name = (json["name"] as? String) ?? rawID.replacingOccurrences(of: "-", with: " ").capitalized
        gifs = (json["gifs"] as? NSNumber)?.intValue
        subscribers = (json["subscribers"] as? NSNumber)?.intValue
        thumbnail = (json["thumbnail"] as? String) ?? (json["cover"] as? String)
    }
}

/// One page of RedGifs search results: GIFs plus matching creators, niches and tags.
struct RedGifsSearchResult {
    var gifs: [[String: Any]]
    var users: [RedGifsUser]
    var niches: [RedGifsNiche]
    var tags: [String]
    var hasMore: Bool
}

/// RedGifs adapter. Used by the Feed tab and by saved RedGifs items.
/// Feed, search and account calls go to the public RedGifs API with a short-lived token.
final class RedGifsSource: SourceAdapter {
    let id = "redgifs"
    let displayName = "RedGifs"
    let shortLabel = "REDGIFS"
    var isEnabled: Bool { true }
    var capabilities: SourceCapabilities { SourceCapabilities() }

    var imageHeaders: [String: String] {
        ["User-Agent": RedGifsService.userAgent, "Referer": "https://www.redgifs.com/"]
    }

    /// Creator page: the creator's RedGifs uploads. Used when a synced RedGifs creator is opened from Library.
    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage {
        let username: String
        if let handle = creator.handle?.trimmingCharacters(in: .whitespacesAndNewlines), !handle.isEmpty {
            username = handle
        } else {
            let parts = (URL(string: creator.pageURL)?.pathComponents ?? []).filter { $0 != "/" && !$0.isEmpty }
            username = parts.last ?? ""
        }
        guard !username.isEmpty else {
            throw SourceError.parsing("RedGifs creator name")
        }
        let order = request.sort == .popular ? "top" : "latest"
        let result = try await RedGifsService.shared.userGifs(username: username, order: order, page: max(1, request.page))
        let posts = result.gifs.compactMap { gif -> MediaPost? in
            guard let item = RedGifsSource.item(from: gif) else { return nil }
            let gifID = RedGifsSource.gifID(from: item) ?? item.id
            return MediaPost(
                id: "redgifs|post|" + gifID,
                sourceID: "redgifs",
                sourceName: "RedGifs",
                creator: creator.name,
                creatorID: creator.pageURL,
                title: item.title,
                text: item.title,
                pageURL: item.pageURL,
                publishedAt: item.publishedAt,
                tags: item.tags ?? [],
                media: [item],
                durationSeconds: item.durationSeconds,
                popularity: item.popularity
            )
        }
        return MediaPostPage(posts: posts, hasMore: result.hasMore, total: nil)
    }

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        var rawURL = item.mediaURL
        if rawURL == nil || rawURL?.isEmpty == true, let gifID = RedGifsSource.gifID(from: item) {
            let gif = try await RedGifsService.shared.gif(id: gifID)
            rawURL = RedGifsSource.mediaURL(from: gif)
        }
        guard let raw = rawURL, !raw.isEmpty, let url = URL(string: raw) else {
            throw SourceError.unsupported
        }
        let referer = item.pageURL ?? "https://www.redgifs.com/"
        return [
            ResolvedMedia(
                url: url.absoluteString,
                kind: item.kind,
                headers: ["User-Agent": RedGifsService.userAgent, "Referer": referer],
                referer: referer,
                label: "HD"
            )
        ]
    }

    static func gifID(from item: MediaItem) -> String? {
        let prefix = "redgifs|gif|"
        if item.id.hasPrefix(prefix) {
            return String(item.id.dropFirst(prefix.count))
        }
        guard let raw = item.pageURL, let url = URL(string: raw) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if let marker = parts.firstIndex(where: { $0 == "watch" || $0 == "ifr" }), marker + 1 < parts.count {
            return parts[marker + 1]
        }
        return nil
    }

    static func mediaURL(from gif: [String: Any]) -> String? {
        let type = (gif["type"] as? NSNumber)?.intValue ?? 1
        let keys = type == 2 ? ["hd", "sd", "poster", "thumbnail", "vthumbnail"] : ["hd", "sd", "silent", "poster"]
        guard let urls = gif["urls"] as? [String: Any] else { return nil }
        for key in keys {
            if let value = urls[key] as? String, !value.isEmpty { return value }
        }
        return nil
    }

    /// Turns one RedGifs API gif object into a ZEROCHILL media item.
    static func item(from gif: [String: Any]) -> MediaItem? {
        guard let gifID = (gif["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !gifID.isEmpty else {
            return nil
        }
        let userName = (gif["userName"] as? String) ?? ""
        let tags = (gif["tags"] as? [Any] ?? []).compactMap { $0 as? String }
        let description = (gif["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title: String
        if !description.isEmpty {
            title = description
        } else if !tags.isEmpty {
            title = tags.prefix(3).joined(separator: ", ")
        } else if !userName.isEmpty {
            title = userName
        } else {
            title = "RedGifs"
        }
        let type = (gif["type"] as? NSNumber)?.intValue ?? 1
        let urls = gif["urls"] as? [String: Any] ?? [:]
        let mediaRaw = mediaURL(from: gif)
        let thumb = (urls["poster"] as? String) ?? (urls["thumbnail"] as? String) ?? (urls["vthumbnail"] as? String)
        let duration = (gif["duration"] as? NSNumber)?.doubleValue
        let width = (gif["width"] as? NSNumber)?.doubleValue ?? 0
        let height = (gif["height"] as? NSNumber)?.doubleValue ?? 0
        let aspect = (width > 0 && height > 0) ? width / height : nil
        let likes = (gif["likes"] as? NSNumber)?.intValue
        let views = (gif["views"] as? NSNumber)?.intValue
        let published = (gif["createDate"] as? NSNumber)?.doubleValue
        let imageOnly = type == 2 || (type != 1 && (mediaRaw.map { isDirectImageURL($0) } ?? false))
        let page = "https://www.redgifs.com/watch/" + gifID
        let creatorPage = userName.isEmpty ? nil : "https://www.redgifs.com/users/" + userName
        return MediaItem(
            id: "redgifs|gif|" + gifID,
            title: title,
            thumbnailURL: thumb,
            pageURL: page,
            mediaURL: mediaRaw,
            kind: imageOnly ? .image : .video,
            sourceID: "redgifs",
            sourceName: "RedGifs",
            creator: userName.isEmpty ? nil : userName,
            creatorID: creatorPage,
            durationSeconds: duration,
            aspectRatio: aspect,
            postText: description.isEmpty ? nil : description,
            publishedAt: published,
            tags: tags,
            popularity: likes,
            views: views
        )
    }
}

/// Talks to api.redgifs.com. The anonymous token is tied to one IP and one
/// User-Agent, so every request uses the same User-Agent and Referer.
actor RedGifsService {
    static let shared = RedGifsService()
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private let apiBase = "https://api.redgifs.com"
    private let referer = "https://www.redgifs.com/"
    private let session: URLSession
    private var anonToken: String?
    private var anonExpiry = Date.distantPast
    private var userToken: String?
    private var userExpiry = Date.distantPast

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        session = URLSession(configuration: config)
    }

    // MARK: - Requests

    private func perform(_ request: URLRequest) async throws -> (status: Int, data: Data) {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data)
    }

    private func temporaryToken() async throws -> String {
        if let token = anonToken, Date() < anonExpiry { return token }
        guard let url = URL(string: apiBase + "/v2/auth/temporary") else {
            throw SourceError.parsing("RedGifs token link")
        }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (status, data) = try await perform(request)
        guard status == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = object["token"] as? String, !token.isEmpty else {
            throw SourceError.http(status)
        }
        anonToken = token
        anonExpiry = Date().addingTimeInterval(20 * 60)
        return token
    }

    private func loggedInToken() async -> String? {
        if let token = userToken, Date() < userExpiry { return token }
        guard let token = await SourceAccountStore.shared.redGifsIDToken(), !token.isEmpty else {
            return nil
        }
        userToken = token
        userExpiry = Date().addingTimeInterval(45 * 60)
        return token
    }

    private func requestJSON(
        path: String,
        token: String,
        method: String = "GET",
        body: Data? = nil
    ) async throws -> (status: Int, object: Any) {
        guard let url = URL(string: apiBase + "/v2/" + path) else {
            throw SourceError.parsing("RedGifs route")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (status, data) = try await perform(request)
        let object = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) ?? [:]
        return (status, object)
    }

    /// JSON with the anonymous token (or the account token when signed in).
    private func publicJSON(path: String) async throws -> Any {
        var token: String
        if let existing = await loggedInToken() {
            token = existing
        } else {
            token = try await temporaryToken()
        }
        var result = try await requestJSON(path: path, token: token)
        if result.status == 401 {
            anonToken = nil
            userToken = nil
            if let existing = await loggedInToken() {
                token = existing
            } else {
                token = try await temporaryToken()
            }
            result = try await requestJSON(path: path, token: token)
        }
        guard result.status == 200 else { throw SourceError.http(result.status) }
        return result.object
    }

    /// JSON that needs a RedGifs account token.
    private func accountJSON(path: String) async throws -> Any {
        guard let token = await loggedInToken() else {
            throw SourceError.blocked("Sign in to RedGifs first.")
        }
        var result = try await requestJSON(path: path, token: token)
        if result.status == 401 {
            userToken = nil
            guard let fresh = await loggedInToken() else {
                throw SourceError.blocked("Sign in to RedGifs first.")
            }
            result = try await requestJSON(path: path, token: fresh)
        }
        guard result.status == 200 else { throw SourceError.http(result.status) }
        return result.object
    }

    // MARK: - Feed and search

    func search(query: String, order: RedGifsOrder, page: Int, tag: String? = nil) async throws -> RedGifsSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let safePage = max(1, page)
        var path = "gifs/search?type=g&order=\(order.rawValue)&count=60&page=\(safePage)"
        if !trimmed.isEmpty {
            path += "&search_text=" + trimmed.urlEncoded
        }
        if let tag = tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
            path += "&tags=" + tag.urlEncoded
        }
        let object = try await publicJSON(path: path)
        let dict = object as? [String: Any] ?? [:]
        let gifs = dict["gifs"] as? [[String: Any]] ?? []
        let users = (dict["users"] as? [[String: Any]] ?? []).compactMap { RedGifsUser(json: $0) }
        let niches = (dict["niches"] as? [[String: Any]] ?? []).compactMap { RedGifsNiche(json: $0) }
        let tags = (dict["tags"] as? [Any] ?? []).compactMap { $0 as? String }
        let pages = (dict["pages"] as? NSNumber)?.intValue ?? 0
        let hasMore = pages > 0 ? safePage < pages : gifs.count >= 60
        return RedGifsSearchResult(gifs: gifs, users: users, niches: niches, tags: tags, hasMore: hasMore && !gifs.isEmpty)
    }

    func feed(query: String, order: RedGifsOrder, page: Int) async throws -> (gifs: [[String: Any]], hasMore: Bool) {
        let result = try await search(query: query, order: order, page: page)
        return (result.gifs, result.hasMore)
    }

    func niches(page: Int = 1, count: Int = 24) async throws -> [RedGifsNiche] {
        let safePage = max(1, page)
        let object = try await publicJSON(path: "niches?count=\(max(1, min(count, 50)))&page=\(safePage)")
        let dict = object as? [String: Any] ?? [:]
        return (dict["niches"] as? [[String: Any]] ?? []).compactMap { RedGifsNiche(json: $0) }
    }

    func nicheGifs(id: String, page: Int) async throws -> (gifs: [[String: Any]], hasMore: Bool) {
        let safePage = max(1, page)
        let object = try await publicJSON(path: "niches/\(id.urlEncoded)/gifs?count=60&page=\(safePage)")
        let dict = object as? [String: Any] ?? [:]
        let gifs = dict["gifs"] as? [[String: Any]] ?? []
        let pages = (dict["pages"] as? NSNumber)?.intValue ?? 0
        let hasMore = pages > 0 ? safePage < pages : gifs.count >= 60
        return (gifs, hasMore && !gifs.isEmpty)
    }

    func userGifs(username: String, order: String, page: Int) async throws -> (gifs: [[String: Any]], hasMore: Bool) {
        let safePage = max(1, page)
        let path = "users/\(username.urlEncoded)/search?count=60&page=\(safePage)&order=\(order)"
        let object = try await publicJSON(path: path)
        let dict = object as? [String: Any] ?? [:]
        let gifs = dict["gifs"] as? [[String: Any]] ?? []
        let pages = (dict["pages"] as? NSNumber)?.intValue ?? 0
        let hasMore = pages > 0 ? safePage < pages : gifs.count >= 60
        return (gifs, hasMore && !gifs.isEmpty)
    }

    func gif(id: String) async throws -> [String: Any] {
        let object = try await publicJSON(path: "gifs/" + id.urlEncoded)
        if let dict = object as? [String: Any] {
            if let gif = dict["gif"] as? [String: Any] { return gif }
            return dict
        }
        throw SourceError.parsing("RedGifs video")
    }

    // MARK: - Account

    /// True when the RedGifs login cookie can be exchanged for an account token.
    func hasAccount() async -> Bool {
        await loggedInToken() != nil
    }

    func me() async throws -> [String: Any] {
        let urlString = apiBase + "/v1/me"
        guard let token = await loggedInToken(), let url = URL(string: urlString) else {
            throw SourceError.blocked("Sign in to RedGifs first.")
        }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (status, data) = try await perform(request)
        guard status == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError.http(status)
        }
        return object
    }

    func following(page: Int) async throws -> (items: [[String: Any]], hasMore: Bool) {
        let safePage = max(1, page)
        let object = try await accountJSON(path: "me/following?count=100&page=\(safePage)")
        let dict = object as? [String: Any] ?? [:]
        let items = dict["items"] as? [[String: Any]] ?? []
        let pages = (dict["pages"] as? NSNumber)?.intValue ?? 1
        return (items, safePage < pages && !items.isEmpty)
    }

    func likes() async throws -> [String] {
        let object = try await accountJSON(path: "likes")
        if let list = object as? [Any] {
            return list.compactMap { $0 as? String }
        }
        if let dict = object as? [String: Any], let list = dict["likes"] as? [Any] {
            return list.compactMap { $0 as? String }
        }
        return []
    }
}
