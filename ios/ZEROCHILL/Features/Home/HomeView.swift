import SwiftUI

/// Home tab with the five ShitTok feeds: Chaos, Straight, Gay, Trans and Groups.
/// Each feed is a vertical pager with preload of the next item and its own saved position.
@MainActor
struct HomeTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = FeedStore(feed: .chaos)
    @State private var feed: FeedKind = .chaos
    @State private var didLoadInitialFeed = false

    var body: some View {
        NavigationStack {
            ZStack {
                theme.palette.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    feedPicker
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                        .padding(.bottom, 8)
                    content
                }
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            if !didLoadInitialFeed {
                didLoadInitialFeed = true
                let saved = FeedKind(rawValue: settings.activeFeed) ?? .chaos
                if saved != feed {
                    feed = saved
                }
            }
        }
        .task(id: feed) {
            store.switchFeed(to: feed)
            await store.loadInitialIfNeeded()
            await store.restorePositionIfPossible()
        }
        .onChange(of: feed) { _, newValue in
            settings.activeFeed = newValue.rawValue
        }
        .onChange(of: store.currentItemID) { _, newValue in
            store.didChangeCurrentItem(newValue)
        }
    }

    private var feedPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FeedKind.allCases) { kind in
                    ZChip(title: kind.title, isSelected: feed == kind, icon: kind.symbol) {
                        guard feed != kind else { return }
                        feed = kind
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            if store.isLoading {
                VStack {
                    Spacer(minLength: 0)
                    LoadingStateView(message: "Loading \(feed.title) feed…")
                    Spacer(minLength: 0)
                }
            } else if let error = store.errorMessage {
                ScrollView {
                    StateMessageView(
                        icon: "wifi.exclamationmark",
                        title: "\(feed.title) feed did not load",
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
                        icon: feed.symbol,
                        title: "\(feed.title) feed is empty",
                        message: "Refresh the feed or try another one.",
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
