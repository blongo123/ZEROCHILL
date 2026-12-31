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
        var built: [String: [MediaItem]] = [:]
        var first: MediaItem?
        var lastError: Error?

        for adapter in adapters {
            for kind in ShowsStore.listingKinds {
                if Task.isCancelled { return }
                do {
                    let page = try await adapter.listMedia(kind: kind, page: 1)
                    let items = Array(page.items.prefix(24))
                    if !items.isEmpty {
                        built["\(adapter.id)|\(kind.rawValue)"] = items
                        if first == nil { first = items.first }
                    }
                } catch let error as SourceError {
                    if case .unsupported = error { continue }
                    lastError = error
                } catch {
                    lastError = error
                }
            }
        }
        rails = built
        featured = first
        if built.isEmpty, let error = lastError {
            errorMessage = error.localizedDescription
        }

        let categoryAdapters = registry.enabledAdapters.filter { $0.capabilities.creatorSearch && $0.capabilities.galleries }
        if let adapter = categoryAdapters.first {
            var shelves: [OnlyFapStore.Shelf] = []
            for category in OnlyFapStore.categories.prefix(5) {
                if Task.isCancelled { return }
                if let page = try? await adapter.categoryCreators(category: category.token, page: 1), !page.items.isEmpty {
                    shelves.append(OnlyFapStore.Shelf(id: category.token, title: category.title, creators: Array(page.items.prefix(12))))
                }
            }
            creatorShelves = shelves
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
