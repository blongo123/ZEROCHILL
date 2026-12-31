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

    private struct FeedLoadResult: Sendable {
        let items: [MediaItem]
        let error: SourceError?
    }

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
        isLoading = false
        isLoadingMore = false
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
        isLoading = false
        isLoadingMore = false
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
        // All feed sources load at the same time so one slow source does not hold the page.
        var bucketsByIndex: [Int: [MediaItem]] = [:]
        var errorsByIndex: [Int: SourceError] = [:]
        await withTaskGroup(of: (Int, FeedLoadResult).self) { group in
            for (offset, adapter) in adapters.enumerated() {
                let kind = kinds[((page - 1) + offset) % kinds.count]
                let name = adapter.displayName
                group.addTask {
                    let loaded = await FeedStore.withTimeout(
                        12,
                        fallback: FeedLoadResult(items: [], error: .network("\(name) took too long to answer."))
                    ) {
                        await FeedStore.loadList(adapter: adapter, kind: kind, page: page)
                    }
                    return (offset, loaded)
                }
            }
            for await result in group {
                if !result.1.items.isEmpty { bucketsByIndex[result.0] = result.1.items }
                if let error = result.1.error { errorsByIndex[result.0] = error }
            }
        }
        var buckets: [[MediaItem]] = []
        for index in adapters.indices {
            if let items = bucketsByIndex[index] { buckets.append(items) }
        }
        let mixed = FeedStore.roundRobin(buckets)
        if mixed.isEmpty, let error = errorsByIndex.values.first { throw error }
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
        let token = feed.categoryToken
        // Category creators and their first pages load at the same time.
        var results: [Int: [MediaItem]] = [:]
        var errors: [Int: SourceError] = [:]
        await withTaskGroup(of: (Int, FeedLoadResult).self) { group in
            for (index, adapter) in adapters.enumerated() {
                let name = adapter.displayName
                group.addTask {
                    let loaded = await FeedStore.withTimeout(
                        14,
                        fallback: FeedLoadResult(items: [], error: .network("\(name) took too long to answer."))
                    ) {
                        await FeedStore.loadCategoryPosts(adapter: adapter, token: token, page: page)
                    }
                    return (index, loaded)
                }
            }
            for await result in group {
                if !result.1.items.isEmpty { results[result.0] = result.1.items }
                if let error = result.1.error { errors[result.0] = error }
            }
        }
        var collected: [MediaItem] = []
        for index in adapters.indices {
            if let items = results[index] { collected.append(contentsOf: items) }
        }
        if collected.isEmpty, let error = errors.values.first { throw error }
        return collected
    }

    private nonisolated static func withTimeout(
        _ seconds: Double,
        fallback: FeedLoadResult,
        _ operation: @escaping @Sendable () async -> FeedLoadResult
    ) async -> FeedLoadResult {
        await withTaskGroup(of: FeedLoadResult.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return fallback
            }
            let first = await group.next() ?? fallback
            group.cancelAll()
            return first
        }
    }

    private nonisolated static func loadList(adapter: SourceAdapter, kind: ListKind, page: Int) async -> FeedLoadResult {
        do {
            let result = try await adapter.listMedia(kind: kind, page: page)
            return FeedLoadResult(items: result.items, error: nil)
        } catch let error as SourceError {
            if case .unsupported = error { return FeedLoadResult(items: [], error: nil) }
            return FeedLoadResult(items: [], error: error)
        } catch {
            return FeedLoadResult(items: [], error: .network(error.localizedDescription))
        }
    }

    private nonisolated static func loadCategoryPosts(adapter: SourceAdapter, token: String, page: Int) async -> FeedLoadResult {
        do {
            let creatorsPage = try await adapter.categoryCreators(category: token, page: page)
            if creatorsPage.items.isEmpty { return FeedLoadResult(items: [], error: nil) }
            let creators = Array(creatorsPage.items.prefix(12))
            var postsByIndex: [Int: [MediaItem]] = [:]
            await withTaskGroup(of: (Int, [MediaItem]).self) { group in
                for (index, creator) in creators.enumerated() {
                    group.addTask {
                        let mediaPage = try? await adapter.creatorMedia(creator: creator, page: 1)
                        // Include images, videos and audio from each creator.
                        return (index, Array((mediaPage?.items ?? []).prefix(8)))
                    }
                }
                for await result in group {
                    if !result.1.isEmpty { postsByIndex[result.0] = result.1 }
                }
            }
            var postsByCreator: [[MediaItem]] = []
            for index in creators.indices {
                if let posts = postsByIndex[index] { postsByCreator.append(posts) }
            }
            return FeedLoadResult(items: FeedStore.roundRobin(postsByCreator), error: nil)
        } catch let error as SourceError {
            if case .unsupported = error { return FeedLoadResult(items: [], error: nil) }
            return FeedLoadResult(items: [], error: error)
        } catch {
            return FeedLoadResult(items: [], error: .network(error.localizedDescription))
        }
    }

    private nonisolated static func roundRobin(_ groups: [[MediaItem]]) -> [MediaItem] {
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
