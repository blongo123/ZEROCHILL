import Foundation
import SwiftData
import Combine

enum SavedList: String, CaseIterable {
    case favorites
    case watchLater

    var title: String {
        switch self {
        case .favorites: return "Favorites"
        case .watchLater: return "Watch Later"
        }
    }
}

/// All local library writes go through this store (favorites, Watch Later, history,
/// collections, favorite creators, downloads metadata, recent searches, cache).
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var revision = 0
    private var container: ModelContainer?

    private init() {}

    func configure(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext? { container?.mainContext }

    private func save() {
        try? context?.save()
        revision += 1
    }

    private func fetch<T: PersistentModel>(_ type: T.Type, sortBy: [SortDescriptor<T>] = []) -> [T] {
        guard let context = context else { return [] }
        let descriptor = FetchDescriptor<T>(sortBy: sortBy)
        return (try? context.fetch(descriptor)) ?? []
    }

    static func encode(_ item: MediaItem) -> Data? {
        try? JSONEncoder().encode(item)
    }

    static func decode(_ data: Data?) -> MediaItem? {
        guard let data = data else { return nil }
        return try? JSONDecoder().decode(MediaItem.self, from: data)
    }

    static func item(from saved: SavedItem) -> MediaItem {
        if let decoded = decode(saved.itemJSON) { return decoded }
        return MediaItem(
            id: saved.itemID,
            title: saved.title,
            thumbnailURL: saved.thumbnailURL,
            pageURL: saved.pageURL,
            mediaURL: saved.mediaURL,
            kind: MediaKind(rawValue: saved.kindRaw) ?? .video,
            sourceID: saved.sourceID,
            sourceName: saved.sourceName,
            creator: saved.creator
        )
    }

    static func item(from history: HistoryItem) -> MediaItem {
        if let decoded = decode(history.itemJSON) { return decoded }
        return MediaItem(
            id: history.itemID,
            title: history.title,
            thumbnailURL: history.thumbnailURL,
            pageURL: history.pageURL,
            mediaURL: history.mediaURL,
            kind: MediaKind(rawValue: history.kindRaw) ?? .video,
            sourceID: history.sourceID,
            sourceName: history.sourceName,
            creator: history.creator
        )
    }

    static func item(from entry: CollectionEntry) -> MediaItem {
        if let decoded = decode(entry.itemJSON) { return decoded }
        return MediaItem(
            id: entry.itemID,
            title: entry.title,
            thumbnailURL: entry.thumbnailURL,
            pageURL: entry.pageURL,
            mediaURL: entry.mediaURL,
            kind: MediaKind(rawValue: entry.kindRaw) ?? .video,
            sourceID: entry.sourceID,
            sourceName: entry.sourceName,
            creator: entry.creator
        )
    }

    // MARK: - Favorites and Watch Later

    func isSaved(itemID: String, list: SavedList) -> Bool {
        let raw = list.rawValue
        return fetch(SavedItem.self).contains { $0.itemID == itemID && $0.listRaw == raw }
    }

    @discardableResult
    func toggleSave(_ item: MediaItem, list: SavedList) -> Bool {
        guard let context = context else { return false }
        let raw = list.rawValue
        let id = raw + "|" + item.id
        let existing = fetch(SavedItem.self).filter { $0.id == id }
        if let first = existing.first {
            context.delete(first)
            save()
            if list == .favorites { InterestStore.shared.removeLike(item) }
            return false
        }
        let saved = SavedItem(
            id: id,
            itemID: item.id,
            listRaw: raw,
            title: item.title,
            thumbnailURL: item.thumbnailURL,
            pageURL: item.pageURL,
            mediaURL: item.mediaURL,
            kindRaw: item.kind.rawValue,
            sourceID: item.sourceID,
            sourceName: item.sourceName,
            creator: item.creator,
            savedAt: Date(),
            itemJSON: LibraryStore.encode(item)
        )
        context.insert(saved)
        save()
        if list == .favorites { InterestStore.shared.recordLike(item) }
        return true
    }

    func removeSaved(_ saved: SavedItem) {
        guard let context = context else { return }
        let isFavorite = saved.listRaw == SavedList.favorites.rawValue
        let item = LibraryStore.item(from: saved)
        context.delete(saved)
        save()
        if isFavorite { InterestStore.shared.removeLike(item) }
    }

    func savedItems(list: SavedList) -> [SavedItem] {
        let raw = list.rawValue
        return fetch(SavedItem.self, sortBy: [SortDescriptor(\SavedItem.savedAt, order: .reverse)])
            .filter { $0.listRaw == raw }
    }

    // MARK: - History

    @discardableResult
    func recordWatch(_ item: MediaItem, position: Double, duration: Double) -> Bool {
        guard let context = context, position.isFinite else { return false }
        if position > 1.5 { InterestStore.shared.recordWatch(item) }
        let existing = fetch(HistoryItem.self).filter { $0.id == item.id }
        if duration > 0, position >= duration * 0.96 {
            for entry in existing { context.delete(entry) }
            save()
            return false
        }
        if let entry = existing.first {
            entry.position = max(0, position)
            if duration > 0 { entry.duration = duration }
            entry.watchedAt = Date()
        } else {
            let entry = HistoryItem(
                id: item.id,
                itemID: item.id,
                title: item.title,
                thumbnailURL: item.thumbnailURL,
                pageURL: item.pageURL,
                mediaURL: item.mediaURL,
                kindRaw: item.kind.rawValue,
                sourceID: item.sourceID,
                sourceName: item.sourceName,
                creator: item.creator,
                watchedAt: Date(),
                position: max(0, position),
                duration: max(0, duration),
                itemJSON: LibraryStore.encode(item)
            )
            context.insert(entry)
        }
        save()
        return true
    }

    func removeHistory(_ entry: HistoryItem) {
        guard let context = context else { return }
        context.delete(entry)
        ResumeStore.clear(itemID: entry.itemID)
        save()
    }

    func clearHistory() {
        guard let context = context else { return }
        for entry in fetch(HistoryItem.self) {
            ResumeStore.clear(itemID: entry.itemID)
            context.delete(entry)
        }
        save()
    }

    func history() -> [HistoryItem] {
        fetch(HistoryItem.self, sortBy: [SortDescriptor(\HistoryItem.watchedAt, order: .reverse)])
    }

    // MARK: - Collections

    func collections() -> [MediaCollection] {
        fetch(MediaCollection.self, sortBy: [SortDescriptor(\MediaCollection.updatedAt, order: .reverse)])
    }

    @discardableResult
    func createCollection(name: String) -> MediaCollection? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let context = context else { return nil }
        let collection = MediaCollection(
            id: UUID().uuidString,
            name: trimmed,
            createdAt: Date(),
            updatedAt: Date(),
            coverURL: nil
        )
        context.insert(collection)
        save()
        return collection
    }

    func renameCollection(_ collection: MediaCollection, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        collection.name = trimmed
        collection.updatedAt = Date()
        save()
    }

    func deleteCollection(_ collection: MediaCollection) {
        guard let context = context else { return }
        let cid = collection.id
        for entry in fetch(CollectionEntry.self).filter({ $0.collectionID == cid }) {
            context.delete(entry)
        }
        context.delete(collection)
        save()
    }

    @discardableResult
    func addToCollection(_ item: MediaItem, collectionID: String) -> Bool {
        guard let context = context else { return false }
        let entryID = collectionID + "|" + item.id
        if fetch(CollectionEntry.self).contains(where: { $0.id == entryID }) {
            return false
        }
        let entry = CollectionEntry(
            id: entryID,
            collectionID: collectionID,
            itemID: item.id,
            title: item.title,
            thumbnailURL: item.thumbnailURL,
            pageURL: item.pageURL,
            mediaURL: item.mediaURL,
            kindRaw: item.kind.rawValue,
            sourceID: item.sourceID,
            sourceName: item.sourceName,
            creator: item.creator,
            addedAt: Date(),
            itemJSON: LibraryStore.encode(item)
        )
        context.insert(entry)
        if let collection = fetch(MediaCollection.self).first(where: { $0.id == collectionID }) {
            collection.updatedAt = Date()
            if collection.coverURL == nil {
                collection.coverURL = item.thumbnailURL
            }
        }
        save()
        return true
    }

    func removeEntry(_ entry: CollectionEntry) {
        guard let context = context else { return }
        context.delete(entry)
        save()
    }

    func entries(in collectionID: String) -> [CollectionEntry] {
        fetch(CollectionEntry.self)
            .filter { $0.collectionID == collectionID }
            .sorted { $0.addedAt > $1.addedAt }
    }

    func entryCount(in collectionID: String) -> Int {
        fetch(CollectionEntry.self).filter { $0.collectionID == collectionID }.count
    }

    // MARK: - Favorite creators

    func isFavoriteCreator(_ creatorID: String) -> Bool {
        fetch(FavoriteCreator.self).contains { $0.id == creatorID }
    }

    @discardableResult
    func toggleFavoriteCreator(_ creator: CreatorItem) -> Bool {
        guard let context = context else { return false }
        let existing = fetch(FavoriteCreator.self).filter { $0.id == creator.id }
        if existing.first != nil {
            for item in existing { context.delete(item) }
            save()
            InterestStore.shared.removeFollow(creator)
            return false
        }
        let favorite = FavoriteCreator(
            id: creator.id,
            name: creator.name,
            avatarURL: creator.avatarURL,
            pageURL: creator.pageURL,
            sourceID: creator.sourceID,
            sourceName: creator.sourceName,
            addedAt: Date()
        )
        context.insert(favorite)
        save()
        InterestStore.shared.recordFollow(creator)
        return true
    }

    func favoriteCreators() -> [FavoriteCreator] {
        fetch(FavoriteCreator.self, sortBy: [SortDescriptor(\FavoriteCreator.name, order: .forward)])
    }

    // MARK: - Source account imports

    /// Adds synced favorites or likes that are not in the list yet. Returns how many were added.
    @discardableResult
    func importSyncedItems(_ items: [MediaItem], list: SavedList = .favorites) -> Int {
        var added = 0
        for item in items where !isSaved(itemID: item.id, list: list) {
            if toggleSave(item, list: list) { added += 1 }
        }
        return added
    }

    /// Adds synced creators that are not favorite creators yet. Returns how many were added.
    @discardableResult
    func importSyncedCreators(_ creators: [CreatorItem]) -> Int {
        var added = 0
        for creator in creators where !isFavoriteCreator(creator.id) {
            if toggleFavoriteCreator(creator) { added += 1 }
        }
        return added
    }

    /// Removes R34V and RedGifs favorites and followed creators from the local
    /// Library. Their tabs keep this data themselves.
    func takeTabOnlySourceContent() -> (items: [String: [MediaItem]], creators: [String: [CreatorItem]]) {
        guard let context = context else { return ([:], [:]) }
        let sourceIDs: Set<String> = ["redgifs", "rule34video"]
        var items: [String: [MediaItem]] = [:]
        for saved in fetch(SavedItem.self) where saved.listRaw == SavedList.favorites.rawValue {
            guard sourceIDs.contains(saved.sourceID) else { continue }
            let item = LibraryStore.item(from: saved)
            items[item.sourceID, default: []].append(item)
            context.delete(saved)
        }
        var creators: [String: [CreatorItem]] = [:]
        for favorite in fetch(FavoriteCreator.self) where sourceIDs.contains(favorite.sourceID) {
            let slug = URL(string: favorite.pageURL)?.lastPathComponent
            creators[favorite.sourceID, default: []].append(CreatorItem(
                id: favorite.id,
                name: favorite.name,
                handle: slug,
                avatarURL: favorite.avatarURL,
                pageURL: favorite.pageURL,
                sourceID: favorite.sourceID,
                sourceName: favorite.sourceName
            ))
            context.delete(favorite)
        }
        if !items.isEmpty || !creators.isEmpty { save() }
        return (items, creators)
    }

    // MARK: - Recent searches

    func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, let context = context else { return }
        InterestStore.shared.recordSearch(trimmed)
        let id = trimmed.lowercased()
        let existing = fetch(RecentSearch.self).filter { $0.id == id }
        if let entry = existing.first {
            entry.searchedAt = Date()
        } else {
            context.insert(RecentSearch(id: id, query: trimmed, searchedAt: Date()))
        }
        save()
    }

    func recentSearches(limit: Int = 12) -> [RecentSearch] {
        let all = fetch(RecentSearch.self, sortBy: [SortDescriptor(\RecentSearch.searchedAt, order: .reverse)])
        return Array(all.prefix(limit))
    }

    func removeSearch(_ search: RecentSearch) {
        guard let context = context else { return }
        context.delete(search)
        save()
    }

    func clearSearches() {
        guard let context = context else { return }
        for entry in fetch(RecentSearch.self) {
            context.delete(entry)
        }
        save()
    }

    // MARK: - Downloads

    func downloads() -> [DownloadedItem] {
        fetch(DownloadedItem.self, sortBy: [SortDescriptor(\DownloadedItem.createdAt, order: .reverse)])
    }

    func download(forRemoteURL url: String) -> DownloadedItem? {
        fetch(DownloadedItem.self).first { $0.remoteURL == url }
    }

    func download(id: String) -> DownloadedItem? {
        fetch(DownloadedItem.self).first { $0.id == id }
    }

    @discardableResult
    func createDownload(id: String = UUID().uuidString, item: MediaItem, remoteURL: String) -> DownloadedItem? {
        guard let context = context else { return nil }
        let record = DownloadedItem(
            id: id,
            itemID: item.id,
            title: item.title,
            sourceID: item.sourceID,
            sourceName: item.sourceName,
            remoteURL: remoteURL,
            localFileName: nil,
            thumbnailURL: item.thumbnailURL,
            pageURL: item.pageURL,
            kindRaw: item.kind.rawValue,
            creator: item.creator,
            stateRaw: DownloadState.queued.rawValue,
            totalBytes: 0,
            createdAt: Date(),
            updatedAt: Date(),
            errorMessage: nil,
            itemJSON: LibraryStore.encode(item)
        )
        context.insert(record)
        save()
        InterestStore.shared.recordDownload(item)
        return record
    }

    func updateDownload(_ record: DownloadedItem, _ mutate: (DownloadedItem) -> Void) {
        mutate(record)
        record.updatedAt = Date()
        save()
    }

    func deleteDownload(_ record: DownloadedItem) {
        guard let context = context else { return }
        context.delete(record)
        save()
    }

    // MARK: - Smart Cache

    func cacheEntries() -> [CacheEntry] {
        fetch(CacheEntry.self, sortBy: [SortDescriptor(\CacheEntry.updatedAt, order: .reverse)])
    }

    func upsertCacheEntry(item: MediaItem, state: String, bytes: Double) {
        guard let context = context else { return }
        let id = item.id
        let existing = fetch(CacheEntry.self).filter { $0.id == id }
        if let entry = existing.first {
            entry.stateRaw = state
            entry.bytes = bytes
            entry.updatedAt = Date()
            if entry.itemJSON == nil { entry.itemJSON = LibraryStore.encode(item) }
            if entry.thumbnailURL == nil { entry.thumbnailURL = item.thumbnailURL }
        } else {
            context.insert(CacheEntry(
                id: id,
                itemID: item.id,
                title: item.title,
                thumbnailURL: item.thumbnailURL,
                sourceID: item.sourceID,
                stateRaw: state,
                bytes: bytes,
                updatedAt: Date(),
                itemJSON: LibraryStore.encode(item)
            ))
        }
        save()
    }

    func deleteCacheEntry(_ entry: CacheEntry) {
        guard let context = context else { return }
        context.delete(entry)
        save()
    }

    func clearCache() {
        guard let context = context else { return }
        for entry in fetch(CacheEntry.self) {
            context.delete(entry)
        }
        save()
    }

    // MARK: - Bulk replace (backup restore)

    /// Removes every local record. Used before restoring a backup.
    func eraseAllLocalData() {
        guard let context = context else { return }
        for item in fetch(SavedItem.self) { context.delete(item) }
        for item in fetch(HistoryItem.self) { context.delete(item) }
        for item in fetch(CollectionEntry.self) { context.delete(item) }
        for item in fetch(MediaCollection.self) { context.delete(item) }
        for item in fetch(FavoriteCreator.self) { context.delete(item) }
        for item in fetch(RecentSearch.self) { context.delete(item) }
        for item in fetch(CacheEntry.self) { context.delete(item) }
        save()
    }

    func insertRestored(saved: [SavedItem], history: [HistoryItem], collections: [MediaCollection], entries: [CollectionEntry], creators: [FavoriteCreator], searches: [RecentSearch]) {
        guard let context = context else { return }
        for item in saved { context.insert(item) }
        for item in history { context.insert(item) }
        for item in collections { context.insert(item) }
        for item in entries { context.insert(item) }
        for item in creators { context.insert(item) }
        for item in searches { context.insert(item) }
        save()
    }
}

/// Download lifecycle states shared by the download manager and Library.
enum DownloadState: String {
    case queued
    case running
    case paused
    case completed
    case failed
    case canceled
}
