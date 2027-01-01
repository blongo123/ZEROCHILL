import Foundation
import Combine

/// Builds the active source adapters from the current configuration.
/// New sources are added here one at a time.
@MainActor
final class SourceRegistry: ObservableObject {
    static let shared = SourceRegistry()

    @Published private(set) var adapters: [SourceAdapter] = []
    private var cancellables = Set<AnyCancellable>()

    init(store: SourceConfigStore = .shared) {
        rebuild(from: store.config)
        store.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] config in
                self?.rebuild(from: config)
            }
            .store(in: &cancellables)
    }

    func rebuild(from config: SourceConfig?) {
        guard let config = config else {
            adapters = []
            return
        }
        var list: [SourceAdapter] = []
        list.append(OnlyHavenSource(config: config.sources.onlyhaven, global: config.global))
        list.append(BunkrSource(config: config.sources.bunkr, global: config.global))
        list.append(PawchiveSource(config: config.sources.pawchive, global: config.global))
        list.append(LeakGallerySource(config: config.sources.leakgallery, global: config.global))
        list.append(CoomerFansSource(config: config.sources.coomerfans, global: config.global))
        // Dedicated tabs only. Their capabilities are all false, so they do not
        // appear in Spotlight, OnlyFap or the old mixed feeds.
        list.append(RedGifsSource())
        list.append(Rule34VideoSource())
        adapters = list
    }

    /// Enabled adapters that the user has not turned off, in registration order.
    var enabledAdapters: [SourceAdapter] {
        let hidden = AppSettings.userHiddenSourceIDs()
        return adapters.filter { $0.isEnabled && !hidden.contains($0.id) }
    }

    /// Adapter for browsing when it is enabled and not turned off by the user.
    func visibleAdapter(id: String) -> SourceAdapter? {
        enabledAdapters.first { $0.id == id }
    }

    func adapter(id: String) -> SourceAdapter? {
        adapters.first { $0.id == id }
    }
}
