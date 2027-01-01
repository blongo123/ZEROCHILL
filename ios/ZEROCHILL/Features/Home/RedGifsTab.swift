import SwiftUI

/// Colors and helpers that match the RedGifs site inside the Feed tab.
enum RedGifsStyle {
    static let background = Color(hex: 0x0D0D10)
    static let card = Color(hex: 0x1A1A1F)
    static let pink = Color(hex: 0xFF2A5E)
    static let textMuted = Color(hex: 0x9A9AA5)
    static let imageHeaders = [
        "User-Agent": RedGifsService.userAgent,
        "Referer": "https://www.redgifs.com/"
    ]
}

/// Routes inside the Feed tab.
enum RedGifsRoute: Hashable {
    case detail(MediaItem)
    case listing(RedGifsListing)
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

/// Loads the RedGifs home feeds (For You and Trending), search results and niches.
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

    enum SearchTab: String, CaseIterable, Identifiable {
        case gifs
        case creators
        case niches

        var id: String { rawValue }

        var title: String {
            switch self {
            case .gifs: return "GIFs"
            case .creators: return "Creators"
            case .niches: return "Niches"
            }
        }
    }

    @Published var query = ""
    @Published private(set) var activeQuery = ""
    @Published var homeTab: HomeTab = .trending
    @Published var order: RedGifsOrder = .trending
    @Published var searchTab: SearchTab = .gifs
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var creators: [RedGifsUser] = []
    @Published private(set) var niches: [RedGifsNiche] = []
    @Published private(set) var suggestionTags: [String] = []
    @Published private(set) var homeNiches: [RedGifsNiche] = []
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
        Task { await self.loadNiches() }
        await reload()
    }

    func loadNiches() async {
        guard homeNiches.isEmpty else { return }
        if let list = try? await RedGifsService.shared.niches(page: 1, count: 18), !list.isEmpty {
            homeNiches = list
        }
    }

    func switchHome(_ tab: HomeTab) async {
        guard tab != homeTab else { return }
        homeTab = tab
        await reload()
    }

    func setOrder(_ next: RedGifsOrder) async {
        guard next != order else { return }
        order = next
        await reload()
    }

    func selectSearchTab(_ tab: SearchTab) {
        searchTab = tab
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await clearSearch()
            return
        }
        activeQuery = trimmed
        searchTab = .gifs
        await reload()
    }

    func clearSearch() async {
        query = ""
        activeQuery = ""
        creators = []
        niches = []
        suggestionTags = []
        await reload()
    }

    func reloadAfterLogin() async {
        requiresLogin = false
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        items = []
        if activeQuery.isEmpty {
            creators = []
            niches = []
            suggestionTags = []
        }
        errorMessage = nil
        requiresLogin = false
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

    // MARK: - Fetching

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
            if !activeQuery.isEmpty {
                let result = try await RedGifsService.shared.search(query: activeQuery, order: order, page: page)
                guard generation == started else { return }
                applySearchMeta(result, reset: reset)
                let mapped = result.gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
                guard append(mapped) else {
                    hasMore = false
                    if items.isEmpty { errorMessage = "No RedGifs GIFs matched “\(activeQuery)”." }
                    return
                }
                hasMore = result.hasMore
            } else if homeTab == .trending {
                let result = try await RedGifsService.shared.search(query: "", order: order, page: page)
                guard generation == started else { return }
                if reset { suggestionTags = result.tags }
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
                    if items.isEmpty { errorMessage = "Nothing came back for For You yet. Follow creators or like GIFs on RedGifs, or try Trending." }
                    return
                }
                hasMore = false
            }
        } catch is CancellationError {
            return
        } catch let error as SourceError {
            guard generation == started else { return }
            if homeTab == .forYou, activeQuery.isEmpty, case .blocked = error {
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
        let fresh = mapped.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return false }
        items.append(contentsOf: fresh)
        page += 1
        return true
    }

    private func applySearchMeta(_ result: RedGifsSearchResult, reset: Bool) {
        if reset {
            creators = result.users
            niches = result.niches
            suggestionTags = result.tags
        } else {
            let knownUsers = Set(creators.map { $0.id })
            creators.append(contentsOf: result.users.filter { !knownUsers.contains($0.id) })
            let knownNiches = Set(niches.map { $0.id })
            niches.append(contentsOf: result.niches.filter { !knownNiches.contains($0.id) })
        }
    }

    /// For You: the account's liked GIFs mixed with recent GIFs from followed creators.
    /// Falls back to Trending when the account has no likes or follows yet.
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
        order = .trending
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
            let fresh = mapped.filter { !known.contains($0.id) }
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

/// Feed tab: RedGifs only. Mirrors the RedGifs site: logo and search bar, For You and
/// Trending tabs, Trending / Top This Week / Top This Month / Latest sorting, niche
/// shortcuts, a GIF grid, creator and niche search, and detail pages with related GIFs.
@MainActor
struct RedGifsTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = RedGifsFeedStore()
    @State private var loginSource: SourceLoginDescriptor?

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 6)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if store.activeQuery.isEmpty {
                            homeTabs
                            nicheRow
                            if store.homeTab == .trending {
                                orderBar
                            }
                        } else {
                            searchTabs
                            tagSuggestions
                        }
                        content
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                    .readableWidth(1120)
                }
                .scrollIndicators(.hidden)
            }
            .background(RedGifsStyle.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: RedGifsRoute.self) { route in
                switch route {
                case .detail(let item):
                    RedGifsDetailView(item: item)
                case .listing(let listing):
                    RedGifsListingView(listing: listing)
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: store.query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !store.activeQuery.isEmpty {
                Task { await store.clearSearch() }
            }
        }
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await SourceAccountStore.shared.sync("redgifs")
                await store.reloadAfterLogin()
            }
        }) { source in
            SourceLoginView(descriptor: source)
                .environmentObject(theme)
        }
    }

    // MARK: - Header

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Text("Red").foregroundStyle(.white)
                    Text("GIFs").foregroundStyle(RedGifsStyle.pink)
                }
                .font(.system(size: 25, weight: .heavy, design: .rounded))
                .accessibilityLabel("RedGifs")
                Spacer(minLength: 0)
                Text("RedGifs only")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.textMuted)
            }
            searchField
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(RedGifsStyle.background)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RedGifsStyle.textMuted)
            TextField("Search RedGifs", text: $store.query)
                .font(theme.font(size: 14))
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { Task { await store.submitSearch() } }
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var homeTabs: some View {
        HStack(spacing: 22) {
            ForEach(RedGifsFeedStore.HomeTab.allCases) { tab in
                Button {
                    theme.tapFeedback()
                    Task { await store.switchHome(tab) }
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.title)
                            .font(.system(size: 15, weight: store.homeTab == tab ? .bold : .semibold))
                            .foregroundStyle(store.homeTab == tab ? .white : RedGifsStyle.textMuted)
                        Capsule()
                            .fill(store.homeTab == tab ? RedGifsStyle.pink : Color.clear)
                            .frame(height: 3)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(store.homeTab == tab ? [.isButton, .isSelected] : .isButton)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var nicheRow: some View {
        if !store.homeNiches.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(store.homeNiches) { niche in
                        NavigationLink(value: RedGifsRoute.listing(
                            RedGifsListing(title: niche.name, subtitle: nicheSubtitle(niche), kind: .niche(niche.id))
                        )) {
                            VStack(spacing: 5) {
                                RemoteImage(url: URL(string: niche.thumbnail ?? ""), headers: RedGifsStyle.imageHeaders)
                                    .frame(width: 58, height: 58)
                                    .clipShape(Circle())
                                    .background(RedGifsStyle.card)
                                    .overlay(Circle().strokeBorder(RedGifsStyle.pink.opacity(0.55), lineWidth: 1.2))
                                Text(niche.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 68)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func nicheSubtitle(_ niche: RedGifsNiche) -> String {
        var parts: [String] = []
        if let gifs = niche.gifs { parts.append(RedGifsFormat.count(gifs) + " GIFs") }
        if let subscribers = niche.subscribers { parts.append(RedGifsFormat.count(subscribers) + " followers") }
        return parts.isEmpty ? "Niche" : parts.joined(separator: " · ")
    }

    private var orderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(RedGifsOrder.allCases) { option in
                    Button {
                        theme.tapFeedback()
                        Task { await store.setOrder(option) }
                    } label: {
                        Text(option.title)
                            .font(.system(size: 13, weight: store.order == option ? .bold : .semibold))
                            .foregroundStyle(store.order == option ? .white : RedGifsStyle.textMuted)
                            .padding(.vertical, 5)
                            .overlay(alignment: .bottom) {
                                if store.order == option {
                                    Capsule()
                                        .fill(RedGifsStyle.pink)
                                        .frame(height: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var searchTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RedGifsFeedStore.SearchTab.allCases) { tab in
                    Button {
                        theme.tapFeedback()
                        store.selectSearchTab(tab)
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab.title)
                            Text(searchCount(tab))
                                .opacity(0.7)
                        }
                        .font(.system(size: 13, weight: store.searchTab == tab ? .bold : .semibold))
                        .foregroundStyle(store.searchTab == tab ? .white : .white.opacity(0.82))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            store.searchTab == tab ? RedGifsStyle.pink : RedGifsStyle.card,
                            in: Capsule(style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func searchCount(_ tab: RedGifsFeedStore.SearchTab) -> String {
        switch tab {
        case .gifs: return "\(store.items.count)"
        case .creators: return "\(store.creators.count)"
        case .niches: return "\(store.niches.count)"
        }
    }

    @ViewBuilder
    private var tagSuggestions: some View {
        if store.searchTab == .gifs && !store.suggestionTags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(store.suggestionTags.prefix(14)), id: \.self) { tag in
                        NavigationLink(value: RedGifsRoute.listing(
                            RedGifsListing(title: tag, subtitle: "Tag", kind: .tag(tag))
                        )) {
                            Text(tag)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if store.activeQuery.isEmpty && store.homeTab == .forYou && store.requiresLogin {
            loginCard
        } else if !store.activeQuery.isEmpty && store.searchTab == .creators {
            creatorsContent
        } else if !store.activeQuery.isEmpty && store.searchTab == .niches {
            nichesContent
        } else {
            gifsContent
        }
    }

    private var loginCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(RedGifsStyle.pink)
            Text("You must be signed in to view the “For You” feed.")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Sign in with your RedGifs account. ZEROCHILL also imports your likes and followed creators.")
                .font(theme.font(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("redgifs")
            } label: {
                Text("Log In")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RedGifsStyle.pink, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            Button {
                theme.tapFeedback()
                Task { await store.switchHome(.trending) }
            } label: {
                Text("Go to Trending")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.top, 20)
    }

    @ViewBuilder
    private var gifsContent: some View {
        if store.items.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Loading RedGifs…")
                    .padding(.top, 30)
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "wifi.exclamationmark",
                    title: "RedGifs did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
                .padding(.top, 16)
            } else {
                StateMessageView(
                    icon: "flame.fill",
                    title: "No RedGifs videos",
                    message: "Try another search, sort or niche.",
                    actionTitle: "Refresh",
                    action: { Task { await store.reload() } }
                )
                .padding(.top, 16)
            }
        } else {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(store.items) { item in
                    NavigationLink(value: RedGifsRoute.detail(item)) {
                        RedGifsGridCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear { store.didAppear(item) }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.pink)
                    Spacer()
                }
                .padding(.vertical, 14)
            }
        }
    }

    @ViewBuilder
    private var creatorsContent: some View {
        if store.creators.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Searching RedGifs creators…")
            } else {
                StateMessageView(
                    icon: "person.2",
                    title: "No creators found",
                    message: "Try another name on RedGifs."
                )
                .padding(.top, 12)
            }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.creators) { user in
                    RedGifsCreatorRow(user: user)
                }
            }
        }
    }

    @ViewBuilder
    private var nichesContent: some View {
        if store.niches.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Searching RedGifs niches…")
            } else {
                StateMessageView(
                    icon: "square.grid.2x2",
                    title: "No niches found",
                    message: "Try another word on RedGifs."
                )
                .padding(.top, 12)
            }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.niches) { niche in
                    NavigationLink(value: RedGifsRoute.listing(
                        RedGifsListing(title: niche.name, subtitle: nicheSubtitle(niche), kind: .niche(niche.id))
                    )) {
                        RedGifsNicheRow(niche: niche)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
