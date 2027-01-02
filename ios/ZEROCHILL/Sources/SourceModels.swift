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
    /// Post metadata shared by every file that belongs to one post.
    var postID: String?
    var postText: String?
    var publishedAt: Double?
    var addedAt: Double?
    var tags: [String]?
    /// True for audio files. Audio plays through the same AVPlayer path as video.
    var isAudio: Bool?
    var popularity: Int?
    /// View count when the source reports it (RedGifs). Nil when unknown.
    var views: Int?
    /// Card metadata kept with synced items (Rule34Video favourites and other lists).
    var ratingPercent: Int?
    var ratingVotes: Int?
    var comments: Int?
    var addedText: String?
    var isHD: Bool?
    var previewURL: String?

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
        albumTitle: String? = nil,
        postID: String? = nil,
        postText: String? = nil,
        publishedAt: Double? = nil,
        addedAt: Double? = nil,
        tags: [String]? = nil,
        isAudio: Bool? = nil,
        popularity: Int? = nil,
        views: Int? = nil,
        ratingPercent: Int? = nil,
        ratingVotes: Int? = nil,
        comments: Int? = nil,
        addedText: String? = nil,
        isHD: Bool? = nil,
        previewURL: String? = nil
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
        self.postID = postID
        self.postText = postText
        self.publishedAt = publishedAt
        self.addedAt = addedAt
        self.tags = tags
        self.isAudio = isAudio
        self.popularity = popularity
        self.views = views
        self.ratingPercent = ratingPercent
        self.ratingVotes = ratingVotes
        self.comments = comments
        self.addedText = addedText
        self.isHD = isHD
        self.previewURL = previewURL
    }

    var isPlayable: Bool { kind == .video || mediaURL != nil }
    var isAudioFile: Bool { isAudio == true }
    var isVideoVisual: Bool { kind == .video && !isAudioFile }
    var isPicture: Bool { kind == .image || kind == .animated }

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
    var handle: String?
    var avatarURL: String?
    var pageURL: String
    var sourceID: String
    var sourceName: String
    var mediaCount: Int?

    init(
        id: String,
        name: String,
        handle: String? = nil,
        avatarURL: String? = nil,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        mediaCount: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.handle = handle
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
    /// Username or handle used to find the same creator on other sources.
    var handle: String?
    var avatarURL: String?
    var pageURL: String
    var sourceID: String
    var sourceName: String
    var mediaCount: Int?
    var category: String?
    /// Other source entries for the same person (merged search results).
    var linkedSources: [CreatorSource]?
    var postCount: Int?
    var videoCount: Int?
    var imageCount: Int?

    init(
        id: String? = nil,
        name: String,
        handle: String? = nil,
        avatarURL: String? = nil,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        mediaCount: Int? = nil,
        category: String? = nil,
        linkedSources: [CreatorSource]? = nil,
        postCount: Int? = nil,
        videoCount: Int? = nil,
        imageCount: Int? = nil
    ) {
        self.id = id ?? "\(sourceID)|creator|\(pageURL)"
        self.name = name
        self.handle = handle
        self.avatarURL = avatarURL
        self.pageURL = pageURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.mediaCount = mediaCount
        self.category = category
        self.linkedSources = linkedSources
        self.postCount = postCount
        self.videoCount = videoCount
        self.imageCount = imageCount
    }

    /// Every source entry for this creator, including the main one.
    var allSources: [CreatorSource] {
        var list = [CreatorSource(
            id: id,
            name: name,
            handle: handle,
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
                handle: source.handle,
                avatarURL: source.avatarURL,
                pageURL: source.pageURL,
                sourceID: source.sourceID,
                sourceName: source.sourceName,
                mediaCount: source.mediaCount,
                category: category,
                postCount: source.sourceID == sourceID ? postCount : nil,
                videoCount: source.sourceID == sourceID ? videoCount : nil,
                imageCount: source.sourceID == sourceID ? imageCount : nil
            )
        }
    }

    /// Normalized names, handles and profile names used to match this creator
    /// with the same person on another source.
    var matchKeys: Set<String> {
        var keys = Set<String>()
        func add(_ raw: String?) {
            guard let raw = raw else { return }
            let key = CreatorItem.nameKey(raw)
            if key.count >= 3 { keys.insert(key) }
        }
        add(name)
        add(handle)
        for source in allSources {
            add(source.name)
            add(source.handle)
            if let url = URL(string: source.pageURL) {
                let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
                if let last = parts.last { add(last) }
            }
        }
        return keys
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
        if merged.handle == nil {
            merged.handle = (other.handle ?? variants.first(where: { $0.handle != nil })?.handle)
        }
        if merged.avatarURL == nil {
            merged.avatarURL = variants.first(where: { $0.avatarURL != nil })?.avatarURL
        }
        let counts = variants.compactMap { $0.mediaCount }
        if !counts.isEmpty {
            merged.mediaCount = counts.reduce(0, +)
        }
        let postCounts = [self.postCount, other.postCount].compactMap { $0 }
        if !postCounts.isEmpty { merged.postCount = postCounts.reduce(0, +) }
        let videoCounts = [self.videoCount, other.videoCount].compactMap { $0 }
        if !videoCounts.isEmpty { merged.videoCount = videoCounts.reduce(0, +) }
        let imageCounts = [self.imageCount, other.imageCount].compactMap { $0 }
        if !imageCounts.isEmpty { merged.imageCount = imageCounts.reduce(0, +) }
        return merged
    }

    nonisolated static func nameKey(_ name: String) -> String {
        let key = name.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }.map { String($0) }.joined()
        return key
    }

    /// Merges creators with the same normalized name or handle into one entry
    /// that keeps every source, so a person appears once with media from all
    /// sources.
    nonisolated static func mergedList(_ creators: [CreatorItem]) -> [CreatorItem] {
        var result: [CreatorItem] = []
        var indexByKey: [String: Int] = [:]
        for creator in creators {
            var keys: [String] = []
            let nameKeyValue = nameKey(creator.name)
            if !nameKeyValue.isEmpty { keys.append(nameKeyValue) }
            let handleKeyValue = nameKey(creator.handle ?? "")
            if handleKeyValue.count >= 3, !keys.contains(handleKeyValue) { keys.append(handleKeyValue) }
            if keys.isEmpty { keys.append("id:" + creator.id) }
            if let index = keys.compactMap({ indexByKey[$0] }).first {
                result[index] = result[index].merging(with: creator)
                for key in keys { indexByKey[key] = index }
            } else {
                let index = result.count
                for key in keys { indexByKey[key] = index }
                result.append(creator)
            }
        }
        return result
    }

    /// Keys used to check whether a search result is the same person as this
    /// creator (name, handle and the last part of the profile link).
    static func matchingKeys(for item: CreatorItem) -> Set<String> {
        var keys = Set<String>()
        func add(_ raw: String?) {
            guard let raw = raw else { return }
            let key = nameKey(raw)
            if key.count >= 3 { keys.insert(key) }
        }
        add(item.name)
        add(item.handle)
        if let url = URL(string: item.pageURL) {
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if let last = parts.last { add(last) }
        }
        return keys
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

/// Type filter for post lists, like cum.st (All, Photos, Videos, Audio, Text, Non-text).
enum PostTypeFilter: String, CaseIterable, Identifiable, Codable {
    case all
    case photos
    case videos
    case audio
    case text
    case nonText

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .photos: return "Photos"
        case .videos: return "Videos"
        case .audio: return "Audio"
        case .text: return "Text"
        case .nonText: return "Non-text"
        }
    }
}

/// Sort order for post lists, like cum.st.
enum PostSortOrder: String, CaseIterable, Identifiable, Codable {
    case bestMatch
    case mostRecent
    case oldest
    case importDate
    case popular
    case attachments
    case duration

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bestMatch: return "Best match"
        case .mostRecent: return "Most recent"
        case .oldest: return "Oldest"
        case .importDate: return "Import date"
        case .popular: return "Most popular"
        case .attachments: return "Most attachments"
        case .duration: return "Video length"
        }
    }
}

/// One request for a page of posts (creator page or post search).
struct PostRequest: Equatable {
    var page: Int = 1
    var query: String = ""
    var type: PostTypeFilter = .all
    var sort: PostSortOrder = .mostRecent
    var minDuration: Double? = nil
    var maxDuration: Double? = nil
    var exactMatch: Bool = false
    var tag: String? = nil

    var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasDurationFilter: Bool {
        if let min = minDuration, min > 0 { return true }
        if let max = maxDuration, max > 0, max < 7200 { return true }
        return false
    }

    var hasFilters: Bool {
        type != .all || hasDurationFilter || !normalizedQuery.isEmpty || (tag ?? "").isEmpty == false
    }

    /// Same request with the page replaced. Resets to page 1 when omitted.
    func page(_ number: Int) -> PostRequest {
        var copy = self
        copy.page = max(1, number)
        return copy
    }
}

/// A post from any source: text, tags, date and every attached image/video/audio.
struct MediaPost: Identifiable, Hashable, Codable {
    let id: String
    var sourceID: String
    var sourceName: String
    var creator: String?
    /// Creator page URL (used to load more or filter by tag).
    var creatorID: String?
    var title: String
    var text: String
    var pageURL: String?
    var publishedAt: Double?
    var addedAt: Double?
    var tags: [String]
    var media: [MediaItem]
    var durationSeconds: Double?
    var popularity: Int?
    var views: Int?
    var ratingPercent: Int?
    /// Relative upload time text from the listing card (Rule34Video), like "58 minutes ago".
    var addedText: String?
    /// Comment count shown on the listing card (Rule34Video).
    var comments: Int?
    /// Number of rating votes behind ratingPercent (Rule34Video).
    var ratingVotes: Int?
    /// True when the listing card marks the video as HD (Rule34Video).
    var isHD: Bool?
    /// Short hover/preview MP4 shown on the site listing card (Rule34Video).
    var previewURL: String?

    init(
        id: String,
        sourceID: String,
        sourceName: String,
        creator: String? = nil,
        creatorID: String? = nil,
        title: String,
        text: String = "",
        pageURL: String? = nil,
        publishedAt: Double? = nil,
        addedAt: Double? = nil,
        tags: [String] = [],
        media: [MediaItem] = [],
        durationSeconds: Double? = nil,
        popularity: Int? = nil,
        views: Int? = nil,
        ratingPercent: Int? = nil,
        addedText: String? = nil,
        comments: Int? = nil,
        ratingVotes: Int? = nil,
        isHD: Bool? = nil,
        previewURL: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.creator = creator
        self.creatorID = creatorID
        self.title = title
        self.text = text
        self.pageURL = pageURL
        self.publishedAt = publishedAt
        self.addedAt = addedAt
        self.tags = tags
        self.media = media
        self.durationSeconds = durationSeconds
        self.popularity = popularity
        self.views = views
        self.ratingPercent = ratingPercent
        self.addedText = addedText
        self.comments = comments
        self.ratingVotes = ratingVotes
        self.isHD = isHD
        self.previewURL = previewURL
    }

    var shortTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed.count > 120 ? String(trimmed.prefix(120)) + "…" : trimmed
        }
        let plainText = PostText.displayText(text)
        let firstLine = plainText.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
        let clean = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            return clean.count > 120 ? String(clean.prefix(120)) + "…" : clean
        }
        return "Untitled post"
    }

    var hasVideo: Bool { media.contains { $0.isVideoVisual } }
    var hasImage: Bool { media.contains { $0.isPicture } }
    var hasAudio: Bool { media.contains { $0.isAudioFile } }
    var isTextOnly: Bool { media.isEmpty }
    var mediaCount: Int { media.count }

    /// First thumbnail that exists, used for the post card.
    var thumbnailURL: String? {
        media.compactMap { $0.thumbnailURL }.first
    }

    var primaryMedia: MediaItem? {
        media.first(where: { $0.isVideoVisual }) ?? media.first
    }

    var aspectRatio: Double? {
        media.compactMap { $0.aspectRatio }.first(where: { $0 > 0 })
    }

    /// Explicit tags plus hashtags found in the title and text.
    var allTags: [String] {
        PostText.normalizedTags(tags + PostText.hashtags(in: title + " " + PostText.displayText(text)))
    }

    func matches(type: PostTypeFilter) -> Bool {
        switch type {
        case .all: return true
        case .photos: return hasImage
        case .videos: return hasVideo
        case .audio: return hasAudio
        case .text: return isTextOnly
        case .nonText: return !isTextOnly
        }
    }
}

struct MediaPostPage {
    var posts: [MediaPost]
    var hasMore: Bool
    var total: Int?
    var totalPages: Int?
    var notice: String?
    /// For you taste summary read from the site page (Rule34Video).
    var taste: Rule34TasteSummary?

    init(posts: [MediaPost], hasMore: Bool, total: Int? = nil, totalPages: Int? = nil, notice: String? = nil, taste: Rule34TasteSummary? = nil) {
        self.posts = posts
        self.hasMore = hasMore
        self.total = total
        self.totalPages = totalPages
        self.notice = notice
        self.taste = taste
    }

    static func empty() -> MediaPostPage {
        MediaPostPage(posts: [], hasMore: false, total: nil)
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
