import Foundation

/// JSON backup of the local library. No account or server is involved.
struct LibraryBackup: Codable {
    struct SavedRecord: Codable {
        var itemID: String
        var list: String
        var item: MediaItem?
        var title: String
        var thumbnailURL: String?
        var pageURL: String?
        var mediaURL: String?
        var kind: String
        var sourceID: String
        var sourceName: String
        var creator: String?
        var savedAt: Date
    }

    struct HistoryRecord: Codable {
        var itemID: String
        var item: MediaItem?
        var title: String
        var thumbnailURL: String?
        var pageURL: String?
        var mediaURL: String?
        var kind: String
        var sourceID: String
        var sourceName: String
        var creator: String?
        var watchedAt: Date
        var position: Double
        var duration: Double
    }

    struct CollectionRecord: Codable {
        var id: String
        var name: String
        var createdAt: Date
        var updatedAt: Date
        var coverURL: String?
    }

    struct EntryRecord: Codable {
        var collectionID: String
        var itemID: String
        var item: MediaItem?
        var title: String
        var thumbnailURL: String?
        var pageURL: String?
        var mediaURL: String?
        var kind: String
        var sourceID: String
        var sourceName: String
        var creator: String?
        var addedAt: Date
    }

    struct CreatorRecord: Codable {
        var id: String
        var name: String
        var avatarURL: String?
        var pageURL: String
        var sourceID: String
        var sourceName: String
        var addedAt: Date
    }

    struct SearchRecord: Codable {
        var query: String
        var searchedAt: Date
    }

    var app: String
    var formatVersion: Int
    var exportedAt: Date
    var saved: [SavedRecord]
    var history: [HistoryRecord]
    var collections: [CollectionRecord]
    var entries: [EntryRecord]
    var creators: [CreatorRecord]
    var searches: [SearchRecord]

    var summary: String {
        "\(saved.count) saved, \(history.count) history, \(collections.count) collections, \(entries.count) collection items, \(creators.count) creators, \(searches.count) searches"
    }
}

enum BackupError: LocalizedError {
    case notAZeroChillBackup
    case unsupportedVersion(Int)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .notAZeroChillBackup:
            return "This file is not a ZEROCHILL library backup."
        case .unsupportedVersion(let version):
            return "This backup uses format version \(version). This app reads version \(BackupService.currentVersion)."
        case .unreadable:
            return "The backup file could not be read."
        }
    }
}

/// Export and restore of the local library as a JSON file.
@MainActor
enum BackupService {
    static let currentVersion = 1

    static func makeBackup() -> LibraryBackup {
        let store = LibraryStore.shared
        let saved = store.savedItems(list: .favorites).map { record in
            LibraryBackup.SavedRecord(
                itemID: record.itemID,
                list: record.listRaw,
                item: LibraryStore.decode(record.itemJSON),
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kind: record.kindRaw,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                savedAt: record.savedAt
            )
        } + store.savedItems(list: .watchLater).map { record in
            LibraryBackup.SavedRecord(
                itemID: record.itemID,
                list: record.listRaw,
                item: LibraryStore.decode(record.itemJSON),
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kind: record.kindRaw,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                savedAt: record.savedAt
            )
        }
        let history = store.history().map { record in
            LibraryBackup.HistoryRecord(
                itemID: record.itemID,
                item: LibraryStore.decode(record.itemJSON),
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kind: record.kindRaw,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                watchedAt: record.watchedAt,
                position: record.position,
                duration: record.duration
            )
        }
        let collections = store.collections().map { collection in
            LibraryBackup.CollectionRecord(
                id: collection.id,
                name: collection.name,
                createdAt: collection.createdAt,
                updatedAt: collection.updatedAt,
                coverURL: collection.coverURL
            )
        }
        var entries: [LibraryBackup.EntryRecord] = []
        for collection in store.collections() {
            for entry in store.entries(in: collection.id) {
                entries.append(LibraryBackup.EntryRecord(
                    collectionID: entry.collectionID,
                    itemID: entry.itemID,
                    item: LibraryStore.decode(entry.itemJSON),
                    title: entry.title,
                    thumbnailURL: entry.thumbnailURL,
                    pageURL: entry.pageURL,
                    mediaURL: entry.mediaURL,
                    kind: entry.kindRaw,
                    sourceID: entry.sourceID,
                    sourceName: entry.sourceName,
                    creator: entry.creator,
                    addedAt: entry.addedAt
                ))
            }
        }
        let creators = store.favoriteCreators().map { creator in
            LibraryBackup.CreatorRecord(
                id: creator.id,
                name: creator.name,
                avatarURL: creator.avatarURL,
                pageURL: creator.pageURL,
                sourceID: creator.sourceID,
                sourceName: creator.sourceName,
                addedAt: creator.addedAt
            )
        }
        let searches = store.recentSearches(limit: 50).map { search in
            LibraryBackup.SearchRecord(query: search.query, searchedAt: search.searchedAt)
        }
        return LibraryBackup(
            app: "ZEROCHILL",
            formatVersion: currentVersion,
            exportedAt: Date(),
            saved: saved,
            history: history,
            collections: collections,
            entries: entries,
            creators: creators,
            searches: searches
        )
    }

    static func writeBackupToTemporaryFile() throws -> URL {
        let backup = makeBackup()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(backup)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let name = "ZEROCHILL-library-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func readBackup(from url: URL) throws -> LibraryBackup {
        let secured = url.startAccessingSecurityScopedResource()
        defer {
            if secured { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else {
            throw BackupError.unreadable
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(LibraryBackup.self, from: data) else {
            throw BackupError.notAZeroChillBackup
        }
        guard backup.app == "ZEROCHILL" else {
            throw BackupError.notAZeroChillBackup
        }
        guard backup.formatVersion == currentVersion else {
            throw BackupError.unsupportedVersion(backup.formatVersion)
        }
        return backup
    }

    /// Replaces the local library with the backup contents.
    static func restore(_ backup: LibraryBackup) {
        let store = LibraryStore.shared
        store.eraseAllLocalData()

        var savedSeen = Set<String>()
        let saved: [SavedItem] = backup.saved.compactMap { record in
            let id = record.list + "|" + record.itemID
            guard savedSeen.insert(id).inserted else { return nil }
            return SavedItem(
                id: id,
                itemID: record.itemID,
                listRaw: record.list,
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kindRaw: record.kind,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                savedAt: record.savedAt,
                itemJSON: record.item.flatMap { LibraryStore.encode($0) }
            )
        }

        var historySeen = Set<String>()
        var history: [HistoryItem] = []
        for record in backup.history where historySeen.insert(record.itemID).inserted {
            history.append(HistoryItem(
                id: record.itemID,
                itemID: record.itemID,
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kindRaw: record.kind,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                watchedAt: record.watchedAt,
                position: record.position,
                duration: record.duration,
                itemJSON: record.item.flatMap { LibraryStore.encode($0) }
            ))
            if record.duration > 0, record.position >= 5 {
                ResumeStore.save(itemID: record.itemID, seconds: record.position, duration: record.duration)
            } else {
                ResumeStore.clear(itemID: record.itemID)
            }
        }

        var collectionSeen = Set<String>()
        let collections: [MediaCollection] = backup.collections.compactMap { record in
            guard collectionSeen.insert(record.id).inserted else { return nil }
            return MediaCollection(
                id: record.id,
                name: record.name,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt,
                coverURL: record.coverURL
            )
        }

        var entrySeen = Set<String>()
        let entries: [CollectionEntry] = backup.entries.compactMap { record in
            guard collectionSeen.contains(record.collectionID) else { return nil }
            let id = record.collectionID + "|" + record.itemID
            guard entrySeen.insert(id).inserted else { return nil }
            return CollectionEntry(
                id: id,
                collectionID: record.collectionID,
                itemID: record.itemID,
                title: record.title,
                thumbnailURL: record.thumbnailURL,
                pageURL: record.pageURL,
                mediaURL: record.mediaURL,
                kindRaw: record.kind,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                creator: record.creator,
                addedAt: record.addedAt,
                itemJSON: record.item.flatMap { LibraryStore.encode($0) }
            )
        }

        var creatorSeen = Set<String>()
        let creators: [FavoriteCreator] = backup.creators.compactMap { record in
            guard creatorSeen.insert(record.id).inserted else { return nil }
            return FavoriteCreator(
                id: record.id,
                name: record.name,
                avatarURL: record.avatarURL,
                pageURL: record.pageURL,
                sourceID: record.sourceID,
                sourceName: record.sourceName,
                addedAt: record.addedAt
            )
        }

        var searchSeen = Set<String>()
        let searches: [RecentSearch] = backup.searches.compactMap { record in
            let trimmed = record.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { return nil }
            let id = trimmed.lowercased()
            guard searchSeen.insert(id).inserted else { return nil }
            return RecentSearch(id: id, query: trimmed, searchedAt: record.searchedAt)
        }

        store.insertRestored(
            saved: saved,
            history: history,
            collections: collections,
            entries: entries,
            creators: creators,
            searches: searches
        )
    }
}
