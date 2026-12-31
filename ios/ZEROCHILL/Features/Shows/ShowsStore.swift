import Foundation
import Combine

/// Shows collections: listing rails per source, a featured item and creator category shelves.
@MainActor
final class ShowsStore: ObservableObject {
    @Published private(set) var rails: [String: [MediaItem]] = [:]
    @Published private(set) var featured: MediaItem?
    @Published private(set) var creatorShelves: [OnlyFapStore.Shelf] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let registry: SourceRegistry
    private var didLoad = false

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
        rails = built
        featured = first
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
        creatorShelves = shelves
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

    /// Rail keys and titles in display order (source order, then kind order).
    func railTitles() -> [(key: String, title: String)] {
        var result: [(key: String, title: String)] = []
        for adapter in registry.enabledAdapters where adapter.capabilities.feeds {
            for kind in ShowsStore.listingKinds {
                let key = "\(adapter.id)|\(kind.rawValue)"
                if rails[key] != nil {
                    result.append((key: key, title: "\(adapter.displayName) · \(kind.title)"))
                }
            }
        }
        return result
    }
}
