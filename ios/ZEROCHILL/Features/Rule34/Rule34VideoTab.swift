import SwiftUI

/// Colors and helpers that match the Rule34Video site inside the R34V tab.
enum Rule34Style {
    static let background = Color(hex: 0x0E0E10)
    static let surface = Color(hex: 0x1B1B1F)
    static let raised = Color(hex: 0x26262C)
    static let orange = Color(hex: 0xF5A623)
    static let textMuted = Color(hex: 0x9A9AA5)
    static let imageHeaders: [String: String] = [
        "User-Agent": "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36",
        "Referer": "https://rule34video.com/"
    ]
}

/// Compact counts like 12K and 3.4M for Rule34Video style cards.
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
}

/// One page request handled by the paginated listing store.
enum Rule34BrowseRequest: Hashable {
    case list(Rule34Sort)
    case search(String)
    case category(String)
    case model(String)
    case tag(String)
}

/// Paged content for listing and index screens.
enum Rule34PagedContent: Hashable {
    case categories
    case models
    case videos(Rule34BrowseRequest)
}

/// Loads Rule34Video sections (New, Most Popular, Top Rated) and search results
/// with page-based navigation like the Rule34Video site.
@MainActor
final class Rule34VideoStore: ObservableObject {
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var page = 1
    @Published var sort: Rule34Sort = .latest
    @Published var query = ""
    @Published private(set) var activeQuery = ""
    @Published private(set) var categories: [Rule34Category] = []

    private let source = Rule34VideoSource()
    private var generation = 0
    private var didLoad = false

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        Task { await loadCategories() }
        await reload()
    }

    func loadCategories() async {
        guard categories.isEmpty else { return }
        if let result = try? await source.listCategories(page: 1), !result.items.isEmpty {
            categories = Array(result.items.prefix(14))
        }
    }

    func setSort(_ next: Rule34Sort) async {
        guard next != sort || !activeQuery.isEmpty else { return }
        sort = next
        activeQuery = ""
        query = ""
        await reload()
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if !activeQuery.isEmpty {
                activeQuery = ""
                query = ""
                await reload()
            }
            return
        }
        activeQuery = trimmed
        await reload()
    }

    func clearSearch() async {
        query = ""
        activeQuery = ""
        await reload()
    }

    func reload() async {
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
        let target = max(1, next)
        guard target != page || posts.isEmpty else { return }
        generation += 1
        let started = generation
        errorMessage = nil
        isLoading = true
        hasMore = false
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
            let result: MediaPostPage
            if activeQuery.isEmpty {
                result = try await source.listVideos(sort: sort, page: target)
            } else {
                result = try await source.searchVideos(query: activeQuery, page: target)
            }
            guard generation == started else { return }
            posts = result.posts
            page = target
            hasMore = result.hasMore
            if posts.isEmpty {
                errorMessage = activeQuery.isEmpty
                    ? "No videos came back from Rule34Video."
                    : "No Rule34Video videos matched “\(activeQuery)”."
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

    private let source = Rule34VideoSource()
    private var generation = 0
    private(set) var content: Rule34PagedContent?

    func configure(_ next: Rule34PagedContent) async {
        if content == next && (!posts.isEmpty || !categories.isEmpty || !models.isEmpty || isLoading) { return }
        content = next
        posts = []
        categories = []
        models = []
        await loadPage(1)
    }

    func reload() async {
        await loadPage(1)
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
                if result.items.isEmpty { errorMessage = "No categories came back from Rule34Video." }
            case .models:
                let result = try await source.listModels(page: target)
                guard generation == started else { return }
                models = result.items
                hasMore = result.hasMore
                page = target
                if result.items.isEmpty { errorMessage = "No artists came back from Rule34Video." }
            case .videos(let request):
                let result: MediaPostPage
                switch request {
                case .list(let sort):
                    result = try await source.listVideos(sort: sort, page: target)
                case .search(let query):
                    result = try await source.searchVideos(query: query, page: target)
                case .category(let slug):
                    result = try await source.categoryVideos(slug: slug, page: target)
                case .model(let slug):
                    result = try await source.modelVideos(slug: slug, page: target)
                case .tag(let slug):
                    result = try await source.tagVideos(slug: slug, page: target)
                }
                guard generation == started else { return }
                posts = result.posts
                hasMore = result.hasMore
                page = target
                if result.posts.isEmpty { errorMessage = "No videos came back from Rule34Video." }
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            errorMessage = error.localizedDescription
        }
    }
}

/// R34V tab: Rule34Video only. Mirrors the Rule34Video site: logo and search bar,
/// New / Most Popular / Top Rated sections, Categories and Artists indexes, tag
/// and category pages, page numbers, and video pages with inline playback,
/// views, rating, tags, description and related videos.
@MainActor
struct Rule34VideoTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = Rule34VideoStore()

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 8)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Color.clear.frame(height: 1).id("top")
                            navTabs
                            if store.activeQuery.isEmpty {
                                categoryChips
                            }
                            content
                            Rule34PagerBar(
                                page: store.page,
                                hasMore: store.hasMore,
                                isLoading: store.isLoading,
                                show: !store.posts.isEmpty || store.page > 1,
                                onPrevious: { Task { await store.previousPage() } },
                                onNext: { Task { await store.nextPage() } }
                            )
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                        .readableWidth(1120)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: store.page) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
                    }
                }
            }
            .background(Rule34Style.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Rule34Route.self) { route in
                switch route {
                case .video(let post):
                    Rule34VideoDetailView(post: post)
                case .category(let ref):
                    Rule34ListingView(title: ref.name, subtitle: "Category", content: .videos(.category(ref.slug)))
                case .model(let model):
                    Rule34ListingView(title: model.name, subtitle: "Artist", content: .videos(.model(model.slug)))
                case .tag(let term):
                    Rule34ListingView(title: term.name, subtitle: "Tag", content: .videos(.tag(term.slug)))
                case .categories:
                    Rule34IndexView(title: "Categories", content: .categories)
                case .models:
                    Rule34IndexView(title: "Top Artists", content: .models)
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: store.query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !store.activeQuery.isEmpty {
                Task { await store.clearSearch() }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Text("Rule34").foregroundStyle(.white)
                    Text("Video").foregroundStyle(Rule34Style.orange)
                }
                .font(.system(size: 23, weight: .heavy, design: .rounded))
                .accessibilityLabel("Rule34Video")
                Spacer(minLength: 0)
                Text("Rule34Video only")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Rule34Style.textMuted)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Rule34Style.textMuted)
                TextField("Search Rule34Video", text: $store.query)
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
                            .foregroundStyle(Rule34Style.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Rule34Style.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
            )
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Rule34Style.background)
    }

    private var navTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Rule34Sort.allCases) { sort in
                    Button {
                        theme.tapFeedback()
                        Task { await store.setSort(sort) }
                    } label: {
                        Text(sort.title)
                            .font(.system(size: 14, weight: store.sort == sort && store.activeQuery.isEmpty ? .bold : .semibold))
                            .foregroundStyle(store.sort == sort && store.activeQuery.isEmpty ? .white : Rule34Style.textMuted)
                            .padding(.vertical, 5)
                            .overlay(alignment: .bottom) {
                                if store.sort == sort && store.activeQuery.isEmpty {
                                    Capsule()
                                        .fill(Rule34Style.orange)
                                        .frame(height: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 1, height: 16)
                NavigationLink(value: Rule34Route.categories) {
                    navPill(title: "Categories", icon: "square.grid.2x2.fill")
                }
                .buttonStyle(.plain)
                NavigationLink(value: Rule34Route.models) {
                    navPill(title: "Artists", icon: "person.2.fill")
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 2)
        }
    }

    private func navPill(title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(title)
                .font(.system(size: 12, weight: .bold))
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Rule34Style.surface, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
        )
    }

    @ViewBuilder
    private var categoryChips: some View {
        if !store.categories.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.categories) { category in
                        NavigationLink(value: Rule34Route.category(
                            Rule34CategoryRef(slug: category.slug, name: category.name)
                        )) {
                            Text(category.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Rule34Style.surface, in: Capsule(style: .continuous))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Rule34Style.orange.opacity(0.28), lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                LoadingStateView(message: store.activeQuery.isEmpty ? "Loading Rule34Video…" : "Searching Rule34Video…")
                    .padding(.top, 30)
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "wifi.exclamationmark",
                    title: "Rule34Video did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
                .padding(.top, 12)
            } else {
                StateMessageView(
                    icon: "film.fill",
                    title: "No videos",
                    message: "Try another section or search.",
                    actionTitle: "Refresh",
                    action: { Task { await store.reload() } }
                )
                .padding(.top, 12)
            }
        } else {
            HStack(spacing: 6) {
                Text(summaryText)
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(Rule34Style.textMuted)
                Spacer(minLength: 0)
                if store.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Rule34Style.orange)
                }
            }
            LazyVGrid(columns: columns, spacing: 10) {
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

    private var summaryText: String {
        if store.activeQuery.isEmpty {
            return store.sort.title + " Videos · Page \(store.page)"
        }
        return "Search: “\(store.activeQuery)” · Page \(store.page)"
    }
}
