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

/// One source entry of a creator. A merged creator can list several of these
/// when the same person is found on more than one source.
struct CreatorSource: Hashable, Codable {
    var id: String
    var name: String
    var avatarURL: String?
    var pageURL: String
    var sourceID: String
    var sourceName: String
    var mediaCount: Int?

    init(
        id: String,
        name: String,
        avatarURL: String? = nil,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        mediaCount: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.pageURL = pageURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.mediaCount = mediaCount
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
    /// Other source entries for the same person (merged search results).
    var linkedSources: [CreatorSource]?

    init(
        id: String? = nil,
        name: String,
        avatarURL: String? = nil,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        mediaCount: Int? = nil,
        category: String? = nil,
        linkedSources: [CreatorSource]? = nil
    ) {
        self.id = id ?? "\(sourceID)|creator|\(pageURL)"
        self.name = name
        self.avatarURL = avatarURL
        self.pageURL = pageURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.mediaCount = mediaCount
        self.category = category
        self.linkedSources = linkedSources
    }

    /// Every source entry for this creator, including the main one.
    var allSources: [CreatorSource] {
        var list = [CreatorSource(
            id: id,
            name: name,
            avatarURL: avatarURL,
            pageURL: pageURL,
            sourceID: sourceID,
            sourceName: sourceName,
            mediaCount: mediaCount
        )]
        for source in linkedSources ?? [] where !list.contains(where: {
            $0.sourceID == source.sourceID && $0.pageURL.lowercased() == source.pageURL.lowercased()
        }) {
            list.append(source)
        }
        return list
    }

    var sourceNames: [String] {
        var names: [String] = []
        for source in allSources where !names.contains(source.sourceName) {
            names.append(source.sourceName)
        }
        return names
    }

    /// One creator entry per source, used to load media from every source.
    var sourceVariants: [CreatorItem] {
        allSources.map { source in
            CreatorItem(
                id: source.id,
                name: source.name,
                avatarURL: source.avatarURL,
                pageURL: source.pageURL,
                sourceID: source.sourceID,
                sourceName: source.sourceName,
                mediaCount: source.mediaCount,
                category: category
            )
        }
    }

    /// Combines this creator with another entry of the same person.
    func merging(with other: CreatorItem) -> CreatorItem {
        var variants = allSources
        for source in other.allSources {
            if let index = variants.firstIndex(where: {
                $0.sourceID == source.sourceID && $0.pageURL.lowercased() == source.pageURL.lowercased()
            }) {
                variants[index] = source
            } else {
                variants.append(source)
            }
        }
        var merged = self
        merged.linkedSources = Array(variants.dropFirst())
        if merged.avatarURL == nil {
            merged.avatarURL = variants.first(where: { $0.avatarURL != nil })?.avatarURL
        }
        let counts = variants.compactMap { $0.mediaCount }
        if !counts.isEmpty {
            merged.mediaCount = counts.reduce(0, +)
        }
        return merged
    }

    nonisolated static func nameKey(_ name: String) -> String {
        let key = name.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }.map { String($0) }.joined()
        return key
    }

    /// Merges creators with the same normalized name into one entry that keeps
    /// every source, so a person appears once with media from all sources.
    nonisolated static func mergedList(_ creators: [CreatorItem]) -> [CreatorItem] {
        var result: [CreatorItem] = []
        var indexByName: [String: Int] = [:]
        var indexById: [String: Int] = [:]
        for creator in creators {
            let rawKey = nameKey(creator.name)
            let key = rawKey.isEmpty ? "id:" + creator.id : rawKey
            if let index = indexByName[key] {
                result[index] = result[index].merging(with: creator)
            } else if let index = indexById[creator.id] {
                result[index] = result[index].merging(with: creator)
            } else {
                indexByName[key] = result.count
                indexById[creator.id] = result.count
                result.append(creator)
            }
        }
        return result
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

enum SourceError: LocalizedError, Equatable, Sendable {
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
