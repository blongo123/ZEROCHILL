import SwiftUI

/// Rule34Video search screen. Before a search it shows the site landing:
/// Trending searches, Top Categories and Top Artists. After a search it shows
/// "Videos for: ..." with Filter, sort, a 2-column card grid and numbered pages.
@MainActor
struct Rule34SearchView: View {
    let initialQuery: String?

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: Rule34SearchStore
    @FocusState private var searchFocused: Bool
    @State private var showSort = false
    @State private var showFilter = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    init(initialQuery: String? = nil) {
        self.initialQuery = initialQuery
        _store = StateObject(wrappedValue: Rule34SearchStore(initialQuery: initialQuery))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if store.activeQuery.isEmpty {
                landingView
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
        .onChange(of: store.query) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty && !store.activeQuery.isEmpty {
                Task { await store.clearResults() }
            }
        }
        .sheet(isPresented: $showSort) {
            Rule34SortSheet(selected: store.sort, onSelect: { next in
                showSort = false
                Task { await store.setSort(next) }
            })
        }
        .sheet(isPresented: $showFilter) {
            Rule34FilterSheet(categories: [], initialSort: store.sort, onApply: { filter in
                let text = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
                Task {
                    if filter.sort != store.sort {
                        await store.setSort(filter.sort)
                    }
                    if !text.isEmpty {
                        store.query = text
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
                TextField("Search videos, tags, artists", text: $store.query)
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
                        store.query = ""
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
            .disabled(store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(Rule34Style.header.ignoresSafeArea(edges: .top))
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
                            store.query = term.name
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

/// Rule34Video For you page (star button). Mixes Top Rated and Most Viewed;
/// ranks them with the Shows taste profile once the user has used the app.
@MainActor
struct Rule34ForYouView: View {
    @EnvironmentObject private var theme: AppTheme
    @State private var posts: [MediaPost] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var isPersonalized = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: "For you")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("For you")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(.white)
                    Text(isPersonalized
                         ? "Pick of Rule34Video's Top Rated and Most Viewed, ranked by what you watch, like and follow."
                         : "Pick of Rule34Video's Top Rated and Most Viewed.")
                        .font(.system(size: 12))
                        .foregroundStyle(Rule34Style.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    content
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
    }

    @ViewBuilder
    private var content: some View {
        if posts.isEmpty {
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Loading For you…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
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
                    message: "Rule34Video did not return any videos.",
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
        let source = Rule34VideoSource()
        async let topTask = source.listVideos(sort: .top, page: 1)
        async let popularTask = source.listVideos(sort: .popular, page: 1)
        do {
            let topPage = try await topTask
            let popularPage = try await popularTask
            var merged: [MediaPost] = []
            var seen = Set<String>()
            let maxCount = max(topPage.posts.count, popularPage.posts.count)
            if maxCount > 0 {
                for index in 0..<maxCount {
                    if index < topPage.posts.count {
                        let post = topPage.posts[index]
                        if seen.insert(post.id).inserted { merged.append(post) }
                    }
                    if index < popularPage.posts.count {
                        let post = popularPage.posts[index]
                        if seen.insert(post.id).inserted { merged.append(post) }
                    }
                }
            }
            let profile = InterestStore.shared.profile()
            if profile.isCold {
                isPersonalized = false
                posts = merged
            } else {
                isPersonalized = true
                var scored: [(index: Int, post: MediaPost, score: Double)] = []
                for (index, post) in merged.enumerated() {
                    let score = profile.score(
                        creator: post.creator,
                        tags: post.allTags,
                        title: post.shortTitle,
                        sourceID: "rule34video"
                    )
                    scored.append((index: index, post: post, score: score))
                }
                scored.sort { lhs, rhs in
                    if lhs.score == rhs.score { return lhs.index < rhs.index }
                    return lhs.score > rhs.score
                }
                posts = scored.map { $0.post }
            }
            if posts.isEmpty {
                errorMessage = "Rule34Video did not return any videos."
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Rule34Video Favourites page (heart button): Rule34Video videos saved as Favorites.
@MainActor
struct Rule34FavoritesView: View {
    @ObservedObject private var library = LibraryStore.shared

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let _ = library.revision
        let posts = favoritePosts()
        VStack(spacing: 0) {
            Rule34PageHeader(title: "Favourites", showsSearch: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Favourites")
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(.white)
                        if !posts.isEmpty {
                            Text("(" + Rule34Format.full(posts.count) + ")")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(Rule34Style.muted)
                        }
                    }
                    if posts.isEmpty {
                        Rule34MessageView(
                            icon: "heart",
                            title: "No favourites yet",
                            message: "Tap the heart or Favourite on a Rule34Video video to keep it here."
                        )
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
                .padding(.horizontal, 8)
                .padding(.top, 12)
                .padding(.bottom, 26)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func favoritePosts() -> [MediaPost] {
        var result: [MediaPost] = []
        for record in library.savedItems(list: .favorites) {
            let item = LibraryStore.item(from: record)
            guard item.sourceID == "rule34video" else { continue }
            result.append(makePost(item))
        }
        return result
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
            views: item.views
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
            views: item.views
        )
    }
}
