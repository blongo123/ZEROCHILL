import Foundation
import Combine

/// Merged results from every enabled source.
struct SpotlightResults {
    var creators: [CreatorItem] = []
    var media: [MediaItem] = []
    var links: [MediaItem] = []
    var errors: [String] = []

    var total: Int {
        creators.count + media.count + links.count
    }

    var isEmpty: Bool {
        total == 0
    }
}

private struct SpotlightPage {
    var creators: [CreatorItem] = []
    var media: [MediaItem] = []
    var links: [MediaItem] = []
    var errors: [String] = []
    var hasMore = false

    var isEmpty: Bool {
        creators.isEmpty && media.isEmpty && links.isEmpty
    }
}

private enum SpotlightOutcome: Sendable {
    case creators([CreatorItem], Bool)
    case media([MediaItem], Bool)
    case links([MediaItem], Bool)
    case skipped
    case failure(String)
}

/// Spotlight: one search box over all working sources. Creators, media and pasted links
/// are fetched in parallel, merged and labelled with their source.
@MainActor
final class SpotlightStore: ObservableObject {
    @Published var query = ""
    @Published private(set) var results = SpotlightResults()
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var searchedQuery = ""
    @Published private(set) var recent: [RecentSearch] = []

    private let registry: SourceRegistry
    private var page = 1
    private var generation = 0
    private var searchTask: Task<Void, Never>?

    init(registry: SourceRegistry = .shared) {
        self.registry = registry
    }

    // MARK: - Recent searches

    func loadRecent() {
        recent = LibraryStore.shared.recentSearches(limit: 12)
    }

    func removeRecent(_ search: RecentSearch) {
        LibraryStore.shared.removeSearch(search)
        loadRecent()
    }

    func clearRecent() {
        LibraryStore.shared.clearSearches()
        loadRecent()
    }

    // MARK: - Search

    /// Debounced search while typing. Clears results when the field is emptied.
    func scheduleSearch(for text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            generation += 1
            results = SpotlightResults()
            searchedQuery = ""
            isLoading = false
            isLoadingMore = false
            hasMore = false
            loadRecent()
            return
        }
        guard trimmed.count >= 2 else { return }
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await self?.searchNew(query: trimmed)
        }
    }

    func searchNew(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        generation += 1
        let started = generation
        page = 1
        searchedQuery = trimmed
        isLoading = true
        isLoadingMore = false
        hasMore = false
        results = SpotlightResults()
        defer {
            if generation == started { isLoading = false }
        }
        let outcome = await fetchPage(query: trimmed, page: 1)
        guard generation == started else { return }
        results = SpotlightResults(
            creators: outcome.creators,
            media: outcome.media,
            links: outcome.links,
            errors: outcome.errors
        )
        hasMore = outcome.hasMore
        if !outcome.isEmpty {
            LibraryStore.shared.recordSearch(trimmed)
            loadRecent()
        }
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, hasMore, !searchedQuery.isEmpty else { return }
        let query = searchedQuery
        let next = page + 1
        let started = generation
        isLoadingMore = true
        Task {
            defer {
                if generation == started { isLoadingMore = false }
            }
            let outcome = await fetchPage(query: query, page: next)
            guard generation == started else { return }
            page = next
            append(outcome, query: query)
            hasMore = outcome.hasMore
        }
    }

    private func append(_ outcome: SpotlightPage, query: String) {
        results.creators = CreatorItem.mergedList(results.creators + outcome.creators)
        for item in outcome.media where !results.media.contains(where: { $0.id == item.id }) {
            results.media.append(item)
        }
        for item in outcome.links where !results.links.contains(where: { $0.id == item.id }) {
            results.links.append(item)
        }
        let knownErrors = Set(results.errors)
        for error in outcome.errors where !knownErrors.contains(error) {
            results.errors.append(error)
        }
    }

    // MARK: - Fetching

    private func fetchPage(query: String, page: Int) async -> SpotlightPage {
        let adapters = registry.enabledAdapters
        let lowered = query.lowercased()
        let looksLikeURL = lowered.hasPrefix("http://") || lowered.hasPrefix("https://")
        let order = Dictionary(uniqueKeysWithValues: adapters.enumerated().map { ($1.id, $0) })

        var outcome = SpotlightPage()
        await withTaskGroup(of: SpotlightOutcome.self) { group in
            for adapter in adapters {
                if looksLikeURL && adapter.capabilities.links {
                    group.addTask {
                        await SpotlightStore.fetchLinks(adapter: adapter, url: query, page: page)
                    }
                }
                if adapter.capabilities.creatorSearch {
                    group.addTask {
                        await SpotlightStore.fetchCreators(adapter: adapter, query: query, page: page)
                    }
                }
                if adapter.capabilities.mediaSearch {
                    group.addTask {
                        await SpotlightStore.fetchMedia(adapter: adapter, query: query, page: page)
                    }
                }
            }
            for await result in group {
                switch result {
                case .creators(let items, let more):
                    for item in items where !outcome.creators.contains(where: { $0.id == item.id }) {
                        outcome.creators.append(item)
                    }
                    outcome.hasMore = outcome.hasMore || more
                case .media(let items, let more):
                    outcome.media.append(contentsOf: items)
                    outcome.hasMore = outcome.hasMore || more
                case .links(let items, let more):
                    outcome.links.append(contentsOf: items)
                    outcome.hasMore = outcome.hasMore || more
                case .skipped:
                    break
                case .failure(let message):
                    outcome.errors.append(message)
                }
            }
        }

        // One entry per person: same-name results from every source are merged
        // into one creator that keeps all of its media sources.
        let sortedCreators = SpotlightStore.stableSort(outcome.creators, order: order) { $0.sourceID }
        outcome.creators = CreatorItem.mergedList(sortedCreators)
        outcome.media = SpotlightStore.stableSort(outcome.media, order: order) { $0.sourceID }
        outcome.links = SpotlightStore.stableSort(outcome.links, order: order) { $0.sourceID }
        return outcome
    }

    /// Caps how long one source can hold up the merged search results.
    private nonisolated static func runWithTimeout(
        _ seconds: Double,
        timeoutMessage: String,
        _ operation: @escaping @Sendable () async -> SpotlightOutcome
    ) async -> SpotlightOutcome {
        await withTaskGroup(of: SpotlightOutcome.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return .failure(timeoutMessage)
            }
            let first = await group.next() ?? .skipped
            group.cancelAll()
            return first
        }
    }

    private nonisolated static func fetchCreators(adapter: SourceAdapter, query: String, page: Int) async -> SpotlightOutcome {
        await runWithTimeout(8, timeoutMessage: "\(adapter.displayName): took too long to answer.") {
            await fetchCreatorsNow(adapter: adapter, query: query, page: page)
        }
    }

    private nonisolated static func fetchCreatorsNow(adapter: SourceAdapter, query: String, page: Int) async -> SpotlightOutcome {
        do {
            let result = try await adapter.searchCreators(query: query, page: page)
            return .creators(result.items, result.hasMore)
        } catch let error as SourceError {
            if case .unsupported = error { return .skipped }
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        } catch is CancellationError {
            return .skipped
        } catch {
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        }
    }

    private nonisolated static func fetchMedia(adapter: SourceAdapter, query: String, page: Int) async -> SpotlightOutcome {
        await runWithTimeout(8, timeoutMessage: "\(adapter.displayName): took too long to answer.") {
            await fetchMediaNow(adapter: adapter, query: query, page: page)
        }
    }

    private nonisolated static func fetchMediaNow(adapter: SourceAdapter, query: String, page: Int) async -> SpotlightOutcome {
        do {
            let result = try await adapter.searchMedia(query: query, page: page)
            return .media(result.items, result.hasMore)
        } catch let error as SourceError {
            if case .unsupported = error { return .skipped }
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        } catch is CancellationError {
            return .skipped
        } catch {
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        }
    }

    private nonisolated static func fetchLinks(adapter: SourceAdapter, url: String, page: Int) async -> SpotlightOutcome {
        await runWithTimeout(8, timeoutMessage: "\(adapter.displayName): took too long to answer.") {
            await fetchLinksNow(adapter: adapter, url: url, page: page)
        }
    }

    private nonisolated static func fetchLinksNow(adapter: SourceAdapter, url: String, page: Int) async -> SpotlightOutcome {
        do {
            let result = try await adapter.fetchLink(url, page: page)
            return .links(result.items, result.hasMore)
        } catch let error as SourceError {
            if case .unsupported = error { return .skipped }
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        } catch is CancellationError {
            return .skipped
        } catch {
            return .failure("\(adapter.displayName): \(error.localizedDescription)")
        }
    }

    /// Sorts items by source order and keeps the original order inside each source.
    private nonisolated static func stableSort<T>(_ items: [T], order: [String: Int], source: (T) -> String) -> [T] {
        items.enumerated()
            .sorted { lhs, rhs in
                let l = order[source(lhs.element)] ?? Int.max
                let r = order[source(rhs.element)] ?? Int.max
                if l != r { return l < r }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
    }
}
