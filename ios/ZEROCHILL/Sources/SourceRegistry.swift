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
        adapters = list
    }

    /// Enabled adapters only, in registration order.
    var enabledAdapters: [SourceAdapter] {
        adapters.filter { $0.isEnabled }
    }

    func adapter(id: String) -> SourceAdapter? {
        adapters.first { $0.id == id }
    }
}
