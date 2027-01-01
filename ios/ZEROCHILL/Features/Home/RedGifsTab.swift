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

/// Search screen state: suggestions, result tabs, order and paging.
@MainActor
final class RedGifsSearchStore: ObservableObject {
    enum SearchTab: String, CaseIterable, Identifiable {
        case gifs
        case creators
        case niches
        case tags

        var id: String { rawValue }

        var title: String {
            switch self {
            case .gifs: return "GIFs"
            case .creators: return "Creators"
            case .niches: return "Niches"
            case .tags: return "Tags"
            }
        }
    }

    @Published var query = ""
    @Published private(set) var activeQuery = ""
    @Published var searchTab: SearchTab = .gifs
    @Published var order: RedGifsOrder = .trending
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var creators: [RedGifsUser] = []
    @Published private(set) var niches: [RedGifsNiche] = []
    @Published private(set) var tags: [String] = []
    @Published private(set) var trendingTags: [String] = []
    @Published private(set) var suggestedNiches: [RedGifsNiche] = []
    @Published private(set) var recentSearches: [String] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var isLoadingSuggestions = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false

    private let recentKey = "zc.redgifs.recentSearches.v1"
    private var page = 1
    private var generation = 0
    private var didLoadSuggestions = false

    init() {
        recentSearches = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
    }

    func loadSuggestions() async {
        guard !didLoadSuggestions else { return }
        didLoadSuggestions = true
        isLoadingSuggestions = true
        defer { isLoadingSuggestions = false }
        if let list = try? await RedGifsService.shared.niches(page: 1, count: 20), !list.isEmpty {
            suggestedNiches = list
        }
        if let result = try? await RedGifsService.shared.search(query: "", order: .trending, page: 1) {
            trendingTags = Array(result.tags.prefix(28))
        }
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await clearSearch()
            return
        }
        addRecent(trimmed)
        InterestStore.shared.recordSearch(trimmed)
        activeQuery = trimmed
        searchTab = .gifs
        order = .trending
        await reload()
    }

    func search(for text: String) async {
        query = text
        await submitSearch()
    }

    func clearSearch() async {
        query = ""
        activeQuery = ""
        items = []
        creators = []
        niches = []
        tags = []
        errorMessage = nil
        hasMore = false
    }

    func selectTab(_ tab: SearchTab) {
        searchTab = tab
    }

    func setOrder(_ next: RedGifsOrder) async {
        guard next != order else { return }
        order = next
        if !activeQuery.isEmpty {
            searchTab = .gifs
            await reload()
        }
    }

    func clearRecent() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: recentKey)
    }

    func reload() async {
        guard !activeQuery.isEmpty else { return }
        generation += 1
        let started = generation
        page = 1
        items = []
        creators = []
        niches = []
        tags = []
        errorMessage = nil
        hasMore = false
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
            let result = try await RedGifsService.shared.search(query: activeQuery, order: order, page: page)
            guard generation == started else { return }
            applyMeta(result, reset: reset)
            let mapped = result.gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
            let known = Set(items.map { $0.id })
            var fresh: [MediaItem] = []
            for item in mapped where !known.contains(item.id) {
                fresh.append(item)
            }
            if fresh.isEmpty {
                hasMore = false
                if items.isEmpty && searchTab == .gifs {
                    errorMessage = "No GIFs matched “" + activeQuery + "”."
                }
            } else {
                items.append(contentsOf: fresh)
                page += 1
                hasMore = result.hasMore
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if items.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    private func applyMeta(_ result: RedGifsSearchResult, reset: Bool) {
        if reset {
            creators = result.users
            niches = result.niches
            tags = result.tags
            return
        }
        let knownUsers = Set(creators.map { $0.id })
        for user in result.users where !knownUsers.contains(user.id) {
            creators.append(user)
        }
        let knownNiches = Set(niches.map { $0.id })
        for niche in result.niches where !knownNiches.contains(niche.id) {
            niches.append(niche)
        }
        let knownTags = Set(tags.map { $0.lowercased() })
        for tag in result.tags where !knownTags.contains(tag.lowercased()) {
            tags.append(tag)
        }
    }

    private func addRecent(_ text: String) {
        var list = recentSearches.filter { $0.lowercased() != text.lowercased() }
        list.insert(text, at: 0)
        if list.count > 10 { list = Array(list.prefix(10)) }
        recentSearches = list
        UserDefaults.standard.set(list, forKey: recentKey)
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

    func configure(_ next: RedGifsListing) async {
        if next == listing {
            if items.isEmpty && !isLoading { await reload() }
            return
        }
        listing = next
        switch next.kind {
        case .creator: order = .latest
        default: order = .trending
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
                let result = try await RedGifsService.shared.search(query: "", order: order, page: page, tag: tag)
                gifs = result.gifs
                more = result.hasMore
            case .search(let query):
                let result = try await RedGifsService.shared.search(query: query, order: order, page: page)
                gifs = result.gifs
                more = result.hasMore
            }
            guard generation == started else { return }
            let mapped = gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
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
                    RedGifsDetailView(item: item)
                case .listing(let listing):
                    RedGifsListingView(listing: listing)
                case .search:
                    RedGifsSearchView()
                case .niches:
                    RedGifsNichesView()
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await SourceAccountStore.shared.sync("redgifs")
                await store.reloadAfterLogin()
            }
        }) { source in
            SourceLoginView(descriptor: source)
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
                    Text("Search RedGIFs..")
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
            RedGifsReelFeed(store: store, onOpen: { item in
                path.append(RedGifsRoute.detail(item))
            })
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
