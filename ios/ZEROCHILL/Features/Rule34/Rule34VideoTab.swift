import SwiftUI

/// Loads Rule34Video listings and search results for the R34V tab.
@MainActor
final class Rule34VideoStore: ObservableObject {
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published var sort: Rule34Sort = .latest
    @Published var query = ""
    @Published private(set) var activeQuery = ""

    private let source = Rule34VideoSource()
    private var page = 1
    private var generation = 0
    private var didLoad = false

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    func setSort(_ next: Rule34Sort) async {
        guard next != sort else { return }
        sort = next
        activeQuery = ""
        query = ""
        await reload()
    }

    func submitSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = trimmed
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        isLoading = true
        isLoadingMore = false
        errorMessage = nil
        hasMore = false
        posts = []
        defer { if generation == started { isLoading = false } }
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        Task { await fetch(reset: false) }
    }

    private func fetch(reset: Bool) async {
        let started = generation
        if reset { isLoading = true } else { isLoadingMore = true }
        errorMessage = nil
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let result: MediaPostPage
            if activeQuery.isEmpty {
                result = try await source.listVideos(sort: sort, page: page)
            } else {
                result = try await source.searchVideos(query: activeQuery, page: page)
            }
            guard generation == started else { return }
            let known = Set(posts.map { $0.id })
            let fresh = result.posts.filter { !known.contains($0.id) }
            guard !fresh.isEmpty else {
                hasMore = false
                if posts.isEmpty {
                    errorMessage = activeQuery.isEmpty ? "No videos came back from Rule34Video." : "No Rule34Video videos matched “\(activeQuery)”."
                }
                return
            }
            posts.append(contentsOf: fresh)
            page += 1
            hasMore = result.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if posts.isEmpty { errorMessage = error.localizedDescription }
        }
    }
}

/// R34V tab: Rule34Video only. Browse New, Popular and Top Rated videos,
/// search the site, open a video page and play it in the native player.
@MainActor
struct Rule34VideoTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = Rule34VideoStore()

    private let columns = [
        GridItem(.adaptive(minimum: 112), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    controls
                    content
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("R34V")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Rule34Video")
            .onSubmit(of: .search) {
                Task { await store.submitSearch() }
            }
            .onChange(of: store.query) { _, newValue in
                if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !store.activeQuery.isEmpty {
                    Task { await store.submitSearch() }
                }
            }
        }
        .task { await store.loadIfNeeded() }
    }

    private var controls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Rule34Sort.allCases) { sort in
                    ZChip(title: sort.title, isSelected: store.sort == sort && store.activeQuery.isEmpty, icon: sortSymbol(sort)) {
                        Task { await store.setSort(sort) }
                    }
                }
                Text("Rule34Video only")
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                    .padding(.leading, 4)
            }
            .padding(.vertical, 2)
        }
    }

    private func sortSymbol(_ sort: Rule34Sort) -> String {
        switch sort {
        case .latest: return "clock.fill"
        case .popular: return "flame.fill"
        case .top: return "star.fill"
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                LoadingStateView(message: store.activeQuery.isEmpty ? "Loading Rule34Video…" : "Searching Rule34Video…")
                    .padding(.top, 40)
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "wifi.exclamationmark",
                    title: "Rule34Video did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
                .padding(.top, 24)
            } else {
                StateMessageView(
                    icon: "film.fill",
                    title: "No videos yet",
                    message: "Try another sort or search.",
                    actionTitle: "Refresh",
                    action: { Task { await store.reload() } }
                )
                .padding(.top, 24)
            }
        } else {
            HStack(spacing: 6) {
                Text(summaryText)
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                Spacer(minLength: 0)
                if store.isLoading && !store.posts.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.palette.accent)
                }
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(store.posts) { post in
                    NavigationLink {
                        PostDetailView(post: post, posts: store.posts)
                    } label: {
                        PostCardView(post: post, headers: [:])
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
            if store.hasMore {
                Button {
                    store.loadMore()
                } label: {
                    SecondaryActionLabel(
                        title: store.isLoadingMore ? "Loading more…" : "Load more",
                        icon: "arrow.down.circle"
                    )
                }
                .buttonStyle(.plain)
                .disabled(store.isLoadingMore)
                .padding(.top, 4)
            }
        }
    }

    private var summaryText: String {
        if store.activeQuery.isEmpty {
            return store.sort.title + " videos from Rule34Video"
        }
        return "Results for “\(store.activeQuery)”"
    }
}
