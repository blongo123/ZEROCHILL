import Foundation

/// One adapter per source. All source-specific logic stays behind this protocol.
protocol SourceAdapter: AnyObject {
    var id: String { get }
    var displayName: String { get }
    var shortLabel: String { get }
    var isEnabled: Bool { get }
    var capabilities: SourceCapabilities { get }

    /// Creator search (for Spotlight and OnlyFap creator search).
    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem>
    /// Media search (for Spotlight).
    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem>
    /// Listing feeds for Home and Shows (latest / hot / popular).
    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem>
    /// Media for one creator (gallery pages).
    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem>
    /// Page or item detail with playable media URLs.
    func detail(for item: MediaItem) async throws -> SourceDetail
    /// Resolve playable media URLs only (fast path).
    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia]
    /// Resolve a pasted page, album or file URL (Bunkr albums, Bunkr files).
    func fetchLink(_ url: String, page: Int) async throws -> SourcePage<MediaItem>
    /// Creator listing for one category token ("women", "men", "trans_women", "groups", ...).
    func categoryCreators(category: String, page: Int) async throws -> SourcePage<CreatorItem>
    /// Featured creators for sources without category tokens (for example Pawchive).
    func featuredCreators(page: Int) async throws -> SourcePage<CreatorItem>
}

extension SourceAdapter {
    var shortLabel: String { displayName }

    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }

    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func detail(for item: MediaItem) async throws -> SourceDetail {
        let media = try await resolveMedia(for: item)
        return SourceDetail(item: item, media: media, related: [], details: nil)
    }

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, !direct.isEmpty {
            return [ResolvedMedia(url: direct, kind: item.kind, headers: [:], referer: item.pageURL, label: nil)]
        }
        throw SourceError.unsupported
    }

    func fetchLink(_ url: String, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func categoryCreators(category: String, page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }

    func featuredCreators(page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }
}
