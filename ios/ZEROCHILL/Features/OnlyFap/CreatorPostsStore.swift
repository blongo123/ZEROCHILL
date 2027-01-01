import Foundation
import Combine

/// Paged posts for one creator, loaded from every active source the creator
/// was found on. The first page of each source is shown as soon as it arrives
/// and the remaining pages fill in through a bounded background task. All
/// loaded posts are filtered and sorted as one list, then split into fixed
/// pages. Sorting (video length, newest, popular, attachments, ...) and
/// filters therefore continue in the same order across pages instead of
/// restarting on each page.
@MainActor
final class CreatorPostsStore: ObservableObject {
    static let pageSize = 50
    private static let maxDurationProbes = 80
    private static let resolveBudget: TimeInterval = 6
    private static let firstPageBudget: TimeInterval = 18
    private static let fillBudget: TimeInterval = 40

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
    private let creatorKey: String
    private let registry: SourceRegistry
    private var currentRequest = PostRequest()
    private var hasLoaded = false
    private var didResolveSources = false
    private var didFetchTagOptions = false
    private var generation = 0
    private var fillEpoch = 0
    private var seenPostIDs = Set<String>()
    private var matchedPosts: [MediaPost] = []
    private var pools: [String: SourcePool] = [:]
    private var fillTasks: [String: Task<Void, Never>] = [:]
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

    private struct FirstPageResult: Sendable {
        let key: String
        let page: PoolPage?
    }

    private struct ResolvedMatch: Sendable {
        let index: Int
        let item: CreatorItem?
        let timedOut: Bool
    }

    init(creator: CreatorItem, registry: SourceRegistry = .shared) {
        self.creator = creator
        self.creatorKey = AppSettings.creatorKey(for: creator)
        self.registry = registry
        self.states = CreatorPostsStore.buildStates(creator: creator, registry: registry, creatorKey: AppSettings.creatorKey(for: creator))
    }

    /// Sources this creator's page hides through its own source chips.
    private var hiddenForCreator: Set<String> {
        AppSettings.userHiddenSourceIDs(forCreator: creatorKey)
    }

    /// Global adapters minus the sources turned off for this creator only.
    private var visibleAdaptersForCreator: [SourceAdapter] {
        let hidden = hiddenForCreator
        return registry.enabledAdapters.filter { !hidden.contains($0.id) }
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
        guard !hasLoaded, !isLoading else { return }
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
        guard hasLoaded else { return }
        recompute(page: number)
    }

    func reload() async {
        cancelFills()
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

    /// Reacts when the user turns sources on or off. Posts already loaded for
    /// the remaining sources stay on screen; a source that is turned off is
    /// removed at once and its loaded posts are kept, so turning it back on
    /// needs no new download.
    func sourcesDidChange() async {
        let visible = visibleAdaptersForCreator
        let visibleByID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [SourceState] = states.filter { visibleByID[$0.adapter.id] != nil }
        for variant in creator.sourceVariants {
            guard let adapter = visibleByID[variant.sourceID] else { continue }
            if !next.contains(where: { $0.adapter.id == adapter.id }) {
                next.append(SourceState(adapter: adapter, creator: variant))
            }
        }
        generation += 1
        states = next
        if states.isEmpty {
            posts = []
            matchedPosts = []
            total = nil
            totalPages = 1
            hasMore = false
            tagCounts = [:]
            tagNames = optionTagNames
            seenPostIDs = []
            seenPostCount = 0
            seenVideoCount = 0
            seenImageCount = 0
            errorMessage = statesErrorMessage()
            hasLoaded = true
            isLoading = false
            return
        }
        rebuildStats()
        recompute(page: page)
        errorMessage = nil
        // A source turned back on may not be in this creator's resolved list
        // yet: look it up again, using the cached pool when one exists.
        let hasUncovered = visible.contains { adapter in
            adapter.capabilities.creatorSearch && adapter.capabilities.galleries
                && !states.contains(where: { $0.adapter.id == adapter.id })
        }
        if hasUncovered || !missingPoolStates(for: currentRequest).isEmpty {
            didResolveSources = false
            await fetch(request: currentRequest)
        } else {
            hasLoaded = true
            isLoading = false
        }
    }

    // MARK: - Loading

    private static func buildStates(creator: CreatorItem, registry: SourceRegistry, creatorKey: String) -> [SourceState] {
        let hidden = AppSettings.userHiddenSourceIDs(forCreator: creatorKey)
        var built: [SourceState] = []
        for variant in creator.sourceVariants {
            if hidden.contains(variant.sourceID) { continue }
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

    private func missingItems(for request: PostRequest) -> [(state: SourceState, key: String, serverTag: String?)] {
        let tag = CreatorPostsStore.wantedTag(request)
        var missing: [(state: SourceState, key: String, serverTag: String?)] = []
        for state in states {
            let key = CreatorPostsStore.poolKey(adapter: state.adapter, tag: tag)
            if pools[key] == nil {
                let serverTag: String? = (state.adapter.handlesTagFilterServerSide && !tag.isEmpty) ? tag : nil
                missing.append((state, key, serverTag))
            }
        }
        return missing
    }

    private func statesErrorMessage() -> String {
        if creator.sourceVariants.isEmpty {
            return "The source for this creator is not available."
        }
        return "All sources for this creator are turned off. Turn one on above the posts."
    }

    private func cancelFills() {
        fillEpoch += 1
        for task in fillTasks.values {
            task.cancel()
        }
        fillTasks = [:]
    }

    private func fetch(request: PostRequest) async {
        generation += 1
        let started = generation
        isLoading = true
        errorMessage = nil
        defer { if generation == started { isLoading = false } }

        // Start the lookup of the same creator on the other sources now. It runs
        // beside the first page of the sources that are already known and has
        // its own time limit, so a slow or blocked source cannot hold the page.
        var resolutionTask: Task<[SourceState], Never>?
        if !didResolveSources {
            didResolveSources = true
            let baseStates = states
            resolutionTask = Task { [weak self] in
                guard let self = self else { return baseStates }
                return await self.resolveStates(from: baseStates, budget: CreatorPostsStore.resolveBudget)
            }
        }

        let tag = CreatorPostsStore.wantedTag(request)

        // Phase 1: first page of every source already known for this creator.
        let knownMissing = missingItems(for: request)
        if !knownMissing.isEmpty {
            await loadFirstPages(knownMissing, request: request, started: started)
        }

        // Phase 2: add the sources found by the bounded lookup and load their
        // first page too. Posts from phase 1 are already visible at this point.
        if let resolutionTask = resolutionTask {
            if Task.isCancelled || generation != started {
                resolutionTask.cancel()
                return
            }
            let resolved = await resolutionTask.value
            guard generation == started, !Task.isCancelled else { return }
            states = resolved
            let newMissing = missingItems(for: request)
            if !newMissing.isEmpty {
                await loadFirstPages(newMissing, request: request, started: started)
            }
        }
        guard generation == started, !Task.isCancelled else { return }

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

        rebuildStats()
        recompute(page: request.page)
        if matchedPosts.isEmpty {
            let errors = states.compactMap {
                pools[CreatorPostsStore.poolKey(adapter: $0.adapter, tag: tag)]?.error
            }
            if errors.count >= states.count, let last = errors.last {
                errorMessage = last
            }
        }
        hasLoaded = true

        // Tag names offered by the source itself (for example LeakGallery tags).
        if !didFetchTagOptions, request.page == 1, request.normalizedQuery.isEmpty {
            didFetchTagOptions = true
            var names: [String: String] = [:]
            for state in states {
                if Task.isCancelled || generation != started { break }
                guard let options = try? await state.adapter.creatorTagOptions(creator: state.creator) else { continue }
                for option in options {
                    let key = PostText.tagKey(option)
                    guard !key.isEmpty, names[key] == nil else { continue }
                    names[key] = option
                }
            }
            if generation == started {
                for (key, name) in names where optionTagNames[key] == nil {
                    optionTagNames[key] = name
                }
                for (key, name) in optionTagNames {
                    if tagNames[key] == nil { tagNames[key] = name }
                    if tagCounts[key] == nil { tagCounts[key] = 0 }
                }
            }
        }
    }

    /// Loads page 1 of the given sources as they arrive. Each source updates
    /// the list at once; a source that does not answer before the deadline is
    /// marked with an error instead of keeping the page loading forever.
    private func loadFirstPages(
        _ items: [(state: SourceState, key: String, serverTag: String?)],
        request: PostRequest,
        started: Int
    ) async {
        guard !items.isEmpty else { return }
        var received = Set<String>()
        await withTaskGroup(of: FirstPageResult.self) { group in
            for item in items {
                let adapter = item.state.adapter
                let creator = item.state.creator
                let key = item.key
                let serverTag = item.serverTag
                group.addTask {
                    let pages = await CreatorPostsStore.fetchPoolPages(
                        adapter: adapter,
                        creator: creator,
                        tag: serverTag,
                        pages: [1]
                    )
                    let page = pages.first ?? PoolPage(page: 1, posts: [], hasMore: false, total: nil, error: nil)
                    return FirstPageResult(key: key, page: page)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(CreatorPostsStore.firstPageBudget * 1_000_000_000))
                return FirstPageResult(key: "", page: nil)
            }
            var remaining = items.count
            for await result in group {
                if Task.isCancelled || generation != started {
                    group.cancelAll()
                    break
                }
                if result.key.isEmpty {
                    group.cancelAll()
                    break
                }
                remaining -= 1
                received.insert(result.key)
                if let page = result.page {
                    acceptFirstPage(key: result.key, page: page, request: request)
                }
                if remaining == 0 {
                    group.cancelAll()
                    break
                }
            }
        }
        guard generation == started, !Task.isCancelled else { return }
        for item in items where !received.contains(item.key) {
            pools[item.key] = SourcePool(
                posts: [],
                error: "\(item.state.adapter.displayName): The source did not answer in time."
            )
        }
    }

    private func acceptFirstPage(key: String, page: PoolPage, request: PostRequest) {
        if let error = page.error {
            pools[key] = SourcePool(posts: [], error: error)
            return
        }
        pools[key] = SourcePool(posts: page.posts, error: nil)
        hasLoaded = true
        errorMessage = nil
        rebuildStats()
        recompute(page: request.page)

        let tag = CreatorPostsStore.wantedTag(request)
        guard let state = states.first(where: {
            CreatorPostsStore.poolKey(adapter: $0.adapter, tag: tag) == key
        }) else { return }
        let adapter = state.adapter
        let perPage = max(1, adapter.postsPerPage)
        let limit = max(1, adapter.creatorPageLimit)
        var pageCount = 1
        if let total = page.total, total > 0 {
            pageCount = min(limit, max(1, Int(ceil(Double(total) / Double(perPage)))))
        } else if page.hasMore, !page.posts.isEmpty {
            pageCount = limit
        }
        guard !page.posts.isEmpty || page.hasMore else { return }
        let serverTag: String? = (adapter.handlesTagFilterServerSide && !tag.isEmpty) ? tag : nil
        startFill(
            key: key,
            adapter: adapter,
            creator: state.creator,
            serverTag: serverTag,
            initialPosts: page.posts,
            pageCount: pageCount
        )
    }

    /// Starts the bounded background load for the remaining pages and the
    /// light detail enrichment (tags, popularity, video length).
    private func startFill(
        key: String,
        adapter: SourceAdapter,
        creator: CreatorItem,
        serverTag: String?,
        initialPosts: [MediaPost],
        pageCount: Int
    ) {
        guard fillTasks[key] == nil else { return }
        let epoch = fillEpoch
        fillTasks[key] = Task { [weak self] in
            let result = await CreatorPostsStore.loadPoolRemainder(
                adapter: adapter,
                creator: creator,
                key: key,
                serverTag: serverTag,
                initialPosts: initialPosts,
                pageCount: pageCount,
                budget: CreatorPostsStore.fillBudget
            )
            guard !Task.isCancelled, let self = self else { return }
            self.finishFill(result: result, epoch: epoch)
        }
    }

    private func finishFill(result: PoolResult, epoch: Int) {
        guard epoch == fillEpoch else { return }
        fillTasks[result.key] = nil
        let existing = pools[result.key]
        pools[result.key] = SourcePool(posts: result.posts, error: existing?.error ?? result.error)
        rebuildStats()
        recompute(page: page)
    }

    /// Finds the same creator on every other active source, so a creator page
    /// loads posts from Pawchive, OnlyHaven, LeakGallery and CoomerFans instead
    /// of only the source the creator was opened from. The search stops after
    /// `budget` seconds and keeps whatever matches arrived before that.
    private func resolveStates(from existing: [SourceState], budget: TimeInterval) async -> [SourceState] {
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
        let hidden = hiddenForCreator
        let adapters = registry.enabledAdapters.filter {
            !hidden.contains($0.id) && $0.capabilities.creatorSearch && $0.capabilities.galleries && !covered.contains($0.id)
        }
        guard !adapters.isEmpty else { return result }

        var collected: [(Int, CreatorItem)] = []
        await withTaskGroup(of: ResolvedMatch.self) { group in
            for (index, adapter) in adapters.enumerated() {
                let searchQueries = queries
                let wanted = candidates
                group.addTask {
                    for query in searchQueries {
                        if Task.isCancelled { break }
                        guard let page = try? await adapter.searchCreators(query: query, page: 1) else { continue }
                        for item in page.items {
                            let keys = CreatorItem.matchingKeys(for: item)
                            if !keys.isDisjoint(with: wanted) {
                                return ResolvedMatch(index: index, item: item, timedOut: false)
                            }
                        }
                    }
                    return ResolvedMatch(index: index, item: nil, timedOut: false)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(budget * 1_000_000_000))
                return ResolvedMatch(index: -1, item: nil, timedOut: true)
            }
            var remaining = adapters.count
            for await match in group {
                if match.timedOut {
                    group.cancelAll()
                    break
                }
                remaining -= 1
                if let item = match.item {
                    collected.append((match.index, item))
                }
                if remaining == 0 {
                    group.cancelAll()
                    break
                }
            }
        }
        guard !Task.isCancelled else { return result }
        for (index, item) in collected.sorted(by: { $0.0 < $1.0 }) {
            guard adapters.indices.contains(index) else { continue }
            let adapter = adapters[index]
            guard !result.contains(where: { $0.adapter.id == adapter.id }) else { continue }
            result.append(SourceState(adapter: adapter, creator: item))
        }
        return result
    }

    /// Fetches the remaining pages of one source, then enriches its posts.
    /// Pages run in small batches when the source allows it; the result is in
    /// page order and is kept, with the pages fetched so far, if time runs out.
    private nonisolated static func loadPoolRemainder(
        adapter: SourceAdapter,
        creator: CreatorItem,
        key: String,
        serverTag: String?,
        initialPosts: [MediaPost],
        pageCount: Int,
        budget: TimeInterval
    ) async -> PoolResult {
        var collected = initialPosts
        var seen = Set(initialPosts.map { $0.id })
        var errorMessage: String?
        let batch = max(1, adapter.pageLoadConcurrency)
        let deadline = Date().addingTimeInterval(budget)
        var next = 2
        while next <= pageCount {
            if Task.isCancelled || Date() > deadline { break }
            let end = min(next + batch - 1, pageCount)
            let pages = Array(next...end)
            let fetched = await fetchPoolPages(adapter: adapter, creator: creator, tag: serverTag, pages: pages)
            var failed = false
            var stop = false
            for entry in fetched {
                if Task.isCancelled {
                    return PoolResult(key: key, posts: collected, error: errorMessage)
                }
                if let error = entry.error {
                    errorMessage = error
                    failed = true
                }
                for post in entry.posts where seen.insert(post.id).inserted {
                    collected.append(post)
                }
                if !entry.hasMore || entry.posts.isEmpty { stop = true }
            }
            if failed || stop { break }
            next = end + 1
        }
        if Task.isCancelled {
            return PoolResult(key: key, posts: collected, error: errorMessage)
        }
        var enriched = await adapter.enrichPosts(collected)
        if !Task.isCancelled {
            enriched = await enrichDurations(posts: enriched, adapter: adapter)
        }
        if Task.isCancelled {
            return PoolResult(key: key, posts: collected, error: errorMessage)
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
