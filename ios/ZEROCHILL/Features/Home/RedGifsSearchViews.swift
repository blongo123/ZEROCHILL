import SwiftUI

/// RedGifs search screen: search field, suggestions before searching and
/// GIFs / Creators / Niches / Tags result tabs with sorting and a 2-column grid.
@MainActor
struct RedGifsSearchView: View {
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = RedGifsSearchStore()
    @FocusState private var searchFocused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if store.activeQuery.isEmpty {
                suggestionsView
            } else {
                resultsView
            }
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.loadSuggestions()
            try? await Task.sleep(nanoseconds: 220_000_000)
            searchFocused = true
        }
        .onChange(of: store.query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !store.activeQuery.isEmpty {
                Task { await store.clearSearch() }
            }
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
                TextField("Search RedGIFs", text: $store.query)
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
            .frame(height: 42)
            .background(RedGifsStyle.card, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            )

            Button("Cancel") {
                theme.tapFeedback()
                dismiss()
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(RedGifsStyle.background)
    }

    // MARK: - Suggestions

    private var suggestionsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !store.recentSearches.isEmpty {
                    HStack {
                        Text("Recent searches")
                            .font(.system(size: 15, weight: .bold))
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
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(store.recentSearches, id: \.self) { text in
                            Button {
                                theme.tapFeedback()
                                searchFocused = false
                                Task { await store.search(for: text) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(RedGifsStyle.textMuted)
                                    Text(text)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if store.isLoadingSuggestions && store.trendingTags.isEmpty && store.suggestedNiches.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().tint(.white)
                        Spacer()
                    }
                    .padding(.top, 30)
                }

                if !store.trendingTags.isEmpty {
                    Text("Popular searches")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(Array(store.trendingTags.prefix(28)), id: \.self) { tag in
                            Button {
                                theme.tapFeedback()
                                searchFocused = false
                                Task { await store.search(for: tag) }
                            } label: {
                                Text(tag)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !store.suggestedNiches.isEmpty {
                    Text("Niches")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(store.suggestedNiches) { niche in
                                NavigationLink(value: RedGifsRoute.listing(
                                    RedGifsListing(title: niche.name, subtitle: RedGifsFormat.nicheMeta(niche), kind: .niche(niche.id))
                                )) {
                                    VStack(spacing: 6) {
                                        RemoteImage(url: URL(string: niche.thumbnail ?? ""), headers: RedGifsStyle.imageHeaders)
                                            .frame(width: 76, height: 76)
                                            .clipShape(Circle())
                                            .background(RedGifsStyle.card)
                                            .overlay(Circle().strokeBorder(RedGifsStyle.red.opacity(0.55), lineWidth: 1.2))
                                        Text(niche.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.9))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                            .frame(width: 86)
                                    }
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Results

    private var resultsView: some View {
        VStack(spacing: 0) {
            searchTabs
            if store.searchTab == .gifs {
                orderBar
            }
            ScrollView {
                resultsContent
                    .padding(.horizontal, store.searchTab == .gifs ? 8 : 12)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var searchTabs: some View {
        HStack(spacing: 0) {
            ForEach(RedGifsSearchStore.SearchTab.allCases) { tab in
                Button {
                    theme.tapFeedback()
                    store.selectTab(tab)
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(.system(size: 13, weight: store.searchTab == tab ? .bold : .medium))
                                .foregroundStyle(store.searchTab == tab ? .white : .white.opacity(0.68))
                            if store.searchTab == tab {
                                Text(tabCount(tab))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(RedGifsStyle.textMuted)
                            }
                        }
                        Rectangle()
                            .fill(store.searchTab == tab ? RedGifsStyle.red : Color.clear)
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

    private func tabCount(_ tab: RedGifsSearchStore.SearchTab) -> String {
        switch tab {
        case .gifs: return "\(store.items.count)"
        case .creators: return "\(store.creators.count)"
        case .niches: return "\(store.niches.count)"
        case .tags: return "\(store.tags.count)"
        }
    }

    private var orderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(RedGifsOrder.allCases) { option in
                    Button {
                        theme.tapFeedback()
                        Task { await store.setOrder(option) }
                    } label: {
                        VStack(spacing: 4) {
                            Text(option.title)
                                .font(.system(size: 12, weight: store.order == option ? .bold : .medium))
                                .foregroundStyle(store.order == option ? .white : RedGifsStyle.textMuted)
                            Rectangle()
                                .fill(store.order == option ? RedGifsStyle.red : Color.clear)
                                .frame(height: 2)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 2)
        }
        .background(RedGifsStyle.background)
    }

    @ViewBuilder
    private var resultsContent: some View {
        switch store.searchTab {
        case .gifs:
            gifResults
        case .creators:
            creatorResults
        case .niches:
            nicheResults
        case .tags:
            tagResults
        }
    }

    @ViewBuilder
    private var gifResults: some View {
        if store.isLoading && store.items.isEmpty {
            loadingView("Searching RedGIFs…")
        } else if store.items.isEmpty, let error = store.errorMessage {
            messageView(icon: "wifi.exclamationmark", title: "Search failed", message: error, retry: true)
        } else if store.items.isEmpty {
            messageView(icon: "magnifyingglass", title: "No GIFs found", message: "Try another search or check the spelling.", retry: false)
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(store.items) { item in
                    NavigationLink(value: RedGifsRoute.detail(item)) {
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
        } else if store.creators.isEmpty {
            messageView(icon: "person.2", title: "No creators found", message: "Try another name on RedGifs.", retry: false)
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
        } else if store.niches.isEmpty {
            messageView(icon: "square.grid.2x2", title: "No niches found", message: "Try another word on RedGifs.", retry: false)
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

    @ViewBuilder
    private var tagResults: some View {
        if store.isLoading && store.tags.isEmpty {
            loadingView("Searching tags…")
        } else if store.tags.isEmpty {
            messageView(icon: "number", title: "No tags found", message: "Try another word on RedGifs.", retry: false)
        } else {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(store.tags, id: \.self) { tag in
                    NavigationLink(value: RedGifsRoute.listing(
                        RedGifsListing(title: tag, subtitle: "Tag", kind: .tag(tag))
                    )) {
                        Text(tag)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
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

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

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
                                        .frame(height: 118)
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
