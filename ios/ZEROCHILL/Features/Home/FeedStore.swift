import Foundation
import Combine

/// Loads and paginates the five ShitTok feeds and remembers the saved position per feed.
/// - Chaos mixes the listing feeds of every enabled feed source.
/// - Straight, Gay, Trans and Groups use creator categories and their recent posts.
@MainActor
final class FeedStore: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = true
    @Published var currentItemID: String?
    @Published private(set) var feed: FeedKind

    private let registry: SourceRegistry
    private let defaults: UserDefaults
    private var nextPage = 1
    private var didRestore = false
    private var generation = 0

    init(feed: FeedKind = .chaos, registry: SourceRegistry = .shared, defaults: UserDefaults = .standard) {
        self.feed = feed
        self.registry = registry
        self.defaults = defaults
    }

    private var positionKey: String {
        "zc.feed.position.\(feed.rawValue)"
    }

    var savedItemID: String? {
        defaults.string(forKey: positionKey)
    }

    /// Switches the active feed, saving the visible position of the old feed first.
    func switchFeed(to newFeed: FeedKind) {
        guard feed != newFeed else { return }
        if let current = currentItemID {
            defaults.set(current, forKey: "zc.feed.position.\(feed.rawValue)")
        }
        feed = newFeed
        items = []
        nextPage = 1
        hasMore = true
        errorMessage = nil
        currentItemID = nil
        didRestore = false
        generation += 1
    }

    /// Saves the visible item for this feed and asks for more items near the end.
    func didChangeCurrentItem(_ id: String?) {
        guard let id = id else { return }
        defaults.set(id, forKey: positionKey)
        if let index = items.firstIndex(where: { $0.id == id }), index >= items.count - 4 {
            loadMore()
        }
    }

    func loadInitialIfNeeded() async {
        guard items.isEmpty, !isLoading else { return }
        await fetchPage(reset: true)
    }

    func reload() async {
        generation += 1
        items = []
        nextPage = 1
        hasMore = true
        errorMessage = nil
        currentItemID = nil
        didRestore = false
        await fetchPage(reset: true)
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        Task { await fetchPage(reset: false) }
    }

    /// Scrolls back to the saved item of this feed when it is in the loaded page.
    func restorePositionIfPossible() async {
        guard !didRestore else { return }
        didRestore = true
        guard let saved = savedItemID, items.contains(where: { $0.id == saved }) else { return }
        try? await Task.sleep(nanoseconds: 250_000_000)
        if items.contains(where: { $0.id == saved }) {
            currentItemID = saved
        }
    }

    // MARK: - Fetching

    private func fetchPage(reset: Bool) async {
        let startedGeneration = generation
        if reset {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        errorMessage = nil
        defer {
            if generation == startedGeneration {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let pageItems = try await fetchItems(page: nextPage)
            guard generation == startedGeneration else { return }
            if pageItems.isEmpty {
                hasMore = false
                if items.isEmpty { errorMessage = emptyMessage }
                return
            }
            let known = Set(items.map { $0.id })
            var fresh: [MediaItem] = []
            var added = known
            for item in pageItems where added.insert(item.id).inserted {
                fresh.append(item)
            }
            if fresh.isEmpty {
                hasMore = false
                if items.isEmpty { items = pageItems }
                return
            }
            items.append(contentsOf: fresh)
            nextPage += 1
            if pageItems.count < 6 { hasMore = false }
        } catch is CancellationError {
            return
        } catch {
            guard generation == startedGeneration else { return }
            if items.isEmpty {
                errorMessage = error.localizedDescription
            }
            Diagnostics.shared.record("feed", "\(feed.rawValue) page \(nextPage) failed: \(error.localizedDescription)")
        }
    }

    private var emptyMessage: String {
        if feed == .chaos {
            return "No feed items came back. Check your connection and try again."
        }
        return "No \(feed.title) items came back. This feed uses creator categories, so check your connection or try another feed."
    }

    private func fetchItems(page: Int) async throws -> [MediaItem] {
        if feed == .chaos {
            return try await fetchChaos(page: page)
        }
        return try await fetchCategory(page: page)
    }

    private func fetchChaos(page: Int) async throws -> [MediaItem] {
        let adapters = registry.enabledAdapters.filter { $0.capabilities.feeds }
        guard !adapters.isEmpty else {
            throw SourceError.empty("No enabled source provides feed listings.")
        }
        let kinds: [ListKind] = [.hot, .latest, .popular]
        var buckets: [[MediaItem]] = []
        var lastError: Error?
        for (offset, adapter) in adapters.enumerated() {
            if Task.isCancelled { return [] }
            let kind = kinds[((page - 1) + offset) % kinds.count]
            do {
                let result = try await adapter.listMedia(kind: kind, page: page)
                if !result.items.isEmpty {
                    buckets.append(result.items)
                }
            } catch let error as SourceError {
                if case .unsupported = error { continue }
                lastError = error
            } catch {
                lastError = error
            }
        }
        let mixed = roundRobin(buckets)
        if mixed.isEmpty, let error = lastError { throw error }
        // Group by creator so the same creator does not repeat back to back.
        var byCreator: [String: [MediaItem]] = [:]
        var order: [String] = []
        for item in mixed {
            let key = (item.creator ?? "~").lowercased()
            if byCreator[key] == nil {
                order.append(key)
                byCreator[key] = []
            }
            byCreator[key]?.append(item)
        }
        var result: [MediaItem] = []
        var progress = true
        while progress {
            progress = false
            for key in order {
                if var bucket = byCreator[key], !bucket.isEmpty {
                    result.append(bucket.removeFirst())
                    byCreator[key] = bucket
                    progress = true
                }
            }
        }
        return result
    }

    private func fetchCategory(page: Int) async throws -> [MediaItem] {
        let adapters = registry.enabledAdapters.filter { $0.capabilities.creatorSearch && $0.capabilities.galleries }
        guard !adapters.isEmpty else {
            throw SourceError.empty("This feed needs a source with creator categories. No enabled source provides one.")
        }
        var collected: [MediaItem] = []
        var lastError: Error?
        for adapter in adapters {
            if Task.isCancelled { return [] }
            do {
                let creatorsPage = try await adapter.categoryCreators(category: feed.categoryToken, page: page)
                if creatorsPage.items.isEmpty { continue }
                var postsByCreator: [[MediaItem]] = []
                for creator in creatorsPage.items.prefix(10) {
                    if Task.isCancelled { return [] }
                    do {
                        let mediaPage = try await adapter.creatorMedia(creator: creator, page: 1)
                        let videos = mediaPage.items.filter { $0.kind == .video }
                        if !videos.isEmpty {
                            postsByCreator.append(Array(videos.prefix(6)))
                        }
                    } catch {
                        continue
                    }
                }
                collected.append(contentsOf: roundRobin(postsByCreator))
            } catch let error as SourceError {
                if case .unsupported = error { continue }
                lastError = error
            } catch {
                lastError = error
            }
        }
        if collected.isEmpty, let error = lastError { throw error }
        return collected
    }

    private func roundRobin(_ groups: [[MediaItem]]) -> [MediaItem] {
        var queues = groups
        var result: [MediaItem] = []
        var progress = true
        while progress {
            progress = false
            for index in queues.indices {
                if !queues[index].isEmpty {
                    result.append(queues[index].removeFirst())
                    progress = true
                }
            }
        }
        return result
    }
}
