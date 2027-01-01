import SwiftUI

/// Spotlight tab: one search over every enabled source with merged, source-labelled results,
/// recent searches and load more.
@MainActor
struct SpotlightTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = SpotlightStore()
    @State private var playlist: [MediaItem] = []
    @State private var playback: PlaybackRequest?
    @State private var viewerItem: MediaItem?
    @State private var openCreator: CreatorItem?

    private var trimmedQuery: String {
        store.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if trimmedQuery.isEmpty {
                        recentSection
                        hintSection
                    } else {
                        resultsContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .readableWidth(780)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Spotlight")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Creators, media or a Bunkr link")
            .onChange(of: store.query) { _, newValue in
                store.scheduleSearch(for: newValue)
            }
            .onSubmit(of: .search) {
                let query = trimmedQuery
                guard query.count >= 2 else { return }
                Task { await store.searchNew(query: query) }
            }
            .onAppear { store.loadRecent() }
            .navigationDestination(item: $openCreator) { creator in
                CreatorGalleryView(creator: creator)
            }
        }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(request: request)
                .environmentObject(theme)
        }
        .fullScreenCover(item: $viewerItem) { item in
            GalleryViewer(creator: nil, items: [item], initialItem: item)
                .environmentObject(theme)
        }
    }

    // MARK: - Idle state

    @ViewBuilder
    private var recentSection: some View {
        if !store.recent.isEmpty {
            HStack {
                SectionTitle(title: "Recent Searches")
                Button {
                    store.clearRecent()
                } label: {
                    Text("Clear")
                        .font(theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(theme.palette.textMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.palette.raised, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
            FlowLayout(spacing: 8) {
                ForEach(store.recent) { search in
                    HStack(spacing: 6) {
                        Button {
                            store.query = search.query
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(search.query)
                                    .font(theme.font(size: 13, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(theme.palette.textPrimary)
                            .padding(.leading, 12)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        Button {
                            store.removeRecent(search)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.palette.textMuted)
                                .padding(.trailing, 11)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove recent search")
                    }
                    .background(
                        theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised,
                        in: Capsule(style: .continuous)
                    )
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                }
            }
        } else {
            SectionTitle(title: "Recent Searches")
            Text("Your recent searches appear here.")
                .font(theme.font(size: 13))
                .foregroundStyle(theme.palette.textMuted)
        }
    }

    private var hintSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Search Everything", subtitle: "One search across all enabled sources")
            VStack(alignment: .leading, spacing: 10) {
                hintRow(icon: "person.2.fill", title: "Creator names", text: "Find creators on every source that supports creator search.")
                hintRow(icon: "play.rectangle.fill", title: "Media titles", text: "Sources with media search add matching videos and galleries.")
                hintRow(icon: "link", title: "Bunkr links", text: "Paste a Bunkr album or file link to list its files.")
                hintRow(icon: "tag.fill", title: "Source labels", text: "Every result shows the source it came from.")
            }
            .padding(14)
            .glassSurface(20)
        }
        .padding(.top, 6)
    }

    private func hintRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.palette.accent)
                .frame(width: 28, height: 28)
                .background(theme.palette.selection, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(size: 14, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(text)
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Results

    @ViewBuilder
    private var resultsContent: some View {
        if store.isLoading {
            LoadingStateView(message: "Searching all sources…")
        } else if trimmedQuery.count < 2 {
            Text("Type at least 2 characters to search.")
                .font(theme.font(size: 14))
                .foregroundStyle(theme.palette.textMuted)
        } else if store.results.isEmpty && store.searchedQuery == trimmedQuery {
            StateMessageView(
                icon: "magnifyingglass",
                title: "No results for “\(store.searchedQuery)”",
                message: "Try another creator name or paste a Bunkr album or file link.",
                actionTitle: "Search again",
                action: { Task { await store.searchNew(query: trimmedQuery) } }
            )
            if !store.results.errors.isEmpty {
                errorNote
            }
        } else if !store.results.isEmpty {
            resultsHeader
            if !store.results.creators.isEmpty {
                SectionTitle(title: "Creators", subtitle: "\(store.results.creators.count) results")
                LazyVStack(spacing: 10) {
                    ForEach(store.results.creators) { creator in
                        creatorRow(creator)
                    }
                }
            }
            if !store.results.links.isEmpty {
                SectionTitle(title: "Link Files", subtitle: "\(store.results.links.count) files from the pasted link")
                LazyVStack(spacing: 10) {
                    ForEach(store.results.links) { item in
                        Button {
                            open(item)
                        } label: {
                            MediaRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !store.results.media.isEmpty {
                SectionTitle(title: "Media", subtitle: "\(store.results.media.count) results")
                LazyVStack(spacing: 10) {
                    ForEach(store.results.media) { item in
                        Button {
                            open(item)
                        } label: {
                            MediaRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !store.results.errors.isEmpty {
                errorNote
            }
            if store.hasMore {
                Button {
                    store.loadMore()
                } label: {
                    SecondaryActionLabel(title: store.isLoadingMore ? "Loading more…" : "Load more results", icon: "arrow.down.circle")
                }
                .buttonStyle(.plain)
                .disabled(store.isLoadingMore)
                .padding(.top, 4)
            }
        } else if store.searchedQuery != trimmedQuery {
            Text("Press return to search for “\(trimmedQuery)”.")
                .font(theme.font(size: 14))
                .foregroundStyle(theme.palette.textMuted)
        }
    }

    private var resultsHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.palette.accent)
            Text("\(store.results.total) merged results for “\(store.searchedQuery)” from \(SourceRegistry.shared.enabledAdapters.map { $0.displayName }.joined(separator: ", "))")
                .font(theme.font(size: 12, weight: .medium))
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(16)
    }

    private var errorNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Some sources did not answer")
                .font(theme.font(size: 12, weight: .bold))
                .foregroundStyle(theme.palette.warning)
            ForEach(store.results.errors, id: \.self) { error in
                Text(error)
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(16)
    }

    private func creatorRow(_ creator: CreatorItem) -> some View {
        Button {
            openCreator = creator
        } label: {
            HStack(spacing: 12) {
                RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
                    .background(theme.palette.raised)
                VStack(alignment: .leading, spacing: 5) {
                    Text(creator.name)
                        .font(theme.font(size: 15, weight: .semibold))
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(creator.sourceNames.joined(separator: " · "))
                            .font(theme.font(size: 11, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                            .lineLimit(2)
                        if let count = creator.mediaCount {
                            Text("\(count) items")
                                .font(theme.font(size: 11))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
            }
            .padding(10)
            .glassSurface(16, interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Opening results

    private func open(_ item: MediaItem) {
        theme.tapFeedback()
        if item.kind == .video {
            let queue = store.results.media.filter { $0.id == item.id }
            playlist = queue.isEmpty ? [item] : queue
            playback = PlaybackRequest(item: item)
        } else {
            viewerItem = item
        }
    }
}

/// Simple wrapping layout for recent search chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat? = nil

    private var rowGap: CGFloat { lineSpacing ?? spacing }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + rowGap
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.minX + maxWidth {
                x = bounds.minX
                y += rowHeight + rowGap
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
