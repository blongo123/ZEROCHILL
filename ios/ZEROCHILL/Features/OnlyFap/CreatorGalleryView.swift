import SwiftUI

/// One tag with the number of loaded posts that carry it.
struct CreatorTagCount: Identifiable, Hashable {
    let id: String
    let tag: String
    let count: Int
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
                sourceFilterBar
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
        .onChange(of: settings.hiddenSourceIDs) { _, _ in
            Task { await store.sourcesDidChange() }
        }
        .onChange(of: settings.creatorHiddenSources) { _, _ in
            Task { await store.sourcesDidChange() }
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
                    Text(store.sourceNames.isEmpty ? "No sources turned on" : store.sourceNames.joined(separator: " · "))
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(theme.palette.accent)
                        .lineLimit(2)
                    Text(store.isLoading ? "Loading all posts…" : "Browse posts by page, search, filter and tag")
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

    /// True when every loaded source was already part of the creator entry, so
    /// the explicit counts from the source are valid for the whole list.
    private var showsAllSources: Bool {
        let loaded = Set(store.sourceIDs)
        let known = Set(creator.allSources.map { $0.sourceID })
        return !loaded.isEmpty && known.isSuperset(of: loaded)
    }

    private var postStat: String {
        if showsAllSources, let explicit = creator.postCount { return explicit.formatted() }
        if let total = store.total { return total.formatted() }
        if store.seenPostCount > 0 {
            return store.hasMore ? "\(store.seenPostCount.formatted())+" : store.seenPostCount.formatted()
        }
        return "–"
    }

    private var videoStat: String {
        if showsAllSources, let explicit = creator.videoCount { return explicit.formatted() }
        return store.seenVideoCount.formatted()
    }

    private var imageStat: String {
        if showsAllSources, let explicit = creator.imageCount { return explicit.formatted() }
        return store.seenImageCount.formatted()
    }

    // MARK: - Sources

    private var creatorSourceKey: String {
        AppSettings.creatorKey(for: creator)
    }

    /// One tap turns a source off or back on for this creator's page only.
    /// The choice is saved per creator and does not change other creators or tabs.
    private var sourceFilterBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sources · tap to turn off or on for this creator")
                .font(theme.font(size: 11, weight: .semibold))
                .foregroundStyle(theme.palette.textMuted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppSettings.sourceChoices) { choice in
                        let isOn = settings.isSourceEnabled(choice.id, forCreator: creatorSourceKey)
                        let name = SourceRegistry.shared.adapter(id: choice.id)?.displayName ?? choice.title
                        Button {
                            theme.tapFeedback()
                            settings.setSource(choice.id, enabled: !isOn, forCreator: creatorSourceKey)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 12, weight: .bold))
                                Text(name)
                                    .font(theme.font(size: 12, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isOn ? theme.palette.accent : theme.palette.textMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isOn ? theme.palette.accent.opacity(0.14) : (theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(isOn ? theme.palette.accent.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isOn ? "Turn \(name) off for \(creator.name)" : "Turn \(name) on for \(creator.name)")
                        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
                    }
                }
                .padding(.vertical, 1)
            }
        }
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
        if store.isLoading && store.posts.isEmpty { return "Loading all posts…" }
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
                LoadingStateView(message: "Loading all posts…")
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

                Text("Tap a tag to see the creator's posts with that tag. Counts cover all posts from the active sources.")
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
