import Foundation

enum MediaKind: String, Codable, Hashable {
    case video
    case image
    case animated
}

enum ListKind: String, CaseIterable, Codable, Hashable, Identifiable {
    case latest
    case hot
    case popular

    var id: String { rawValue }

    var title: String {
        switch self {
        case .latest: return "New"
        case .hot: return "Hot"
        case .popular: return "Popular"
        }
    }
}

/// A playable or viewable item from any source.
struct MediaItem: Identifiable, Hashable, Codable {
    let id: String
    var title: String
    var thumbnailURL: String?
    var pageURL: String?
    /// Direct media URL when the source already knows it (feeds, albums).
    var mediaURL: String?
    var kind: MediaKind
    var sourceID: String
    var sourceName: String
    var creator: String?
    var creatorID: String?
    var durationSeconds: Double?
    var aspectRatio: Double?
    var albumTitle: String?

    init(
        id: String? = nil,
        title: String,
        thumbnailURL: String? = nil,
        pageURL: String? = nil,
        mediaURL: String? = nil,
        kind: MediaKind = .video,
        sourceID: String,
        sourceName: String,
        creator: String? = nil,
        creatorID: String? = nil,
        durationSeconds: Double? = nil,
        aspectRatio: Double? = nil,
        albumTitle: String? = nil
    ) {
        let key = pageURL ?? mediaURL ?? title
        self.id = id ?? "\(sourceID)|\(key)"
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.mediaURL = mediaURL
        self.kind = kind
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.creator = creator
        self.creatorID = creatorID
        self.durationSeconds = durationSeconds
        self.aspectRatio = aspectRatio
        self.albumTitle = albumTitle
    }

    var isPlayable: Bool { kind == .video || mediaURL != nil }

    var shortTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }
}

struct CreatorItem: Identifiable, Hashable, Codable {
    let id: String
    var name: String
    var avatarURL: String?
    var pageURL: String
    var sourceID: String
    var sourceName: String
    var mediaCount: Int?
    var category: String?

    init(
        id: String? = nil,
        name: String,
        avatarURL: String? = nil,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        mediaCount: Int? = nil,
        category: String? = nil
    ) {
        self.id = id ?? "\(sourceID)|creator|\(pageURL)"
        self.name = name
        self.avatarURL = avatarURL
        self.pageURL = pageURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.mediaCount = mediaCount
        self.category = category
    }
}

/// One resolved stream or image URL plus the headers the player should send.
struct ResolvedMedia: Hashable, Codable {
    var url: String
    var kind: MediaKind
    var headers: [String: String]
    var referer: String?
    var label: String?
}

struct SourceDetail: Hashable, Codable {
    var item: MediaItem
    var media: [ResolvedMedia]
    var related: [MediaItem]
    var details: String?
}

struct SourcePage<Item> {
    var items: [Item]
    var hasMore: Bool
    var nextPage: Int?

    static func empty() -> SourcePage<Item> {
        SourcePage(items: [], hasMore: false, nextPage: nil)
    }
}

struct SourceCapabilities: Hashable {
    var creatorSearch: Bool = false
    var mediaSearch: Bool = false
    var feeds: Bool = false
    var galleries: Bool = false
    var links: Bool = false
    /// True when the source provides a featured creator shelf (not category based).
    var featuredShelf: Bool = false
}

enum SourceError: LocalizedError, Equatable {
    case disabled(String)
    case unsupported
    case notFound
    case blocked(String)
    case http(Int)
    case rateLimited
    case parsing(String)
    case network(String)
    case empty(String)

    var errorDescription: String? {
        switch self {
        case .disabled(let name):
            return "\(name) is turned off in the source configuration."
        case .unsupported:
            return "This source does not support that action."
        case .notFound:
            return "The page was not found."
        case .blocked(let reason):
            return "The source refused the request. \(reason)"
        case .http(let code):
            return "The source returned HTTP \(code)."
        case .rateLimited:
            return "Too many requests. Try again in a moment."
        case .parsing(let what):
            return "The source page could not be read (\(what))."
        case .network(let message):
            return "Network error: \(message)"
        case .empty(let what):
            return what
        }
    }
}
