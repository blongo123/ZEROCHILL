import Foundation
import Combine

/// Paged posts for one creator, loaded from every active source the creator
/// was found on. All source pages are collected once, filtered and sorted as
/// one list, then split into fixed pages. Sorting (video length, newest,
/// popular, attachments, ...) and filters therefore continue in the same
/// order across pages instead of restarting on each page.
@MainActor
final class CreatorPostsStore: ObservableObject {
    static let pageSize = 50
    private static let maxPagesPerSource = 200
    private static let maxDurationProbes = 80

    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var page = 1
    @Published private(set) var totalPages = 1
    @Published private(set) var total: Int?
    @Published private(set) var hasMore = false
    @Published private(set) var tagCounts: [String: Int] = [:]
    @Published private(set) var tagNames: [String: String] = [:]
    @Published private(set) var seenPostCount = 0
    @Published private(set) var seenVideoCount = 0
    @Published private(set) var seenImageCount = 0

    let creator: CreatorItem
    private let registry: SourceRegistry
    private var currentRequest = PostRequest()
    private var hasLoaded = false
    private var didResolveSources = false
    private var didFetchTagOptions = false
    private var generation = 0
    private var seenPostIDs = Set<String>()
    private var matchedPosts: [MediaPost] = []
    private var pools: [String: SourcePool] = [:]
    private var optionTagNames: [String: String] = [:]
    private var states: [SourceState] = []

    private struct SourceState {
        let adapter: SourceAdapter
        let creator: CreatorItem
    }

    private struct SourcePool {
        let posts: [MediaPost]
        let error: String?
    }

    private struct PoolResult: Sendable {
        let key: String
        let posts: [MediaPost]
        let error: String?
    }

    private struct PoolPage: Sendable {
        let page: Int
        let posts: [MediaPost]
        let hasMore: Bool
        let total: Int?
        let error: String?
    }

    init(creator: CreatorItem, registry: SourceRegistry = .shared) {
        self.creator = creator
        self.registry = registry
        self.states = CreatorPostsStore.buildStates(creator: creator, registry: registry)
    }

    var sourceNames: [String] {
        states.map { $0.adapter.displayName }
    }

    var sourceIDs: [String] {
        states.map { $0.adapter.id }
    }

    /// Fixed number of posts on each page of the merged, sorted list.
    var pageCapacity: Int { CreatorPostsStore.pageSize }

    /// Every tag seen in the loaded posts (plus source-provided tag names), most used first.
    var tagList: [CreatorTagCount] {
        tagCounts.keys.compactMap { key -> CreatorTagCount? in
            guard let name = tagNames[key], !name.isEmpty else { return nil }
            return CreatorTagCount(id: key, tag: name, count: tagCounts[key] ?? 0)
        }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
        }
    }

    func headers(for post: MediaPost) -> [String: String] {
        states.first(where: { $0.adapter.id == post.sourceID })?.adapter.imageHeaders ?? [:]
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await fetch(request: currentRequest)
    }

    /// Applies new search/filter/sort/tag values. Only missing source pools are
    /// loaded; when every pool is ready the list is filtered and sorted locally.
    func apply(request newRequest: PostRequest) async {
        var normalized = newRequest
        normalized.page = max(1, normalized.page)
        if hasLoaded && normalized == currentRequest && !posts.isEmpty { return }
        currentRequest = normalized
        if hasLoaded && missingPoolStates(for: normalized).isEmpty {
            // Every needed pool is in memory: discard any older pool load and
            // filter, sort and page the list locally without a spinner.
            generation += 1
            isLoading = false
            errorMessage = nil
            recompute(page: normalized.page)
            return
        }
        await fetch(request: normalized)
    }

    /// Shows another page of the already sorted list. The order never restarts.
    func goTo(page number: Int) async {
        guard hasLoaded, !isLoading else { return }
        recompute(page: number)
    }

    func reload() async {
        hasLoaded = false
        didResolveSources = false
        pools = [:]
        optionTagNames = [:]
        didFetchTagOptions = false
        tagCounts = [:]
        tagNames = [:]
        seenPostIDs = []
        seenPostCount = 0
        seenVideoCount = 0
        seenImageCount = 0
        total = nil
        totalPages = 1
        page = 1
        await fetch(request: currentRequest)
    }

    /// Reloads when the user turns sources on or off.
    func sourcesDidChange() async {
        let rebuilt = buildStates()
        guard rebuilt.map({ $0.adapter.id }) != states.map({ $0.adapter.id }) else { return }
        generation += 1
        states = rebuilt
        hasLoaded = false
        didResolveSources = false
        didFetchTagOptions = false
        posts = []
        matchedPosts = []
        total = nil
        totalPages = 1
        hasMore = false
        page = 1
        await fetch(request: currentRequest)
    }

    // MARK: - Loading

    private func buildStates() -> [SourceState] {
        CreatorPostsStore.buildStates(creator: creator, registry: registry)
    }

    private static func buildStates(creator: CreatorItem, registry: SourceRegistry) -> [SourceState] {
        var built: [SourceState] = []
        for variant in creator.sourceVariants {
            if let adapter = registry.visibleAdapter(id: variant.sourceID) {
                built.append(SourceState(adapter: adapter, creator: variant))
            }
        }
        return built
    }

    private nonisolated static func wantedTag(_ request: PostRequest) -> String {
        PostText.tagKey(request.tag ?? "")
    }

    /// Pool key for a source. Only sources that filter by tag themselves get
    /// the tag in their key; other sources load one unfiltered pool.
    private nonisolated static func poolKey(adapter: SourceAdapter, tag: String) -> String {
        let serverTag = adapter.handlesTagFilterServerSide ? PostText.tagKey(tag) : ""
        return adapter.id + "|" + serverTag
    }

    private func missingPoolStates(for request: PostRequest) -> [SourceState] {
        let tag = CreatorPostsStore.wantedTag(request)
        return states.filter { pools[CreatorPostsStore.poolKey(adapter: $0.adapter, tag: tag)] == nil }
    }

    private func statesErrorMessage() -> String {
        if creator.sourceVariants.isEmpty {
            return "The source for this creator is not available."
        }
        return "All sources for this creator are turned off. Turn one on in Sources."
    }

    private func fetch(request: PostRequest) async {
        generation += 1
        let started = generation
        isLoading = true
        errorMessage = nil
        if !didResolveSources {
            didResolveSources = true
            let resolved = await resolveStates(from: states)
            guard generation == started, !Task.isCancelled else {
                didResolveSources = false
                return
            }
            states = resolved
        }
        guard !states.isEmpty else {
            errorMessage = statesErrorMessage()
            posts = []
            matchedPosts = []
            total = nil
            totalPages = 1
            hasMore = false
            isLoading = false
            hasLoaded = true
            return
        }
        defer { if generation == started { isLoading = false } }

        let jobs = states
        let tag = CreatorPostsStore.wantedTag(request)
        var missing: [(state: SourceState, key: String, serverTag: String?)] = []
        for state in jobs {
            let key = CreatorPostsStore.poolKey(adapter: state.adapter, tag: tag)
            if pools[key] == nil {
                let serverTag: String? = (state.adapter.handlesTagFilterServerSide && !tag.isEmpty) ? tag : nil
                missing.append((state, key, serverTag))
            }
        }

        if !missing.isEmpty {
            var results: [PoolResult] = []
            await withTaskGroup(of: PoolResult.self) { group in
                for item in missing {
                    let adapter = item.state.adapter
                    let creator = item.state.creator
                    let key = item.key
                    let serverTag = item.serverTag
                    group.addTask {
                        await CreatorPostsStore.loadPool(
                            adapter: adapter,
                            creator: creator,
                            key: key,
                            serverTag: serverTag
                        )
                    }
                }
                for await result in group { results.append(result) }
            }
            guard generation == started, !Task.isCancelled else { return }
            for result in results {
                pools[result.key] = SourcePool(posts: result.posts, error: result.error)
            }
        }

        rebuildStats()
        recompute(page: request.page)

        let activePools = jobs.compactMap { pools[CreatorPostsStore.poolKey(adapter: $0.adapter, tag: tag)] }
        let errors = activePools.compactMap { $0.error }
        if matchedPosts.isEmpty, errors.count >= jobs.count, let last = errors.last {
            errorMessage = last
        }
        hasLoaded = true

        // Tag names offered by the source itself (for example LeakGallery tags).
        if !didFetchTagOptions, request.page == 1, request.normalizedQuery.isEmpty {
            didFetchTagOptions = true
            var names: [String: String] = [:]
            for state in jobs {
                guard let options = try? await state.adapter.creatorTagOptions(creator: state.creator) else { continue }
                guard generation == started else { return }
                for option in options {
                    let key = PostText.tagKey(option)
                    guard !key.isEmpty, names[key] == nil else { continue }
                    names[key] = option
                }
            }
            guard generation == started else { return }
            for (key, name) in names where optionTagNames[key] == nil {
                optionTagNames[key] = name
            }
            for (key, name) in optionTagNames {
                if tagNames[key] == nil { tagNames[key] = name }
                if tagCounts[key] == nil { tagCounts[key] = 0 }
            }
        }
    }

    /// Finds the same creator on every other active source, so a creator page
    /// loads posts from Pawchive, OnlyHaven, LeakGallery and CoomerFans instead
    /// of only the source the creator was opened from.
    private func resolveStates(from existing: [SourceState]) async -> [SourceState] {
        var result = existing
        var queries: [String] = []
        let rawQueries: [String?] = [creator.handle, creator.name]
        for raw in rawQueries {
            guard let raw = raw else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }
            if !queries.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                queries.append(trimmed)
            }
        }
        if queries.isEmpty {
            for source in creator.allSources {
                let parts = URL(string: source.pageURL)?.pathComponents.filter { $0 != "/" && !$0.isEmpty } ?? []
                if let last = parts.last, last.count >= 2, !queries.contains(last) {
                    queries.append(last)
                }
            }
        }
        queries = Array(queries.prefix(2))
        guard !queries.isEmpty else { return result }

        let candidates = creator.matchKeys
        guard !candidates.isEmpty else { return result }
        let covered = Set(existing.map { $0.adapter.id })
        let adapters = registry.enabledAdapters.filter {
            $0.capabilities.creatorSearch && $0.capabilities.galleries && !covered.contains($0.id)
        }
        guard !adapters.isEmpty else { return result }

        let found: [(Int, CreatorItem)] = await withTaskGroup(of: (Int, CreatorItem?).self) { group in
            for (index, adapter) in adapters.enumerated() {
                let searchQueries = queries
                group.addTask {
                    for query in searchQueries {
                        if Task.isCancelled { break }
                        guard let page = try? await adapter.searchCreators(query: query, page: 1) else { continue }
                        for item in page.items {
                            let keys = CreatorItem.matchingKeys(for: item)
                            if !keys.isDisjoint(with: candidates) {
                                return (index, item)
                            }
                        }
                    }
                    return (index, nil)
                }
            }
            var collected: [(Int, CreatorItem)] = []
            for await (index, item) in group {
                if let item = item { collected.append((index, item)) }
            }
            return collected
        }
        guard !Task.isCancelled else { return result }
        for (index, item) in found.sorted(by: { $0.0 < $1.0 }) {
            guard adapters.indices.contains(index) else { continue }
            let adapter = adapters[index]
            guard !result.contains(where: { $0.adapter.id == adapter.id }) else { continue }
            result.append(SourceState(adapter: adapter, creator: item))
        }
        return result
    }

    /// Fetches every page of one source for the pool. Pages run in small
    /// batches when the source allows it; the result is always in page order.
    private nonisolated static func loadPool(
        adapter: SourceAdapter,
        creator: CreatorItem,
        key: String,
        serverTag: String?
    ) async -> PoolResult {
        let perPage = max(1, adapter.postsPerPage)
        let batch = max(1, adapter.pageLoadConcurrency)
        var collected: [MediaPost] = []
        var seen = Set<String>()
        var errorMessage: String?

        func add(_ posts: [MediaPost]) {
            for post in posts where seen.insert(post.id).inserted {
                collected.append(post)
            }
        }

        let firstBatch = await fetchPoolPages(adapter: adapter, creator: creator, tag: serverTag, pages: [1])
        guard let first = firstBatch.first else {
            return PoolResult(key: key, posts: [], error: nil)
        }
        if let error = first.error {
            return PoolResult(key: key, posts: [], error: error)
        }
        add(first.posts)

        if let total = first.total, total > 0 {
            // The source told us how many posts exist: fetch the remaining pages.
            let pageCount = min(maxPagesPerSource, max(1, Int(ceil(Double(total) / Double(perPage)))))
            var next = 2
            while next <= pageCount {
                if Task.isCancelled { break }
                let end = min(next + batch - 1, pageCount)
                let pages = Array(next...end)
                let fetched = await fetchPoolPages(adapter: adapter, creator: creator, tag: serverTag, pages: pages)
                var failed = false
                var gotAny = false
                for entry in fetched {
                    if let error = entry.error {
                        errorMessage = error
                        failed = true
                    }
                    if !entry.posts.isEmpty { gotAny = true }
                    add(entry.posts)
                }
                if failed || !gotAny { break }
                next = end + 1
            }
        } else if first.hasMore, !first.posts.isEmpty {
            // No total: fetch waves of pages until a page reports the end.
            var next = 2
            while next <= maxPagesPerSource {
                if Task.isCancelled { break }
                let end = min(next + batch - 1, maxPagesPerSource)
                let pages = Array(next...end)
                let fetched = await fetchPoolPages(adapter: adapter, creator: creator, tag: serverTag, pages: pages)
                var stop = false
                var failed = false
                for entry in fetched {
                    if let error = entry.error {
                        errorMessage = error
                        failed = true
                    }
                    add(entry.posts)
                    if !entry.hasMore || entry.posts.isEmpty { stop = true }
                }
                if stop || failed { break }
                next = end + 1
            }
        }
        if Task.isCancelled {
            return PoolResult(key: key, posts: [], error: nil)
        }
        var enriched = await adapter.enrichPosts(collected)
        enriched = await enrichDurations(posts: enriched, adapter: adapter)
        if Task.isCancelled {
            return PoolResult(key: key, posts: [], error: nil)
        }
        return PoolResult(key: key, posts: enriched, error: errorMessage)
    }

    /// Reads video lengths from the stream for videos whose source does not
    /// report one. Only a limited number of videos per source are probed.
    private nonisolated static func enrichDurations(
        posts: [MediaPost],
        adapter: SourceAdapter
    ) async -> [MediaPost] {
        var indexes: [Int] = []
        for (index, post) in posts.enumerated() where post.hasVideo && (post.durationSeconds ?? 0) <= 0 {
            indexes.append(index)
            if indexes.count >= maxDurationProbes { break }
        }
        guard !indexes.isEmpty else { return posts }
        var result = posts
        var cursor = 0
        let concurrency = 8
        let started = Date()
        let budget: TimeInterval = 12
        while cursor < indexes.count {
            if Task.isCancelled { break }
            if Date().timeIntervalSince(started) > budget { break }
            let batch = Array(indexes[cursor..<min(cursor + concurrency, indexes.count)])
            cursor += batch.count
            await withTaskGroup(of: (Int, Double?).self) { group in
                for index in batch {
                    let post = posts[index]
                    group.addTask {
                        let value = await MediaDurationProbe.shared.duration(for: post, adapter: adapter)
                        return (index, value)
                    }
                }
                for await (index, value) in group {
                    guard let value = value, value > 0, result.indices.contains(index) else { continue }
                    var post = result[index]
                    post.durationSeconds = value
                    for mediaIndex in post.media.indices where post.media[mediaIndex].isVideoVisual && (post.media[mediaIndex].durationSeconds ?? 0) <= 0 {
                        post.media[mediaIndex].durationSeconds = value
                    }
                    result[index] = post
                }
            }
        }
        return result
    }

    private nonisolated static func fetchPoolPages(
        adapter: SourceAdapter,
        creator: CreatorItem,
        tag: String?,
        pages: [Int]
    ) async -> [PoolPage] {
        return await withTaskGroup(of: PoolPage.self) { group in
            for number in pages {
                group.addTask {
                    let request = PostRequest(page: number, tag: tag)
                    do {
                        let result = try await adapter.creatorPosts(creator: creator, request: request)
                        return PoolPage(
                            page: number,
                            posts: result.posts,
                            hasMore: result.hasMore,
                            total: result.total,
                            error: nil
                        )
                    } catch let error as SourceError {
                        if case .unsupported = error {
                            return PoolPage(page: number, posts: [], hasMore: false, total: nil, error: nil)
                        }
                        if case .disabled = error {
                            return PoolPage(page: number, posts: [], hasMore: false, total: nil, error: nil)
                        }
                        return PoolPage(
                            page: number,
                            posts: [],
                            hasMore: false,
                            total: nil,
                            error: "\(adapter.displayName): \(error.localizedDescription)"
                        )
                    } catch is CancellationError {
                        return PoolPage(page: number, posts: [], hasMore: false, total: nil, error: nil)
                    } catch {
                        return PoolPage(
                            page: number,
                            posts: [],
                            hasMore: false,
                            total: nil,
                            error: "\(adapter.displayName): \(error.localizedDescription)"
                        )
                    }
                }
            }
            var list: [PoolPage] = []
            for await entry in group { list.append(entry) }
            return list.sorted { $0.page < $1.page }
        }
    }

    // MARK: - Filtering, sorting and local paging

    private func rebuildStats() {
        let tag = CreatorPostsStore.wantedTag(currentRequest)
        seenPostIDs = []
        seenPostCount = 0
        seenVideoCount = 0
        seenImageCount = 0
        tagCounts = [:]
        tagNames = optionTagNames
        var combined: [MediaPost] = []
        for state in states {
            let plainKey = CreatorPostsStore.poolKey(adapter: state.adapter, tag: "")
            let activeKey = CreatorPostsStore.poolKey(adapter: state.adapter, tag: tag)
            guard let pool = pools[plainKey] ?? pools[activeKey] else { continue }
            combined.append(contentsOf: pool.posts)
        }
        for post in PostIdentity.deduplicated(combined) {
            guard seenPostIDs.insert(post.id).inserted else { continue }
            seenPostCount += 1
            if post.hasVideo { seenVideoCount += 1 }
            if post.hasImage { seenImageCount += 1 }
            for rawTag in post.allTags {
                let key = PostText.tagKey(rawTag)
                guard !key.isEmpty else { continue }
                var display = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                while display.hasPrefix("#") { display.removeFirst() }
                if tagNames[key] == nil { tagNames[key] = display }
                tagCounts[key, default: 0] += 1
            }
        }
    }

    private func recompute(page requestedPage: Int) {
        let tag = CreatorPostsStore.wantedTag(currentRequest)
        var serverTagged = Set<String>()
        if !tag.isEmpty {
            for state in states where state.adapter.handlesTagFilterServerSide {
                serverTagged.insert(state.adapter.id)
            }
        }
        var combined: [MediaPost] = []
        for state in states {
            let key = CreatorPostsStore.poolKey(adapter: state.adapter, tag: tag)
            guard let pool = pools[key] else { continue }
            combined.append(contentsOf: pool.posts)
        }
        let unique = PostIdentity.deduplicated(combined)
        let filtered = unique.filter { post in
            PostQuery.matches(
                post,
                request: currentRequest,
                serverTagsHandled: serverTagged.contains(post.sourceID)
            )
        }
        matchedPosts = PostQuery.sort(filtered, by: currentRequest.sort)
        let size = CreatorPostsStore.pageSize
        let pages = max(1, Int(ceil(Double(matchedPosts.count) / Double(size))))
        let safePage = min(max(1, requestedPage), pages)
        page = safePage
        totalPages = pages
        total = matchedPosts.count
        hasMore = safePage < pages
        let start = (safePage - 1) * size
        if start < matchedPosts.count {
            posts = Array(matchedPosts[start..<min(start + size, matchedPosts.count)])
        } else {
            posts = []
        }
    }
}
