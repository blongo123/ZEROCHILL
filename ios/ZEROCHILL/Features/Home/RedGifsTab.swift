import SwiftUI

/// Loads the RedGifs-only feed and search results for the Feed tab.
@MainActor
final class RedGifsFeedStore: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = true
    @Published var currentItemID: String?
    @Published var query = ""
    @Published var order: RedGifsOrder = .hot

    private var page = 1
    private var generation = 0
    private var didLoad = false

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    func setOrder(_ next: RedGifsOrder) async {
        guard next != order else { return }
        order = next
        await reload()
    }

    func submitSearch() async {
        await reload()
    }

    func reload() async {
        generation += 1
        let started = generation
        page = 1
        isLoading = true
        isLoadingMore = false
        errorMessage = nil
        currentItemID = nil
        hasMore = true
        items = []
        defer { if generation == started { isLoading = false } }
        await fetch(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        Task { await fetch(reset: false) }
    }

    func didChangeCurrentItem(_ id: String?) {
        guard let id = id, let index = items.firstIndex(where: { $0.id == id }) else { return }
        if index >= items.count - 3 {
            loadMore()
        }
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
            let result = try await RedGifsService.shared.feed(query: query, order: order, page: page)
            guard generation == started else { return }
            let mapped = result.gifs.compactMap { RedGifsSource.item(from: $0) }.filter { $0.kind == .video }
            guard !mapped.isEmpty else {
                hasMore = false
                if items.isEmpty {
                    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    errorMessage = trimmed.isEmpty
                        ? "No videos came back from RedGifs. Try again."
                        : "No RedGifs videos matched “\(trimmed)”."
                }
                return
            }
            let known = Set(items.map { $0.id })
            let fresh = mapped.filter { !known.contains($0.id) }
            guard !fresh.isEmpty else {
                hasMore = false
                if items.isEmpty { items = mapped }
                return
            }
            items.append(contentsOf: fresh)
            page += 1
            hasMore = result.hasMore && mapped.count >= 6
            if currentItemID == nil { currentItemID = items.first?.id }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            if items.isEmpty { errorMessage = error.localizedDescription }
        }
    }
}

/// Feed tab: RedGifs only. A full-screen vertical pager of RedGifs videos with
/// autoplay, mute, favorites, search and Hot / New / Top sorting.
@MainActor
struct RedGifsTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = RedGifsFeedStore()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                controls
                content
            }
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Feed")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: store.currentItemID) { _, newValue in
            store.didChangeCurrentItem(newValue)
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                TextField("Search RedGifs", text: $store.query)
                    .font(theme.font(size: 14))
                    .foregroundStyle(theme.palette.textPrimary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { Task { await store.submitSearch() } }
                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                        Task { await store.submitSearch() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.palette.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear RedGifs search")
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RedGifsOrder.allCases) { order in
                        ZChip(title: order.title, isSelected: store.order == order, icon: orderSymbol(order)) {
                            Task { await store.setOrder(order) }
                        }
                    }
                    Text("RedGifs only")
                        .font(theme.font(size: 11, weight: .semibold))
                        .foregroundStyle(theme.palette.textMuted)
                        .padding(.leading, 4)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func orderSymbol(_ order: RedGifsOrder) -> String {
        switch order {
        case .hot: return "flame.fill"
        case .fresh: return "clock.fill"
        case .top: return "arrow.up.circle.fill"
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            if store.isLoading {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LoadingStateView(message: "Loading RedGifs feed…")
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.errorMessage {
                ScrollView {
                    StateMessageView(
                        icon: "wifi.exclamationmark",
                        title: "RedGifs feed did not load",
                        message: error,
                        actionTitle: "Try again",
                        action: { Task { await store.reload() } },
                        isError: true
                    )
                    .padding(16)
                }
                .scrollIndicators(.hidden)
            } else {
                ScrollView {
                    StateMessageView(
                        icon: "flame.fill",
                        title: "No RedGifs videos",
                        message: "Try another search or sort.",
                        actionTitle: "Refresh",
                        action: { Task { await store.reload() } }
                    )
                    .padding(16)
                }
                .scrollIndicators(.hidden)
            }
        } else {
            feedList
        }
    }

    private var feedList: some View {
        GeometryReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(store.items) { item in
                        FeedCell(
                            item: item,
                            isActive: store.currentItemID == item.id,
                            isNeighbor: isNeighbor(item),
                            onProgress: { seconds, duration in
                                LibraryStore.shared.recordWatch(item, position: seconds, duration: duration)
                            }
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    if store.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView().tint(theme.palette.accent)
                            Spacer()
                        }
                        .frame(height: 56)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $store.currentItemID)
            .scrollIndicators(.hidden)
        }
    }

    private func isNeighbor(_ item: MediaItem) -> Bool {
        let currentIndex = store.items.firstIndex(where: { $0.id == store.currentItemID }) ?? 0
        guard let index = store.items.firstIndex(where: { $0.id == item.id }) else { return false }
        return index == currentIndex + 1
    }
}
