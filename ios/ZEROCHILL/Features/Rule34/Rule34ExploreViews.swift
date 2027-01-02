import SwiftUI

/// Rule34Video search screen, matching rule34video.com/search:
/// before a search it shows the site landing (Trending searches, Top Categories,
/// Top Artists). While typing it shows live Tags / Categories / Artists
/// suggestions. Results use "Videos for: ...", Filter, search sorts (Most relevant
/// first), a 2-column grid and numbered pages.
@MainActor
struct Rule34SearchView: View {
    let initialQuery: String?

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: Rule34SearchStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var searchFocused: Bool
    @State private var showSort = false
    @State private var showFilter = false

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    init(initialQuery: String? = nil) {
        self.initialQuery = initialQuery
        _store = StateObject(wrappedValue: Rule34SearchStore(initialQuery: initialQuery))
    }

    private var queryBinding: Binding<String> {
        Binding(
            get: { store.query },
            set: { next in store.queryChanged(next) }
        )
    }

    private var trimmedQuery: String {
        store.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if store.activeQuery.isEmpty {
                if trimmedQuery.isEmpty {
                    landingView
                } else {
                    suggestionsView
                }
            } else {
                resultsView
            }
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.loadInitial()
            if store.activeQuery.isEmpty && (initialQuery ?? "").isEmpty {
                try? await Task.sleep(nanoseconds: 220_000_000)
                searchFocused = true
            }
        }
        .sheet(isPresented: $showSort) {
            Rule34SortSheet(selected: store.sort, options: Rule34Sort.searchCases, onSelect: { next in
                showSort = false
                Task { await store.setSort(next) }
            })
        }
        .sheet(isPresented: $showFilter) {
            Rule34FilterSheet(categories: [], initialSort: store.sort, sortOptions: Rule34Sort.searchCases, onApply: { filter in
                let text = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
                Task {
                    if filter.sort != store.sort {
                        await store.setSort(filter.sort)
                    }
                    if !text.isEmpty {
                        store.queryChanged(text)
                        await store.submitSearch()
                    }
                }
            })
        }
    }

    // MARK: - Search bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Button {
                theme.tapFeedback()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Rule34Style.muted)
                TextField("Search videos, tags, artists", text: queryBinding)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .tint(Rule34Style.accentLight)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit {
                        searchFocused = false
                        Task { await store.submitSearch() }
                    }
                if !store.query.isEmpty {
                    Button {
                        store.queryChanged("")
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Rule34Style.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 42)
            .background(Rule34Style.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Rule34Style.line, lineWidth: 0.8)
            )

            Button("Search") {
                theme.tapFeedback()
                searchFocused = false
                Task { await store.submitSearch() }
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Rule34Style.accentLight)
            .buttonStyle(.plain)
            .disabled(trimmedQuery.isEmpty)
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(Rule34Style.header.ignoresSafeArea(edges: .top))
    }

    // MARK: - Live suggestions

    private var suggestionsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    theme.tapFeedback()
                    searchFocused = false
                    Task { await store.submitSearch() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Rule34Style.accentLight)
                        Text("Search for “" + trimmedQuery + "”")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text("All videos")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Rule34Style.muted)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if trimmedQuery.count < 2 {
                    Text("Keep typing to see matching tags, categories and artists.")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                } else if store.isLoadingSuggestions && store.suggestions.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().tint(.white)
                        Spacer()
                    }
                    .padding(.top, 26)
                } else if store.suggestions.isEmpty {
                    Text("No suggestions for “" + trimmedQuery + "”. Press Search to look for videos.")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    if !store.suggestions.tags.isEmpty {
                        Text("Tags")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        VStack(spacing: 6) {
                            ForEach(store.suggestions.tags) { item in
                                NavigationLink(value: Rule34Route.tag(Rule34Term(name: item.title, slug: item.slug))) {
                                    suggestionRow(item, icon: "number")
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                            }
                        }
                    }
                    if !store.suggestions.categories.isEmpty {
                        Text("Categories")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.top, 2)
                        VStack(spacing: 6) {
                            ForEach(store.suggestions.categories) { item in
                                NavigationLink(value: Rule34Route.category(Rule34CategoryRef(slug: item.slug, name: item.title))) {
                                    suggestionRow(item, icon: "square.grid.2x2")
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                            }
                        }
                    }
                    if !store.suggestions.artists.isEmpty {
                        Text("Artists")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.top, 2)
                        VStack(spacing: 6) {
                            ForEach(store.suggestions.artists) { item in
                                NavigationLink(value: Rule34Route.model(Rule34Model(slug: item.slug, name: item.title, count: item.total, imageURL: nil))) {
                                    suggestionRow(item, icon: "person")
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 26)
            .readableWidth(1120)
        }
        .scrollIndicators(.hidden)
    }

    private func suggestionRow(_ item: Rule34Suggestion, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Rule34Style.accentLight)
                .frame(width: 22)
            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Rule34Style.titleText)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let total = item.total {
                Text(Rule34Format.count(total))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Rule34Style.muted)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Rule34Style.muted)
        }
        .padding(.horizontal, 11)
        .frame(height: 44)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Rule34Style.softLine, lineWidth: 0.8)
        )
        .contentShape(Rectangle())
    }

    // MARK: - Landing

    private var landingView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if store.isLoadingLanding && store.landing == nil {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.large).tint(.white)
                        Text("Loading search…")
                            .font(.system(size: 13))
                            .foregroundStyle(Rule34Style.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 50)
                } else if let error = store.landingError, store.landing == nil {
                    Rule34MessageView(
                        icon: "wifi.exclamationmark",
                        title: "Search did not load",
                        message: error,
                        retryTitle: "Try again",
                        retry: { Task { await store.reloadLanding() } }
                    )
                } else if let landing = store.landing {
                    landingContent(landing)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 26)
            .readableWidth(1120)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func landingContent(_ landing: Rule34SearchLanding) -> some View {
        if !landing.trendingSearches.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeading("Trending searches")
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(landing.trendingSearches) { term in
                        Button {
                            theme.tapFeedback()
                            searchFocused = false
                            store.queryChanged(term.name)
                            Task { await store.submitSearch() }
                        } label: {
                            Text(term.name)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        if !landing.topCategories.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    sectionHeading("Top Categories")
                    Spacer(minLength: 0)
                    NavigationLink(value: Rule34Route.categories) {
                        Text("All categories")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Rule34Style.accentLight)
                    }
                    .buttonStyle(.plain)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(landing.topCategories.prefix(6))) { category in
                        NavigationLink(value: Rule34Route.category(
                            Rule34CategoryRef(slug: category.slug, name: category.name)
                        )) {
                            Rule34TermTile(
                                title: category.name,
                                subtitle: category.count.map { Rule34Format.count($0) + " videos" },
                                imageURL: category.imageURL
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        if !landing.topArtists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    sectionHeading("Top Artists")
                    Spacer(minLength: 0)
                    NavigationLink(value: Rule34Route.models) {
                        Text("All artists")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Rule34Style.accentLight)
                    }
                    .buttonStyle(.plain)
                }
                let artists = Array(landing.topArtists.prefix(10))
                VStack(spacing: 8) {
                    ForEach(artists.indices, id: \.self) { index in
                        artistRow(rank: index + 1, artist: artists[index])
                    }
                }
            }
        }

        if landing.trendingSearches.isEmpty && landing.topCategories.isEmpty && landing.topArtists.isEmpty {
            Rule34MessageView(
                icon: "magnifyingglass",
                title: "Search Rule34Video",
                message: "Type a tag, artist or video name above to start searching."
            )
        }
    }

    private func artistRow(rank: Int, artist: Rule34LandingArtist) -> some View {
        NavigationLink(value: Rule34Route.model(
            Rule34Model(slug: artist.slug, name: artist.name, count: nil, imageURL: artist.imageURL)
        )) {
            HStack(spacing: 10) {
                Text(String(format: "%02d", rank))
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Rule34Style.accentLight)
                    .frame(width: 24, alignment: .leading)
                RemoteImage(url: URL(string: artist.imageURL ?? ""), headers: Rule34Style.imageHeaders)
                    .frame(width: 42, height: 42)
                    .clipShape(Circle())
                    .background(Rule34Style.button)
                    .overlay(Circle().strokeBorder(Rule34Style.line, lineWidth: 0.8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Rule34Style.titleText)
                        .lineLimit(1)
                    if let rating = artist.ratingPercent {
                        HStack(spacing: 4) {
                            Image(systemName: "hand.thumbsup.fill")
                                .font(.system(size: 9))
                            Text("\(rating)%")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Rule34Style.like)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Rule34Style.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Rule34Style.softLine, lineWidth: 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
    }

    // MARK: - Results

    private var resultsView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Color.clear.frame(height: 1).id("top")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Videos for: " + store.activeQuery)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let total = store.total {
                            Text("(" + Rule34Format.full(total) + ")")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Rule34Style.muted)
                        }
                        Spacer(minLength: 0)
                        if store.isLoading && !store.posts.isEmpty {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                    }
                    Rule34FilterSortButtons(
                        sortTitle: store.sort.buttonTitle,
                        onFilter: { showFilter = true },
                        onSort: { showSort = true }
                    )
                    resultsContent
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

    @ViewBuilder
    private var resultsContent: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Searching Rule34Video…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
            } else if let error = store.errorMessage {
                Rule34MessageView(
                    icon: "magnifyingglass",
                    title: "No results",
                    message: error,
                    retryTitle: "Try again",
                    retry: { Task { await store.reload() } }
                )
            } else {
                Rule34MessageView(
                    icon: "magnifyingglass",
                    title: "No videos found",
                    message: "Try another tag, artist or word.",
                    retryTitle: "Search again",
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
}

/// Rule34Video Tags page: the site's popular tags as tappable chips.
@MainActor
struct Rule34TagsView: View {
    @EnvironmentObject private var theme: AppTheme
    @State private var tags: [Rule34Term] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: "Tags")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isLoading && tags.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView().controlSize(.large).tint(.white)
                            Text("Loading tags…")
                                .font(.system(size: 13))
                                .foregroundStyle(Rule34Style.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 44)
                    } else if let error = errorMessage, tags.isEmpty {
                        Rule34MessageView(
                            icon: "wifi.exclamationmark",
                            title: "Tags did not load",
                            message: error,
                            retryTitle: "Try again",
                            retry: { Task { await load(force: true) } }
                        )
                    } else if tags.isEmpty {
                        Rule34MessageView(
                            icon: "number",
                            title: "No tags",
                            message: "Rule34Video did not list any tags.",
                            retryTitle: "Refresh",
                            retry: { Task { await load(force: true) } }
                        )
                    } else {
                        Text("Popular tags (" + Rule34Format.full(tags.count) + ")")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 2)
                        FlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(tags) { tag in
                                NavigationLink(value: Rule34Route.tag(tag)) {
                                    Text(tag.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Rule34Style.titleText)
                                        .lineLimit(1)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8)
                                        .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Rule34Style.line, lineWidth: 0.7)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 26)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load(force: false) }
    }

    private func load(force: Bool) async {
        if didLoad && !force { return }
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            tags = try await Rule34VideoSource().popularTags()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Rule34Video For you page (star button). It reads the site's /for-you/ page with
/// the signed-in account. Logged out it shows the site signup promo and the
/// public "Meanwhile, popular this week" videos.
@MainActor
struct Rule34ForYouView: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var posts: [MediaPost] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var page = 1
    @State private var total: Int?
    @State private var totalPages: Int?
    @State private var hasMore = false
    @State private var taste: Rule34TasteSummary?
    @State private var showFilter = false
    @State private var showSort = false
    @State private var pendingSearch = ""
    @State private var searchPresented = false
    @State private var loginSource: SourceLoginDescriptor?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let source = Rule34VideoSource()
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    private var signedIn: Bool { accounts.isSignedIn("rule34video") }

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: "For you")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if signedIn {
                        signedInHeader
                        Rule34FilterSortButtons(
                            sortTitle: Rule34Sort.bestMatch.buttonTitle,
                            onFilter: { showFilter = true },
                            onSort: { showSort = true }
                        )
                        if let taste = taste, taste.totalActions != nil || !taste.pills.isEmpty {
                            tasteCard(taste)
                        }
                    } else {
                        signedOutPromo
                    }
                    content
                    Rule34PaginationBar(
                        page: page,
                        totalPages: totalPages,
                        hasMore: hasMore,
                        isLoading: isLoading,
                        show: signedIn && !posts.isEmpty && page > 1,
                        onSelect: { target in Task { await goToPage(target) } },
                        onPrevious: { Task { await goToPage(page - 1) } },
                        onNext: { Task { await goToPage(page + 1) } }
                    )
                }
                .padding(.horizontal, 8)
                .padding(.top, 12)
                .padding(.bottom, 26)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load(force: false) }
        .onChange(of: accounts.signedInIDs) { _, _ in
            Task { await load(force: true) }
        }
        .sheet(isPresented: $showSort) {
            Rule34SortSheet(selected: .bestMatch, options: [.bestMatch], onSelect: { _ in
                showSort = false
            })
        }
        .sheet(isPresented: $showFilter) {
            Rule34FilterSheet(categories: [], initialSort: .bestMatch, sortOptions: [.bestMatch], onApply: { filter in
                let text = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    pendingSearch = text
                    searchPresented = true
                }
            })
        }
        .navigationDestination(isPresented: $searchPresented) {
            Rule34SearchView(initialQuery: pendingSearch)
        }
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await SourceAccountStore.shared.sync("rule34video")
                await load(force: true)
            }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }

    private var signedInHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("For you")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            if accounts.isSyncing("rule34video") {
                ProgressView().controlSize(.small).tint(.white)
            }
        }
    }

    private func tasteCard(_ taste: Rule34TasteSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your taste")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if let total = taste.totalActions {
                    Text(tasteTotalText(total))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Rule34Style.muted)
                }
            }
            if let summary = tasteSummaryText(taste) {
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(Rule34Style.titleText.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !taste.pills.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(taste.pills) { pill in
                        tastePill(pill)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Rule34Style.accentLight.opacity(0.7), lineWidth: 1)
        )
    }

    private func tasteTotalText(_ total: Int) -> String {
        let count = Rule34Format.full(total)
        return "\(count) things you did"
    }

    private func tasteSummaryText(_ taste: Rule34TasteSummary) -> String? {
        guard let subs = taste.subscriptions, let likes = taste.likes, let favs = taste.favourites else {
            return nil
        }
        let subsText = Rule34Format.full(subs)
        let likesText = Rule34Format.full(likes)
        let favsText = Rule34Format.full(favs)
        return "From \(subsText) subscriptions, \(likesText) likes and \(favsText) favourites."
    }

    private func tastePill(_ pill: Rule34TastePill) -> some View {
        HStack(spacing: 5) {
            Text(pill.letter)
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(Rule34Style.accentLight)
                .lineLimit(1)
            Text(pill.name)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if !pill.detail.isEmpty {
                Text(pill.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Rule34Style.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Rule34Style.line, lineWidth: 0.7)
        )
    }

    private var signedOutPromo: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "star.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Rule34Style.accentLight)
                Text("Get videos picked for you")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            Text("Log in to Rule34Video to see your own recommendations, favourites, playlists and more inside ZEROCHILL.")
                .font(.system(size: 13))
                .foregroundStyle(Rule34Style.titleText.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                promoLine("Recommended videos based on what you watch")
                promoLine("Favourites and playlists from your account")
                promoLine("Subscriptions to artists you follow")
            }
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("rule34video")
            } label: {
                Text("Log in to Rule34Video")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            if let url = URL(string: "https://rule34video.com/login/") {
                Link(destination: url) {
                    Text("Create an account on Rule34Video")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.accentLight)
                }
                .buttonStyle(.plain)
            }
            Text("Meanwhile, popular this week")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Rule34Style.line, lineWidth: 0.8)
        )
    }

    private func promoLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Rule34Style.accentLight)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Rule34Style.titleText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if posts.isEmpty {
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text(signedIn ? "Loading your recommendations…" : "Loading popular videos…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 36)
            } else if let error = errorMessage {
                Rule34MessageView(
                    icon: "wifi.exclamationmark",
                    title: "For you did not load",
                    message: error,
                    retryTitle: "Try again",
                    retry: { Task { await load(force: true) } }
                )
            } else {
                Rule34MessageView(
                    icon: "star",
                    title: "Nothing here yet",
                    message: signedIn
                        ? "Rule34Video did not return any recommendations for your account yet."
                        : "Rule34Video did not return any videos.",
                    retryTitle: "Refresh",
                    retry: { Task { await load(force: true) } }
                )
            }
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(posts) { post in
                    NavigationLink(value: Rule34Route.video(post)) {
                        Rule34VideoCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
        }
    }

    private func load(force: Bool) async {
        if didLoad && !force { return }
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await source.accountForYou(page: 1)
            posts = result.posts
            taste = result.taste
            page = 1
            total = result.total
            totalPages = result.totalPages
            hasMore = result.hasMore
            if posts.isEmpty {
                errorMessage = signedIn
                    ? "Rule34Video did not return any recommendations for your account yet."
                    : "Rule34Video did not return any videos."
            }
        } catch is CancellationError {
            return
        } catch {
            posts = []
            errorMessage = error.localizedDescription
        }
    }

    private func goToPage(_ target: Int) async {
        guard signedIn, !isLoading else { return }
        let safe = max(1, target)
        guard safe != page else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await source.accountForYou(page: safe)
            posts = result.posts
            taste = result.taste
            page = safe
            total = result.total
            totalPages = result.totalPages
            hasMore = result.hasMore
            if posts.isEmpty {
                errorMessage = "Rule34Video did not return any videos for this page."
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Rule34Video Favourites page (heart button). Signed in, it reads the account's
/// favourites from /my/favourites/videos/ with sorting and numbered pages.
/// Logged out, it shows the site login prompt and videos saved on this device.
@MainActor
struct Rule34FavoritesView: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var posts: [MediaPost] = []
    @State private var sort: Rule34Sort = .latest
    @State private var page = 1
    @State private var total: Int?
    @State private var totalPages: Int?
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var showSort = false
    @State private var loginSource: SourceLoginDescriptor?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let source = Rule34VideoSource()
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    private var signedIn: Bool { accounts.isSignedIn("rule34video") }
    private var username: String {
        accounts.profile("rule34video")?.username ?? ""
    }

    var body: some View {
        let localPosts = favoritePosts()
        VStack(spacing: 0) {
            Rule34PageHeader(title: "Favourites", showsSearch: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if signedIn {
                        signedInContent(localPosts: localPosts)
                    } else {
                        signedOutContent(localPosts: localPosts)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 12)
                .padding(.bottom, 26)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load(force: false) }
        .onChange(of: accounts.signedInIDs) { _, _ in
            Task { await load(force: true) }
        }
        .onChange(of: accounts.tabItems["rule34video"]?.map(\.id) ?? []) { _, _ in
            Task { await load(force: true) }
        }
        .sheet(isPresented: $showSort) {
            Rule34SortSheet(selected: sort, options: [.latest, .popular, .top, .longest], onSelect: { next in
                showSort = false
                sort = next
            })
        }
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await SourceAccountStore.shared.sync("rule34video")
                await load(force: true)
            }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }

    @ViewBuilder
    private func signedInContent(localPosts: [MediaPost]) -> some View {
        let sorted = sortedFavorites(localPosts)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Favourites")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
            if !sorted.isEmpty {
                Text("(" + Rule34Format.full(sorted.count) + ")")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Rule34Style.muted)
            }
            Spacer(minLength: 0)
            Button {
                theme.tapFeedback()
                Task { await accounts.sync("rule34video") }
            } label: {
                HStack(spacing: 5) {
                    if accounts.isSyncing("rule34video") {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .bold))
                    }
                    Text(accounts.isSyncing("rule34video") ? "Syncing…" : "Sync")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(accounts.isSyncing("rule34video"))
        }
        if !username.isEmpty {
            Text("Favourites from " + username + "'s Rule34Video account.")
                .font(.system(size: 12))
                .foregroundStyle(Rule34Style.muted)
        }
        Button {
            theme.tapFeedback()
            showSort = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13, weight: .bold))
                Text(sort.buttonTitle.uppercased())
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.6)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Rule34Style.line, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)

        if sorted.isEmpty {
            if accounts.isSyncing("rule34video") || isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Syncing your favourites…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            } else if let error = accounts.errors["rule34video"] ?? errorMessage {
                Rule34MessageView(
                    icon: "wifi.exclamationmark",
                    title: "Favourites did not load",
                    message: error,
                    retryTitle: "Sync again",
                    retry: { Task { await accounts.sync("rule34video") } }
                )
            } else {
                Rule34MessageView(
                    icon: "heart",
                    title: "No favourites yet",
                    message: "Tap Favourite on a Rule34Video video to add it to your account and see it here."
                )
            }
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(sorted) { post in
                    NavigationLink(value: Rule34Route.video(post)) {
                        Rule34VideoCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
        }
    }

    private func sortedFavorites(_ input: [MediaPost]) -> [MediaPost] {
        switch sort {
        case .popular:
            return input.sorted { ($0.views ?? 0) > ($1.views ?? 0) }
        case .top:
            return input.sorted { ($0.ratingPercent ?? 0) > ($1.ratingPercent ?? 0) }
        case .longest:
            return input.sorted { ($0.durationSeconds ?? 0) > ($1.durationSeconds ?? 0) }
        default:
            return input
        }
    }

    @ViewBuilder
    private func signedOutContent(localPosts: [MediaPost]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Rule34Style.accentLight)
                Text("Log in to keep favourites and playlists")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Log in to Rule34Video to see your account favourites, playlists and subscriptions inside the R34V tab. Videos you favourite on this device stay inside R34V.")
                .font(.system(size: 13))
                .foregroundStyle(Rule34Style.titleText.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("rule34video")
            } label: {
                Text("Log in to Rule34Video")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            if let url = URL(string: "https://rule34video.com/login/") {
                Link(destination: url) {
                    Text("Open Rule34Video login page")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.accentLight)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Rule34Style.line, lineWidth: 0.8)
        )

        localSection(localPosts)
    }

    @ViewBuilder
    private func localSection(_ localPosts: [MediaPost]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Saved in R34V on this device")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            if !localPosts.isEmpty {
                Text("(" + Rule34Format.full(localPosts.count) + ")")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Rule34Style.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
        if localPosts.isEmpty {
            Rule34MessageView(
                icon: "heart",
                title: "No favourites yet",
                message: "Tap Favourite on a Rule34Video video to keep it on this device."
            )
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(localPosts) { post in
                    NavigationLink(value: Rule34Route.video(post)) {
                        Rule34VideoCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
        }
    }

    private func load(force: Bool) async {
        guard signedIn else {
            posts = []
            didLoad = true
            errorMessage = nil
            return
        }
        if didLoad && !force { return }
        didLoad = true
        errorMessage = nil
        if accounts.items(for: "rule34video").isEmpty && !accounts.isSyncing("rule34video") {
            isLoading = true
            await accounts.sync("rule34video")
            isLoading = false
        }
        posts = []
    }

    private func goToPage(_ target: Int) async {
        guard signedIn, !isLoading else { return }
        let safe = max(1, target)
        guard safe != page else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await source.accountFavourites(page: safe, sort: sort)
            posts = result.posts
            page = safe
            total = result.total
            totalPages = result.totalPages
            hasMore = result.hasMore
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// R34V favourites kept inside the R34V tab. Never read from ZEROCHILL Library.
    private func favoritePosts() -> [MediaPost] {
        accounts.items(for: "rule34video").map { makePost($0) }
    }

    private func makePost(_ item: MediaItem) -> MediaPost {
        let media = MediaItem(
            id: item.id,
            title: item.title,
            thumbnailURL: item.thumbnailURL,
            pageURL: item.pageURL,
            mediaURL: item.mediaURL,
            kind: .video,
            sourceID: item.sourceID,
            sourceName: item.sourceName,
            creator: item.creator,
            creatorID: item.creatorID,
            durationSeconds: item.durationSeconds,
            aspectRatio: item.aspectRatio,
            albumTitle: item.albumTitle,
            postID: item.postID,
            postText: item.postText,
            publishedAt: item.publishedAt,
            addedAt: item.addedAt,
            tags: item.tags,
            isAudio: item.isAudio,
            popularity: item.popularity,
            views: item.views,
            ratingPercent: item.ratingPercent,
            ratingVotes: item.ratingVotes,
            comments: item.comments,
            addedText: item.addedText,
            isHD: item.isHD,
            previewURL: item.previewURL
        )
        return MediaPost(
            id: "rule34video|favorite|" + item.id,
            sourceID: "rule34video",
            sourceName: "Rule34Video",
            creator: item.creator,
            creatorID: item.creatorID,
            title: item.title,
            text: item.postText ?? "",
            pageURL: item.pageURL,
            publishedAt: item.publishedAt,
            addedAt: item.addedAt,
            tags: item.tags ?? [],
            media: [media],
            durationSeconds: item.durationSeconds,
            popularity: item.popularity,
            views: item.views,
            ratingPercent: item.ratingPercent,
            addedText: item.addedText,
            comments: item.comments,
            ratingVotes: item.ratingVotes,
            isHD: item.isHD,
            previewURL: item.previewURL
        )
    }
}

/// Rule34Video Subscriptions page: artists followed by the signed-in R34V
/// account. Data comes from the R34V sync and stays inside the R34V tab.
@MainActor
struct Rule34SubscriptionsView: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var loginSource: SourceLoginDescriptor?

    private var signedIn: Bool { accounts.isSignedIn("rule34video") }
    private var syncing: Bool { accounts.isSyncing("rule34video") }
    private var artists: [CreatorItem] { accounts.creators(for: "rule34video") }
    private var username: String { accounts.profile("rule34video")?.username ?? "" }

    /// Opens a followed artist inside the R34V tab.
    static func route(for creator: CreatorItem) -> Rule34Route {
        if let url = URL(string: creator.pageURL) {
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if parts.count >= 2, parts[0] == "models" {
                return .model(Rule34Model(slug: parts[1], name: creator.name, count: nil, imageURL: creator.avatarURL))
            }
        }
        return .page(title: creator.name, url: creator.pageURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: "Subscriptions", showsSearch: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if signedIn {
                        header
                        if artists.isEmpty {
                            if syncing {
                                VStack(spacing: 10) {
                                    ProgressView().controlSize(.large).tint(.white)
                                    Text("Syncing your subscriptions…")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Rule34Style.muted)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                            } else {
                                Rule34MessageView(
                                    icon: "person.2",
                                    title: "No subscriptions yet",
                                    message: "Follow artists on Rule34Video, then tap Sync to see them here.",
                                    retryTitle: "Sync now",
                                    retry: { Task { await accounts.sync("rule34video") } }
                                )
                            }
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(artists) { artist in
                                    NavigationLink(value: Rule34SubscriptionsView.route(for: artist)) {
                                        row(artist)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        signedOut
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 12)
                .padding(.bottom, 26)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard signedIn, artists.isEmpty, !syncing else { return }
            await accounts.sync("rule34video")
        }
        .sheet(item: $loginSource, onDismiss: {
            Task { await accounts.sync("rule34video") }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Subscriptions")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(.white)
                if !artists.isEmpty {
                    Text("(" + Rule34Format.full(artists.count) + ")")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Rule34Style.muted)
                }
                Spacer(minLength: 0)
                Button {
                    theme.tapFeedback()
                    Task { await accounts.sync("rule34video") }
                } label: {
                    HStack(spacing: 5) {
                        if syncing {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(syncing ? "Syncing…" : "Sync")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(syncing)
            }
            Text(username.isEmpty ? "Artists you follow on Rule34Video." : "Artists " + username + " follows on Rule34Video.")
                .font(.system(size: 12))
                .foregroundStyle(Rule34Style.muted)
        }
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Rule34Style.accentLight)
                Text("Log in to see artists you follow")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Log in to Rule34Video to see your account favourites, recommendations and subscriptions inside the R34V tab.")
                .font(.system(size: 13))
                .foregroundStyle(Rule34Style.titleText.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("rule34video")
            } label: {
                Text("Log in to Rule34Video")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Rule34Style.line, lineWidth: 0.8)
        )
    }

    private func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "-" })
        var letters = ""
        for word in words.prefix(2) {
            if let first = word.first { letters.append(first) }
        }
        if letters.isEmpty { letters = String(name.prefix(1)) }
        return letters.uppercased()
    }

    private func row(_ artist: CreatorItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Rule34Style.button)
                Text(initials(artist.name))
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                if let raw = artist.avatarURL, !raw.isEmpty, let url = URL(string: raw) {
                    RemoteImage(url: url, headers: Rule34Style.imageHeaders)
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())
                }
            }
            .frame(width: 46, height: 46)
            .overlay(Circle().strokeBorder(Rule34Style.line, lineWidth: 0.8))
            VStack(alignment: .leading, spacing: 4) {
                Text(artist.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("ARTIST")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(Rule34Style.accentLight)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Rule34Style.accentLight.opacity(0.7), lineWidth: 0.8)
                    )
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Rule34Style.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Rule34Style.softLine, lineWidth: 0.8)
        )
        .contentShape(Rectangle())
    }
}
