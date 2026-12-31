import SwiftUI

/// Paginated media for one creator.
@MainActor
final class CreatorGalleryStore: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = true

    private let creator: CreatorItem
    private let adapter: SourceAdapter?
    private var nextPage = 1
    private var generation = 0

    init(creator: CreatorItem, adapter: SourceAdapter?) {
        self.creator = creator
        self.adapter = adapter
    }

    func loadInitialIfNeeded() async {
        guard items.isEmpty, !isLoading else { return }
        await fetch(reset: true)
    }

    func reload() async {
        generation += 1
        items = []
        nextPage = 1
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
        if index >= items.count - 6 {
            loadMore()
        }
    }

    private func fetch(reset: Bool) async {
        guard let adapter = adapter else {
            errorMessage = "The source for this creator is not available."
            return
        }
        let started = generation
        if reset {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        errorMessage = nil
        defer {
            if generation == started {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let page = try await adapter.creatorMedia(creator: creator, page: nextPage)
            guard generation == started else { return }
            let known = Set(items.map { $0.id })
            var fresh: [MediaItem] = []
            var added = known
            for item in page.items where added.insert(item.id).inserted {
                fresh.append(item)
            }
            if fresh.isEmpty {
                hasMore = false
                if items.isEmpty { items = page.items }
                return
            }
            items.append(contentsOf: fresh)
            nextPage += 1
            hasMore = page.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if items.isEmpty {
                errorMessage = error.localizedDescription
            }
            Diagnostics.shared.record("gallery", "\(creator.sourceID) creator media failed: \(error.localizedDescription)")
        }
    }
}

/// Creator gallery: adaptive grid, favorite creator button and the full-screen viewer.
@MainActor
struct CreatorGalleryView: View {
    let creator: CreatorItem

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store: CreatorGalleryStore
    @State private var isFavorite = false
    @State private var viewerItem: MediaItem?

    init(creator: CreatorItem) {
        self.creator = creator
        let adapter = SourceRegistry.shared.adapter(id: creator.sourceID)
        _store = StateObject(wrappedValue: CreatorGalleryStore(creator: creator, adapter: adapter))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if store.items.isEmpty {
                    if store.isLoading {
                        LoadingStateView(message: "Loading gallery…")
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
                Text("\(creator.sourceName) · \(store.items.count) items loaded")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassSurface(18)
    }

    private var grid: some View {
        let count = max(2, min(settings.gridColumns, 3))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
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
