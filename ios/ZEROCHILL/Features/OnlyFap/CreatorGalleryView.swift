import SwiftUI

/// Paginated media for one creator, loaded from every source the creator was found on.
@MainActor
final class CreatorGalleryStore: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = true

    private struct SourceState {
        let adapter: SourceAdapter
        let creator: CreatorItem
        var nextPage = 1
        var hasMore = true
    }

    private struct PageResult: Sendable {
        let index: Int
        let items: [MediaItem]
        let hasMore: Bool
        let error: String?
    }

    private let creator: CreatorItem
    private var states: [SourceState]
    private var generation = 0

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

    var sourceNames: [String] {
        creator.sourceNames
    }

    var sourceCount: Int {
        states.count
    }

    func loadInitialIfNeeded() async {
        guard items.isEmpty, !isLoading else { return }
        await fetch(reset: true)
    }

    func reload() async {
        generation += 1
        items = []
        for index in states.indices {
            states[index].nextPage = 1
            states[index].hasMore = true
        }
        hasMore = true
        errorMessage = nil
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        Task { await fetch(reset: false) }
    }

    func loadMoreIfNeeded(currentItem: MediaItem) {
        guard let index = items.firstIndex(where: { $0.id == currentItem.id }) else { return }
        if index >= items.count - 8 {
            loadMore()
        }
    }

    private func fetch(reset: Bool) async {
        guard !states.isEmpty else {
            errorMessage = "The source for this creator is not available."
            return
        }
        let started = generation
        if reset {
            isLoading = true
            errorMessage = nil
        } else {
            isLoadingMore = true
        }
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        let jobs = states.indices.filter { reset || states[$0].hasMore }
        guard !jobs.isEmpty else {
            hasMore = false
            return
        }
        let work = jobs.map { index -> (Int, SourceAdapter, CreatorItem, Int) in
            let state = states[index]
            return (index, state.adapter, state.creator, reset ? 1 : state.nextPage)
        }
        var results: [Int: PageResult] = [:]
        await withTaskGroup(of: PageResult.self) { group in
            for job in work {
                let index = job.0
                let adapter = job.1
                let creator = job.2
                let page = job.3
                group.addTask {
                    await CreatorGalleryStore.loadPage(index: index, adapter: adapter, creator: creator, page: page)
                }
            }
            for await result in group {
                results[result.index] = result
            }
        }
        guard generation == started else { return }

        var buckets: [[MediaItem]] = []
        var lastError: String?
        var anyMore = false
        for index in jobs {
            let page = reset ? 1 : states[index].nextPage
            guard let result = results[index] else {
                anyMore = anyMore || states[index].hasMore
                continue
            }
            if let error = result.error {
                lastError = error
                states[index].hasMore = false
                continue
            }
            if result.items.isEmpty {
                states[index].hasMore = false
            } else {
                states[index].nextPage = page + 1
                states[index].hasMore = result.hasMore
                buckets.append(result.items)
            }
            anyMore = anyMore || states[index].hasMore
        }
        if !reset {
            for index in states.indices where !jobs.contains(index) {
                anyMore = anyMore || states[index].hasMore
            }
        }
        let known = Set(items.map { $0.id })
        var added = known
        var fresh: [MediaItem] = []
        for item in CreatorGalleryStore.roundRobin(buckets) where added.insert(item.id).inserted {
            fresh.append(item)
        }
        items.append(contentsOf: fresh)
        hasMore = anyMore
        if items.isEmpty, let error = lastError {
            errorMessage = error
        }
    }

    private nonisolated static func loadPage(
        index: Int,
        adapter: SourceAdapter,
        creator: CreatorItem,
        page: Int
    ) async -> PageResult {
        do {
            let result = try await adapter.creatorMedia(creator: creator, page: page)
            return PageResult(index: index, items: result.items, hasMore: result.hasMore, error: nil)
        } catch let error as SourceError {
            if case .unsupported = error {
                return PageResult(index: index, items: [], hasMore: false, error: nil)
            }
            return PageResult(index: index, items: [], hasMore: false, error: "\(adapter.displayName): \(error.localizedDescription)")
        } catch is CancellationError {
            return PageResult(index: index, items: [], hasMore: false, error: nil)
        } catch {
            return PageResult(index: index, items: [], hasMore: false, error: "\(adapter.displayName): \(error.localizedDescription)")
        }
    }

    /// Mixes pages from all sources so media from every source appears together.
    private nonisolated static func roundRobin(_ groups: [[MediaItem]]) -> [MediaItem] {
        var queues = groups
        var result: [MediaItem] = []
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

/// Creator gallery: adaptive grid, favorite creator button and the full-screen viewer.
@MainActor
struct CreatorGalleryView: View {
    let creator: CreatorItem

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store: CreatorGalleryStore
    @State private var isFavorite = false
    @State private var viewerItem: MediaItem?

    init(creator: CreatorItem) {
        self.creator = creator
        _store = StateObject(wrappedValue: CreatorGalleryStore(creator: creator))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if store.items.isEmpty {
                    if store.isLoading {
                        LoadingStateView(message: "Loading gallery from all sources…")
                    } else if let error = store.errorMessage {
                        StateMessageView(
                            icon: "photo.on.rectangle.angled",
                            title: "Gallery did not load",
                            message: error,
                            actionTitle: "Try again",
                            action: { Task { await store.reload() } },
                            isError: true
                        )
                    } else {
                        StateMessageView(
                            icon: "photo.on.rectangle.angled",
                            title: "No media yet",
                            message: "This creator has no loaded items."
                        )
                    }
                } else {
                    grid
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 24)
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
        .task { await store.loadInitialIfNeeded() }
        .fullScreenCover(item: $viewerItem) { item in
            GalleryViewer(creator: creator, items: store.items, initialItem: item)
                .environmentObject(settings)
                .environmentObject(theme)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                .frame(width: 58, height: 58)
                .clipShape(Circle())
                .background(theme.palette.raised)
            VStack(alignment: .leading, spacing: 3) {
                Text(creator.name)
                    .font(theme.font(size: 18, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                Text(store.sourceNames.joined(separator: " · "))
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
                    .lineLimit(2)
                Text("\(store.items.count) items loaded\(store.isLoadingMore ? " · loading more…" : "")")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassSurface(18)
    }

    private var grid: some View {
        let columns: [GridItem]
        if sizeClass == .regular {
            // iPad and landscape: fill the width with more, evenly sized tiles.
            columns = [GridItem(.adaptive(minimum: 168), spacing: 6)]
        } else {
            let count = max(2, min(settings.gridColumns, 3))
            columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
        }
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(store.items) { item in
                Button {
                    viewerItem = item
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Color.clear
                            .aspectRatio(3.0 / 4.0, contentMode: .fit)
                            .overlay(
                                RemoteImage(url: URL(string: item.thumbnailURL ?? ""))
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7)
                            )
                        Image(systemName: item.kind == .video ? "play.fill" : "photo")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Color.black.opacity(0.55), in: Circle())
                            .padding(6)
                    }
                }
                .buttonStyle(.plain)
                .onAppear {
                    store.loadMoreIfNeeded(currentItem: item)
                }
                .accessibilityLabel(item.shortTitle)
            }
            if store.hasMore && !store.items.isEmpty {
                Color.clear
                    .frame(height: 1)
                    .onAppear { store.loadMore() }
            }
        }
        .overlay(alignment: .bottom) {
            if store.isLoadingMore {
                ProgressView()
                    .tint(theme.palette.accent)
                    .padding(.vertical, 10)
            }
        }
    }
}
