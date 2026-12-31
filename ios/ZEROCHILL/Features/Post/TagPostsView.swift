import SwiftUI

/// Posts for one tag with numbered pagination; tapping a post opens its post page.
@MainActor
struct TagPostsView: View {
    let tag: String
    let post: MediaPost

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store: TagPostsStore
    @State private var layoutMode: LayoutMode = .grid

    private enum LayoutMode { case grid, list }

    init(tag: String, post: MediaPost) {
        self.tag = tag
        self.post = post
        _store = StateObject(wrappedValue: TagPostsStore(tag: tag, post: post))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if store.posts.isEmpty {
                    if store.isLoading {
                        LoadingStateView(message: "Loading #\(store.tag) posts…")
                    } else if let error = store.errorMessage {
                        StateMessageView(
                            icon: "number",
                            title: "Tag posts did not load",
                            message: error,
                            actionTitle: "Try again",
                            action: { Task { await store.reload() } },
                            isError: true
                        )
                    } else {
                        StateMessageView(
                            icon: "number",
                            title: "No posts with #\(store.tag)",
                            message: "No posts on this page carry that tag. Try another page or a different tag."
                        )
                    }
                } else {
                    if layoutMode == .grid { grid } else { list }
                }
                if store.totalPages > 1 || store.page > 1 {
                    PaginationBar(currentPage: store.page, totalPages: store.totalPages) { number in
                        Task { await store.goTo(page: number) }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .readableWidth(1100)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("#\(store.tag)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadIfNeeded() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.palette.accent.opacity(0.16))
                    Text("#")
                        .font(theme.font(size: 20, weight: .heavy))
                        .foregroundStyle(theme.palette.accent)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("#\(store.tag)")
                        .font(theme.font(size: 19, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(1)
                    Text("Tagged posts · \(store.sourceName)")
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(theme.palette.accent)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    theme.tapFeedback()
                    layoutMode = layoutMode == .grid ? .list : .grid
                } label: {
                    Image(systemName: layoutMode == .grid ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layoutMode == .grid ? "Show as list" : "Show as grid")
            }
            Text(showLine)
                .font(theme.font(size: 12))
                .foregroundStyle(theme.palette.textMuted)
        }
        .padding(12)
        .glassSurface(16)
    }

    private var showLine: String {
        if store.isLoading && store.posts.isEmpty { return "Loading posts…" }
        guard !store.posts.isEmpty else { return "No posts on this page" }
        let perPage = 50
        let start = (store.page - 1) * perPage + 1
        let end = min(store.page * perPage, start + store.posts.count - 1)
        if let total = store.total, total > 0 {
            return "Showing \(start)-\(end) of \(total)"
        }
        return "Showing \(store.posts.count) posts on page \(store.page)"
    }

    private var columns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 154), spacing: 6)]
        }
        let count = max(2, min(settings.gridColumns, 3))
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(store.posts) { item in
                NavigationLink {
                    PostDetailView(post: item, posts: store.posts)
                } label: {
                    PostCardView(post: item, headers: store.imageHeaders)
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
                    PostListRow(post: item, headers: store.imageHeaders)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.shortTitle)
            }
        }
    }
}
