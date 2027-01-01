import Foundation
import Combine

/// OnlyFap discovery: creator shelves by category, creator search and favorite creators.
@MainActor
final class OnlyFapStore: ObservableObject {
    struct Shelf: Identifiable {
        let id: String
        let title: String
        let creators: [CreatorItem]
    }

    @Published private(set) var shelves: [Shelf] = []
    @Published private(set) var favorites: [CreatorItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var searchResults: [CreatorItem] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchError: String?

    private let registry: SourceRegistry
    private var didLoad = false

    static let categories: [(token: String, title: String)] = [
        ("women", "Women"),
        ("men", "Men"),
        ("trans_women", "Trans Women"),
        ("trans_men", "Trans Men"),
        ("non_binary", "Non-binary"),
        ("groups", "Groups")
    ]

    init(registry: SourceRegistry = .shared) {
        self.registry = registry
    }

    func loadIfNeeded() async {
        refreshFavorites()
        guard !didLoad else { return }
        await reload()
    }

    func reload() async {
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let adapters = registry.enabledAdapters.filter { $0.capabilities.creatorSearch && $0.capabilities.galleries }
        let featuredAdapters = adapters.filter { $0.capabilities.featuredShelf }
        guard !adapters.isEmpty else {
            errorMessage = "No source is available for creators. Turn a source on in Sources."
            shelves = []
            return
        }
        let categories = OnlyFapStore.categories
        // Load every category, every featured shelf and every adapter at the same time.
        var categoryResults: [Int: (creators: [CreatorItem], error: String?)] = [:]
        var featuredResults: [Int: (creators: [CreatorItem], error: String?)] = [:]
        var lastError: String?
        // Publishes shelves as each request finishes, so fast sources appear first.
        func rebuildShelves() {
            var built: [Shelf] = []
            for (index, adapter) in featuredAdapters.enumerated() {
                guard let result = featuredResults[index] else { continue }
                if result.error != nil { lastError = result.error }
                if !result.creators.isEmpty {
                    built.append(Shelf(id: "featured-\(adapter.id)", title: adapter.displayName, creators: Array(result.creators.prefix(16))))
                }
            }
            for (index, category) in categories.enumerated() {
                guard let result = categoryResults[index] else { continue }
                if result.error != nil { lastError = result.error }
                let mergedCreators = CreatorItem.mergedList(result.creators)
                if !mergedCreators.isEmpty {
                    built.append(Shelf(id: category.token, title: category.title, creators: Array(mergedCreators.prefix(16))))
                }
            }
            shelves = built
        }
        await withTaskGroup(of: (Int, Int, [CreatorItem], String?).self) { group in
            for (index, category) in categories.enumerated() {
                group.addTask {
                    let loaded = await OnlyFapStore.loadCategory(adapters: adapters, category: category.token)
                    return (0, index, loaded.creators, loaded.error)
                }
            }
            for (index, adapter) in featuredAdapters.enumerated() {
                group.addTask {
                    let loaded = await OnlyFapStore.loadFeatured(adapter: adapter)
                    return (1, index, loaded.creators, loaded.error)
                }
            }
            for await result in group {
                if result.0 == 0 {
                    categoryResults[result.1] = (result.2, result.3)
                } else {
                    featuredResults[result.1] = (result.2, result.3)
                }
                rebuildShelves()
            }
        }
        rebuildShelves()
        if shelves.isEmpty, let error = lastError {
            errorMessage = error
        }
    }

    func search(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            clearSearch()
            return
        }
        isSearching = true
        searchError = nil
        defer { isSearching = false }
        let adapters = registry.enabledAdapters.filter { $0.capabilities.creatorSearch }
        var results: [Int: (creators: [CreatorItem], error: String?)] = [:]
        await withTaskGroup(of: (Int, [CreatorItem], String?).self) { group in
            for (index, adapter) in adapters.enumerated() {
                group.addTask {
                    let loaded = await OnlyFapStore.searchOne(adapter: adapter, query: trimmed)
                    return (index, loaded.creators, loaded.error)
                }
            }
            for await result in group {
                results[result.0] = (result.1, result.2)
            }
        }
        var merged: [CreatorItem] = []
        var lastError: String?
        for index in adapters.indices {
            guard let result = results[index] else { continue }
            if result.error != nil { lastError = result.error }
            for creator in result.creators where !merged.contains(where: { $0.id == creator.id }) {
                merged.append(creator)
            }
        }
        // Same-name creators from different sources become one result.
        searchResults = CreatorItem.mergedList(merged)
        if merged.isEmpty, let error = lastError {
            searchError = error
        }
    }

    private nonisolated static func loadCategory(adapters: [SourceAdapter], category: String) async -> (creators: [CreatorItem], error: String?) {
        var creators: [CreatorItem] = []
        var lastError: String?
        for adapter in adapters {
            if Task.isCancelled { break }
            do {
                let page = try await adapter.categoryCreators(category: category, page: 1)
                for creator in page.items where !creators.contains(where: { $0.id == creator.id }) {
                    creators.append(creator)
                }
            } catch let error as SourceError {
                if case .unsupported = error { continue }
                lastError = error.localizedDescription
            } catch {
                lastError = error.localizedDescription
            }
        }
        return (creators, lastError)
    }

    private nonisolated static func loadFeatured(adapter: SourceAdapter) async -> (creators: [CreatorItem], error: String?) {
        do {
            let page = try await adapter.featuredCreators(page: 1)
            return (page.items, nil)
        } catch let error as SourceError {
            if case .unsupported = error { return ([], nil) }
            return ([], error.localizedDescription)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    private nonisolated static func searchOne(adapter: SourceAdapter, query: String) async -> (creators: [CreatorItem], error: String?) {
        do {
            let page = try await adapter.searchCreators(query: query, page: 1)
            return (page.items, nil)
        } catch let error as SourceError {
            if case .unsupported = error { return ([], nil) }
            return ([], error.localizedDescription)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    func clearSearch() {
        searchResults = []
        searchError = nil
        isSearching = false
    }

    func refreshFavorites() {
        favorites = LibraryStore.shared.favoriteCreators().map { favorite in
            CreatorItem(
                id: favorite.id,
                name: favorite.name,
                avatarURL: favorite.avatarURL,
                pageURL: favorite.pageURL,
                sourceID: favorite.sourceID,
                sourceName: favorite.sourceName
            )
        }
    }
}
