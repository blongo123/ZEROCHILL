import SwiftUI

/// Colors that match the Rule34Video mobile site inside the R34V tab.
enum Rule34Style {
    static let page = Color(hex: 0x212B31)
    static let header = Color(hex: 0x202124)
    static let sheet = Color(hex: 0x303942)
    static let card = Color(hex: 0x2A343B)
    static let button = Color(hex: 0x424C55)
    static let buttonSoft = Color(hex: 0x2D3941)
    static let hover = Color(hex: 0x535F6A)
    static let field = Color(hex: 0x181D27)
    static let muted = Color(hex: 0x8B9BA9)
    static let titleText = Color(hex: 0xDCE5EE)
    static let accent = Color(hex: 0xCE5F5D)
    static let accentLight = Color(hex: 0xEC796F)
    static let like = Color(hex: 0xB4DC38)
    static let line = Color.white.opacity(0.12)
    static let softLine = Color.white.opacity(0.06)
    static let imageHeaders: [String: String] = [
        "User-Agent": "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36",
        "Referer": "https://rule34video.com/"
    ]
}

/// Compact counts like 12K, 3.4M and 357,744 for Rule34Video cards and headings.
enum Rule34Format {
    static func count(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: value >= 10_000_000 ? "%.0fM" : "%.1fM", Double(value) / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: value >= 10_000 ? "%.0fK" : "%.1fK", Double(value) / 1_000)
        }
        return "\(value)"
    }

    static func full(_ value: Int) -> String {
        let raw = String(value)
        var out = ""
        let total = raw.count
        for (index, character) in raw.enumerated() {
            if index > 0 && (total - index) % 3 == 0 {
                out.append(",")
            }
            out.append(character)
        }
        return out
    }
}

/// Short category reference used by navigation routes.
struct Rule34CategoryRef: Hashable {
    let slug: String
    let name: String
}

/// Navigation routes inside the R34V tab.
enum Rule34Route: Hashable {
    case video(MediaPost)
    case category(Rule34CategoryRef)
    case model(Rule34Model)
    case tag(Rule34Term)
    case categories
    case models
    case search(String?)
    case tags
    case forYou
    case favorites
    case subscriptions
    case page(title: String, url: String)
}

/// One page request handled by the paged listing store.
struct Rule34BrowseRequest: Hashable {
    enum Kind: Hashable {
        case list
        case search(String)
        case category(String)
        case model(String)
        case tag(String)
        case page(String)
    }

    var kind: Kind
    var sort: Rule34Sort = .latest
}

/// Paged content for listing and index screens.
enum Rule34PagedContent: Hashable {
    case categories
    case models
    case videos(Rule34BrowseRequest)
}

/// Root Rule34Video list store: Newest, Most Viewed, Top Rated, Longest or Random.
@MainActor
final class Rule34VideoStore: ObservableObject {
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var page = 1
    @Published private(set) var total: Int?
    @Published private(set) var totalPages: Int?
    @Published private(set) var notice: String?
    @Published var sort: Rule34Sort = .latest
    @Published private(set) var categories: [Rule34Category] = []
    @Published private(set) var recommendations: [MediaPost] = []

    private let source = Rule34VideoSource()
    private var generation = 0
    private var didLoad = false

    var hasMore: Bool {
        if let pages = totalPages, pages > 0 {
            return page < pages
        }
        return posts.count >= 20
    }

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        Task { await loadCategories() }
        await reload()
        await loadRecommendations()
    }

    /// Signed-in For you picks shown as a row on the R34V home screen.
    func loadRecommendations(force: Bool = false) async {
        guard SourceAccountStore.shared.isSignedIn("rule34video") else {
            recommendations = []
            return
        }
        if !force && !recommendations.isEmpty { return }
        if let result = try? await source.accountForYou(page: 1) {
            recommendations = Array(result.posts.prefix(6))
        }
    }

    func loadCategories() async {
        guard categories.isEmpty else { return }
        if let result = try? await source.listCategories(page: 1), !result.items.isEmpty {
            categories = Array(result.items.prefix(40))
        }
    }

    func setSort(_ next: Rule34Sort) async {
        guard next != sort else { return }
        sort = next
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        posts = []
        errorMessage = nil
        isLoading = true
        defer { if generation == started { isLoading = false } }
        await fetchPage(1, started: started)
    }

    func goToPage(_ next: Int) async {
        let target = max(1, next)
        guard target != page || posts.isEmpty else { return }
        generation += 1
        let started = generation
        errorMessage = nil
        isLoading = true
        defer { if generation == started { isLoading = false } }
        await fetchPage(target, started: started)
    }

    func nextPage() async {
        if hasMore { await goToPage(page + 1) }
    }

    func previousPage() async {
        if page > 1 { await goToPage(page - 1) }
    }

    private func fetchPage(_ target: Int, started: Int) async {
        do {
            let result = try await source.listVideos(sort: sort, page: target)
            guard generation == started else { return }
            posts = result.posts
            page = target
            total = result.total
            totalPages = result.totalPages
            if let notice = result.notice, !notice.isEmpty {
                self.notice = notice
            }
            if posts.isEmpty {
                errorMessage = "No videos came back from Rule34Video."
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            posts = []
            errorMessage = error.localizedDescription
        }
    }
}

/// Loads category, artist and tag video pages plus the categories and artists indexes.
@MainActor
final class Rule34PagedStore: ObservableObject {
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var categories: [Rule34Category] = []
    @Published private(set) var models: [Rule34Model] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var page = 1
    @Published private(set) var total: Int?
    @Published private(set) var totalPages: Int?

    private let source = Rule34VideoSource()
    private var generation = 0
    private(set) var content: Rule34PagedContent?

    func configure(_ next: Rule34PagedContent) async {
        if content == next && (!posts.isEmpty || !categories.isEmpty || !models.isEmpty || isLoading) { return }
        content = next
        posts = []
        categories = []
        models = []
        total = nil
        totalPages = nil
        await loadPage(1)
    }

    func reload() async {
        await loadPage(page)
    }

    func goToPage(_ next: Int) async {
        let target = max(1, next)
        guard target != page else { return }
        await loadPage(target)
    }

    func nextPage() async {
        if hasMore { await goToPage(page + 1) }
    }

    func previousPage() async {
        if page > 1 { await goToPage(page - 1) }
    }

    func setSort(_ next: Rule34Sort) async {
        guard var current = content, case .videos(var request) = current else { return }
        guard request.sort != next else { return }
        request.sort = next
        current = .videos(request)
        content = current
        await loadPage(1)
    }

    private func loadPage(_ target: Int) async {
        guard let content = content else { return }
        generation += 1
        let started = generation
        isLoading = true
        errorMessage = nil
        hasMore = false
        defer { if generation == started { isLoading = false } }
        do {
            switch content {
            case .categories:
                let result = try await source.listCategories(page: target)
                guard generation == started else { return }
                categories = result.items
                hasMore = result.hasMore
                page = target
                totalPages = nil
                total = nil
                if result.items.isEmpty { errorMessage = "No categories came back from Rule34Video." }
            case .models:
                let result = try await source.listModels(page: target)
                guard generation == started else { return }
                models = result.items
                hasMore = result.hasMore
                page = target
                totalPages = nil
                total = nil
                if result.items.isEmpty { errorMessage = "No artists came back from Rule34Video." }
            case .videos(let request):
                let result = try await fetchVideos(request: request, page: target)
                guard generation == started else { return }
                posts = result.posts
                page = target
                total = result.total
                totalPages = result.totalPages
                hasMore = result.hasMore
                if result.posts.isEmpty { errorMessage = "No videos came back from Rule34Video." }
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func fetchVideos(request: Rule34BrowseRequest, page target: Int) async throws -> MediaPostPage {
        switch request.kind {
        case .list:
            return try await source.listVideos(sort: request.sort, page: target)
        case .search(let query):
            return try await source.searchVideos(query: query, page: target, sort: request.sort)
        case .category(let slug):
            return try await source.categoryVideos(slug: slug, page: target, sort: request.sort)
        case .model(let slug):
            return try await source.modelVideos(slug: slug, page: target, sort: request.sort)
        case .tag(let slug):
            return try await source.tagVideos(slug: slug, page: target, sort: request.sort)
        case .page(let url):
            return try await source.pageVideos(urlString: url, page: target, sort: request.sort)
        }
    }
}

/// Search screen store: landing data before a search and paged results after.
@MainActor
final class Rule34SearchStore: ObservableObject {
    @Published var query = ""
    @Published private(set) var activeQuery = ""
    @Published var sort: Rule34Sort = .relevance
    @Published private(set) var suggestions = Rule34Suggestions()
    @Published private(set) var isLoadingSuggestions = false
    @Published private(set) var landing: Rule34SearchLanding?
    @Published private(set) var isLoadingLanding = false
    @Published private(set) var landingError: String?
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var page = 1
    @Published private(set) var total: Int?
    @Published private(set) var totalPages: Int?
    @Published private(set) var hasMore = false

    private let source = Rule34VideoSource()
    private var generation = 0
    private var didLoadLanding = false
    private var suggestionGeneration = 0
    private var suggestionTask: Task<Void, Never>?

    init(initialQuery: String? = nil) {
        if let initialQuery = initialQuery {
            query = initialQuery
        }
    }

    /// Handles text edits and loads live tags, categories and artists after a short pause.
    func queryChanged(_ text: String) {
        query = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestionTask?.cancel()
        suggestionGeneration += 1
        let started = suggestionGeneration
        if trimmed.isEmpty {
            suggestions = Rule34Suggestions()
            isLoadingSuggestions = false
            if !activeQuery.isEmpty { clearResults() }
            return
        }
        if activeQuery.lowercased() == trimmed.lowercased() {
            suggestions = Rule34Suggestions()
            isLoadingSuggestions = false
            return
        }
        if trimmed.count < 2 {
            suggestions = Rule34Suggestions()
            isLoadingSuggestions = false
            return
        }
        isLoadingSuggestions = true
        suggestionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await self?.loadSuggestions(for: trimmed, started: started)
        }
    }

    private func loadSuggestions(for text: String, started: Int) async {
        let result = try? await source.searchSuggestions(query: text)
        guard suggestionGeneration == started else { return }
        suggestions = result ?? Rule34Suggestions()
        isLoadingSuggestions = false
    }

    func loadInitial() async {
        await loadLandingIfNeeded()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && activeQuery.isEmpty {
            await submitSearch()
        }
    }

    func loadLandingIfNeeded() async {
        guard !didLoadLanding else { return }
        didLoadLanding = true
        isLoadingLanding = true
        landingError = nil
        defer { isLoadingLanding = false }
        do {
            landing = try await source.searchLanding()
        } catch {
            landingError = error.localizedDescription
        }
    }

    func reloadLanding() async {
        didLoadLanding = true
        isLoadingLanding = true
        landingError = nil
        defer { isLoadingLanding = false }
        do {
            landing = try await source.searchLanding()
        } catch {
            landingError = error.localizedDescription
        }
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }
        suggestionTask?.cancel()
        suggestionGeneration += 1
        suggestions = Rule34Suggestions()
        isLoadingSuggestions = false
        InterestStore.shared.recordSearch(trimmed)
        activeQuery = trimmed
        await reload()
    }

    func clearResults() {
        activeQuery = ""
        posts = []
        errorMessage = nil
        total = nil
        totalPages = nil
        hasMore = false
        page = 1
        suggestions = Rule34Suggestions()
        isLoadingSuggestions = false
    }

    func setSort(_ next: Rule34Sort) async {
        guard next != sort else { return }
        sort = next
        if !activeQuery.isEmpty {
            await reload()
        }
    }

    func reload() async {
        guard !activeQuery.isEmpty else { return }
        generation += 1
        let started = generation
        page = 1
        posts = []
        errorMessage = nil
        hasMore = false
        isLoading = true
        defer { if generation == started { isLoading = false } }
        await fetchPage(1, started: started)
    }

    func goToPage(_ next: Int) async {
        guard !activeQuery.isEmpty else { return }
        let target = max(1, next)
        guard target != page else { return }
        generation += 1
        let started = generation
        errorMessage = nil
        isLoading = true
        defer { if generation == started { isLoading = false } }
        await fetchPage(target, started: started)
    }

    func nextPage() async {
        if hasMore { await goToPage(page + 1) }
    }

    func previousPage() async {
        if page > 1 { await goToPage(page - 1) }
    }

    private func fetchPage(_ target: Int, started: Int) async {
        do {
            let result = try await source.searchVideos(query: activeQuery, page: target, sort: sort)
            guard generation == started else { return }
            posts = result.posts
            page = target
            total = result.total
            totalPages = result.totalPages
            hasMore = result.hasMore
            if posts.isEmpty {
                errorMessage = "No videos matched “" + activeQuery + "”."
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            posts = []
            errorMessage = error.localizedDescription
        }
    }
}

/// R34V tab: Rule34Video only. Mirrors the Rule34Video mobile site: header with menu,
/// logo, search and account, quick links, site notice, section heading, Filter and
/// sort buttons, responsive 2/4-column cards with date/rating/comments/views and numbered pages.
@MainActor
struct Rule34VideoTab: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @StateObject private var store = Rule34VideoStore()
    @State private var path = NavigationPath()
    @State private var showMenu = false
    @State private var showFilter = false
    @State private var showSort = false
    @State private var showAccountSheet = false
    @State private var loginSource: SourceLoginDescriptor?
    @State private var didRequestSync = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    header
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Color.clear.frame(height: 1).id("top")
                                quickButtons
                                if accounts.isSignedIn("rule34video"), !store.recommendations.isEmpty {
                                    recommendedSection
                                }
                                if accounts.isSignedIn("rule34video"), !accounts.creators(for: "rule34video").isEmpty {
                                    followedArtistsSection
                                }
                                if let notice = store.notice, !notice.isEmpty {
                                    noticeBanner(notice)
                                }
                                headline
                                filterSortRow
                                content
                                Rule34PaginationBar(
                                    page: store.page,
                                    totalPages: store.totalPages,
                                    hasMore: store.hasMore,
                                    isLoading: store.isLoading,
                                    show: !store.posts.isEmpty || store.page > 1,
                                    onSelect: { target in Task { await store.goToPage(target) } },
                                    onPrevious: { Task { await store.previousPage() } },
                                    onNext: { Task { await store.nextPage() } }
                                )
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 10)
                            .padding(.bottom, 24)
                            .readableWidth(1120)
                        }
                        .scrollIndicators(.hidden)
                        .onChange(of: store.page) { _, _ in
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Rule34Style.page.ignoresSafeArea())

                if showMenu {
                    menuOverlay
                }
            }
            .animation(.easeOut(duration: 0.2), value: showMenu)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Rule34Route.self) { route in
                switch route {
                case .video(let post):
                    Rule34VideoDetailView(post: post)
                case .category(let ref):
                    Rule34ListingView(
                        title: ref.name,
                        subtitle: "Category",
                        content: .videos(Rule34BrowseRequest(kind: .category(ref.slug)))
                    )
                case .model(let model):
                    Rule34ListingView(
                        title: model.name,
                        subtitle: "Artist",
                        content: .videos(Rule34BrowseRequest(kind: .model(model.slug)))
                    )
                case .tag(let term):
                    Rule34ListingView(
                        title: term.name,
                        subtitle: "Tag",
                        content: .videos(Rule34BrowseRequest(kind: .tag(term.slug)))
                    )
                case .categories:
                    Rule34IndexView(title: "Categories", content: .categories)
                case .models:
                    Rule34IndexView(title: "Top Artists", content: .models)
                case .search(let initialQuery):
                    Rule34SearchView(initialQuery: initialQuery)
                case .tags:
                    Rule34TagsView()
                case .forYou:
                    Rule34ForYouView()
                case .favorites:
                    Rule34FavoritesView()
                case .subscriptions:
                    Rule34SubscriptionsView()
                case .page(let title, let url):
                    Rule34ListingView(
                        title: title,
                        subtitle: "Artist",
                        content: .videos(Rule34BrowseRequest(kind: .page(url)))
                    )
                }
            }
            .sheet(isPresented: $showFilter) {
                Rule34FilterSheet(
                    categories: store.categories,
                    initialSort: store.sort,
                    onApply: { filter in applyFilter(filter) }
                )
            }
            .sheet(isPresented: $showSort) {
                Rule34SortSheet(
                    selected: store.sort,
                    options: Rule34Sort.browseCases,
                    onSelect: { next in
                        showSort = false
                        Task { await store.setSort(next) }
                    }
                )
            }
            .sheet(item: $loginSource, onDismiss: {
                Task {
                    await SourceAccountStore.shared.sync("rule34video")
                    await store.reload()
                    await store.loadRecommendations(force: true)
                }
            }) { source in
                SourceLoginView(descriptor: source, onSignedIn: {
                    loginSource = nil
                })
                .environmentObject(theme)
            }
            .sheet(isPresented: $showAccountSheet) {
                SourceAccountPanel(
                    sourceID: "rule34video",
                    displayName: "Rule34Video",
                    siteURL: URL(string: "https://rule34video.com/") ?? URL(string: "https://rule34video.com/")!,
                    background: Rule34Style.page,
                    surface: Rule34Style.card,
                    accent: Rule34Style.accent,
                    textColor: .white,
                    mutedColor: Rule34Style.muted,
                    onChanged: {
                        Task { await store.loadRecommendations(force: true) }
                    }
                )
                .environmentObject(theme)
            }
        }
        .task {
            await store.loadIfNeeded()
            await syncIfNeeded()
        }
        .onChange(of: accounts.signedInIDs) { _, _ in
            Task {
                await syncIfNeeded()
                await store.loadRecommendations(force: true)
            }
        }
        .onChange(of: accounts.tabItems["rule34video"]?.count ?? 0) { _, _ in
            refreshRecommendationsIfNeeded()
        }
        .onChange(of: accounts.tabCreators["rule34video"]?.count ?? 0) { _, _ in
            refreshRecommendationsIfNeeded()
        }
    }

    private func refreshRecommendationsIfNeeded() {
        guard accounts.isSignedIn("rule34video") else { return }
        Task { await store.loadRecommendations(force: true) }
    }

    private func syncIfNeeded() async {
        guard !didRequestSync, accounts.isSignedIn("rule34video"), !accounts.isSyncing("rule34video") else { return }
        didRequestSync = true
        if accounts.items(for: "rule34video").isEmpty || accounts.creators(for: "rule34video").isEmpty {
            await accounts.sync("rule34video")
        }
    }

    private func artistInitials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "-" })
        var letters = ""
        for word in words.prefix(2) {
            if let first = word.first { letters.append(first) }
        }
        if letters.isEmpty { letters = String(name.prefix(1)) }
        return letters.uppercased()
    }

    private var recommendedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recommended for you")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                NavigationLink(value: Rule34Route.forYou) {
                    Text("See all")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.accentLight)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(store.recommendations) { post in
                        NavigationLink(value: Rule34Route.video(post)) {
                            Rule34VideoCard(post: post)
                                .frame(width: 186)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(post.shortTitle)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private var followedArtistsSection: some View {
        let artists = accounts.creators(for: "rule34video")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Artists you follow")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                NavigationLink(value: Rule34Route.subscriptions) {
                    Text("See all")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.accentLight)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(artists.indices, id: \.self) { index in
                        let artist = artists[index]
                        NavigationLink(value: Rule34SubscriptionsView.route(for: artist)) {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    ZStack {
                                        Circle().fill(Rule34Style.button)
                                        Text(artistInitials(artist.name))
                                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                                            .foregroundStyle(.white)
                                        if let raw = artist.avatarURL, !raw.isEmpty, let url = URL(string: raw) {
                                            RemoteImage(url: url, headers: Rule34Style.imageHeaders)
                                                .frame(width: 62, height: 62)
                                                .clipShape(Circle())
                                        }
                                    }
                                    .frame(width: 62, height: 62)
                                    .overlay(Circle().strokeBorder(Rule34Style.line, lineWidth: 0.8))
                                    Text("\(index + 1)")
                                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                        .frame(width: 20, height: 20)
                                        .background(Rule34Style.accent, in: Circle())
                                        .offset(x: 2, y: -2)
                                }
                                Text(artist.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Rule34Style.titleText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 74)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(artist.name)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.top, 2)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Header

    private var header: some View {
        ZStack {
            Rule34LogoView()
            HStack(spacing: 0) {
                Button {
                    theme.tapFeedback()
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = true }
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 23, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Menu")

                Spacer(minLength: 0)

                NavigationLink(value: Rule34Route.search(nil)) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search Rule34Video")

                Button {
                    openAccount()
                } label: {
                    Image(systemName: "person")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rule34Video account")
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, 2)
        .background(Rule34Style.header.ignoresSafeArea(edges: .top))
    }

    private var quickButtons: some View {
        HStack(spacing: 10) {
            NavigationLink(value: Rule34Route.tags) {
                Text("Tags")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 106, height: 46)
                    .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)

            NavigationLink(value: Rule34Route.forYou) {
                Image(systemName: "star.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 46)
                    .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("For you")

            NavigationLink(value: Rule34Route.favorites) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 46)
                    .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Favourites")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle().fill(Color(hex: 0x2E9E5B).opacity(0.28)).frame(width: 20, height: 20)
                Circle().fill(Color(hex: 0x2E9E5B)).frame(width: 10, height: 10)
            }
            Text(text)
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.84))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 2)
    }

    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(store.sort.title)
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
            if let total = store.total {
                Text("(" + Rule34Format.full(total) + ")")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Rule34Style.muted)
            }
            Spacer(minLength: 0)
            if store.isLoading && !store.posts.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
            }
        }
        .padding(.horizontal, 2)
    }

    private var filterSortRow: some View {
        HStack(spacing: 10) {
            Button {
                theme.tapFeedback()
                showFilter = true
            } label: {
                filterSortLabel(icon: "line.3.horizontal.decrease", text: "FILTER")
            }
            .buttonStyle(.plain)

            Button {
                theme.tapFeedback()
                showSort = true
            } label: {
                filterSortLabel(icon: "arrow.up.arrow.down", text: store.sort.buttonTitle.uppercased())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
    }

    private func filterSortLabel(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .tracking(0.6)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Rule34Style.line, lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private var content: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Loading Rule34Video…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
            } else if let error = store.errorMessage {
                Rule34MessageView(
                    icon: "wifi.exclamationmark",
                    title: "Rule34Video did not load",
                    message: error,
                    retryTitle: "Try again",
                    retry: { Task { await store.reload() } }
                )
            } else {
                Rule34MessageView(
                    icon: "film",
                    title: "No videos",
                    message: "Try another section.",
                    retryTitle: "Refresh",
                    retry: { Task { await store.reload() } }
                )
            }
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(store.posts) { post in
                    NavigationLink(value: Rule34Route.video(post)) {
                        Rule34VideoCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
        }
    }

    // MARK: - Side menu

    private var menuOverlay: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
                }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Rule34LogoView()
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) { showMenu = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Rule34Style.button, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close menu")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 12)
                Rectangle().fill(Rule34Style.line).frame(height: 0.5)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        menuSectionTitle("Browse")
                        menuSortButton(.latest, icon: "clock")
                        menuSortButton(.popular, icon: "eye")
                        menuSortButton(.top, icon: "hand.thumbsup")
                        menuSortButton(.longest, icon: "hourglass")
                        menuSortButton(.random, icon: "shuffle")

                        menuDivider
                        menuSectionTitle("Discover")
                        menuLink(title: "Categories", icon: "square.grid.2x2", route: .categories)
                        menuLink(title: "Top Artists", icon: "person.2", route: .models)
                        menuLink(title: "Tags", icon: "number", route: .tags)
                        menuLink(title: "For you", icon: "star", route: .forYou)
                        menuLink(title: "Favourites", icon: "heart", route: .favorites)
                        menuLink(title: "Subscriptions", icon: "person.2.fill", route: .subscriptions)
                        menuLink(title: "Search", icon: "magnifyingglass", route: .search(nil))

                        menuDivider
                        Button {
                            closeMenu()
                            openAccount()
                        } label: {
                            menuRow(title: SourceAccountStore.shared.isSignedIn("rule34video") ? "Account" : "Log in", icon: "person.crop.circle")
                        }
                        .buttonStyle(.plain)

                        Link(destination: URL(string: "https://rule34video.com/") ?? URL(string: "https://rule34video.com/")!) {
                            menuRow(title: "Open Rule34Video", icon: "safari")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 300)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Rule34Style.header.ignoresSafeArea())
            .transition(.move(edge: .leading))
        }
    }

    private func menuSectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(1.2)
            .foregroundStyle(Rule34Style.muted)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Rule34Style.line)
            .frame(height: 0.5)
            .padding(.vertical, 6)
    }

    private func menuRow(title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Rule34Style.accentLight)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Rule34Style.muted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func menuSortButton(_ sort: Rule34Sort, icon: String) -> some View {
        Button {
            closeMenu()
            Task { await store.setSort(sort) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(store.sort == sort ? Rule34Style.accentLight : Rule34Style.muted)
                    .frame(width: 24)
                Text(sort.title)
                    .font(.system(size: 15, weight: store.sort == sort ? .bold : .semibold))
                    .foregroundStyle(store.sort == sort ? Rule34Style.accentLight : .white)
                Spacer(minLength: 0)
                if store.sort == sort {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.accentLight)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func menuLink(title: String, icon: String, route: Rule34Route) -> some View {
        NavigationLink(value: route) {
            menuRow(title: title, icon: icon)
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
        if accounts.isSignedIn("rule34video") {
            showAccountSheet = true
        } else {
            loginSource = SourceAccountStore.shared.descriptor("rule34video")
        }
    }

    private func applyFilter(_ filter: Rule34Filter) {
        let text = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let category = filter.category {
            Task { await store.setSort(filter.sort) }
            path.append(Rule34Route.category(category))
        } else if !text.isEmpty {
            Task { await store.setSort(filter.sort) }
            path.append(Rule34Route.search(text))
        } else {
            Task { await store.setSort(filter.sort) }
        }
    }
}
