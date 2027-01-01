import Foundation
import Combine
import WebKit

/// One source that offers an account login for importing favorites and creators.
struct SourceLoginDescriptor: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let loginURL: String
    let cookieDomains: [String]
}

/// Result of one source sync.
struct SourceSyncOutcome {
    var verified: Bool
    var items: [MediaItem] = []
    var creators: [CreatorItem] = []
    var message: String? = nil

    static func notSignedIn(_ message: String? = nil) -> SourceSyncOutcome {
        SourceSyncOutcome(verified: false, message: message)
    }
}

/// Signs in to source websites inside the app, keeps their cookies in the
/// default WebKit store and imports favorites, likes and creators into Library.
@MainActor
final class SourceAccountStore: ObservableObject {
    static let shared = SourceAccountStore()

    static let sources: [SourceLoginDescriptor] = [
        SourceLoginDescriptor(
            id: "pawchive",
            title: "Pawchive",
            subtitle: "Favorite creators",
            loginURL: "https://pawchive.pw/account/login?location=/favorites",
            cookieDomains: ["pawchive.pw"]
        ),
        SourceLoginDescriptor(
            id: "onlyhaven",
            title: "OnlyHaven",
            subtitle: "Bookmarked creators",
            loginURL: "https://cum.st/auth/signin",
            cookieDomains: ["cum.st"]
        ),
        SourceLoginDescriptor(
            id: "leakgallery",
            title: "LeakGallery",
            subtitle: "Bookmarks and likes",
            loginURL: "https://leakgallery.com/login",
            cookieDomains: ["leakgallery.com"]
        ),
        SourceLoginDescriptor(
            id: "redgifs",
            title: "RedGifs",
            subtitle: "Likes and followed creators",
            loginURL: "https://www.redgifs.com/login",
            cookieDomains: ["redgifs.com"]
        ),
        SourceLoginDescriptor(
            id: "rule34video",
            title: "R34V",
            subtitle: "Favorite videos and subscriptions",
            loginURL: "https://rule34video.com/login/",
            cookieDomains: ["rule34video.com"]
        )
    ]

    static let unsupportedNote = "CoomerFans and Bunkr do not have an account login to import from."

    private enum Keys {
        static let signedIn = "zc.sourceAccounts.signedIn"
        static let messages = "zc.sourceAccounts.messages"
    }

    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    @Published private(set) var signedInIDs: Set<String>
    @Published private(set) var messages: [String: String]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var syncingID: String?
    @Published private(set) var isSyncingAll = false

    private let session: URLSession
    private var redGifsCache: (token: String, expiry: Date)?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        session = URLSession(configuration: config)
        signedInIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.signedIn) ?? [])
        messages = (UserDefaults.standard.dictionary(forKey: Keys.messages) as? [String: String]) ?? [:]
    }

    func descriptor(_ id: String) -> SourceLoginDescriptor? {
        Self.sources.first { $0.id == id }
    }

    func isSignedIn(_ id: String) -> Bool {
        signedInIDs.contains(id)
    }

    func isSyncing(_ id: String) -> Bool {
        syncingID == id
    }

    // MARK: - Sync

    func syncAll() async {
        guard !isSyncingAll else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }
        for source in Self.sources {
            await sync(source.id)
        }
    }

    /// Checks the login for one source and imports its favorites, likes and creators.
    func sync(_ sourceID: String) async {
        guard let source = descriptor(sourceID) else { return }
        guard syncingID == nil else { return }
        syncingID = sourceID
        errors[sourceID] = nil
        defer { syncingID = nil }
        do {
            let outcome: SourceSyncOutcome
            switch sourceID {
            case "pawchive":
                outcome = try await syncPawchive()
            case "onlyhaven":
                outcome = try await syncOnlyHaven()
            case "leakgallery":
                outcome = try await syncLeakGallery()
            case "redgifs":
                outcome = try await syncRedGifs()
            case "rule34video":
                outcome = try await syncRule34Video()
            default:
                outcome = .notSignedIn()
            }
            if outcome.verified {
                signedInIDs.insert(sourceID)
                persistSignedIn()
                let addedItems = LibraryStore.shared.importSyncedItems(outcome.items)
                let addedCreators = LibraryStore.shared.importSyncedCreators(outcome.creators)
                if addedItems == 0 && addedCreators == 0 {
                    messages[sourceID] = outcome.message ?? "Signed in. Nothing new to import yet."
                } else {
                    let itemWord = addedItems == 1 ? "favorite" : "favorites"
                    let creatorWord = addedCreators == 1 ? "creator" : "creators"
                    messages[sourceID] = "Imported \(addedItems) \(itemWord) and \(addedCreators) \(creatorWord)."
                }
            } else {
                signedInIDs.remove(sourceID)
                persistSignedIn()
                messages[sourceID] = nil
                errors[sourceID] = outcome.message ?? "Sign in to \(source.title) to import your favorites, likes and creators."
            }
            persistMessages()
        } catch let error as SourceError {
            if case .blocked = error {
                signedInIDs.remove(sourceID)
                persistSignedIn()
                messages[sourceID] = nil
                errors[sourceID] = "Sign in to \(source.title) to import your favorites, likes and creators."
            } else {
                errors[sourceID] = error.localizedDescription
            }
            persistMessages()
        } catch {
            errors[sourceID] = error.localizedDescription
            persistMessages()
        }
    }

    /// Signs out and clears the site cookies for this source. Imported items stay in Library.
    func signOut(_ sourceID: String) async {
        if let source = descriptor(sourceID) {
            await deleteCookies(for: source.cookieDomains)
        }
        if sourceID == "redgifs" {
            redGifsCache = nil
        }
        signedInIDs.remove(sourceID)
        messages[sourceID] = nil
        errors[sourceID] = nil
        persistSignedIn()
        persistMessages()
    }

    private func persistSignedIn() {
        UserDefaults.standard.set(Array(signedInIDs).sorted(), forKey: Keys.signedIn)
    }

    private func persistMessages() {
        UserDefaults.standard.set(messages, forKey: Keys.messages)
    }

    // MARK: - RedGifs account token (used by the Feed tab too)

    /// Exchanges the RedGifs browser login cookie for an account API token.
    func redGifsIDToken() async -> String? {
        if let cache = redGifsCache, Date() < cache.expiry, !cache.token.isEmpty {
            return cache.token
        }
        let cookie = await cookieHeader(for: ["redgifs.com"])
        guard !cookie.isEmpty else { return nil }
        let body = "client_id=e06c34dac7654821bcb37e0393b54350&grant_type=refresh_token".data(using: .utf8)
        let headers = [
            "Cookie": cookie,
            "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
            "Kinde-SDK": "JavaScript/4.1.1",
            "Origin": "https://www.redgifs.com",
            "Referer": "https://www.redgifs.com/",
            "Accept": "application/json"
        ]
        guard let result = try? await fetch("https://auth2.redgifs.com/oauth2/token", headers: headers, method: "POST", body: body),
              result.status == 200,
              let object = jsonObject(result.data) as? [String: Any],
              let token = object["id_token"] as? String, !token.isEmpty else {
            return nil
        }
        redGifsCache = (token, Date().addingTimeInterval(50 * 60))
        return token
    }

    // MARK: - Cookies

    private func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }

    private func cookies(for domains: [String]) async -> [HTTPCookie] {
        let all = await allCookies()
        return all.filter { cookie in
            domains.contains { domainMatches(cookie.domain, $0) }
        }
    }

    private func domainMatches(_ cookieDomain: String, _ domain: String) -> Bool {
        let value = cookieDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let target = domain.lowercased()
        return value == target || value.hasSuffix("." + target)
    }

    private func cookieHeader(for domains: [String]) async -> String {
        await cookies(for: domains)
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    private func deleteCookies(for domains: [String]) async {
        let list = await cookies(for: domains)
        let store = WKWebsiteDataStore.default().httpCookieStore
        for cookie in list {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.delete(cookie) {
                    continuation.resume()
                }
            }
        }
    }

    // MARK: - Small helpers

    private func fetch(
        _ urlString: String,
        headers: [String: String] = [:],
        method: String = "GET",
        body: Data? = nil
    ) async throws -> (status: Int, data: Data, finalURL: URL) {
        guard let url = URL(string: urlString) else {
            throw SourceError.parsing("Source account link")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        return (http?.statusCode ?? 0, data, http?.url ?? url)
    }

    private func jsonObject(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private func string(_ object: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            if let value = object[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let number = object[key] as? NSNumber {
                return number.stringValue
            }
        }
        return ""
    }

    private func collectDictionaries(from value: Any, into rows: inout [[String: Any]], depth: Int) {
        guard depth < 5 else { return }
        if let dict = value as? [String: Any] {
            rows.append(dict)
            for (_, child) in dict {
                if child is [String: Any] || child is [Any] {
                    collectDictionaries(from: child, into: &rows, depth: depth + 1)
                }
            }
        } else if let list = value as? [Any] {
            for child in list {
                collectDictionaries(from: child, into: &rows, depth: depth + 1)
            }
        }
    }

    private func rowsFromJSON(_ root: Any) -> [[String: Any]] {
        var rows: [[String: Any]] = []
        collectDictionaries(from: root, into: &rows, depth: 0)
        return rows
    }

    // MARK: - Pawchive

    private func syncPawchive() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["pawchive.pw"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let result = try await fetch("https://pawchive.pw/favorites", headers: [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml"
        ])
        guard result.status == 200, !result.finalURL.path.contains("login") else {
            return .notSignedIn()
        }
        let html = String(data: result.data, encoding: .utf8) ?? ""
        guard let doc = HTML.document(html, baseURL: "https://pawchive.pw/") else {
            return .notSignedIn("Pawchive sent a page that could not be read.")
        }
        let base = URL(string: "https://pawchive.pw/")
        var creators: [String: CreatorItem] = [:]
        for anchor in HTML.select(doc, "a[href]") {
            guard let href = HTML.absURL(anchor, "href", base: base), let url = URL(string: href) else { continue }
            let host = (url.host ?? "").lowercased()
            guard host == "pawchive.pw" || host.hasSuffix(".pawchive.pw") else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            // /{service}/user/{creatorId} and /{service}/user/{creatorId}/post/{postId}
            guard parts.count >= 3, parts[1] == "user" else { continue }
            let service = parts[0]
            guard service.range(of: "^[a-z][a-z0-9-]{1,20}$", options: .regularExpression) != nil else { continue }
            let user = parts[2]
            let key = service + "/" + user
            if creators[key] != nil { continue }
            var name = HTML.text(anchor)
            if name.count > 60 || name.lowercased().contains("favorite") { name = "" }
            if name.isEmpty, let img = HTML.first(anchor, "img") {
                name = HTML.attr(img, "alt")
            }
            if name.isEmpty || name.count > 60 { name = user }
            let page = "https://pawchive.pw/\(service)/user/\(user)"
            creators[key] = CreatorItem(
                id: "pawchive|creator|\(service)/\(user)",
                name: name,
                handle: user,
                avatarURL: "https://pawchive.pw/icons/\(service)/\(user)",
                pageURL: page,
                sourceID: "pawchive",
                sourceName: "Pawchive"
            )
        }
        let list = Array(creators.values)
        if list.isEmpty {
            return SourceSyncOutcome(verified: true, message: "Signed in. No Pawchive favorites were found yet.")
        }
        return SourceSyncOutcome(verified: true, creators: list)
    }

    // MARK: - OnlyHaven

    private func syncOnlyHaven() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["cum.st"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let result = try await fetch("https://cum.st/api/v1/bookmarks", headers: [
            "Cookie": cookie,
            "Accept": "application/json",
            "Referer": "https://cum.st/"
        ])
        if result.status == 401 || result.status == 403 || result.finalURL.path.contains("signin") {
            return .notSignedIn()
        }
        guard result.status == 200 else { throw SourceError.http(result.status) }
        guard let root = jsonObject(result.data) else {
            return .notSignedIn("OnlyHaven sent a response that could not be read.")
        }
        let rows = rowsFromJSON(root)
        var creators: [String: CreatorItem] = [:]
        for row in rows {
            if row["attachments"] != nil || row["variants"] != nil || row["storageKey"] != nil { continue }
            let service = string(row, ["service", "platform"])
            let creatorID = string(row, ["creatorId", "creator_id", "serviceId", "service_id", "id"])
            guard !service.isEmpty, !creatorID.isEmpty else { continue }
            let creatorName = string(row, ["creatorName", "creator_name", "username", "handle", "name", "displayName", "display_name"])
            let key = service + "/" + creatorID
            if creators[key] != nil { continue }
            let name = creatorName.isEmpty ? creatorID : creatorName
            let page = "https://cum.st/creators/\(service)/\(creatorID)"
            let avatarRaw = string(row, ["avatar", "avatarUrl", "avatar_url", "avatarPath", "avatar_path", "image", "imageUrl", "image_url", "profileImageUrl", "thumbnail"])
            let avatar = normalizeURL(avatarRaw, base: URL(string: "https://cum.st/")) ?? "https://img.cum.st/creator/\(service)/\(creatorID)/avatar.webp"
            creators[key] = CreatorItem(
                name: name,
                handle: creatorName.isEmpty ? nil : creatorName,
                avatarURL: avatar,
                pageURL: page,
                sourceID: "onlyhaven",
                sourceName: "OnlyHaven",
                postCount: PostText.intValue(row["postCount"] ?? row["post_count"]),
                videoCount: PostText.intValue(row["videoCount"] ?? row["video_count"]),
                imageCount: PostText.intValue(row["imageCount"] ?? row["image_count"])
            )
        }
        let list = Array(creators.values)
        if list.isEmpty {
            return SourceSyncOutcome(verified: true, message: "Signed in. No OnlyHaven bookmarks were found yet.")
        }
        return SourceSyncOutcome(verified: true, creators: list)
    }

    // MARK: - LeakGallery

    private func syncLeakGallery() async throws -> SourceSyncOutcome {
        let cookieList = await cookies(for: ["leakgallery.com"])
        guard let token = cookieList.first(where: { $0.name == "connected" })?.value, !token.isEmpty else {
            return .notSignedIn()
        }
        let headers = [
            "Authorization": "Bearer " + token,
            "Accept": "application/json",
            "Origin": "https://leakgallery.com",
            "Referer": "https://leakgallery.com/"
        ]
        var items: [MediaItem] = []
        var creators: [CreatorItem] = []
        var verified = false
        for type in ["video", "videos", "post", "posts", "media", "medias", "creator", "creators", "profile", "profiles"] {
            guard let result = try? await fetch("https://api.leakgallery.com/bookmarks/me/\(type)?folder=all", headers: headers) else { continue }
            if result.status == 401 { return .notSignedIn() }
            guard result.status == 200, let root = jsonObject(result.data) else { continue }
            verified = true
            let rows = rowsFromJSON(root)
            if type.contains("creator") || type.contains("profile") {
                creators.append(contentsOf: leakCreators(from: rows))
            } else {
                items.append(contentsOf: leakItems(from: rows))
            }
        }
        if let liked = try? await fetch("https://api.leakgallery.com/likes/me-media-like/1", headers: headers) {
            if liked.status == 401 { return .notSignedIn() }
            if liked.status == 200, let root = jsonObject(liked.data) {
                verified = true
                items.append(contentsOf: leakItems(from: rowsFromJSON(root)))
            }
        }
        guard verified else {
            return .notSignedIn("LeakGallery sign-in could not be checked. Sign in again.")
        }
        var seenItems = Set<String>()
        let uniqueItems = items.filter { seenItems.insert($0.id).inserted }
        var seenCreators = Set<String>()
        let uniqueCreators = creators.filter { seenCreators.insert($0.id).inserted }
        if uniqueItems.isEmpty && uniqueCreators.isEmpty {
            return SourceSyncOutcome(verified: true, message: "Signed in. No LeakGallery bookmarks or likes were found yet.")
        }
        return SourceSyncOutcome(verified: true, items: uniqueItems, creators: uniqueCreators)
    }

    private func leakItems(from rows: [[String: Any]]) -> [MediaItem] {
        let base = URL(string: "https://leakgallery.com/")
        var result: [MediaItem] = []
        var seen = Set<String>()
        for row in rows {
            if row["attachments"] != nil || row["variants"] != nil { continue }
            var mediaRaw = string(row, ["mediaUrl", "media_url", "fileUrl", "file_url", "videoUrl", "video_url", "url", "src", "media", "link", "path"])
            if let media = row["media"] as? [String: Any] {
                let nested = string(media, ["url", "src", "file", "link", "path", "mediaUrl", "media_url"])
                if !nested.isEmpty { mediaRaw = nested }
            }
            guard let media = normalizeURL(mediaRaw, base: base) else { continue }
            let idRaw = string(row, ["id", "_id", "mediaId", "media_id", "itemId", "item_id"])
            let key = "leakgallery|" + (idRaw.isEmpty ? media : idRaw)
            guard seen.insert(key).inserted else { continue }
            let title = string(row, ["title", "name", "description", "caption", "text", "filename"])
            let thumbRaw = string(row, ["thumbnail", "thumbnailUrl", "thumbnail_url", "poster", "thumb", "preview", "previewUrl", "image", "imageUrl"])
            let pageRaw = string(row, ["pageUrl", "page_url", "postUrl", "post_url", "link", "url", "sourceUrl", "source_url"])
            let duration = (row["duration"] as? NSNumber)?.doubleValue
            result.append(MediaItem(
                id: key,
                title: title.isEmpty ? "LeakGallery item" : title,
                thumbnailURL: normalizeURL(thumbRaw, base: base),
                pageURL: normalizeURL(pageRaw, base: base),
                mediaURL: media,
                kind: isDirectImageURL(media) ? .image : .video,
                sourceID: "leakgallery",
                sourceName: "LeakGallery",
                creator: string(row, ["creatorName", "creator_name", "username", "author", "model", "creator"]),
                durationSeconds: duration,
                tags: PostText.parseTags(row["tags"])
            ))
            if result.count >= 200 { break }
        }
        return result
    }

    private func leakCreators(from rows: [[String: Any]]) -> [CreatorItem] {
        let base = URL(string: "https://leakgallery.com/")
        var result: [CreatorItem] = []
        var seen = Set<String>()
        for row in rows {
            if row["media"] != nil || row["attachments"] != nil { continue }
            let name = string(row, ["name", "username", "creatorName", "creator_name", "displayName", "display_name", "title"])
            let pageRaw = string(row, ["pageUrl", "page_url", "profileUrl", "profile_url", "creatorUrl", "creator_url", "url", "link"])
            let idRaw = string(row, ["id", "_id", "creatorId", "creator_id"])
            guard !name.isEmpty else { continue }
            let page = normalizeURL(pageRaw, base: base) ?? (idRaw.isEmpty ? "" : "https://leakgallery.com/creators/\(idRaw)")
            guard !page.isEmpty, page.contains("leakgallery.com"), !page.contains("/media/"), !page.contains("/videos/"), !page.contains("/posts/"), !page.contains("/bookmarks") else { continue }
            guard seen.insert(page).inserted else { continue }
            let avatarRaw = string(row, ["avatar", "avatarUrl", "avatar_url", "image", "imageUrl", "image_url", "thumbnail"])
            let handle = string(row, ["username", "handle"])
            result.append(CreatorItem(
                name: name,
                handle: handle.isEmpty ? nil : handle,
                avatarURL: normalizeURL(avatarRaw, base: base),
                pageURL: page,
                sourceID: "leakgallery",
                sourceName: "LeakGallery"
            ))
            if result.count >= 100 { break }
        }
        return result
    }

    // MARK: - RedGifs

    private func syncRedGifs() async throws -> SourceSyncOutcome {
        guard await redGifsIDToken() != nil else {
            return .notSignedIn("Sign in to RedGifs to import your likes and followed creators.")
        }
        _ = try await RedGifsService.shared.me()
        var creators: [CreatorItem] = []
        var seenCreators = Set<String>()
        var page = 1
        while page <= 3 {
            let following = try await RedGifsService.shared.following(page: page)
            for item in following.items {
                let username = string(item, ["username"])
                guard !username.isEmpty else { continue }
                let name = string(item, ["name"])
                let pageRaw = string(item, ["url"])
                let pageURL = normalizeURL(pageRaw, base: URL(string: "https://www.redgifs.com/")) ?? "https://www.redgifs.com/users/\(username)"
                guard seenCreators.insert(username.lowercased()).inserted else { continue }
                let avatar = normalizeURL(string(item, ["profileImageUrl", "profileImage", "thumbnail", "avatar"]), base: URL(string: "https://www.redgifs.com/"))
                creators.append(CreatorItem(
                    name: name.isEmpty ? username : name,
                    handle: username,
                    avatarURL: avatar,
                    pageURL: pageURL,
                    sourceID: "redgifs",
                    sourceName: "RedGifs"
                ))
            }
            if !following.hasMore { break }
            page += 1
        }
        let likeIDs = try await RedGifsService.shared.likes()
        let wanted = Array(likeIDs.prefix(120))
        var items: [MediaItem] = []
        var cursor = 0
        while cursor < wanted.count {
            let batch = Array(wanted[cursor..<min(cursor + 6, wanted.count)])
            cursor += batch.count
            let fetched: [MediaItem] = await withTaskGroup(of: MediaItem?.self) { group in
                for gifID in batch {
                    group.addTask {
                        guard let gif = try? await RedGifsService.shared.gif(id: gifID) else { return nil }
                        return RedGifsSource.item(from: gif)
                    }
                }
                var collected: [MediaItem] = []
                for await item in group {
                    if let item = item { collected.append(item) }
                }
                return collected
            }
            items.append(contentsOf: fetched)
        }
        var seenItems = Set<String>()
        let uniqueItems = items.filter { seenItems.insert($0.id).inserted }
        if uniqueItems.isEmpty && creators.isEmpty {
            return SourceSyncOutcome(verified: true, message: "Signed in. No RedGifs likes or followed creators were found yet.")
        }
        return SourceSyncOutcome(verified: true, items: uniqueItems, creators: creators)
    }

    // MARK: - Rule34Video

    private func syncRule34Video() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["rule34video.com"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let headers = [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml",
            "Referer": "https://rule34video.com/"
        ]
        let my = try await fetch("https://rule34video.com/my/", headers: headers)
        guard my.status == 200, !my.finalURL.path.contains("login") else {
            return .notSignedIn()
        }
        let myHTML = String(data: my.data, encoding: .utf8) ?? ""
        guard let memberID = Regex.firstMatch("rule34video\\.com/members/(\\d+)", in: myHTML) ?? Regex.firstMatch("/members/(\\d+)/", in: myHTML) else {
            return SourceSyncOutcome(verified: true, message: "Signed in. Your Rule34Video profile was not found, so nothing was imported.")
        }
        var items: [MediaItem] = []
        if let fav = try? await fetch("https://rule34video.com/members/\(memberID)/favourites/videos/", headers: headers), fav.status == 200 {
            let html = String(data: fav.data, encoding: .utf8) ?? ""
            let posts = Rule34VideoSource.parseCards(from: html, baseURL: fav.finalURL.absoluteString)
            for post in posts {
                if let media = post.primaryMedia { items.append(media) }
            }
        }
        var creators: [CreatorItem] = []
        var seenCreators = Set<String>()
        if let subs = try? await fetch("https://rule34video.com/my/subscriptions/", headers: headers), subs.status == 200 {
            let html = String(data: subs.data, encoding: .utf8) ?? ""
            if let doc = HTML.document(html, baseURL: "https://rule34video.com/"), let base = URL(string: "https://rule34video.com/") {
                for anchor in HTML.select(doc, "a[href]") {
                    guard let href = HTML.absURL(anchor, "href", base: base), let url = URL(string: href) else { continue }
                    let host = (url.host ?? "").lowercased()
                    guard host == "rule34video.com" || host.hasSuffix(".rule34video.com") else { continue }
                    let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
                    guard parts.count >= 2, ["members", "models", "channels"].contains(parts[0]) else { continue }
                    if parts[0] == "members", parts[1] == memberID { continue }
                    if parts.contains("videos") || parts.contains("albums") { continue }
                    let page = url.absoluteString.hasSuffix("/") ? url.absoluteString : url.absoluteString + "/"
                    guard seenCreators.insert(page).inserted else { continue }
                    var name = HTML.text(anchor)
                    if name.count > 60 { name = "" }
                    if name.isEmpty, let img = HTML.first(anchor, "img") {
                        name = HTML.attr(img, "alt")
                    }
                    if name.isEmpty { name = parts.last ?? "Rule34Video creator" }
                    creators.append(CreatorItem(
                        name: name,
                        handle: parts.last,
                        avatarURL: HTML.absURL(HTML.first(anchor, "img"), "src", base: base),
                        pageURL: page,
                        sourceID: "rule34video",
                        sourceName: "R34V"
                    ))
                    if creators.count >= 100 { break }
                }
            }
        }
        var seenItems = Set<String>()
        let uniqueItems = items.filter { seenItems.insert($0.id).inserted }
        if uniqueItems.isEmpty && creators.isEmpty {
            return SourceSyncOutcome(verified: true, message: "Signed in. No Rule34Video favorites or subscriptions were found yet.")
        }
        return SourceSyncOutcome(verified: true, items: uniqueItems, creators: creators)
    }
}
