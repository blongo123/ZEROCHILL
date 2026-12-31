import Foundation
import SwiftData

/// A favorite or Watch Later entry.
@Model
final class SavedItem {
    @Attribute(.unique) var id: String
    var itemID: String
    var listRaw: String
    var title: String
    var thumbnailURL: String?
    var pageURL: String?
    var mediaURL: String?
    var kindRaw: String
    var sourceID: String
    var sourceName: String
    var creator: String?
    var savedAt: Date
    var itemJSON: Data?

    init(
        id: String,
        itemID: String,
        listRaw: String,
        title: String,
        thumbnailURL: String?,
        pageURL: String?,
        mediaURL: String?,
        kindRaw: String,
        sourceID: String,
        sourceName: String,
        creator: String?,
        savedAt: Date,
        itemJSON: Data?
    ) {
        self.id = id
        self.itemID = itemID
        self.listRaw = listRaw
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.mediaURL = mediaURL
        self.kindRaw = kindRaw
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.creator = creator
        self.savedAt = savedAt
        self.itemJSON = itemJSON
    }
}

/// Playback history entry with resume position.
@Model
final class HistoryItem {
    @Attribute(.unique) var id: String
    var itemID: String
    var title: String
    var thumbnailURL: String?
    var pageURL: String?
    var mediaURL: String?
    var kindRaw: String
    var sourceID: String
    var sourceName: String
    var creator: String?
    var watchedAt: Date
    var position: Double
    var duration: Double
    var itemJSON: Data?

    init(
        id: String,
        itemID: String,
        title: String,
        thumbnailURL: String?,
        pageURL: String?,
        mediaURL: String?,
        kindRaw: String,
        sourceID: String,
        sourceName: String,
        creator: String?,
        watchedAt: Date,
        position: Double,
        duration: Double,
        itemJSON: Data?
    ) {
        self.id = id
        self.itemID = itemID
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.mediaURL = mediaURL
        self.kindRaw = kindRaw
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.creator = creator
        self.watchedAt = watchedAt
        self.position = position
        self.duration = duration
        self.itemJSON = itemJSON
    }
}

/// A custom named collection.
@Model
final class MediaCollection {
    @Attribute(.unique) var id: String
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var coverURL: String?

    init(id: String, name: String, createdAt: Date, updatedAt: Date, coverURL: String?) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.coverURL = coverURL
    }
}

/// One saved item inside a collection.
@Model
final class CollectionEntry {
    @Attribute(.unique) var id: String
    var collectionID: String
    var itemID: String
    var title: String
    var thumbnailURL: String?
    var pageURL: String?
    var mediaURL: String?
    var kindRaw: String
    var sourceID: String
    var sourceName: String
    var creator: String?
    var addedAt: Date
    var itemJSON: Data?

    init(
        id: String,
        collectionID: String,
        itemID: String,
        title: String,
        thumbnailURL: String?,
        pageURL: String?,
        mediaURL: String?,
        kindRaw: String,
        sourceID: String,
        sourceName: String,
        creator: String?,
        addedAt: Date,
        itemJSON: Data?
    ) {
        self.id = id
        self.collectionID = collectionID
        self.itemID = itemID
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.mediaURL = mediaURL
        self.kindRaw = kindRaw
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.creator = creator
        self.addedAt = addedAt
        self.itemJSON = itemJSON
    }
}

/// A favorite creator.
@Model
final class FavoriteCreator {
    @Attribute(.unique) var id: String
    var name: String
    var avatarURL: String?
    var pageURL: String
    var sourceID: String
    var sourceName: String
    var addedAt: Date

    init(
        id: String,
        name: String,
        avatarURL: String?,
        pageURL: String,
        sourceID: String,
        sourceName: String,
        addedAt: Date
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.pageURL = pageURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.addedAt = addedAt
    }
}

/// Download metadata. The file itself lives in Documents/Downloads.
@Model
final class DownloadedItem {
    @Attribute(.unique) var id: String
    var itemID: String
    var title: String
    var sourceID: String
    var sourceName: String
    var remoteURL: String
    var localFileName: String?
    var thumbnailURL: String?
    var pageURL: String?
    var kindRaw: String
    var creator: String?
    /// queued, running, paused, completed, failed, canceled
    var stateRaw: String
    var totalBytes: Double
    var createdAt: Date
    var updatedAt: Date
    var errorMessage: String?
    var itemJSON: Data?

    init(
        id: String,
        itemID: String,
        title: String,
        sourceID: String,
        sourceName: String,
        remoteURL: String,
        localFileName: String?,
        thumbnailURL: String?,
        pageURL: String?,
        kindRaw: String,
        creator: String?,
        stateRaw: String,
        totalBytes: Double,
        createdAt: Date,
        updatedAt: Date,
        errorMessage: String?,
        itemJSON: Data?
    ) {
        self.id = id
        self.itemID = itemID
        self.title = title
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.remoteURL = remoteURL
        self.localFileName = localFileName
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.kindRaw = kindRaw
        self.creator = creator
        self.stateRaw = stateRaw
        self.totalBytes = totalBytes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.errorMessage = errorMessage
        self.itemJSON = itemJSON
    }
}

/// Recent Spotlight search.
@Model
final class RecentSearch {
    @Attribute(.unique) var id: String
    var query: String
    var searchedAt: Date

    init(id: String, query: String, searchedAt: Date) {
        self.id = id
        self.query = query
        self.searchedAt = searchedAt
    }
}

/// Smart Cache entry (pre-fetched thumbnail or video).
@Model
final class CacheEntry {
    @Attribute(.unique) var id: String
    var itemID: String
    var title: String
    var thumbnailURL: String?
    var sourceID: String
    /// queued, running, cached, failed, canceled
    var stateRaw: String
    var bytes: Double
    var updatedAt: Date
    var itemJSON: Data?

    init(
        id: String,
        itemID: String,
        title: String,
        thumbnailURL: String?,
        sourceID: String,
        stateRaw: String,
        bytes: Double,
        updatedAt: Date,
        itemJSON: Data?
    ) {
        self.id = id
        self.itemID = itemID
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.sourceID = sourceID
        self.stateRaw = stateRaw
        self.bytes = bytes
        self.updatedAt = updatedAt
        self.itemJSON = itemJSON
    }
}
