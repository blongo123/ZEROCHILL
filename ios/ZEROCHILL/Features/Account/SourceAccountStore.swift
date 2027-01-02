import Foundation
import Combine
import WebKit
import SwiftSoup

/// One source that offers an account login for syncing favorites and creators.
struct SourceLoginDescriptor: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let loginURL: String
    let cookieDomains: [String]
    let userAgent: String
}

/// Account details read from a signed-in source website.
struct SourceAccountProfile: Codable, Hashable {
    var sourceID: String
    var memberID: String
    var username: String
    var avatarURL: String?
    var pageURL: String?
    var favoritesCount: Int?
    var subscriptionsCount: Int?
    var updatedAt: Double
}

/// Result of one source sync.
struct SourceSyncOutcome {
    var verified: Bool
    var items: [MediaItem] = []
    var creators: [CreatorItem] = []
    var profile: SourceAccountProfile? = nil
    var message: String? = nil

    static func notSignedIn(_ message: String? = nil) -> SourceSyncOutcome {
        SourceSyncOutcome(verified: false, message: message)
    }
}

/// What the source website says about the saved browser login.
enum SourceSessionState: Equatable {
    case signedIn
    case signedOut
    case unreachable
}

/// Signs in to source websites inside the app, keeps their cookies in the
/// default WebKit store and syncs favorites, likes and creators. Other sources
/// import into Library; RedGifs and R34V keep their account data inside the
/// Feed and R34V tabs only.
@MainActor
final class SourceAccountStore: ObservableObject {
    static let shared = SourceAccountStore()

    /// RedGifs and R34V account data stays inside their tabs and never goes into Library.
    static let tabOnlySourceIDs: Set<String> = ["redgifs", "rule34video"]

    static func keepsAccountDataInTab(_ sourceID: String) -> Bool {
        tabOnlySourceIDs.contains(sourceID)
    }

    static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static let sources: [SourceLoginDescriptor] = [
        SourceLoginDescriptor(
            id: "pawchive",
            title: "Pawchive",
            subtitle: "Favorite creators",
            loginURL: "https://pawchive.pw/account/login?location=/favorites",
            cookieDomains: ["pawchive.pw"],
            userAgent: mobileUserAgent
        ),
        SourceLoginDescriptor(
            id: "onlyhaven",
            title: "OnlyHaven",
            subtitle: "Bookmarked creators",
            loginURL: "https://cum.st/auth/signin",
            cookieDomains: ["cum.st"],
            userAgent: mobileUserAgent
        ),
        SourceLoginDescriptor(
            id: "leakgallery",
            title: "LeakGallery",
            subtitle: "Bookmarks and likes",
            loginURL: "https://leakgallery.com/login",
            cookieDomains: ["leakgallery.com"],
            userAgent: mobileUserAgent
        ),
        SourceLoginDescriptor(
            id: "redgifs",
            title: "RedGifs",
            subtitle: "Likes and followed creators",
            loginURL: "https://www.redgifs.com/login",
            cookieDomains: ["redgifs.com"],
            userAgent: RedGifsService.userAgent
        ),
        SourceLoginDescriptor(
            id: "rule34video",
            title: "R34V",
            subtitle: "Favourites, For you and subscriptions",
            loginURL: "https://rule34video.com/login/",
            cookieDomains: ["rule34video.com"],
            userAgent: Rule34VideoSource.userAgent
        )
    ]

    static let unsupportedNote = "CoomerFans and Bunkr do not have an account login to import from."

    private enum Keys {
        static let signedIn = "zc.sourceAccounts.signedIn"
        static let messages = "zc.sourceAccounts.messages"
        static let profiles = "zc.sourceAccounts.profiles"
        static let tabItems = "zc.sourceAccounts.tabItems"
        static let tabCreators = "zc.sourceAccounts.tabCreators"
        static let tabLiked = "zc.sourceAccounts.tabLiked"
        static let migratedOutOfLibrary = "zc.sourceAccounts.migratedOutOfLibrary"
        static let syncVersion = "zc.sourceAccounts.syncVersion"
    }

    private static let userAgent = mobileUserAgent

    private struct RedGifsTokenCache {
        let token: String
        let expiry: Date
        let cookie: String
    }

    @Published private(set) var signedInIDs: Set<String>
    @Published private(set) var messages: [String: String]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var profiles: [String: SourceAccountProfile] = [:]
    @Published private(set) var syncingIDs: Set<String> = []
    @Published private(set) var isSyncingAll = false
    /// Likes, favourites and followed artists kept inside the RedGifs Feed and R34V tabs.
    @Published private(set) var tabItems: [String: [MediaItem]] = [:]
    @Published private(set) var tabCreators: [String: [CreatorItem]] = [:]
    @Published private(set) var tabLikedIDs: [String: [String]] = [:]

    private let session: URLSession
    private var redGifsCache: RedGifsTokenCache?
    private var pendingSyncIDs: Set<String> = []
    private var isRestoring = false
    private var lastRestore = Date.distantPast

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        session = URLSession(configuration: config)
        signedInIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.signedIn) ?? [])
        messages = (UserDefaults.standard.dictionary(forKey: Keys.messages) as? [String: String]) ?? [:]
        if let data = UserDefaults.standard.data(forKey: Keys.profiles),
           let saved = try? JSONDecoder().decode([String: SourceAccountProfile].self, from: data) {
            profiles = saved
        }
        if let data = UserDefaults.standard.data(forKey: Keys.tabItems),
           let saved = try? JSONDecoder().decode([String: [MediaItem]].self, from: data) {
            tabItems = saved
        }
        if let data = UserDefaults.standard.data(forKey: Keys.tabCreators),
           let saved = try? JSONDecoder().decode([String: [CreatorItem]].self, from: data) {
            tabCreators = saved
        }
        if let data = UserDefaults.standard.data(forKey: Keys.tabLiked),
           let saved = try? JSONDecoder().decode([String: [String]].self, from: data) {
            tabLikedIDs = saved
        }
    }

    func profile(_ id: String) -> SourceAccountProfile? {
        profiles[id]
    }

    /// Cookie header for a signed-in source, used by source pages that need the account.
    func cookieHeader(forSourceID sourceID: String) async -> String {
        guard let source = descriptor(sourceID) else { return "" }
        return await cookieHeader(for: source.cookieDomains)
    }

    func descriptor(_ id: String) -> SourceLoginDescriptor? {
        Self.sources.first { $0.id == id }
    }

    func isSignedIn(_ id: String) -> Bool {
        signedInIDs.contains(id)
    }

    func isSyncing(_ id: String) -> Bool {
        syncingIDs.contains(id)
    }

    // MARK: - Data kept inside the R34V and Feed tabs

    func items(for sourceID: String) -> [MediaItem] {
        tabItems[sourceID] ?? []
    }

    func creators(for sourceID: String) -> [CreatorItem] {
        tabCreators[sourceID] ?? []
    }

    func isItemSaved(_ itemID: String, sourceID: String) -> Bool {
        (tabItems[sourceID] ?? []).contains { $0.id == itemID }
    }

    @discardableResult
    func toggleItemSaved(_ item: MediaItem) -> Bool {
        let sourceID = item.sourceID
        guard Self.keepsAccountDataInTab(sourceID) else { return false }
        let saved = !isItemSaved(item.id, sourceID: sourceID)
        setItemSaved(item, sourceID: sourceID, saved: saved)
        return saved
    }

    func setItemSaved(_ item: MediaItem, sourceID: String, saved: Bool) {
        guard Self.keepsAccountDataInTab(sourceID) else { return }
        var list = tabItems[sourceID] ?? []
        list.removeAll { $0.id == item.id }
        if saved { list.insert(item, at: 0) }
        tabItems[sourceID] = list
        persistTabData()
    }

    func isLiked(_ itemID: String, sourceID: String) -> Bool {
        (tabLikedIDs[sourceID] ?? []).contains(itemID)
    }

    @discardableResult
    func toggleLiked(_ itemID: String, sourceID: String) -> Bool {
        guard Self.keepsAccountDataInTab(sourceID) else { return false }
        var list = tabLikedIDs[sourceID] ?? []
        let liked: Bool
        if let index = list.firstIndex(of: itemID) {
            list.remove(at: index)
            liked = false
        } else {
            list.insert(itemID, at: 0)
            liked = true
        }
        tabLikedIDs[sourceID] = list
        persistTabData()
        return liked
    }

    func isCreatorFollowed(_ creator: CreatorItem) -> Bool {
        let key = Self.creatorKey(creator)
        return (tabCreators[creator.sourceID] ?? []).contains { Self.creatorKey($0) == key }
    }

    @discardableResult
    func toggleCreatorFollowed(_ creator: CreatorItem) -> Bool {
        let followed = !isCreatorFollowed(creator)
        setCreatorFollowed(creator, followed: followed)
        return followed
    }

    func setCreatorFollowed(_ creator: CreatorItem, followed: Bool) {
        let sourceID = creator.sourceID
        guard Self.keepsAccountDataInTab(sourceID) else { return }
        let key = Self.creatorKey(creator)
        var list = tabCreators[sourceID] ?? []
        list.removeAll { Self.creatorKey($0) == key }
        if followed { list.insert(creator, at: 0) }
        tabCreators[sourceID] = list
        persistTabData()
    }

    private static func creatorKey(_ creator: CreatorItem) -> String {
        let handle = (creator.handle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !handle.isEmpty { return creator.sourceID + "|" + handle }
        return creator.sourceID + "|" + creator.pageURL.lowercased()
    }

    /// Moves R34V and RedGifs favorites and followed creators out of the local Library once.
    func migrateLegacyLibraryDataIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Keys.migratedOutOfLibrary) else { return }
        let moved = LibraryStore.shared.takeTabOnlySourceContent()
        for (sourceID, list) in moved.items where Self.keepsAccountDataInTab(sourceID) {
            tabItems[sourceID] = Self.mergeItems(server: tabItems[sourceID] ?? [], local: list)
        }
        for (sourceID, list) in moved.creators where Self.keepsAccountDataInTab(sourceID) {
            tabCreators[sourceID] = Self.mergeCreators(server: tabCreators[sourceID] ?? [], local: list)
        }
        persistTabData()
        UserDefaults.standard.set(true, forKey: Keys.migratedOutOfLibrary)
    }

    private static func mergeItems(server: [MediaItem], local: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        var result: [MediaItem] = []
        for item in server + local where seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }

    private static func mergeCreators(server: [CreatorItem], local: [CreatorItem]) -> [CreatorItem] {
        var seen = Set<String>()
        var result: [CreatorItem] = []
        for creator in server + local {
            let key = Self.creatorKey(creator)
            if seen.insert(key).inserted { result.append(creator) }
        }
        return result
    }

    private func storeSyncedTabData(sourceID: String, items: [MediaItem], creators: [CreatorItem]) {
        if sourceID == "redgifs" {
            tabItems[sourceID] = Self.mergeItems(server: items, local: tabItems[sourceID] ?? [])
            tabCreators[sourceID] = Self.mergeCreators(server: creators, local: tabCreators[sourceID] ?? [])
        } else {
            tabItems[sourceID] = items
            tabCreators[sourceID] = creators
        }
        persistTabData()
    }

    private func clearTabData(_ sourceID: String) {
        tabItems[sourceID] = nil
        tabCreators[sourceID] = nil
        tabLikedIDs[sourceID] = nil
        persistTabData()
    }

    private func persistTabData() {
        if let data = try? JSONEncoder().encode(tabItems) {
            UserDefaults.standard.set(data, forKey: Keys.tabItems)
        }
        if let data = try? JSONEncoder().encode(tabCreators) {
            UserDefaults.standard.set(data, forKey: Keys.tabCreators)
        }
        if let data = try? JSONEncoder().encode(tabLikedIDs) {
            UserDefaults.standard.set(data, forKey: Keys.tabLiked)
        }
    }

    // MARK: - Session checks

    /// Asks the source website whether the saved browser cookies are a real signed-in session.
    func verifySession(_ sourceID: String) async -> SourceSessionState {
        guard let source = descriptor(sourceID) else { return .signedOut }
        let cookie = await cookieHeader(for: source.cookieDomains)
        return await verifySession(sourceID, cookie: cookie)
    }

    private func verifySession(_ sourceID: String, cookie: String) async -> SourceSessionState {
        guard let source = descriptor(sourceID) else { return .signedOut }
        guard !cookie.isEmpty else {
            if sourceID == "redgifs" { redGifsCache = nil }
            return .signedOut
        }
        switch sourceID {
        case "pawchive":
            return await verifyPawchive(cookie: cookie, userAgent: source.userAgent)
        case "onlyhaven":
            return await verifyOnlyHaven(cookie: cookie, userAgent: source.userAgent)
        case "leakgallery":
            let list = await cookies(for: ["leakgallery.com"])
            guard let token = list.first(where: { $0.name == "connected" && !$0.value.isEmpty })?.value else {
                return .signedOut
            }
            return await verifyLeakGallery(token: token, userAgent: source.userAgent)
        case "redgifs":
            return await verifyRedGifs()
        case "rule34video":
            return await verifyRule34Video(cookie: cookie, userAgent: source.userAgent)
        default:
            return .signedOut
        }
    }

    private func verifyPawchive(cookie: String, userAgent: String) async -> SourceSessionState {
        let headers = [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml"
        ]
        do {
            let result = try await fetch("https://pawchive.pw/favorites", headers: headers, userAgent: userAgent)
            let final = result.finalURL.absoluteString.lowercased()
            let html = String(data: result.data, encoding: .utf8) ?? ""
            if result.status == 200 {
                if final.contains("login") || final.contains("signin") { return .signedOut }
                if html.contains("id=\"login_form\"") { return .signedOut }
                return .signedIn
            }
            if result.status == 401 || result.status == 403 || final.contains("login") { return .signedOut }
            return .unreachable
        } catch {
            return .unreachable
        }
    }

    private func verifyOnlyHaven(cookie: String, userAgent: String) async -> SourceSessionState {
        let headers = [
            "Cookie": cookie,
            "Accept": "application/json",
            "Referer": "https://cum.st/"
        ]
        do {
            let result = try await fetch("https://cum.st/api/v1/bookmarks", headers: headers, userAgent: userAgent)
            if result.status == 200 && jsonObject(result.data) != nil { return .signedIn }
            if result.status == 401 || result.status == 403 || result.finalURL.path.lowercased().contains("signin") {
                return .signedOut
            }
            return .unreachable
        } catch {
            return .unreachable
        }
    }

    private func verifyLeakGallery(token: String, userAgent: String) async -> SourceSessionState {
        let headers = [
            "Authorization": "Bearer " + token,
            "Accept": "application/json",
            "Origin": "https://leakgallery.com",
            "Referer": "https://leakgallery.com/"
        ]
        do {
            let result = try await fetch("https://api.leakgallery.com/bookmarks/me/1?folder=all", headers: headers, userAgent: userAgent)
            if result.status == 200 && jsonObject(result.data) != nil { return .signedIn }
            if result.status == 401 || result.status == 403 { return .signedOut }
            return .unreachable
        } catch {
            return .unreachable
        }
    }

    private func verifyRule34Video(cookie: String, userAgent: String) async -> SourceSessionState {
        let headers = [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
            "Referer": "https://rule34video.com/",
            "Origin": "https://rule34video.com"
        ]
        do {
            let result = try await fetch("https://rule34video.com/my/", headers: headers, userAgent: userAgent)
            let html = String(data: result.data, encoding: .utf8) ?? ""
            let path = result.finalURL.path.lowercased()
            let query = result.finalURL.query?.lowercased() ?? ""
            if result.status == 200 {
                if path.contains("login") || path.contains("signin") || query.contains("login") { return .signedOut }
                if html.contains("id=\"login_pass\"") || html.contains("id='login_pass'") { return .signedOut }
                return .signedIn
            }
            if result.status == 401 { return .signedOut }
            return .unreachable
        } catch {
            return .unreachable
        }
    }

    // MARK: - Sync

    /// Checks every source account again and imports new items for signed-in sources.
    func syncAll() async {
        guard !isSyncingAll else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }
        for source in Self.sources {
            await sync(source.id)
        }
    }

    /// Checks one login and syncs its favorites, likes and creators.
    func sync(_ sourceID: String) async {
        guard let source = descriptor(sourceID) else { return }
        migrateLegacyLibraryDataIfNeeded()
        if syncingIDs.contains(sourceID) {
            pendingSyncIDs.insert(sourceID)
            return
        }
        syncingIDs.insert(sourceID)
        errors[sourceID] = nil
        defer {
            syncingIDs.remove(sourceID)
            if pendingSyncIDs.remove(sourceID) != nil {
                Task { @MainActor [weak self] in
                    await self?.sync(sourceID)
                }
            }
        }

        let cookie = await cookieHeader(for: source.cookieDomains)
        guard !cookie.isEmpty else {
            markSignedOut(sourceID, source: source)
            return
        }
        var state = await verifySession(sourceID, cookie: cookie)
        if state == .signedOut {
            // WebKit can need a moment to store cookies from a just-closed login page.
            try? await Task.sleep(nanoseconds: 700_000_000)
            state = await verifySession(sourceID)
        }
        switch state {
        case .unreachable:
            errors[sourceID] = "Could not reach \(source.title). Check your connection and try again."
            persistMessages()
            return
        case .signedOut:
            markSignedOut(sourceID, source: source)
            return
        case .signedIn:
            break
        }

        signedInIDs.insert(sourceID)
        persistSignedIn()
        do {
            let outcome = try await importData(for: sourceID)
            if !outcome.verified {
                markSignedOut(sourceID, source: source)
                return
            }
            if Self.keepsAccountDataInTab(sourceID) {
                storeSyncedTabData(sourceID: sourceID, items: outcome.items, creators: outcome.creators)
                if var profile = outcome.profile {
                    profile.favoritesCount = outcome.items.count
                    profile.subscriptionsCount = outcome.creators.count
                    profiles[sourceID] = profile
                    persistProfiles()
                }
                if outcome.items.isEmpty && outcome.creators.isEmpty {
                    messages[sourceID] = outcome.message ?? "Signed in. Nothing to sync yet."
                } else {
                    let itemWord = sourceID == "redgifs" ? "like" : "favourite"
                    let creatorWord = sourceID == "redgifs" ? "followed creator" : "subscription"
                    let itemsWord = outcome.items.count == 1 ? itemWord : itemWord + "s"
                    let creatorsWord = outcome.creators.count == 1 ? creatorWord : creatorWord + "s"
                    let place = sourceID == "redgifs" ? "Feed" : "R34V"
                    messages[sourceID] = "Synced \(outcome.items.count) \(itemsWord) and \(outcome.creators.count) \(creatorsWord) inside \(place)."
                }
            } else {
                if let profile = outcome.profile {
                    profiles[sourceID] = profile
                    persistProfiles()
                }
                let addedItems = LibraryStore.shared.importSyncedItems(outcome.items)
                let addedCreators = LibraryStore.shared.importSyncedCreators(outcome.creators)
                if addedItems == 0 && addedCreators == 0 {
                    messages[sourceID] = outcome.message ?? "Signed in. Nothing new to import yet."
                } else {
                    let itemWord = addedItems == 1 ? "favorite" : "favorites"
                    let creatorWord = addedCreators == 1 ? "creator" : "creators"
                    messages[sourceID] = "Imported \(addedItems) \(itemWord) and \(addedCreators) \(creatorWord) to Library."
                }
            }
            errors[sourceID] = nil
            persistMessages()
        } catch let error as SourceError {
            if case .blocked = error {
                markSignedOut(sourceID, source: source)
            } else {
                signedInIDs.insert(sourceID)
                persistSignedIn()
                errors[sourceID] = "Signed in, but \(source.title) data could not be synced yet. " + error.localizedDescription
                persistMessages()
            }
        } catch {
            signedInIDs.insert(sourceID)
            persistSignedIn()
            errors[sourceID] = "Signed in, but \(source.title) data could not be synced yet. " + error.localizedDescription
            persistMessages()
        }
    }

    /// Finds website logins that were saved before the app knew they were signed in
    /// (for example a login window closed by leaving the app) and syncs them.
    func restoreSessions() async {
        migrateLegacyLibraryDataIfNeeded()
        guard !isRestoring else { return }
        if Date().timeIntervalSince(lastRestore) < 5 { return }
        lastRestore = Date()
        isRestoring = true
        defer { isRestoring = false }
        let currentSyncVersion = 3
        if UserDefaults.standard.integer(forKey: Keys.syncVersion) < currentSyncVersion {
            for source in Self.sources where source.id == "rule34video" && signedInIDs.contains(source.id) && !syncingIDs.contains(source.id) {
                await sync(source.id)
            }
            UserDefaults.standard.set(currentSyncVersion, forKey: Keys.syncVersion)
        }
        for source in Self.sources where !signedInIDs.contains(source.id) && !syncingIDs.contains(source.id) {
            let cookie = await cookieHeader(for: source.cookieDomains)
            guard !cookie.isEmpty else { continue }
            if await verifySession(source.id, cookie: cookie) == .signedIn {
                await sync(source.id)
            }
        }
    }

    private func importData(for sourceID: String) async throws -> SourceSyncOutcome {
        switch sourceID {
        case "pawchive":
            return try await importPawchive()
        case "onlyhaven":
            return try await importOnlyHaven()
        case "leakgallery":
            return try await importLeakGallery()
        case "redgifs":
            return try await importRedGifs()
        case "rule34video":
            return try await importRule34Video()
        default:
            return .notSignedIn()
        }
    }

    private func markSignedOut(_ sourceID: String, source: SourceLoginDescriptor) {
        signedInIDs.remove(sourceID)
        profiles[sourceID] = nil
        messages[sourceID] = nil
        if sourceID == "redgifs" { redGifsCache = nil }
        errors[sourceID] = "Sign in to \(source.title) to sync your favorites, likes and creators."
        persistSignedIn()
        persistProfiles()
        persistMessages()
    }

    /// Signs out and clears the site cookies for this source. Other sources keep
    /// their imported items in Library; R34V and RedGifs clear their tab data.
    func signOut(_ sourceID: String) async {
        if let source = descriptor(sourceID) {
            await deleteCookies(for: source.cookieDomains)
        }
        if sourceID == "redgifs" {
            redGifsCache = nil
        }
        if Self.keepsAccountDataInTab(sourceID) {
            clearTabData(sourceID)
        }
        signedInIDs.remove(sourceID)
        profiles[sourceID] = nil
        messages[sourceID] = nil
        errors[sourceID] = nil
        persistSignedIn()
        persistProfiles()
        persistMessages()
    }

    private func persistSignedIn() {
        UserDefaults.standard.set(Array(signedInIDs).sorted(), forKey: Keys.signedIn)
    }

    private func persistMessages() {
        UserDefaults.standard.set(messages, forKey: Keys.messages)
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Keys.profiles)
        }
    }

    // MARK: - RedGifs account token (used by the Feed tab too)

    func invalidateRedGifsToken() {
        redGifsCache = nil
    }

    /// Exchanges the RedGifs browser login cookie for an account API token.
    func redGifsIDToken() async -> String? {
        let cookie = await redGifsAuthCookie()
        guard !cookie.isEmpty else {
            redGifsCache = nil
            return nil
        }
        if let cache = redGifsCache, Date() < cache.expiry, cache.cookie == cookie, !cache.token.isEmpty {
            return cache.token
        }
        let result = await requestRedGifsToken(cookie: cookie)
        return result.token
    }

    private func verifyRedGifs() async -> SourceSessionState {
        let cookie = await redGifsAuthCookie()
        guard !cookie.isEmpty else {
            redGifsCache = nil
            return .signedOut
        }
        if let cache = redGifsCache, Date() < cache.expiry, cache.cookie == cookie, !cache.token.isEmpty {
            return .signedIn
        }
        let result = await requestRedGifsToken(cookie: cookie)
        return result.state
    }

    /// Cookies a browser would send to the RedGifs sign-in service (auth2.redgifs.com).
    private func redGifsAuthCookie() async -> String {
        await cookieHeader(for: ["redgifs.com"], host: "auth2.redgifs.com")
    }

    private func requestRedGifsToken(cookie: String) async -> (state: SourceSessionState, token: String?) {
        let body = "client_id=e06c34dac7654821bcb37e0393b54350&grant_type=refresh_token".data(using: .utf8)
        let headers = [
            "Cookie": cookie,
            "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
            "Kinde-SDK": "JavaScript/4.1.1",
            "Origin": "https://www.redgifs.com",
            "Referer": "https://www.redgifs.com/",
            "Accept": "application/json"
        ]
        do {
            let result = try await fetch(
                "https://auth2.redgifs.com/oauth2/token",
                headers: headers,
                method: "POST",
                body: body,
                userAgent: descriptor("redgifs")?.userAgent
            )
            if result.status == 200,
               let object = jsonObject(result.data) as? [String: Any],
               let token = object["id_token"] as? String,
               !token.isEmpty {
                redGifsCache = RedGifsTokenCache(token: token, expiry: Date().addingTimeInterval(50 * 60), cookie: cookie)
                return (.signedIn, token)
            }
            redGifsCache = nil
            if result.status == 400 || result.status == 401 || result.status == 403 {
                return (.signedOut, nil)
            }
            return (.unreachable, nil)
        } catch {
            return (.unreachable, nil)
        }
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

    private func cookieHeader(for domains: [String], host: String? = nil) async -> String {
        let list = await cookies(for: domains)
        if let host = host {
            let filtered = list.filter { domainApplies($0.domain, host: host) }
            return header(from: filtered)
        }
        return header(from: list)
    }

    private func domainApplies(_ cookieDomain: String, host: String) -> Bool {
        let value = cookieDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let target = host.lowercased()
        return value == target || target.hasSuffix("." + value)
    }

    private func header(from list: [HTTPCookie]) -> String {
        let now = Date()
        let sorted = list.sorted { ($0.domain.count + $0.path.count) > ($1.domain.count + $1.path.count) }
        var seen = Set<String>()
        var parts: [String] = []
        for cookie in sorted {
            guard !cookie.value.isEmpty else { continue }
            if let expires = cookie.expiresDate, expires <= now { continue }
            guard seen.insert(cookie.name).inserted else { continue }
            parts.append(cookie.name + "=" + cookie.value)
        }
        return parts.joined(separator: "; ")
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
        body: Data? = nil,
        userAgent: String? = nil
    ) async throws -> (status: Int, data: Data, finalURL: URL) {
        guard let url = URL(string: urlString) else {
            throw SourceError.parsing("Source account link")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(userAgent ?? Self.userAgent, forHTTPHeaderField: "User-Agent")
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

    // MARK: - Pawchive import

    private func importPawchive() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["pawchive.pw"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let result = try await fetch("https://pawchive.pw/favorites", headers: [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml"
        ], userAgent: descriptor("pawchive")?.userAgent)
        guard result.status == 200, !result.finalURL.path.contains("login") else {
            return .notSignedIn()
        }
        let html = String(data: result.data, encoding: .utf8) ?? ""
        guard let doc = HTML.document(html, baseURL: "https://pawchive.pw/") else {
            return SourceSyncOutcome(verified: true, message: "Signed in. Pawchive favorites could not be read yet.")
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

    // MARK: - OnlyHaven import

    private func importOnlyHaven() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["cum.st"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let result = try await fetch("https://cum.st/api/v1/bookmarks", headers: [
            "Cookie": cookie,
            "Accept": "application/json",
            "Referer": "https://cum.st/"
        ], userAgent: descriptor("onlyhaven")?.userAgent)
        if result.status == 401 || result.status == 403 || result.finalURL.path.contains("signin") {
            return .notSignedIn()
        }
        guard result.status == 200 else { throw SourceError.http(result.status) }
        guard let root = jsonObject(result.data) else {
            return SourceSyncOutcome(verified: true, message: "Signed in. OnlyHaven bookmarks could not be read yet.")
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

    // MARK: - LeakGallery import

    private func importLeakGallery() async throws -> SourceSyncOutcome {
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
        let userAgent = descriptor("leakgallery")?.userAgent
        var items: [MediaItem] = []
        let creators: [CreatorItem] = []
        for page in [1, 2] {
            guard let result = try? await fetch("https://api.leakgallery.com/bookmarks/me/\(page)?folder=all", headers: headers, userAgent: userAgent) else { break }
            if result.status == 401 || result.status == 403 { return .notSignedIn() }
            guard result.status == 200, let root = jsonObject(result.data) else { break }
            let pageItems = leakItems(from: rowsFromJSON(root))
            items.append(contentsOf: pageItems)
            if pageItems.count < 20 { break }
        }
        if let liked = try? await fetch("https://api.leakgallery.com/likes/me-media-like/1", headers: headers, userAgent: userAgent) {
            if liked.status == 401 || liked.status == 403 { return .notSignedIn() }
            if liked.status == 200, let root = jsonObject(liked.data) {
                items.append(contentsOf: leakItems(from: rowsFromJSON(root)))
            }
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
        let cdn = "https://cdn.leakgallery.com/"
        var result: [MediaItem] = []
        var seen = Set<String>()
        for row in rows {
            if row["attachments"] != nil || row["variants"] != nil { continue }
            let mediaRow = (row["media"] as? [String: Any]) ?? row
            var mediaRaw = string(mediaRow, ["file_path", "mediaUrl", "media_url", "fileUrl", "file_url", "videoUrl", "video_url", "url", "src", "media", "link", "path"])
            if mediaRaw.isEmpty, let media = row["media"] as? [String: Any] {
                mediaRaw = string(media, ["file_path", "url", "src", "file", "link", "path", "mediaUrl", "media_url"])
            }
            guard !mediaRaw.isEmpty else { continue }
            var media = normalizeURL(mediaRaw, base: base)
            if !mediaRaw.lowercased().hasPrefix("http") {
                let cleaned = mediaRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                media = mediaRaw.contains(".") ? cdn + cleaned : normalizeURL(mediaRaw, base: base)
            }
            guard let mediaURL = media else { continue }
            let idRaw = string(mediaRow, ["id", "media_id", "mediaId", "_id", "itemId", "item_id"])
            let key = "leakgallery|" + (idRaw.isEmpty ? mediaURL : idRaw)
            guard seen.insert(key).inserted else { continue }
            let title = string(mediaRow, ["title", "name", "description", "caption", "text", "filename", "file_name"])
            var thumbRaw = string(mediaRow, ["thumbnail_path", "thumbnailUrl", "thumbnail_url", "thumbnail", "poster", "thumb", "preview", "previewUrl", "image", "imageUrl"])
            if !thumbRaw.lowercased().hasPrefix("http") {
                let cleaned = thumbRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !cleaned.isEmpty { thumbRaw = cdn + cleaned }
            }
            let profile = row["profile"] as? [String: Any] ?? [:]
            var username = string(mediaRow, ["profile_username", "profileUsername", "username", "creatorName", "creator_name"])
            if username.isEmpty { username = string(profile, ["username", "name"]) }
            if username.isEmpty { username = string(row, ["username"]) }
            var pageRaw = string(mediaRow, ["pageUrl", "page_url", "postUrl", "post_url", "sourceUrl", "source_url"])
            if pageRaw.isEmpty, !username.isEmpty, !idRaw.isEmpty {
                pageRaw = "https://leakgallery.com/" + username + "/" + idRaw
            }
            let duration = (mediaRow["duration"] as? NSNumber)?.doubleValue
            let isVideoFlag = (mediaRow["is_video"] as? Bool) ?? ((mediaRow["is_video"] as? NSNumber)?.boolValue)
            let kind: MediaKind
            if let flag = isVideoFlag {
                kind = flag ? .video : .image
            } else {
                kind = isDirectImageURL(mediaURL) ? .image : .video
            }
            var avatarRaw = string(profile, ["avatar_path", "avatar", "avatarUrl", "avatar_url"])
            if !avatarRaw.isEmpty, !avatarRaw.lowercased().hasPrefix("http") {
                avatarRaw = cdn + avatarRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            let creatorName = username.isEmpty ? string(mediaRow, ["author", "model", "creator"]) : username
            result.append(MediaItem(
                id: key,
                title: title.isEmpty ? (creatorName.isEmpty ? "LeakGallery item" : creatorName) : title,
                thumbnailURL: normalizeURL(thumbRaw, base: URL(string: cdn)) ?? normalizeURL(thumbRaw, base: base),
                pageURL: normalizeURL(pageRaw, base: base),
                mediaURL: mediaURL,
                kind: kind,
                sourceID: "leakgallery",
                sourceName: "LeakGallery",
                creator: creatorName.isEmpty ? nil : creatorName,
                durationSeconds: duration,
                tags: PostText.parseTags(mediaRow["tags"])
            ))
            if result.count >= 200 { break }
        }
        return result
    }

    // MARK: - RedGifs import

    private func importRedGifs() async throws -> SourceSyncOutcome {
        var profile: SourceAccountProfile?
        if let me = try? await RedGifsService.shared.me() {
            let meRow = (me["user"] as? [String: Any]) ?? me
            let meUsername = string(meRow, ["username", "name", "userName"])
            if !meUsername.isEmpty {
                let avatar = normalizeURL(
                    string(meRow, ["profileImageUrl", "profileImage", "avatar", "thumbnail"]),
                    base: URL(string: "https://www.redgifs.com/")
                )
                profile = SourceAccountProfile(
                    sourceID: "redgifs",
                    memberID: meUsername,
                    username: meUsername,
                    avatarURL: avatar,
                    pageURL: "https://www.redgifs.com/users/" + meUsername,
                    favoritesCount: nil,
                    subscriptionsCount: (meRow["following"] as? NSNumber)?.intValue,
                    updatedAt: Date().timeIntervalSince1970
                )
            }
        }
        var creators: [CreatorItem] = []
        var seenCreators = Set<String>()
        var page = 1
        while page <= 3 {
            guard let following = try? await RedGifsService.shared.following(page: page) else { break }
            for item in following.items {
                let username = string(item, ["username", "userName", "name"])
                guard !username.isEmpty else { continue }
                let name = string(item, ["name", "username", "userName"])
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
        var items: [MediaItem] = []
        if let payload = try? await RedGifsService.shared.likesPayload() {
            let inline = RedGifsService.gifRows(from: payload)
            for gif in inline {
                if let item = RedGifsSource.item(from: gif) { items.append(item) }
            }
            var inlineIDs = Set<String>()
            for gif in inline {
                let gifID = (gif["id"] as? String ?? "").lowercased()
                if !gifID.isEmpty { inlineIDs.insert(gifID) }
            }
            let wanted = Array(RedGifsService.likeIDs(from: payload).filter { !inlineIDs.contains($0.lowercased()) }.prefix(120))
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
        }
        var seenItems = Set<String>()
        let uniqueItems = items.filter { seenItems.insert($0.id).inserted }
        if uniqueItems.isEmpty && creators.isEmpty {
            return SourceSyncOutcome(verified: true, profile: profile, message: "Signed in. No RedGifs likes or followed creators were found yet.")
        }
        return SourceSyncOutcome(verified: true, items: uniqueItems, creators: creators, profile: profile)
    }

    // MARK: - Rule34Video import

    private func fetchRule34CardsPage(
        candidates: [String],
        headers: [String: String],
        userAgent: String
    ) async -> (html: String, finalURL: URL, posts: [MediaPost])? {
        var tried = Set<String>()
        for candidate in candidates where tried.insert(candidate).inserted {
            guard let result = try? await fetch(candidate, headers: headers, userAgent: userAgent), result.status == 200 else { continue }
            let finalURL = result.finalURL.absoluteString
            let lower = finalURL.lowercased()
            if lower.contains("login") || lower.contains("signup") { continue }
            let html = String(data: result.data, encoding: .utf8) ?? ""
            if html.contains("id=\"login_pass\"") || html.contains("id='login_pass'") { continue }
            let posts = Rule34VideoSource.parseCards(from: html, baseURL: finalURL)
            if !posts.isEmpty { return (html, result.finalURL, posts) }
        }
        return nil
    }

    private func fetchRule34HTMLPage(
        candidates: [String],
        headers: [String: String],
        userAgent: String
    ) async -> (html: String, finalURL: URL)? {
        var tried = Set<String>()
        for candidate in candidates where tried.insert(candidate).inserted {
            guard let result = try? await fetch(candidate, headers: headers, userAgent: userAgent), result.status == 200 else { continue }
            let finalURL = result.finalURL.absoluteString
            let lower = finalURL.lowercased()
            if lower.contains("login") || lower.contains("signup") { continue }
            let html = String(data: result.data, encoding: .utf8) ?? ""
            if html.contains("id=\"login_pass\"") || html.contains("id='login_pass'") { continue }
            return (html, result.finalURL)
        }
        return nil
    }

    private func parseRule34Creators(
        from html: String,
        baseURL: String,
        currentMemberID: String?
    ) -> (creators: [CreatorItem], expectedTotal: Int?, nextURL: String?, pagerURLs: [String]) {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else {
            return ([], nil, nil, [])
        }
        var expectedTotal: Int?
        let pageText = HTML.text(doc)
        if let raw = Regex.firstMatch("Members\\s*\\(\\s*([0-9,]+)\\s*\\)", in: pageText) {
            expectedTotal = Int(raw.replacingOccurrences(of: ",", with: ""))
        }
        if expectedTotal == nil, let raw = Regex.firstMatch("Subscriptions\\s*\\(\\s*([0-9,]+)\\s*\\)", in: pageText) {
            expectedTotal = Int(raw.replacingOccurrences(of: ",", with: ""))
        }
        let subsList = HTML.first(doc, "[data-rdm-subs-list]")
        let membersBlock = HTML.first(doc, "#list_members_subscriptions_my_subscriptions")
            ?? subsList
            ?? HTML.select(doc, "[data-rdm-list]").first {
                let value = HTML.attr($0, "data-rdm-list").lowercased()
                return (value.contains("subscrib") || value.contains("member")) && !value.contains("video") && !value.contains("album")
            }
        if expectedTotal == nil, let block = membersBlock {
            let raw = HTML.attr(block, "data-rdm-total").replacingOccurrences(of: ",", with: "")
            expectedTotal = Int(raw)
        }
        if expectedTotal == nil, let block = HTML.first(doc, "[data-rdm-total]") {
            let raw = HTML.attr(block, "data-rdm-total").replacingOccurrences(of: ",", with: "")
            expectedTotal = Int(raw)
        }
        var nextURL: String?
        if let anchor = Rule34VideoSource.nextAnchor(in: doc, root: membersBlock) {
            nextURL = HTML.absURL(anchor, "href", base: base)
        }
        let pagers = HTML.select(doc, "nav[data-rd-jump-base]")
        var pagerURLs: [String] = []
        for pager in pagers {
            if let url = rule34PagerNextURL(pager: pager, base: base, doc: doc), !pagerURLs.contains(url) {
                pagerURLs.append(url)
            }
        }
        let preferredPager = pagers.first {
            let value = HTML.attr($0, "data-rd-jump-base").lowercased()
            return value.contains("subscrib") || value.contains("member") || value.contains("subs")
        } ?? (pagers.count == 1 ? pagers.first : nil)
        if nextURL == nil, let pager = preferredPager {
            nextURL = rule34PagerNextURL(pager: pager, base: base, doc: doc)
        }
        let blockedNames: Set<String> = ["unsubscribe", "subscribe", "unfollow", "follow", "following", "members", "artists", "artist", "channel", "model", "more", "videos", "new videos"]
        var creators: [CreatorItem] = []
        var indexByKey: [String: Int] = [:]
        let container: Element
        if let membersBlock = membersBlock {
            container = membersBlock
        } else {
            container = doc
        }
        var rows = HTML.select(container, "[data-rdp-sub-item]")
        if rows.isEmpty { rows = HTML.select(doc, "[data-rdp-sub-item]") }
        for row in rows {
            var refs: [String] = []
            if HTML.hasAttr(row, "href") {
                refs.append(HTML.absURL(row, "href", base: base) ?? HTML.attr(row, "href"))
            }
            for key in ["data-url", "data-href", "data-subscribed-url", "data-profile-url", "data-link"] {
                let value = HTML.attr(row, key)
                if !value.isEmpty { refs.append(value) }
            }
            let rowAnchors = HTML.select(row, "a[href]")
            for anchor in rowAnchors {
                let abs = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
                if !abs.isEmpty { refs.append(abs) }
            }
            for link in HTML.select(row, "a[data-href]") {
                let abs = HTML.absURL(link, "data-href", base: base) ?? HTML.attr(link, "data-href")
                if !abs.isEmpty { refs.append(abs) }
            }
            var match: (key: String, page: String, slug: String)?
            for raw in refs {
                if let found = rule34CreatorMatch(raw: raw, base: base, currentMemberID: currentMemberID) {
                    match = found
                    break
                }
            }
            guard let match = match, indexByKey[match.key] == nil else { continue }
            var name = sanitizedRule34CreatorName(HTML.attr(row, "data-title"), blockedNames: blockedNames)
            if name.isEmpty {
                for anchor in rowAnchors {
                    let candidate = sanitizedRule34CreatorName(HTML.text(anchor), blockedNames: blockedNames)
                    if !candidate.isEmpty {
                        name = candidate
                        break
                    }
                }
            }
            let rowImage = HTML.first(row, "img")
            if name.isEmpty, let img = rowImage {
                name = sanitizedRule34CreatorName(HTML.attr(img, "alt"), blockedNames: blockedNames)
            }
            let fallback = match.slug.replacingOccurrences(of: "-", with: " ").capitalized
            let avatar = HTML.absURL(rowImage, "data-rd-src", base: base)
                ?? HTML.absURL(rowImage, "data-original", base: base)
                ?? HTML.absURL(rowImage, "data-src", base: base)
                ?? HTML.absURL(rowImage, "src", base: base)
            let item = CreatorItem(
                name: name.isEmpty ? fallback : name,
                handle: match.slug,
                avatarURL: avatar,
                pageURL: match.page,
                sourceID: "rule34video",
                sourceName: "R34V"
            )
            indexByKey[match.key] = creators.count
            creators.append(item)
        }
        if creators.isEmpty {
        for anchor in HTML.select(container, "a[href]") {
            let rawHref = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
            guard !rawHref.isEmpty, let url = URL(string: rawHref) else { continue }
            let host = (url.host ?? "").lowercased()
            guard host == "rule34video.com" || host.hasSuffix(".rule34video.com") else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2, ["members", "models", "channels"].contains(parts[0]) else { continue }
            let section = parts[0]
            let slug = parts[1]
            guard !slug.isEmpty else { continue }
            if section == "members" {
                if ["view", "all", "online", "new", "search", "login", "signup"].contains(slug.lowercased()) { continue }
                if let me = currentMemberID, slug == me { continue }
            }
            let page = "https://rule34video.com/" + section + "/" + slug + "/"
            let key = section + "|" + slug.lowercased()
            let rawLabel = HTML.text(anchor)
            var rawName = rawLabel
                .split(whereSeparator: { $0.isWhitespace })
                .filter { !blockedNames.contains($0.lowercased()) }
                .joined(separator: " ")
            if rawName.count > 60 || blockedNames.contains(rawName.lowercased()) { rawName = "" }
            let imgEl = HTML.first(anchor, "img")
            if rawName.isEmpty, let img = imgEl {
                let alt = HTML.attr(img, "alt")
                if !alt.isEmpty, alt.count <= 60, !blockedNames.contains(alt.lowercased()) { rawName = alt }
            }
            let fallback = slug.replacingOccurrences(of: "-", with: " ").capitalized
            let avatar = HTML.absURL(imgEl, "data-rd-src", base: base)
                ?? HTML.absURL(imgEl, "data-original", base: base)
                ?? HTML.absURL(imgEl, "data-src", base: base)
                ?? HTML.absURL(imgEl, "src", base: base)
            if let existing = indexByKey[key] {
                var creator = creators[existing]
                if !rawName.isEmpty && (creator.name == fallback || creator.name.lowercased() == slug.lowercased() || creator.name.isEmpty) {
                    creator.name = rawName
                }
                if let avatar = avatar, (creator.avatarURL ?? "").isEmpty { creator.avatarURL = avatar }
                creators[existing] = creator
            } else {
                let item = CreatorItem(
                    name: rawName.isEmpty ? fallback : rawName,
                    handle: slug,
                    avatarURL: avatar,
                    pageURL: page,
                    sourceID: "rule34video",
                    sourceName: "R34V"
                )
                indexByKey[key] = creators.count
                creators.append(item)
            }
        }
        }
        return (creators, expectedTotal, nextURL, pagerURLs)
    }

    private func rule34PagerNextURL(pager: Element, base: URL, doc: Document) -> String? {
        if let anchor = Rule34VideoSource.nextAnchor(in: doc, root: pager) {
            let href = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
            if !href.isEmpty { return href }
        }
        let baseJump = HTML.attr(pager, "data-rd-jump-base")
        guard !baseJump.isEmpty else { return nil }
        let nextPage = (Int(HTML.attr(pager, "data-rd-jump-page")) ?? 1) + 1
        let pages = Int(HTML.attr(pager, "data-rd-jump-pages")) ?? 0
        guard pages == 0 || nextPage <= pages else { return nil }
        let separator: String
        if baseJump.hasSuffix("=") || baseJump.hasSuffix("&") || baseJump.hasSuffix("?") {
            separator = ""
        } else {
            separator = baseJump.contains("?") ? "=" : "?"
        }
        let raw = baseJump + separator + String(nextPage)
        return URL(string: raw, relativeTo: base)?.absoluteString
    }

    private func rule34CreatorMatch(raw: String, base: URL, currentMemberID: String?) -> (key: String, page: String, slug: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let resolved: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            resolved = trimmed
        } else {
            resolved = URL(string: trimmed, relativeTo: base)?.absoluteString ?? trimmed
        }
        guard let url = URL(string: resolved), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let host = (url.host ?? "").lowercased()
        guard host == "rule34video.com" || host.hasSuffix(".rule34video.com") else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard parts.count >= 2 else { return nil }
        let section = parts[0].lowercased()
        guard section == "members" || section == "models" || section == "channels" else { return nil }
        let slug = parts[1]
        guard !slug.isEmpty else { return nil }
        let lowerSlug = slug.lowercased()
        if ["login", "signup", "join", "search", "view", "all", "online", "new"].contains(lowerSlug) { return nil }
        if section == "members", let me = currentMemberID, slug == me { return nil }
        return (section + "|" + lowerSlug, "https://rule34video.com/" + section + "/" + slug + "/", slug)
    }

    private func sanitizedRule34CreatorName(_ raw: String, blockedNames: Set<String>) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var name = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .filter { !blockedNames.contains($0.lowercased()) }
            .joined(separator: " ")
        if name.count > 60 || blockedNames.contains(name.lowercased()) { name = "" }
        return name
    }

    private func rule34CreatorKey(_ creator: CreatorItem) -> String {
        creator.pageURL.lowercased()
    }

    private func importRule34Video() async throws -> SourceSyncOutcome {
        let cookie = await cookieHeader(for: ["rule34video.com"])
        guard !cookie.isEmpty else { return .notSignedIn() }
        let userAgent = descriptor("rule34video")?.userAgent ?? Rule34VideoSource.userAgent
        let headers = [
            "Cookie": cookie,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
            "Referer": "https://rule34video.com/",
            "Origin": "https://rule34video.com"
        ]
        let my = try await fetch("https://rule34video.com/my/", headers: headers, userAgent: userAgent)
        let myHTML = String(data: my.data, encoding: .utf8) ?? ""
        let finalMy = my.finalURL.absoluteString.lowercased()
        if my.status == 401 || finalMy.contains("login") || myHTML.contains("id=\"login_pass\"") {
            return .notSignedIn()
        }
        var memberID = Rule34VideoSource.parseMemberID(from: myHTML)
        if memberID == nil {
            let cookieList = await cookies(for: ["rule34video.com"])
            if let raw = cookieList.first(where: { $0.name == "kt_member" })?.value,
               raw.range(of: "^[0-9]+$", options: .regularExpression) != nil {
                memberID = raw
            }
        }
        var profile: SourceAccountProfile?
        if let id = memberID {
            let memberURL = "https://rule34video.com/members/\(id)/"
            if let member = try? await fetch(memberURL, headers: headers, userAgent: userAgent), member.status == 200 {
                let html = String(data: member.data, encoding: .utf8) ?? ""
                profile = Rule34VideoSource.parseProfile(from: html, baseURL: member.finalURL.absoluteString, memberID: id)
            }
            if profile == nil {
                profile = Rule34VideoSource.parseProfile(from: myHTML, baseURL: my.finalURL.absoluteString, memberID: id)
            }
        }

        // Subscriptions load in parallel so followed artists appear while favourites sync.
        let subsMemberID = memberID
        let subsTask = Task { @MainActor [weak self] in
            guard let self = self else { return [CreatorItem]() }
            let found = await self.fetchRule34Subscriptions(headers: headers, userAgent: userAgent, memberID: subsMemberID)
            if !found.isEmpty {
                let existing = self.tabItems["rule34video"] ?? []
                self.storeSyncedTabData(sourceID: "rule34video", items: existing, creators: found)
            }
            return found
        }

        // Favourites: follow rel="next" and the member-zone pager until every page is read.
        var items: [MediaItem] = []
        var seenItems = Set<String>()
        var loadedFavourites = false
        let favouriteBases: [String]
        if let id = memberID {
            favouriteBases = [
                "https://rule34video.com/my/favourites/videos/",
                "https://rule34video.com/members/\(id)/favourites/videos/"
            ]
        } else {
            favouriteBases = ["https://rule34video.com/my/favourites/videos/"]
        }
        for baseURL in favouriteBases where !loadedFavourites {
            guard let first = await fetchRule34CardsPage(candidates: [baseURL], headers: headers, userAgent: userAgent) else { continue }
            loadedFavourites = true
            var page = 1
            var posts = first.posts
            var pageHTML = first.html
            var pageFinalURL = first.finalURL.absoluteString
            while page <= 40 {
                var freshOnPage = 0
                for post in posts {
                    if let media = post.primaryMedia, seenItems.insert(media.id).inserted {
                        items.append(media)
                        freshOnPage += 1
                    }
                }
                if freshOnPage == 0 || page == 40 { break }
                let nextPage = page + 1
                var candidates: [String] = []
                if let next = Rule34VideoSource.nextPageURL(from: pageHTML, baseURL: pageFinalURL), !candidates.contains(next) {
                    candidates.append(next)
                }
                for candidate in Rule34VideoSource.memberPageCandidates(base: baseURL, page: nextPage) where !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
                guard let next = await fetchRule34CardsPage(candidates: candidates, headers: headers, userAgent: userAgent) else { break }
                posts = next.posts
                pageHTML = next.html
                pageFinalURL = next.finalURL.absoluteString
                page = nextPage
            }
        }

        let creators = await subsTask.value
        if items.isEmpty && creators.isEmpty {
            return SourceSyncOutcome(verified: true, profile: profile, message: "Signed in. No Rule34Video favourites or subscriptions were found yet.")
        }
        return SourceSyncOutcome(verified: true, items: items, creators: creators, profile: profile)
    }

    /// Reads every page of the member-zone subscriptions list.
    private func fetchRule34Subscriptions(
        headers: [String: String],
        userAgent: String,
        memberID: String?
    ) async -> [CreatorItem] {
        var creators: [CreatorItem] = []
        var seenCreatorKeys = Set<String>()
        let subsBase = "https://rule34video.com/my/subscriptions/"
        guard let firstSubs = await fetchRule34HTMLPage(candidates: [subsBase], headers: headers, userAgent: userAgent) else {
            return creators
        }
        var pageHTML = firstSubs.html
        var pageFinalURL = firstSubs.finalURL.absoluteString
        var page = 1
        while page <= 60 {
            let parsed = parseRule34Creators(from: pageHTML, baseURL: pageFinalURL, currentMemberID: memberID)
            var freshOnPage = 0
            for creator in parsed.creators {
                let key = rule34CreatorKey(creator)
                if seenCreatorKeys.insert(key).inserted {
                    creators.append(creator)
                    freshOnPage += 1
                }
            }
            if freshOnPage == 0 || page == 60 { break }
            let nextPage = page + 1
            var candidates: [String] = []
            if let next = parsed.nextURL, !candidates.contains(next) {
                candidates.append(next)
            }
            for next in parsed.pagerURLs where !candidates.contains(next) {
                candidates.append(next)
            }
            if candidates.isEmpty, let next = Rule34VideoSource.nextPageURL(from: pageHTML, baseURL: pageFinalURL), !candidates.contains(next) {
                candidates.append(next)
            }
            for candidate in Rule34VideoSource.memberPageCandidates(base: subsBase, page: nextPage) where !candidates.contains(candidate) {
                candidates.append(candidate)
            }
            var foundNext: (html: String, finalURL: URL)?
            for candidate in candidates {
                guard let fetched = await fetchRule34HTMLPage(candidates: [candidate], headers: headers, userAgent: userAgent) else { continue }
                let nextParsed = parseRule34Creators(from: fetched.html, baseURL: fetched.finalURL.absoluteString, currentMemberID: memberID)
                let hasFresh = nextParsed.creators.contains { !seenCreatorKeys.contains(rule34CreatorKey($0)) }
                if hasFresh {
                    foundNext = (fetched.html, fetched.finalURL)
                    break
                }
            }
            guard let next = foundNext else { break }
            pageHTML = next.html
            pageFinalURL = next.finalURL.absoluteString
            page = nextPage
        }
        return creators
    }
}
