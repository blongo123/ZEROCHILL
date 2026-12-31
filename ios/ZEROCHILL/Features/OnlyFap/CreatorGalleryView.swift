import SwiftUI

/// One tag with the number of loaded posts that carry it.
struct CreatorTagCount: Identifiable, Hashable {
    let id: String
    let tag: String
    let count: Int
}

/// Paged posts for one creator, loaded from every source the creator was found on.
/// A page number requests one page from each source (not everything at once), so
/// the numbered pager under the grid behaves like pawchive.pw and cum.st.
@MainActor
final class CreatorPostsStore: ObservableObject {
    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var page = 1
    @Published private(set) var totalPages = 1
    @Published private(set) var total: Int?
    @Published private(set) var hasMore = false
    @Published private(set) var tagCounts: [String: Int] = [:]
    @Published private(set) var tagNames: [String: String] = [:]
    @Published private(set) var seenPostCount = 0
    @Published private(set) var seenVideoCount = 0
    @Published private(set) var seenImageCount = 0

    let creator: CreatorItem
    private var currentRequest = PostRequest()
    private var hasLoaded = false
    private var didFetchTagOptions = false
    private var generation = 0
    private var seenPostIDs = Set<String>()

    private struct SourceState {
        let adapter: SourceAdapter
        let creator: CreatorItem
    }

    private struct PageResult: Sendable {
        let index: Int
        let posts: [MediaPost]
        let hasMore: Bool
        let total: Int?
        let error: String?
        let perPage: Int
    }

    private var states: [SourceState] = []

    init(creator: CreatorItem, registry: SourceRegistry = .shared) {
        self.creator = creator
        var built: [SourceState] = []
        for variant in creator.sourceVariants {
            if let adapter = registry.adapter(id: variant.sourceID) {
                built.append(SourceState(adapter: adapter, creator: variant))
            }
        }
        self.states = built
    }

    var sourceNames: [String] { creator.sourceNames }

    /// Total posts per page across all active sources.
    var pageCapacity: Int {
        max(1, states.reduce(0) { $0 + max(1, $1.adapter.postsPerPage) })
    }

    /// Every tag seen so far (plus source-provided tag names), most used first.
    var tagList: [CreatorTagCount] {
        tagCounts.keys.compactMap { key -> CreatorTagCount? in
            guard let name = tagNames[key], !name.isEmpty else { return nil }
            return CreatorTagCount(id: key, tag: name, count: tagCounts[key] ?? 0)
        }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
        }
    }

    func headers(for post: MediaPost) -> [String: String] {
        states.first(where: { $0.adapter.id == post.sourceID })?.adapter.imageHeaders ?? [:]
    }

    func loadIfNeeded() async {
        guard !hasLoaded, !isLoading else { return }
        await fetch(request: currentRequest)
    }

    /// Applies new search/filter/sort/tag values from page 1.
    func apply(request newRequest: PostRequest) async {
        var normalized = newRequest
        normalized.page = max(1, normalized.page)
        if hasLoaded && normalized == currentRequest && !posts.isEmpty { return }
        currentRequest = normalized
        await fetch(request: normalized)
    }

    func goTo(page number: Int) async {
        var updated = currentRequest
        updated.page = max(1, number)
        guard updated != currentRequest || posts.isEmpty else { return }
        currentRequest = updated
        await fetch(request: updated)
    }

    func reload() async {
        hasLoaded = false
        tagCounts = [:]
        tagNames = [:]
        seenPostIDs = []
        seenPostCount = 0
        seenVideoCount = 0
        seenImageCount = 0
        total = nil
        totalPages = 1
        page = 1
        await fetch(request: currentRequest)
    }

    private func fetch(request: PostRequest) async {
        generation += 1
        let started = generation
        guard !states.isEmpty else {
            errorMessage = "The source for this creator is not available."
            posts = []
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        defer { if generation == started { isLoading = false } }
        let jobs = states
        var results: [PageResult] = []
        await withTaskGroup(of: PageResult.self) { group in
            for (index, state) in jobs.enumerated() {
                let adapter = state.adapter
                let creator = state.creator
                let req = request
                group.addTask {
                    await CreatorPostsStore.loadPage(index: index, adapter: adapter, creator: creator, request: req)
                }
            }
            for await result in group { results.append(result) }
        }
        guard generation == started else { return }
        results.sort { $0.index < $1.index }

        var buckets: [[MediaPost]] = []
        var anyMore = false
        var everySourceHasTotal = true
        var hasAnyTotal = false
        var totalSum = 0
        var maxPages = 1
        var successCount = 0
        var lastError: String?

        for result in results {
            let state = jobs[result.index]
            if let error = result.error { lastError = error }
            if result.error == nil { successCount += 1 }

            // Count stats and tags from the raw source posts, once per post.
            for post in result.posts {
                guard seenPostIDs.insert(post.id).inserted else { continue }
                seenPostCount += 1
                if post.hasVideo { seenVideoCount += 1 }
                if post.hasImage { seenImageCount += 1 }
                for tag in post.allTags {
                    let key = PostText.tagKey(tag)
                    guard !key.isEmpty else { continue }
                    var display = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                    while display.hasPrefix("#") { display.removeFirst() }
                    if tagNames[key] == nil { tagNames[key] = display }
                    tagCounts[key, default: 0] += 1
                }
            }

            // Sources that filter by tag themselves (LeakGallery) skip the client tag check.
            let filtered = PostQuery.apply(
                result.posts,
                request: request,
                serverTagsHandled: state.adapter.handlesTagFilterServerSide
            )
            if !filtered.isEmpty { buckets.append(filtered) }
            anyMore = anyMore || result.hasMore

            if let sourceTotal = result.total {
                hasAnyTotal = true
                totalSum += sourceTotal
                let perPage = max(1, result.perPage)
                maxPages = max(maxPages, max(1, Int(ceil(Double(sourceTotal) / Double(perPage)))))
            } else {
                everySourceHasTotal = false
                if result.hasMore {
                    maxPages = max(maxPages, request.page + 1)
                } else if result.error == nil {
                    maxPages = max(maxPages, request.page)
                }
            }
        }

        let merged = CreatorPostsStore.roundRobin(buckets)
        var seen = Set<String>()
        posts = merged.filter { seen.insert($0.id).inserted }
        page = request.page
        hasMore = anyMore
        total = (everySourceHasTotal && hasAnyTotal) ? totalSum : nil
        if total != nil {
            totalPages = max(1, maxPages)
        } else if anyMore {
            totalPages = max(maxPages, request.page + 1)
        } else if posts.isEmpty, request.page > 1 {
            totalPages = max(1, request.page - 1)
        } else {
            totalPages = max(1, max(maxPages, request.page))
        }
        hasLoaded = true
        if posts.isEmpty, successCount == 0, let error = lastError {
            errorMessage = error
        }

        // Tag names offered by the source itself (for example LeakGallery tags).
        if !didFetchTagOptions, request.page == 1, request.normalizedQuery.isEmpty {
            didFetchTagOptions = true
            for state in jobs {
                guard let options = try? await state.adapter.creatorTagOptions(creator: state.creator) else { continue }
                guard generation == started else { return }
                for option in options {
                    let key = PostText.tagKey(option)
                    guard !key.isEmpty else { continue }
                    if tagNames[key] == nil { tagNames[key] = option }
                    if tagCounts[key] == nil { tagCounts[key] = 0 }
                }
            }
        }
    }

    private nonisolated static func loadPage(
        index: Int,
        adapter: SourceAdapter,
        creator: CreatorItem,
        request: PostRequest
    ) async -> PageResult {
        do {
            let result = try await adapter.creatorPosts(creator: creator, request: request)
            return PageResult(
                index: index,
                posts: result.posts,
                hasMore: result.hasMore,
                total: result.total,
                error: nil,
                perPage: adapter.postsPerPage
            )
        } catch let error as SourceError {
            if case .unsupported = error {
                return PageResult(index: index, posts: [], hasMore: false, total: nil, error: nil, perPage: adapter.postsPerPage)
            }
            if case .disabled = error {
                return PageResult(index: index, posts: [], hasMore: false, total: nil, error: nil, perPage: adapter.postsPerPage)
            }
            return PageResult(
                index: index,
                posts: [],
                hasMore: false,
                total: nil,
                error: "\(adapter.displayName): \(error.localizedDescription)",
                perPage: adapter.postsPerPage
            )
        } catch is CancellationError {
            return PageResult(index: index, posts: [], hasMore: false, total: nil, error: nil, perPage: adapter.postsPerPage)
        } catch {
            return PageResult(
                index: index,
                posts: [],
                hasMore: false,
                total: nil,
                error: "\(adapter.displayName): \(error.localizedDescription)",
                perPage: adapter.postsPerPage
            )
        }
    }

    /// Mixes pages from all sources so posts from every source appear together.
    private nonisolated static func roundRobin(_ groups: [[MediaPost]]) -> [MediaPost] {
        var queues = groups
        var result: [MediaPost] = []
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

/// Creator page: profile stats, Posts/Tags tabs, search, cum.st-style Filters and
/// Sort by sheet, numbered pagination, grid/list layouts and the post page.
@MainActor
struct CreatorGalleryView: View {
    let creator: CreatorItem

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store: CreatorPostsStore
    @State private var isFavorite = false
    @State private var tab: CreatorTab = .posts
    @State private var request = PostRequest()
    @State private var searchText = ""
    @State private var showFilters = false
    @State private var layoutMode: LayoutMode = .grid

    private enum CreatorTab: String, CaseIterable {
        case posts = "Posts"
        case tags = "Tags"
    }

    private enum LayoutMode {
        case grid
        case list
    }

    init(creator: CreatorItem) {
        self.creator = creator
        _store = StateObject(wrappedValue: CreatorPostsStore(creator: creator))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                tabBar
                if tab == .posts {
                    searchAndFilterBar
                    if let tagKey = request.tag, !tagKey.isEmpty {
                        activeTagChip(tagKey)
                    }
                    resultSummary
                    postsContent
                    if store.totalPages > 1 || store.page > 1 {
                        PaginationBar(currentPage: store.page, totalPages: store.totalPages) { number in
                            Task { await store.goTo(page: number) }
                        }
                        .padding(.top, 4)
                    }
                } else {
                    tagsContent
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .readableWidth(1180)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle(creator.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    theme.tapFeedback()
                    isFavorite = LibraryStore.shared.toggleFavoriteCreator(creator)
                    if isFavorite { theme.successFeedback() }
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? theme.palette.accent : theme.palette.textPrimary)
                }
                .accessibilityLabel(isFavorite ? "Remove favorite creator" : "Favorite creator")
            }
        }
        .onAppear {
            isFavorite = LibraryStore.shared.isFavoriteCreator(creator.id)
        }
        .task {
            await store.loadIfNeeded()
        }
        .task(id: searchText) {
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == request.normalizedQuery { return }
            if !trimmed.isEmpty {
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            if Task.isCancelled { return }
            if trimmed != request.normalizedQuery {
                request.query = trimmed
                request.page = 1
            }
        }
        .onChange(of: request) { _, newValue in
            Task { await store.apply(request: newValue) }
        }
        .sheet(isPresented: $showFilters) {
            PostFilterSheet(request: $request, tagOptions: store.tagList.map { $0.tag })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .environmentObject(theme)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                    .frame(width: 62, height: 62)
                    .clipShape(Circle())
                    .background(theme.palette.raised)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(creator.name)
                        .font(theme.font(size: 19, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(2)
                    Text(creator.sourceNames.joined(separator: " · "))
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(theme.palette.accent)
                        .lineLimit(2)
                    Text(store.isLoading ? "Loading posts…" : "Browse posts by page, search, filter and tag")
                        .font(theme.font(size: 11))
                        .foregroundStyle(theme.palette.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                statBlock(value: postStat, label: "Posts")
                statBlock(value: videoStat, label: "Videos")
                statBlock(value: imageStat, label: "Images")
                statBlock(value: postTagCount.formatted(), label: "Tags")
            }
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.palette.raised.opacity(0.55))
            )
        }
        .padding(12)
        .glassSurface(18)
    }

    private func statBlock(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(theme.font(size: 15, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(theme.font(size: 10, weight: .semibold))
                .foregroundStyle(theme.palette.textMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var postTagCount: Int {
        store.tagList.filter { $0.count > 0 }.count
    }

    private var postStat: String {
        if let explicit = creator.postCount { return explicit.formatted() }
        if let total = store.total { return total.formatted() }
        if store.seenPostCount > 0 {
            return store.hasMore ? "\(store.seenPostCount.formatted())+" : store.seenPostCount.formatted()
        }
        return "–"
    }

    private var videoStat: String {
        if let explicit = creator.videoCount { return explicit.formatted() }
        return store.seenVideoCount.formatted()
    }

    private var imageStat: String {
        if let explicit = creator.imageCount { return explicit.formatted() }
        return store.seenImageCount.formatted()
    }

    // MARK: - Tabs

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(CreatorTab.allCases, id: \.self) { item in
                Button {
                    theme.tapFeedback()
                    tab = item
                } label: {
                    VStack(spacing: 6) {
                        Text(item.rawValue)
                            .font(theme.font(size: 14, weight: .bold))
                            .foregroundStyle(tab == item ? theme.palette.accent : theme.palette.textSecondary)
                        Rectangle()
                            .fill(tab == item ? theme.palette.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.top, 2)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.palette.divider)
                .frame(height: 0.7)
        }
    }

    // MARK: - Search, filters, sort

    private var hasActiveFilters: Bool {
        request.type != .all
            || request.hasDurationFilter
            || !request.normalizedQuery.isEmpty
            || (request.tag ?? "").isEmpty == false
            || request.sort != .mostRecent
            || request.exactMatch
    }

    private func applySearchNow() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != request.normalizedQuery {
            request.query = trimmed
            request.page = 1
        } else {
            let reset = request.page(1)
            Task { await store.apply(request: reset) }
        }
    }

    private var searchAndFilterBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                TextField("Search posts", text: $searchText)
                    .font(theme.font(size: 14))
                    .foregroundStyle(theme.palette.textPrimary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { applySearchNow() }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        applySearchNow()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.palette.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
            )

            Button {
                theme.tapFeedback()
                showFilters = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(hasActiveFilters ? theme.palette.onAccent : theme.palette.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(hasActiveFilters ? theme.palette.accent : (theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(hasActiveFilters ? 0 : 0.08), lineWidth: 0.7)
                        )
                    if hasActiveFilters {
                        Circle()
                            .fill(theme.palette.warning)
                            .frame(width: 8, height: 8)
                            .offset(x: 2, y: -2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Filters and sort")

            Button {
                theme.tapFeedback()
                layoutMode = layoutMode == .grid ? .list : .grid
            } label: {
                Image(systemName: layoutMode == .grid ? "list.bullet" : "square.grid.2x2")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layoutMode == .grid ? "Show as list" : "Show as grid")
        }
    }

    private func activeTagChip(_ key: String) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "number")
                    .font(.system(size: 10, weight: .bold))
                Text(store.tagNames[key] ?? key)
                    .font(theme.font(size: 12, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.palette.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.palette.accent.opacity(0.12), in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(theme.palette.accent.opacity(0.35), lineWidth: 0.7)
            )
            Button {
                theme.tapFeedback()
                selectTag(nil)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(theme.palette.textMuted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear tag filter")
            Spacer(minLength: 0)
        }
    }

    private var resultSummary: some View {
        HStack(spacing: 6) {
            Text(summaryText)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(theme.palette.textMuted)
            Spacer(minLength: 0)
            if store.isLoading, !store.posts.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.palette.accent)
            }
            if request.sort != .mostRecent {
                Text(request.sort.title)
                    .font(theme.font(size: 11, weight: .bold))
                    .foregroundStyle(theme.palette.accent)
            }
        }
    }

    private var summaryText: String {
        if store.isLoading && store.posts.isEmpty { return "Loading posts…" }
        guard !store.posts.isEmpty else {
            return store.page > 1 ? "No posts on page \(store.page)" : "No posts"
        }
        let start = (store.page - 1) * store.pageCapacity + 1
        let end = start + store.posts.count - 1
        if let total = store.total, total > 0 {
            return "Showing \(start.formatted())-\(end.formatted()) of \(total.formatted())"
        }
        if store.hasMore {
            return "Showing \(start.formatted())-\(end.formatted())"
        }
        return "Showing \(start.formatted())-\(end.formatted())"
    }

    // MARK: - Posts content

    @ViewBuilder private var postsContent: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Loading posts…")
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "photo.on.rectangle.angled",
                    title: "Posts did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
            } else {
                emptyPostsState
            }
        } else if layoutMode == .grid {
            grid
        } else {
            list
        }
    }

    @ViewBuilder private var emptyPostsState: some View {
        if hasActiveFilters {
            StateMessageView(
                icon: "photo.on.rectangle.angled",
                title: store.page > 1 ? "No posts on this page" : "No posts found",
                message: "Try a different search, filter or tag, or reset the filters.",
                actionTitle: "Reset filters",
                action: { resetFilters() }
            )
        } else {
            StateMessageView(
                icon: "photo.on.rectangle.angled",
                title: store.page > 1 ? "No posts on this page" : "No posts found",
                message: store.page > 1
                    ? "Go back to an earlier page."
                    : "Try a different search, filter or tag."
            )
        }
    }

    private var gridColumns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 154), spacing: 6)]
        }
        let count = max(2, min(settings.gridColumns, 3))
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
    }

    private var grid: some View {
        LazyVGrid(columns: gridColumns, spacing: 6) {
            ForEach(store.posts) { item in
                NavigationLink {
                    PostDetailView(post: item, posts: store.posts)
                } label: {
                    PostCardView(post: item, headers: store.headers(for: item))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.shortTitle)
            }
        }
    }

    private var list: some View {
        LazyVStack(spacing: 8) {
            ForEach(store.posts) { item in
                NavigationLink {
                    PostDetailView(post: item, posts: store.posts)
                } label: {
                    PostListRow(post: item, headers: store.headers(for: item))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.shortTitle)
            }
        }
    }

    // MARK: - Tags content

    @ViewBuilder private var tagsContent: some View {
        if store.tagList.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Loading tags…")
            } else {
                StateMessageView(
                    icon: "number",
                    title: "No tags yet",
                    message: "Tags appear here when posts from this creator include them."
                )
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(store.tagList) { entry in
                        Button {
                            theme.tapFeedback()
                            selectTag(entry.tag)
                        } label: {
                            HStack(spacing: 5) {
                                Text("#" + entry.tag)
                                    .font(theme.font(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                if entry.count > 0 {
                                    Text("\(entry.count)")
                                        .font(theme.font(size: 11, weight: .bold))
                                        .foregroundStyle(theme.palette.textMuted)
                                }
                            }
                            .foregroundStyle(theme.palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised,
                                in: Capsule(style: .continuous)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Posts tagged \(entry.tag)")
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(16)

                Text("Tap a tag to see the creator's posts with that tag. Counts cover the posts loaded so far.")
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.palette.textMuted)
                    .padding(.horizontal, 2)
            }
        }
    }

    // MARK: - Actions

    private func selectTag(_ tag: String?) {
        if let tag = tag, !tag.isEmpty {
            request.tag = PostText.tagKey(tag)
            request.query = ""
            searchText = ""
        } else {
            request.tag = nil
        }
        request.page = 1
        tab = .posts
    }

    private func resetFilters() {
        searchText = ""
        request = PostRequest()
    }
}
