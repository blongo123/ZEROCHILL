import SwiftUI

/// RedGifs search screen, matching redgifs.com/search:
/// empty state with recent history and Trending Searches, live suggestions in
/// Niches / Creators / Tags / All tabs while typing, then the query results page
/// with GIFs / Images / Creators / Niches tabs, Verified only and sort orders.
@MainActor
struct RedGifsSearchView: View {
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store = RedGifsSearchStore()
    @FocusState private var searchFocused: Bool
    @State private var watch: RedGifsWatchRequest?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: sizeClass == .regular ? 10 : 6), count: sizeClass == .regular ? 4 : 2)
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

    private var recentValues: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for entry in store.history where seen.insert(entry.value.lowercased()).inserted {
            list.append(entry.value)
        }
        for value in store.localRecent where seen.insert(value.lowercased()).inserted {
            list.append(value)
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if store.isShowingResults {
                resultsView
            } else if trimmedQuery.isEmpty {
                landingView
            } else {
                suggestionsView
            }
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.loadLanding()
            try? await Task.sleep(nanoseconds: 220_000_000)
            if store.activeQuery.isEmpty {
                searchFocused = true
            }
        }
        .fullScreenCover(item: $watch) { request in
            RedGifsWatchView(request: request)
                .environmentObject(theme)
        }
    }

    // MARK: - Top bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Button {
                theme.tapFeedback()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                TextField("Search RedGIFs...", text: queryBinding)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .tint(RedGifsStyle.red)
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
                            .foregroundStyle(RedGifsStyle.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(RedGifsStyle.card, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            )

            if store.isShowingResults {
                Button("Cancel") {
                    theme.tapFeedback()
                    searchFocused = false
                    store.queryChanged("")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(RedGifsStyle.background)
    }

    // MARK: - Empty state (recent history + trending searches)

    private var landingView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !recentValues.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recent searches")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer(minLength: 0)
                            Button("Clear") {
                                theme.tapFeedback()
                                store.clearRecent()
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(RedGifsStyle.textMuted)
                            .buttonStyle(.plain)
                        }
                        VStack(spacing: 0) {
                            ForEach(recentValues, id: \.self) { value in
                                recentRow(value)
                            }
                        }
                        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Trending Searches")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    if store.isLoadingLanding && store.trendingTags.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView().tint(.white)
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    } else if store.trendingTags.isEmpty {
                        Text("Trending searches did not load. Type a word above to search RedGIFs.")
                            .font(.system(size: 13))
                            .foregroundStyle(RedGifsStyle.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(store.trendingTags) { tag in
                                trendingRow(tag)
                            }
                        }
                        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.hidden)
    }

    private func recentRow(_ value: String) -> some View {
        HStack(spacing: 10) {
            Button {
                theme.tapFeedback()
                searchFocused = false
                Task { await store.search(for: value) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RedGifsStyle.textMuted)
                    Text(value)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.queryChanged(value)
                searchFocused = true
            } label: {
                Image(systemName: "arrow.up.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.textMuted)
                    .frame(width: 34, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use search " + value)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
    }

    private func trendingRow(_ tag: RedGifsTagStat) -> some View {
        Button {
            theme.tapFeedback()
            searchFocused = false
            Task { await store.search(for: tag.name) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.red)
                Text(tag.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count = tag.count {
                    Text(RedGifsFormat.count(count) + " GIFs")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live suggestions while typing

    private var suggestionsView: some View {
        VStack(spacing: 0) {
            freeTextRow
            suggestionTabs
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if trimmedQuery.count < 2 {
                        Text("Keep typing to see niches, creators and tags.")
                            .font(.system(size: 13))
                            .foregroundStyle(RedGifsStyle.textMuted)
                            .padding(.top, 10)
                    } else if store.isLoadingSuggestions && !hasAnySuggestion {
                        HStack {
                            Spacer()
                            ProgressView().tint(.white)
                            Spacer()
                        }
                        .padding(.top, 30)
                    } else if !hasAnySuggestion {
                        Text("No suggestions for “" + trimmedQuery + "”. Press search to look for GIFs.")
                            .font(.system(size: 13))
                            .foregroundStyle(RedGifsStyle.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                    } else {
                        suggestionsContent
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var hasAnySuggestion: Bool {
        !store.suggestedNiches.isEmpty || !store.suggestedCreators.isEmpty || !store.suggestedTags.isEmpty
    }

    private var freeTextRow: some View {
        Button {
            theme.tapFeedback()
            searchFocused = false
            Task { await store.submitSearch() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RedGifsStyle.red)
                Text("Search for “" + trimmedQuery + "”")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(RedGifsStyle.textMuted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.top, 2)
    }

    private var suggestionTabs: some View {
        HStack(spacing: 0) {
            ForEach(RedGifsSearchStore.SuggestionTab.allCases) { tab in
                Button {
                    theme.tapFeedback()
                    store.suggestionTab = tab
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.title)
                            .font(.system(size: 13, weight: store.suggestionTab == tab ? .bold : .medium))
                            .foregroundStyle(store.suggestionTab == tab ? .white : .white.opacity(0.68))
                        Rectangle()
                            .fill(store.suggestionTab == tab ? RedGifsStyle.red : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .background(RedGifsStyle.background)
    }

    @ViewBuilder
    private var suggestionsContent: some View {
        switch store.suggestionTab {
        case .niches:
            suggestionSection(title: "Niches", seeMore: .niches, isEmpty: store.suggestedNiches.isEmpty) {
                ForEach(store.suggestedNiches) { niche in
                    NavigationLink(value: RedGifsRoute.listing(
                        RedGifsListing(title: niche.name, subtitle: RedGifsFormat.nicheMeta(niche), kind: .niche(niche.id))
                    )) {
                        RedGifsNicheRow(niche: niche)
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                }
            }
        case .creators:
            suggestionSection(title: "Creators", seeMore: .creators, isEmpty: store.suggestedCreators.isEmpty) {
                ForEach(store.suggestedCreators) { user in
                    RedGifsCreatorRow(user: user)
                        .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                }
            }
        case .tags:
            suggestionSection(title: "Tags", seeMore: .tags, isEmpty: store.suggestedTags.isEmpty) {
                VStack(spacing: 0) {
                    ForEach(store.suggestedTags) { tag in
                        tagRow(tag)
                    }
                }
                .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        case .all:
            VStack(alignment: .leading, spacing: 16) {
                if !store.suggestedNiches.isEmpty {
                    suggestionSection(title: "Niches", seeMore: .niches, isEmpty: false) {
                        ForEach(store.suggestedNiches) { niche in
                            NavigationLink(value: RedGifsRoute.listing(
                                RedGifsListing(title: niche.name, subtitle: RedGifsFormat.nicheMeta(niche), kind: .niche(niche.id))
                            )) {
                                RedGifsNicheRow(niche: niche)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                        }
                    }
                }
                if !store.suggestedCreators.isEmpty {
                    suggestionSection(title: "Creators", seeMore: .creators, isEmpty: false) {
                        ForEach(store.suggestedCreators) { user in
                            RedGifsCreatorRow(user: user)
                                .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                        }
                    }
                }
                if !store.suggestedTags.isEmpty {
                    suggestionSection(title: "Tags", seeMore: .tags, isEmpty: false) {
                        VStack(spacing: 0) {
                            ForEach(store.suggestedTags) { tag in
                                tagRow(tag)
                            }
                        }
                        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
    }

    private func suggestionSection<Content: View>(
        title: String,
        seeMore tab: RedGifsSearchStore.SuggestionTab,
        isEmpty: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if !isEmpty {
                    Button("See more " + title) {
                        theme.tapFeedback()
                        searchFocused = false
                        Task { await store.seeMore(tab) }
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(RedGifsStyle.red)
                    .buttonStyle(.plain)
                }
            }
            if isEmpty {
                Text("No " + title.lowercased() + " matched “" + trimmedQuery + "”.")
                    .font(.system(size: 13))
                    .foregroundStyle(RedGifsStyle.textMuted)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    content()
                }
            }
        }
    }

    private func tagRow(_ tag: RedGifsTagStat) -> some View {
        Button {
            theme.tapFeedback()
            searchFocused = false
            Task { await store.search(for: tag.name) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "number")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RedGifsStyle.red)
                Text(tag.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count = tag.count {
                    Text(RedGifsFormat.count(count) + " GIFs")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Results

    private var resultsView: some View {
        VStack(spacing: 0) {
            Text(store.activeQuery + " Porn GIFs and Pics")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 6)
            topicTabs
            controlsRow
            ScrollView {
                resultsContent
                    .padding(.horizontal, 8)
                    .padding(.top, 10)
                    .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var topicTabs: some View {
        HStack(spacing: 0) {
            ForEach(RedGifsSearchStore.SearchTopic.allCases) { item in
                Button {
                    theme.tapFeedback()
                    Task { await store.selectTopic(item) }
                } label: {
                    VStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 13, weight: store.topic == item ? .bold : .medium))
                            .foregroundStyle(store.topic == item ? .white : .white.opacity(0.68))
                        Rectangle()
                            .fill(store.topic == item ? RedGifsStyle.red : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .background(RedGifsStyle.background)
    }

    private var controlsRow: some View {
        HStack(spacing: 12) {
            if store.topic == .gifs || store.topic == .images || store.topic == .creators {
                Button {
                    theme.tapFeedback()
                    Task { await store.setVerified(!store.verifiedOnly) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.verifiedOnly ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(store.verifiedOnly ? RedGifsStyle.red : RedGifsStyle.textMuted)
                        Text("Verified only")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(store.orderOptions) { option in
                    Button(store.order == option ? "✓ " + option.title : option.title) {
                        Task { await store.setOrder(option) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(store.order.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
            }
            .accessibilityLabel("Sort by " + store.order.title)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background(RedGifsStyle.background)
    }

    @ViewBuilder
    private var resultsContent: some View {
        switch store.topic {
        case .gifs, .images:
            gifResults
        case .creators:
            creatorResults
        case .niches:
            nicheResults
        }
    }

    private var resultsEmptyTitle: String {
        switch store.topic {
        case .images: return "No images found"
        case .gifs: return "No GIFs found"
        case .creators: return "No creators found"
        case .niches: return "No niches found"
        }
    }

    @ViewBuilder
    private var gifResults: some View {
        if store.isLoading && store.items.isEmpty {
            loadingView("Searching RedGIFs…")
        } else if store.items.isEmpty, let error = store.errorMessage {
            messageView(icon: "wifi.exclamationmark", title: "Search failed", message: error, retry: true)
        } else if store.items.isEmpty {
            messageView(icon: "magnifyingglass", title: resultsEmptyTitle, message: "Try another search or change the sort.", retry: false)
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(store.items) { item in
                    Button {
                        theme.tapFeedback()
                        watch = RedGifsWatchRequest(
                            listing: RedGifsListing(
                                title: "Search: " + store.activeQuery,
                                subtitle: nil,
                                kind: .search(store.activeQuery),
                                searchType: store.topic == .images ? "i" : "g",
                                verifiedOnly: store.verifiedOnly
                            ),
                            order: store.order,
                            items: store.items,
                            startItem: item
                        )
                    } label: {
                        RedGifsGridCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item.id == store.items.last?.id {
                            store.loadMore()
                        }
                    }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.red)
                    Spacer()
                }
                .padding(.vertical, 14)
            }
        }
    }

    @ViewBuilder
    private var creatorResults: some View {
        if store.isLoading && store.creators.isEmpty {
            loadingView("Searching creators…")
        } else if store.creators.isEmpty, let error = store.errorMessage {
            messageView(icon: "wifi.exclamationmark", title: "Search failed", message: error, retry: true)
        } else if store.creators.isEmpty {
            messageView(icon: "person.2", title: resultsEmptyTitle, message: "Try another name on RedGifs.", retry: false)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.creators) { user in
                    RedGifsCreatorRow(user: user)
                        .onAppear {
                            if user.id == store.creators.last?.id {
                                store.loadMore()
                            }
                        }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.red)
                    Spacer()
                }
                .padding(.vertical, 12)
            }
        }
    }

    @ViewBuilder
    private var nicheResults: some View {
        if store.isLoading && store.niches.isEmpty {
            loadingView("Searching niches…")
        } else if store.niches.isEmpty, let error = store.errorMessage {
            messageView(icon: "wifi.exclamationmark", title: "Search failed", message: error, retry: true)
        } else if store.niches.isEmpty {
            messageView(icon: "square.grid.2x2", title: resultsEmptyTitle, message: "Try another word on RedGifs.", retry: false)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.niches) { niche in
                    NavigationLink(value: RedGifsRoute.listing(
                        RedGifsListing(title: niche.name, subtitle: RedGifsFormat.nicheMeta(niche), kind: .niche(niche.id))
                    )) {
                        RedGifsNicheRow(niche: niche)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if niche.id == store.niches.last?.id {
                            store.loadMore()
                        }
                    }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.red)
                    Spacer()
                }
                .padding(.vertical, 12)
            }
        }
    }

    private func loadingView(_ message: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.large).tint(.white)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private func messageView(icon: String, title: String, message: String, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
            if retry {
                Button {
                    Task { await store.reload() }
                } label: {
                    Text("Try again")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.horizontal, 20)
    }
}

/// Loads the full RedGifs niche list.
@MainActor
final class RedGifsNichesStore: ObservableObject {
    @Published private(set) var niches: [RedGifsNiche] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?

    private var page = 1
    private var hasMore = true
    private var generation = 0
    private var didLoad = false

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        niches = []
        hasMore = true
        errorMessage = nil
        isLoading = true
        defer { if generation == started { isLoading = false } }
        await fetch(page: 1, started: started)
    }

    func loadMore() {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        Task { await fetchMore() }
    }

    private func fetchMore() async {
        isLoadingMore = true
        let started = generation
        defer { isLoadingMore = false }
        await fetch(page: page + 1, started: started)
    }

    private func fetch(page target: Int, started: Int) async {
        do {
            let list = try await RedGifsService.shared.niches(page: target, count: 24)
            guard generation == started else { return }
            let known = Set(niches.map { $0.id })
            var fresh: [RedGifsNiche] = []
            for niche in list where !known.contains(niche.id) {
                fresh.append(niche)
            }
            if fresh.isEmpty {
                hasMore = false
                if niches.isEmpty { errorMessage = "No niches came back from RedGifs." }
                return
            }
            niches.append(contentsOf: fresh)
            page = target
            hasMore = list.count >= 24
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if niches.isEmpty { errorMessage = error.localizedDescription }
        }
    }
}

/// Niches page opened from the Feed side menu.
@MainActor
struct RedGifsNichesView: View {
    @StateObject private var store = RedGifsNichesStore()
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    private var tileHeight: CGFloat {
        sizeClass == .regular ? 150 : 118
    }

    var body: some View {
        VStack(spacing: 0) {
            RedGifsSubHeader(title: "Niches")
            ScrollView {
                if store.niches.isEmpty {
                    if store.isLoading {
                        VStack(spacing: 10) {
                            ProgressView().controlSize(.large).tint(.white)
                            Text("Loading niches…")
                                .font(.system(size: 13))
                                .foregroundStyle(RedGifsStyle.textMuted)
                        }
                        .padding(.top, 60)
                    } else if let error = store.errorMessage {
                        VStack(spacing: 10) {
                            Text("Niches did not load")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundStyle(RedGifsStyle.textMuted)
                                .multilineTextAlignment(.center)
                            Button("Try again") {
                                Task { await store.reload() }
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                            .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 50)
                        .padding(.horizontal, 24)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(store.niches) { niche in
                            NavigationLink(value: RedGifsRoute.listing(
                                RedGifsListing(title: niche.name, subtitle: RedGifsFormat.nicheMeta(niche), kind: .niche(niche.id))
                            )) {
                                VStack(alignment: .leading, spacing: 6) {
                                    RemoteImage(url: URL(string: niche.thumbnail ?? ""), headers: RedGifsStyle.imageHeaders)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: tileHeight)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .background(RedGifsStyle.card)
                                    Text(niche.name)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(RedGifsFormat.nicheMeta(niche))
                                        .font(.system(size: 11))
                                        .foregroundStyle(RedGifsStyle.textMuted)
                                        .lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if niche.id == store.niches.last?.id {
                                    store.loadMore()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    if store.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView().tint(RedGifsStyle.red)
                            Spacer()
                        }
                        .padding(.vertical, 14)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await store.loadIfNeeded() }
    }
}
