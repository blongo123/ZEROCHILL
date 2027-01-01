import Foundation
import Combine

/// Shows collections: listing rails per source, a featured item and creator shelves.
/// A new user sees a random mix. Follows, likes, watches, downloads and searches build
/// a local taste profile; Shows then ranks posts and creators and adds personal rails.
@MainActor
final class ShowsStore: ObservableObject {
    @Published private(set) var rails: [String: [MediaItem]] = [:]
    @Published private(set) var railOrder: [String] = []
    @Published private(set) var featured: MediaItem?
    @Published private(set) var creatorShelves: [OnlyFapStore.Shelf] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isPersonalized = false
    @Published private(set) var personalizationNote = "Random picks · like, follow and watch to make Shows yours."

    private let registry: SourceRegistry
    private var didLoad = false

    private var rawRails: [String: [MediaItem]] = [:]
    private var rawFeatured: MediaItem?
    private var rawShelves: [OnlyFapStore.Shelf] = []
    private var railTitleByKey: [String: String] = [:]
    private var personalRailTitles: [String: String] = [:]

    private var followedCreatorItems: [String: [MediaItem]] = [:]
    private var followedCreatorsFetched = Set<String>()
    private var pendingRefresh: Task<Void, Never>?

    static let listingKinds: [ListKind] = [.latest, .hot, .popular]

    init(registry: SourceRegistry = .shared) {
        self.registry = registry
    }

    func loadIfNeeded() async {
        guard !didLoad else { return }
        await reload()
    }

    func reload() async {
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let adapters = registry.enabledAdapters.filter { $0.capabilities.feeds }
        let kinds = ShowsStore.listingKinds
        // Every rail loads at the same time so Shows does not wait for each request in turn.
        var railById: [String: [MediaItem]] = [:]
        var railErrors: [String] = []
        var titleByKey: [String: String] = [:]
        for adapter in adapters {
            for kind in kinds {
                titleByKey["\(adapter.id)|\(kind.rawValue)"] = "\(adapter.displayName) · \(kind.title)"
            }
        }
        await withTaskGroup(of: (String, [MediaItem], String?).self) { group in
            for adapter in adapters {
                for kind in kinds {
                    group.addTask {
                        let loaded = await ShowsStore.loadRail(adapter: adapter, kind: kind)
                        return ("\(adapter.id)|\(kind.rawValue)", loaded.items, loaded.error)
                    }
                }
            }
            for await result in group {
                if let error = result.2 { railErrors.append(error) }
                if !result.1.isEmpty { railById[result.0] = result.1 }
            }
        }
        var built: [String: [MediaItem]] = [:]
        var first: MediaItem?
        for adapter in adapters {
            for kind in kinds {
                let key = "\(adapter.id)|\(kind.rawValue)"
                if let items = railById[key], !items.isEmpty {
                    built[key] = items
                    if first == nil { first = items.first }
                }
            }
        }
        rawRails = built
        railTitleByKey = titleByKey
        rawFeatured = first
        if built.isEmpty, let error = railErrors.first {
            errorMessage = error
        }

        let categoryAdapters = registry.enabledAdapters.filter { $0.capabilities.creatorSearch && $0.capabilities.galleries }
        let categorySource = categoryAdapters.first
        let featuredAdapters = categoryAdapters.filter { $0.capabilities.featuredShelf }
        let categories = Array(OnlyFapStore.categories.prefix(5))
        var shelfByIndex: [Int: OnlyFapStore.Shelf] = [:]
        var featuredByIndex: [Int: OnlyFapStore.Shelf] = [:]
        await withTaskGroup(of: (Int, Int, OnlyFapStore.Shelf?).self) { group in
            if let source = categorySource {
                for (index, category) in categories.enumerated() {
                    group.addTask {
                        guard let page = try? await source.categoryCreators(category: category.token, page: 1), !page.items.isEmpty else {
                            return (0, index, nil)
                        }
                        return (0, index, OnlyFapStore.Shelf(id: category.token, title: category.title, creators: Array(page.items.prefix(12))))
                    }
                }
            }
            for (index, adapter) in featuredAdapters.enumerated() {
                group.addTask {
                    guard let page = try? await adapter.featuredCreators(page: 1), !page.items.isEmpty else {
                        return (1, index, nil)
                    }
                    return (1, index, OnlyFapStore.Shelf(id: "featured-\(adapter.id)", title: adapter.displayName, creators: Array(page.items.prefix(12))))
                }
            }
            for await result in group {
                guard let shelf = result.2 else { continue }
                if result.0 == 0 { shelfByIndex[result.1] = shelf } else { featuredByIndex[result.1] = shelf }
            }
        }
        var shelves: [OnlyFapStore.Shelf] = []
        for index in featuredAdapters.indices { if let shelf = featuredByIndex[index] { shelves.append(shelf) } }
        for index in categories.indices { if let shelf = shelfByIndex[index] { shelves.append(shelf) } }
        rawShelves = shelves

        await refreshPersonalization()
    }

    /// Debounced refresh used when Library changes (likes, follows, watches, downloads).
    func schedulePersonalizationRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await self?.refreshPersonalization()
        }
    }

    /// Rebuilds the visible Shows layout from the local taste profile and followed creators.
    func refreshPersonalization() async {
        guard didLoad else { return }
        let library = LibraryStore.shared
        let profile = InterestStore.shared.profile()
        let follows = library.favoriteCreators()
        await loadFollowedMedia(for: follows)
        apply(profile: profile, follows: follows)
    }

    private func loadFollowedMedia(for follows: [FavoriteCreator]) async {
        let wanted = Array(follows.prefix(10))
        var missing: [FavoriteCreator] = []
        for favorite in wanted where followedCreatorItems[favorite.id] == nil && !followedCreatorsFetched.contains(favorite.id) {
            missing.append(favorite)
        }
        guard !missing.isEmpty else { return }
        for favorite in missing { followedCreatorsFetched.insert(favorite.id) }
        let adapters = registry.adapters
        var fetched: [String: [MediaItem]] = [:]
        await withTaskGroup(of: (String, [MediaItem]).self) { group in
            for favorite in missing {
                guard let adapter = adapters.first(where: { $0.id == favorite.sourceID }) else { continue }
                let creator = CreatorItem(
                    id: favorite.id,
                    name: favorite.name,
                    handle: favorite.name,
                    avatarURL: favorite.avatarURL,
                    pageURL: favorite.pageURL,
                    sourceID: favorite.sourceID,
                    sourceName: favorite.sourceName
                )
                group.addTask {
                    let items = await ShowsStore.loadCreatorItems(adapter: adapter, creator: creator)
                    return (favorite.id, items)
                }
            }
            for await result in group {
                fetched[result.0] = result.1
            }
        }
        for (id, items) in fetched {
            followedCreatorItems[id] = items
        }
    }

    private nonisolated static func loadCreatorItems(adapter: SourceAdapter, creator: CreatorItem) async -> [MediaItem] {
        do {
            if adapter.capabilities.galleries {
                let page = try await adapter.creatorMedia(creator: creator, page: 1)
                return Array(page.items.prefix(12))
            }
            var request = PostRequest()
            request.page = 1
            let posts = try await adapter.creatorPosts(creator: creator, request: request)
            let items = posts.posts.compactMap { $0.primaryMedia }
            return Array(items.prefix(12))
        } catch {
            return []
        }
    }

    private func apply(profile: TasteProfile, follows: [FavoriteCreator]) {
        let cold = profile.isCold
        isPersonalized = !cold
        if cold {
            personalizationNote = "Random picks · like, follow and watch to make Shows yours."
        } else if profile.confidence < 0.55 {
            personalizationNote = "Learning your taste from your likes, follows and watches."
        } else {
            personalizationNote = "Made for you from your likes, follows and watches."
        }

        let followedItems = followedCreatorItems.values.flatMap { $0 }
        var allRaw: [MediaItem] = []
        var seen = Set<String>()
        for key in rawRails.keys.sorted() {
            for item in rawRails[key] ?? [] where seen.insert(item.id).inserted {
                allRaw.append(item)
            }
        }
        for item in followedItems where seen.insert(item.id).inserted {
            allRaw.append(item)
        }

        var nextRails: [String: [MediaItem]] = [:]
        var nextOrder: [String] = []
        var titles: [String: String] = [:]
        var nextFeatured: MediaItem?

        if cold {
            // Fresh install: shuffle rails, rail items and creator shelves for a random start.
            for key in rawRails.keys.shuffled() {
                guard var items = rawRails[key], !items.isEmpty else { continue }
                items.shuffle()
                nextRails[key] = items
                nextOrder.append(key)
                titles[key] = railTitleByKey[key] ?? key
                if nextFeatured == nil { nextFeatured = items.first }
            }
            if nextFeatured == nil { nextFeatured = rawFeatured }
        } else {
            let confidence = profile.confidence
            let jitterRange = max(0.5, 6.0 * (1 - confidence))
            func blended(_ item: MediaItem) -> Double {
                profile.score(item: item) * confidence + Double.random(in: 0..<jitterRange)
            }

            let rankedAll = allRaw
                .map { (item: $0, value: profile.score(item: $0)) }
                .filter { $0.value > 0 }
                .sorted { $0.value > $1.value }

            let picked = rankedAll.prefix(24).map { $0.item }
            if picked.count >= 4 {
                nextRails["foryou"] = Array(picked)
                nextOrder.append("foryou")
                titles["foryou"] = "Picked for you"
            }

            var uniqueFollowed: [MediaItem] = []
            var seenFollowed = Set<String>()
            for item in followedItems.sorted(by: { profile.score(item: $0) > profile.score(item: $1) }) {
                if seenFollowed.insert(item.id).inserted {
                    uniqueFollowed.append(item)
                }
            }
            if !uniqueFollowed.isEmpty {
                nextRails["following"] = Array(uniqueFollowed.prefix(24))
                nextOrder.append("following")
                titles["following"] = "More from people you follow"
            }

            let topTags = Set(profile.topTags.map { $0.lowercased() })
            if !topTags.isEmpty {
                let topCreatorKeys = Set(profile.topCreators)
                let related = allRaw
                    .filter { item in
                        let tags = Set((item.tags ?? []).map { $0.lowercased() })
                        guard !tags.isDisjoint(with: topTags) else { return false }
                        return !topCreatorKeys.contains(CreatorItem.nameKey(item.creator ?? ""))
                    }
                    .sorted { profile.score(item: $0) > profile.score(item: $1) }
                if related.count >= 4 {
                    let name = topInterestName(profile: profile, follows: follows, items: allRaw)
                    nextRails["related"] = Array(related.prefix(20))
                    nextOrder.append("related")
                    titles["related"] = name.map { "More like \($0)" } ?? "More like what you like"
                }
            }

            let orderedKeys = rawRails.keys.sorted { lhs, rhs in
                let left = railRelevance(rawRails[lhs] ?? [], profile: profile)
                let right = railRelevance(rawRails[rhs] ?? [], profile: profile)
                if left != right { return left > right }
                return lhs < rhs
            }
            for key in orderedKeys {
                guard let items = rawRails[key], !items.isEmpty else { continue }
                let ordered = items.enumerated()
                    .map { (offset: $0.offset, item: $0.element, value: blended($0.element)) }
                    .sorted { $0.value == $1.value ? $0.offset < $1.offset : $0.value > $1.value }
                    .map { $0.item }
                nextRails[key] = ordered
                nextOrder.append(key)
                titles[key] = railTitleByKey[key] ?? key
            }

            if nextFeatured == nil {
                nextFeatured = rankedAll.first?.item ?? rawFeatured
            }
        }

        rails = nextRails
        railOrder = nextOrder
        personalRailTitles = titles
        featured = nextFeatured ?? rawFeatured

        if cold {
            creatorShelves = rawShelves.shuffled().map { shelf in
                OnlyFapStore.Shelf(id: shelf.id, title: shelf.title, creators: shelf.creators.shuffled())
            }
        } else {
            var shelves: [OnlyFapStore.Shelf] = []
            if !follows.isEmpty {
                let followedCreators: [CreatorItem] = follows.map { favorite in
                    CreatorItem(
                        id: favorite.id,
                        name: favorite.name,
                        handle: favorite.name,
                        avatarURL: favorite.avatarURL,
                        pageURL: favorite.pageURL,
                        sourceID: favorite.sourceID,
                        sourceName: favorite.sourceName
                    )
                }
                shelves.append(OnlyFapStore.Shelf(id: "following", title: "People you follow", creators: followedCreators))
            }
            let rankedShelves = rawShelves
                .map { shelf -> (shelf: OnlyFapStore.Shelf, score: Double) in
                    let sortedCreators = shelf.creators.sorted { profile.score(creator: $0) > profile.score(creator: $1) }
                    let score = sortedCreators.prefix(8).reduce(0.0) { $0 + profile.score(creator: $1) }
                    return (OnlyFapStore.Shelf(id: shelf.id, title: shelf.title, creators: sortedCreators), score)
                }
                .sorted { $0.score == $1.score ? $0.shelf.title < $1.shelf.title : $0.score > $1.score }
                .map { $0.shelf }
            shelves.append(contentsOf: rankedShelves)
            creatorShelves = shelves
        }
    }

    private func railRelevance(_ items: [MediaItem], profile: TasteProfile) -> Double {
        guard !items.isEmpty else { return 0 }
        let sample = items.prefix(12)
        let total = sample.reduce(0.0) { $0 + profile.score(item: $1) }
        return total / Double(sample.count)
    }

    private func topInterestName(profile: TasteProfile, follows: [FavoriteCreator], items: [MediaItem]) -> String? {
        if let key = profile.topCreators.first {
            if let favorite = follows.first(where: { CreatorItem.nameKey($0.name) == key }) {
                return favorite.name
            }
            if let item = items.first(where: { CreatorItem.nameKey($0.creator ?? "") == key }),
               let creator = item.creator, !creator.isEmpty {
                return creator
            }
        }
        if let name = follows.first?.name, !name.isEmpty { return name }
        return items.first(where: { ($0.creator ?? "").isEmpty == false })?.creator
    }

    private nonisolated static func loadRail(adapter: SourceAdapter, kind: ListKind) async -> (items: [MediaItem], error: String?) {
        do {
            let page = try await adapter.listMedia(kind: kind, page: 1)
            return (Array(page.items.prefix(24)), nil)
        } catch let error as SourceError {
            if case .unsupported = error { return ([], nil) }
            return ([], error.localizedDescription)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    func railTitle(for key: String) -> String {
        personalRailTitles[key] ?? railTitleByKey[key] ?? key
    }

    /// Rail keys and titles in display order (personal rails first when personalized).
    func railTitles() -> [(key: String, title: String)] {
        railOrder.map { (key: $0, title: railTitle(for: $0)) }
    }
}
