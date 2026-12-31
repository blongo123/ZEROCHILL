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
        guard !adapters.isEmpty else {
            errorMessage = "No enabled source provides creator categories."
            shelves = []
            return
        }
        var built: [Shelf] = []
        var lastError: Error?
        for category in OnlyFapStore.categories {
            if Task.isCancelled { return }
            var creators: [CreatorItem] = []
            for adapter in adapters {
                do {
                    let page = try await adapter.categoryCreators(category: category.token, page: 1)
                    for creator in page.items where !creators.contains(where: { $0.id == creator.id }) {
                        creators.append(creator)
                    }
                } catch let error as SourceError {
                    if case .unsupported = error { continue }
                    lastError = error
                } catch {
                    lastError = error
                }
            }
            if !creators.isEmpty {
                built.append(Shelf(id: category.token, title: category.title, creators: Array(creators.prefix(16))))
            }
        }
        shelves = built
        if built.isEmpty, let error = lastError {
            errorMessage = error.localizedDescription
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
        var merged: [CreatorItem] = []
        var lastError: Error?
        for adapter in registry.enabledAdapters where adapter.capabilities.creatorSearch {
            do {
                let page = try await adapter.searchCreators(query: trimmed, page: 1)
                for creator in page.items where !merged.contains(where: { $0.id == creator.id }) {
                    merged.append(creator)
                }
            } catch let error as SourceError {
                if case .unsupported = error { continue }
                lastError = error
            } catch {
                lastError = error
            }
        }
        searchResults = merged
        if merged.isEmpty, let error = lastError {
            searchError = error.localizedDescription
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
