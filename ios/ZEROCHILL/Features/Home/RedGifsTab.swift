import SwiftUI

/// Colors that match the RedGifs mobile site inside the Feed tab.
enum RedGifsStyle {
    static let background = Color(hex: 0x0B0B0D)
    static let card = Color(hex: 0x18181C)
    static let red = Color(hex: 0xE5194D)
    static let pink = Color(hex: 0xFF2A5E)
    static let yellow = Color(hex: 0xE4FF3D)
    static let textMuted = Color(hex: 0x9A9AA5)
    static let imageHeaders: [String: String] = [
        "User-Agent": RedGifsService.userAgent,
        "Referer": "https://www.redgifs.com/"
    ]
}

/// Routes inside the Feed tab.
enum RedGifsRoute: Hashable {
    case detail(MediaItem)
    case listing(RedGifsListing)
    case search
    case niches
    case likes
    case following
}

/// One creator, niche, tag or search listing inside the Feed tab.
struct RedGifsListing: Hashable {
    enum Kind: Hashable {
        case creator(String)
        case niche(String)
        case tag(String)
        case search(String)
    }

    let title: String
    let subtitle: String?
    let kind: Kind
    /// Search result type ("g" for GIFs, "i" for images) and Verified filter.
    var searchType: String = "g"
    var verifiedOnly: Bool = false
}

/// Loads the RedGifs home feeds: For You (when signed in) and Trending.
@MainActor
final class RedGifsFeedStore: ObservableObject {
    enum HomeTab: String, CaseIterable, Identifiable {
        case forYou
        case trending

        var id: String { rawValue }

        var title: String {
            switch self {
            case .forYou: return "For You"
            case .trending: return "Trending"
            }
        }
    }

    @Published var homeTab: HomeTab = .trending
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var requiresLogin = false

    private var page = 1
    private var generation = 0
    private var didLoad = false
    private var didSetupTab = false

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        if !didSetupTab {
            didSetupTab = true
            homeTab = SourceAccountStore.shared.isSignedIn("redgifs") ? .forYou : .trending
        }
        await reload()
    }

    func switchHome(_ tab: HomeTab) async {
        guard tab != homeTab else { return }
        homeTab = tab
        await reload()
    }

    func reloadAfterLogin() async {
        requiresLogin = false
        if homeTab != .forYou { homeTab = .forYou }
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        items = []
        errorMessage = nil
        requiresLogin = false
        hasMore = false
        isLoading = true
        isLoadingMore = false
        defer { if generation == started { isLoading = false } }
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore, homeTab == .trending else { return }
        Task { await fetch(reset: false) }
    }

    private func fetch(reset: Bool) async {
        let started = generation
        if reset { isLoading = true } else { isLoadingMore = true }
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            if homeTab == .trending {
                let result = try await RedGifsService.shared.search(query: "", order: .trending, page: page)
                guard generation == started else { return }
                let mapped = result.gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
                guard append(mapped) else {
                    hasMore = false
                    if items.isEmpty { errorMessage = "No videos came back from RedGifs. Try again." }
                    return
                }
                hasMore = result.hasMore
            } else {
                guard await RedGifsService.shared.hasAccount() else {
                    guard generation == started else { return }
                    requiresLogin = true
                    items = []
                    hasMore = false
                    return
                }
                let mapped = try await fetchForYou()
                guard generation == started else { return }
                guard append(mapped) else {
                    hasMore = false
                    if items.isEmpty { errorMessage = "Nothing came back for For You yet. Like GIFs or follow creators on RedGifs, or try Trending." }
                    return
                }
                hasMore = false
            }
        } catch is CancellationError {
            return
        } catch let error as SourceError {
            guard generation == started else { return }
            if homeTab == .forYou, case .blocked = error {
                requiresLogin = true
                items = []
                return
            }
            if items.isEmpty { errorMessage = error.localizedDescription }
        } catch {
            guard generation == started else { return }
            if items.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    private func append(_ mapped: [MediaItem]) -> Bool {
        let known = Set(items.map { $0.id })
        var fresh: [MediaItem] = []
        for item in mapped where !known.contains(item.id) {
            fresh.append(item)
        }
        guard !fresh.isEmpty else { return false }
        items.append(contentsOf: fresh)
        page += 1
        return true
    }

    /// For You: the account's liked GIFs mixed with recent GIFs from followed creators.
    private func fetchForYou() async throws -> [MediaItem] {
        let service = RedGifsService.shared
        let followingItems = (try? await service.following(page: 1))?.items ?? []
        var usernames: [String] = []
        for row in followingItems {
            let raw = (row["username"] as? String) ?? (row["name"] as? String) ?? ""
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !usernames.contains(name) { usernames.append(name) }
        }
        let likeIDs = (try? await service.likes()) ?? []
        let wantedLikes = Array(likeIDs.prefix(12))
        let likedItems: [MediaItem] = await withTaskGroup(of: (Int, MediaItem?).self) { group in
            for (index, gifID) in wantedLikes.enumerated() {
                group.addTask {
                    guard let gif = try? await RedGifsService.shared.gif(id: gifID),
                          let item = RedGifsSource.item(from: gif),
                          item.kind == .video else { return (index, nil as MediaItem?) }
                    return (index, item)
                }
            }
            var found: [(Int, MediaItem)] = []
            for await result in group {
                if let item = result.1 { found.append((result.0, item)) }
            }
            return found.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        let wantedUsers = Array(usernames.prefix(6))
        let followedBuckets: [[MediaItem]] = await withTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, username) in wantedUsers.enumerated() {
                group.addTask {
                    let result = try? await RedGifsService.shared.userGifs(username: username, order: "latest", page: 1)
                    let items = (result?.gifs ?? []).compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
                    return (index, Array(items.prefix(12)))
                }
            }
            var found: [(Int, [MediaItem])] = []
            for await result in group {
                if !result.1.isEmpty { found.append((result.0, result.1)) }
            }
            return found.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        let followedMixed = RedGifsFeedStore.interleave(followedBuckets)
        var mixed: [MediaItem] = []
        var likeIndex = 0
        var followIndex = 0
        while likeIndex < likedItems.count || followIndex < followedMixed.count {
            if likeIndex < likedItems.count {
                mixed.append(likedItems[likeIndex])
                likeIndex += 1
            }
            if followIndex < followedMixed.count {
                mixed.append(followedMixed[followIndex])
                followIndex += 1
            }
        }
        var seen = Set<String>()
        let unique = mixed.filter { seen.insert($0.id).inserted }
        if unique.isEmpty {
            let fallback = try await service.search(query: "", order: .trending, page: 1)
            return fallback.gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
        }
        return Array(unique.prefix(96))
    }

    private static func interleave(_ buckets: [[MediaItem]]) -> [MediaItem] {
        var queues = buckets
        var result: [MediaItem] = []
        var progress = true
        while progress {
            progress = false
            for index in queues.indices where !queues[index].isEmpty {
                result.append(queues[index].removeFirst())
                progress = true
            }
        }
        return result
    }
}

/// Search screen state, mirroring redgifs.com/search: live suggestions in
/// Niches / Creators / Tags / All tabs, then GIFs / Images / Creators / Niches
/// result pages with the site's orders and Verified only filter.
@MainActor
final class RedGifsSearchStore: ObservableObject {
    enum SuggestionTab: String, CaseIterable, Identifiable {
        case niches
        case creators
        case tags
        case all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .niches: return "Niches"
            case .creators: return "Creators"
            case .tags: return "Tags"
            case .all: return "All"
            }
        }
    }

    enum SearchTopic: String, CaseIterable, Identifiable {
        case gifs
        case images
        case creators
        case niches

        var id: String { rawValue }

        var title: String {
            switch self {
            case .gifs: return "GIFs"
            case .images: return "Images"
            case .creators: return "Creators"
            case .niches: return "Niches"
            }
        }
    }

    @Published var query = ""
    @Published private(set) var activeQuery = ""
    @Published var suggestionTab: SuggestionTab = .niches
    @Published var topic: SearchTopic = .gifs
    @Published var order: RedGifsOrder = .relevance
    @Published var verifiedOnly = false
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var creators: [RedGifsUser] = []
    @Published private(set) var niches: [RedGifsNiche] = []
    @Published private(set) var suggestedTags: [RedGifsTagStat] = []
    @Published private(set) var suggestedCreators: [RedGifsUser] = []
    @Published private(set) var suggestedNiches: [RedGifsNiche] = []
    @Published private(set) var trendingTags: [RedGifsTagStat] = []
    @Published private(set) var history: [RedGifsSearchHistoryItem] = []
    @Published private(set) var localRecent: [String] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var isLoadingSuggestions = false
    @Published private(set) var isLoadingLanding = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var total: Int?

    private let recentKey = "zc.redgifs.recentSearches.v1"
    private var page = 1
    private var generation = 0
    private var suggestionGeneration = 0
    private var didLoadLanding = false
    private var suggestionTask: Task<Void, Never>?

    init() {
        localRecent = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
    }

    var isShowingResults: Bool {
        !activeQuery.isEmpty && query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == activeQuery.lowercased()
    }

    var isTyping: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isShowingResults
    }

    var orderOptions: [RedGifsOrder] {
        switch topic {
        case .gifs, .images:
            return RedGifsOrder.searchOptions
        case .creators:
            return [.relevance, .trending, .latest]
        case .niches:
            return [.relevance, .trending, .latest]
        }
    }

    var orderQueryValue: String {
        switch topic {
        case .gifs, .images:
            return order.rawValue
        case .creators:
            switch order {
            case .relevance: return "best_match"
            case .trending: return "trending"
            case .topWeek: return "top7"
            case .topMonth: return "top28"
            case .latest: return "latest"
            }
        case .niches:
            switch order {
            case .relevance: return "best_match"
            case .trending: return "trending"
            case .topWeek: return "subscribers"
            case .topMonth: return "subscribers"
            case .latest: return "latest"
            }
        }
    }

    func loadLanding() async {
        guard !didLoadLanding else { return }
        didLoadLanding = true
        isLoadingLanding = true
        defer { isLoadingLanding = false }
        async let trendingTask = RedGifsService.shared.trendingTags()
        async let historyTask = RedGifsService.shared.searchHistory()
        if let tags = try? await trendingTask { trendingTags = tags }
        let remoteHistory = await historyTask
        history = remoteHistory
    }

    func queryChanged(_ text: String) {
        query = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            suggestionTask?.cancel()
            suggestionGeneration += 1
            suggestedTags = []
            suggestedCreators = []
            suggestedNiches = []
            isLoadingSuggestions = false
            if !activeQuery.isEmpty {
                clearResults()
            }
            return
        }
        if isShowingResults {
            return
        }
        suggestionTask?.cancel()
        suggestionGeneration += 1
        let started = suggestionGeneration
        if trimmed.count < 2 {
            suggestedTags = []
            suggestedCreators = []
            suggestedNiches = []
            isLoadingSuggestions = false
            return
        }
        isLoadingSuggestions = true
        suggestionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await self?.loadSuggestions(for: trimmed, generation: started)
        }
    }

    private func loadSuggestions(for text: String, generation started: Int) async {
        async let tagsTask = RedGifsService.shared.suggestTags(query: text)
        async let creatorsTask = RedGifsService.shared.searchCreators(query: text, order: "best_match", page: 1, count: 3)
        async let nichesTask = RedGifsService.shared.searchNiches(query: text, order: "best_match", page: 1, count: 3)
        let tags = (try? await tagsTask) ?? []
        let creators = (try? await creatorsTask)?.users ?? []
        let niches = (try? await nichesTask)?.niches ?? []
        guard suggestionGeneration == started else { return }
        suggestedTags = Array(tags.prefix(3))
        suggestedCreators = Array(creators.prefix(3))
        suggestedNiches = Array(niches.prefix(3))
        isLoadingSuggestions = false
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }
        query = trimmed
        addRecent(trimmed)
        InterestStore.shared.recordSearch(trimmed)
        activeQuery = trimmed
        topic = .gifs
        order = .relevance
        verifiedOnly = false
        await reload()
        Task { await RedGifsService.shared.addSearchHistory(value: trimmed, type: "free_type") }
    }

    func search(for text: String) async {
        query = text
        await submitSearch()
    }

    func seeMore(_ tab: SuggestionTab) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        addRecent(trimmed)
        InterestStore.shared.recordSearch(trimmed)
        activeQuery = trimmed
        switch tab {
        case .niches:
            topic = .niches
            order = .relevance
        case .creators:
            topic = .creators
            order = .relevance
        case .tags, .all:
            topic = .gifs
            order = .relevance
        }
        verifiedOnly = false
        await reload()
    }

    func clearSearch() {
        query = ""
        clearResults()
    }

    func clearResults() {
        activeQuery = ""
        items = []
        creators = []
        niches = []
        errorMessage = nil
        hasMore = false
        total = nil
        page = 1
        suggestionGeneration += 1
    }

    func selectTopic(_ next: SearchTopic) async {
        guard next != topic else { return }
        topic = next
        if next == .creators || next == .niches {
            if order != .relevance && order != .trending && order != .latest {
                order = .relevance
            }
        }
        if !activeQuery.isEmpty {
            await reload()
        }
    }

    func setOrder(_ next: RedGifsOrder) async {
        guard next != order else { return }
        order = next
        if !activeQuery.isEmpty { await reload() }
    }

    func setVerified(_ value: Bool) async {
        guard value != verifiedOnly else { return }
        verifiedOnly = value
        if !activeQuery.isEmpty { await reload() }
    }

    func clearRecent() {
        history = []
        localRecent = []
        UserDefaults.standard.removeObject(forKey: recentKey)
        Task { await RedGifsService.shared.clearSearchHistory() }
    }

    func reload() async {
        guard !activeQuery.isEmpty else { return }
        generation += 1
        let started = generation
        page = 1
        items = []
        creators = []
        niches = []
        errorMessage = nil
        hasMore = false
        total = nil
        isLoading = true
        isLoadingMore = false
        defer { if generation == started { isLoading = false } }
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore, !activeQuery.isEmpty else { return }
        Task { await fetch(reset: false) }
    }

    private func fetch(reset: Bool) async {
        guard !activeQuery.isEmpty else { return }
        let started = generation
        if reset { isLoading = true } else { isLoadingMore = true }
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            switch topic {
            case .gifs, .images:
                let type = topic == .images ? "i" : "g"
                let result = try await RedGifsService.shared.searchGifs(
                    query: activeQuery,
                    type: type,
                    order: order,
                    page: page,
                    count: 40,
                    verified: verifiedOnly
                )
                guard generation == started else { return }
                let mapped = result.gifs.compactMap { RedGifsSource.item(from: $0) }
                let known = Set(items.map { $0.id })
                var fresh: [MediaItem] = []
                for item in mapped where !known.contains(item.id) {
                    fresh.append(item)
                }
                total = result.total
                if fresh.isEmpty {
                    hasMore = false
                    if items.isEmpty { errorMessage = "No results for “" + activeQuery + "”." }
                } else {
                    items.append(contentsOf: fresh)
                    page += 1
                    hasMore = result.hasMore
                }
            case .creators:
                let result = try await RedGifsService.shared.searchCreators(
                    query: activeQuery,
                    order: orderQueryValue,
                    page: page,
                    count: 30,
                    verified: verifiedOnly
                )
                guard generation == started else { return }
                let known = Set(creators.map { $0.id })
                var fresh: [RedGifsUser] = []
                for user in result.users where !known.contains(user.id) {
                    fresh.append(user)
                }
                if fresh.isEmpty {
                    hasMore = false
                    if creators.isEmpty { errorMessage = "No creators found for “" + activeQuery + "”." }
                } else {
                    creators.append(contentsOf: fresh)
                    page += 1
                    hasMore = result.hasMore
                }
            case .niches:
                let result = try await RedGifsService.shared.searchNiches(
                    query: activeQuery,
                    order: orderQueryValue,
                    page: page,
                    count: 30
                )
                guard generation == started else { return }
                let known = Set(niches.map { $0.id })
                var fresh: [RedGifsNiche] = []
                for niche in result.niches where !known.contains(niche.id) {
                    fresh.append(niche)
                }
                if fresh.isEmpty {
                    hasMore = false
                    if niches.isEmpty { errorMessage = "No niches found for “" + activeQuery + "”." }
                } else {
                    niches.append(contentsOf: fresh)
                    page += 1
                    hasMore = result.hasMore
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if items.isEmpty && creators.isEmpty && niches.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    private func addRecent(_ text: String) {
        var local = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        local = local.filter { $0.lowercased() != text.lowercased() }
        local.insert(text, at: 0)
        if local.count > 10 { local = Array(local.prefix(10)) }
        localRecent = local
        UserDefaults.standard.set(local, forKey: recentKey)
    }
}

/// Loads one creator, niche, tag or search listing inside the Feed tab.
@MainActor
final class RedGifsListingStore: ObservableObject {
    @Published private(set) var listing: RedGifsListing?
    @Published var order: RedGifsOrder = .trending
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false

    private var page = 1
    private var generation = 0

    func configure(_ next: RedGifsListing, order overrideOrder: RedGifsOrder? = nil) async {
        if next == listing {
            if let overrideOrder = overrideOrder { order = overrideOrder }
            if items.isEmpty && !isLoading { await reload() }
            return
        }
        listing = next
        if let overrideOrder = overrideOrder {
            order = overrideOrder
        } else {
            switch next.kind {
            case .creator: order = .latest
            default: order = .trending
            }
        }
        await reload()
    }

    func setOrder(_ next: RedGifsOrder) async {
        guard next != order else { return }
        order = next
        await reload()
    }

    func reload() async {
        guard listing != nil else { return }
        generation += 1
        let started = generation
        page = 1
        items = []
        errorMessage = nil
        hasMore = false
        isLoading = true
        isLoadingMore = false
        defer { if generation == started { isLoading = false } }
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        Task { await fetch(reset: false) }
    }

    func didAppear(_ item: MediaItem) {
        if item.id == items.last?.id {
            loadMore()
        }
    }

    private func fetch(reset: Bool) async {
        guard let listing = listing else { return }
        let started = generation
        if reset { isLoading = true } else { isLoadingMore = true }
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let gifs: [[String: Any]]
            let more: Bool
            switch listing.kind {
            case .creator(let username):
                let result = try await RedGifsService.shared.userGifs(
                    username: username,
                    order: order == .latest ? "latest" : "top",
                    page: page
                )
                gifs = result.gifs
                more = result.hasMore
            case .niche(let id):
                let result = try await RedGifsService.shared.nicheGifs(id: id, page: page)
                gifs = result.gifs
                more = result.hasMore
            case .tag(let tag):
                let result = try await RedGifsService.shared.searchGifs(
                    query: "",
                    type: listing.searchType,
                    order: order,
                    page: page,
                    count: 40,
                    verified: listing.verifiedOnly,
                    tag: tag
                )
                gifs = result.gifs
                more = result.hasMore
            case .search(let query):
                let result = try await RedGifsService.shared.searchGifs(
                    query: query,
                    type: listing.searchType,
                    order: order,
                    page: page,
                    count: 40,
                    verified: listing.verifiedOnly
                )
                gifs = result.gifs
                more = result.hasMore
            }
            guard generation == started else { return }
            let includesImages: Bool
            switch listing.kind {
            case .search, .tag:
                includesImages = listing.searchType == "i"
            case .creator, .niche:
                includesImages = false
            }
            let mapped = gifs.compactMap { RedGifsSource.item(from: $0) }.filter {
                $0.kind == .video || (includesImages && $0.kind == .image)
            }
            let known = Set(items.map { $0.id })
            var fresh: [MediaItem] = []
            for item in mapped where !known.contains(item.id) {
                fresh.append(item)
            }
            guard !fresh.isEmpty else {
                hasMore = false
                if items.isEmpty { errorMessage = "No GIFs came back from RedGifs." }
                return
            }
            items.append(contentsOf: fresh)
            page += 1
            hasMore = more
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if items.isEmpty { errorMessage = error.localizedDescription }
        }
    }
}

/// Feed tab: RedGifs only. Mirrors the RedGifs mobile site: RG logo, search pill,
/// account and menu buttons, For You / Trending tabs and a full-screen vertical feed.
@MainActor
struct RedGifsTab: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @StateObject private var store = RedGifsFeedStore()
    @State private var path = NavigationPath()
    @State private var showMenu = false
    @State private var showAccountSheet = false
    @State private var loginSource: SourceLoginDescriptor?

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    header
                    homeTabs
                    content
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(RedGifsStyle.background.ignoresSafeArea())

                if showMenu {
                    menuOverlay
                }
            }
            .animation(.easeOut(duration: 0.2), value: showMenu)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: RedGifsRoute.self) { route in
                switch route {
                case .detail(let item):
                    RedGifsWatchView(request: RedGifsWatchRequest(listing: nil, order: nil, items: [item], startItem: item))
                case .listing(let listing):
                    RedGifsListingView(listing: listing)
                case .search:
                    RedGifsSearchView()
                case .niches:
                    RedGifsNichesView()
                case .likes:
                    RedGifsLikesView()
                case .following:
                    RedGifsFollowingView()
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await SourceAccountStore.shared.sync("redgifs")
                if SourceAccountStore.shared.isSignedIn("redgifs") {
                    await store.reloadAfterLogin()
                }
            }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
        .sheet(isPresented: $showAccountSheet) {
            SourceAccountPanel(
                sourceID: "redgifs",
                displayName: "RedGifs",
                siteURL: URL(string: "https://www.redgifs.com/") ?? URL(string: "https://www.redgifs.com/")!,
                background: RedGifsStyle.background,
                surface: RedGifsStyle.card,
                accent: RedGifsStyle.red,
                textColor: .white,
                mutedColor: RedGifsStyle.textMuted,
                onChanged: {
                    Task { await store.reloadAfterLogin() }
                }
            )
            .environmentObject(theme)
        }
        .onChange(of: accounts.signedInIDs) { _, ids in
            let signedIn = ids.contains("redgifs")
            Task {
                if signedIn {
                    await store.reloadAfterLogin()
                } else if store.homeTab == .forYou {
                    await store.switchHome(.trending)
                }
            }
        }
        .onChange(of: accounts.tabItems["redgifs"]?.count ?? 0) { _, _ in
            refreshForYouIfNeeded()
        }
        .onChange(of: accounts.tabCreators["redgifs"]?.count ?? 0) { _, _ in
            refreshForYouIfNeeded()
        }
    }

    private func refreshForYouIfNeeded() {
        guard store.homeTab == .forYou, accounts.isSignedIn("redgifs") else { return }
        Task { await store.reload() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Text("RG")
                .font(.system(size: 31, weight: .black, design: .rounded))
                .kerning(-2)
                .foregroundStyle(RedGifsStyle.red)
                .accessibilityLabel("RedGifs")

            NavigationLink(value: RedGifsRoute.search) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Search RedGIFs...")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 42)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.2)
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search RedGifs")

            Button {
                openAccount()
            } label: {
                Image(systemName: "person")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("RedGifs account")

            Button {
                theme.tapFeedback()
                withAnimation(.easeOut(duration: 0.2)) { showMenu = true }
            } label: {
                ZStack {
                    Circle()
                        .fill(RedGifsStyle.yellow)
                        .frame(width: 42, height: 42)
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(.black)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Menu")
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(RedGifsStyle.background)
    }

    private var homeTabs: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(RedGifsFeedStore.HomeTab.allCases) { tab in
                    Button {
                        theme.tapFeedback()
                        Task { await store.switchHome(tab) }
                    } label: {
                        VStack(spacing: 0) {
                            Text(tab.title)
                                .font(.system(size: 15, weight: store.homeTab == tab ? .bold : .medium))
                                .foregroundStyle(.white.opacity(store.homeTab == tab ? 1 : 0.72))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            Rectangle()
                                .fill(store.homeTab == tab ? Color.white : Color.clear)
                                .frame(height: 3.5)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.homeTab == tab ? [.isButton, .isSelected] : .isButton)
                }
            }
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
        }
        .background(RedGifsStyle.background)
    }

    @ViewBuilder
    private var content: some View {
        if store.homeTab == .forYou && store.requiresLogin {
            loginPrompt
        } else if store.isLoading && store.items.isEmpty {
            loadingView
        } else if store.items.isEmpty, let error = store.errorMessage {
            errorView(error)
        } else if store.items.isEmpty {
            errorView("No videos came back from RedGifs. Try again.")
        } else {
            RedGifsReelFeed(items: store.items, onNearEnd: { store.loadMore() })
            .id(store.homeTab)
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
            Text("Loading RedGIFs…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RedGifsStyle.background)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
            Text("RedGifs did not load")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                theme.tapFeedback()
                Task { await store.reload() }
            } label: {
                Text("Try again")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(RedGifsStyle.red, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RedGifsStyle.background)
    }

    private var loginPrompt: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 30)
            Text("RG")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .kerning(-2)
                .foregroundStyle(RedGifsStyle.red)
            Text("For You")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
            Text("Log in to RedGifs to see your likes and followed creators here.")
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 30)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("redgifs")
            } label: {
                Text("Log In")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 220)
                    .padding(.vertical, 12)
                    .background(RedGifsStyle.red, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            Button {
                theme.tapFeedback()
                Task { await store.switchHome(.trending) }
            } label: {
                Text("Go to Trending")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 220)
                    .padding(.vertical, 11)
                    .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            Spacer(minLength: 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RedGifsStyle.background)
    }

    // MARK: - Side menu

    private var menuOverlay: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
                }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("RG")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .kerning(-2)
                        .foregroundStyle(RedGifsStyle.red)
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RedGifsStyle.background, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close menu")
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)
                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 0.5)

                drawerButton(title: "For You", icon: "sparkles") {
                    closeMenu()
                    Task { await store.switchHome(.forYou) }
                }
                drawerButton(title: "Trending", icon: "flame.fill") {
                    closeMenu()
                    Task { await store.switchHome(.trending) }
                }
                drawerLink(title: "Likes", icon: "heart.fill", route: .likes)
                drawerLink(title: "Following", icon: "person.2.fill", route: .following)
                drawerLink(title: "Search", icon: "magnifyingglass", route: .search)
                drawerLink(title: "Niches", icon: "square.grid.2x2.fill", route: .niches)
                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 0.5).padding(.vertical, 6)

                drawerButton(title: SourceAccountStore.shared.isSignedIn("redgifs") ? "Account" : "Log In", icon: "person.crop.circle") {
                    closeMenu()
                    openAccount()
                }
                Link(destination: URL(string: "https://www.redgifs.com/") ?? URL(string: "https://www.redgifs.com/")!) {
                    drawerRow(title: "Open RedGifs", icon: "safari")
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                Text("RedGIFs only")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.textMuted)
                    .padding(16)
            }
            .frame(width: 300)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(RedGifsStyle.card.ignoresSafeArea())
            .transition(.move(edge: .leading))
        }
    }

    private func drawerRow(title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func drawerButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            drawerRow(title: title, icon: icon)
        }
        .buttonStyle(.plain)
    }

    private func drawerLink(title: String, icon: String, route: RedGifsRoute) -> some View {
        NavigationLink(value: route) {
            drawerRow(title: title, icon: icon)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
        })
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
    }

    private func openAccount() {
        theme.tapFeedback()
        if SourceAccountStore.shared.isSignedIn("redgifs") {
            showAccountSheet = true
        } else {
            loginSource = SourceAccountStore.shared.descriptor("redgifs")
        }
    }
}
