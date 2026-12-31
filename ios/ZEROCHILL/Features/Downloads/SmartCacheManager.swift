import Foundation
import Combine
import BackgroundTasks

/// State of one Smart Cache entry.
enum CacheState: String {
    case queued
    case running
    case cached
    case failed
    case canceled
}

/// Smart Cache: pre-fetches thumbnails and small video copies (up to 60 MB each) of
/// Favorites, Watch Later and recent history into the app cache folder. Runs as an in-app
/// batch while the app is active, or from a background app-refresh task when iOS grants one.
@MainActor
final class SmartCacheManager: ObservableObject {
    static let shared = SmartCacheManager()
    static let taskIdentifier = "com.blongo123.zerochill.refresh"
    static let maxVideoBytes: Int64 = 60 * 1024 * 1024
    static let maxImageBytes: Int64 = 4 * 1024 * 1024

    @Published private(set) var isRunning = false
    @Published private(set) var currentTitle: String?
    @Published private(set) var batchDone = 0
    @Published private(set) var batchTotal = 0

    private var batchTask: Task<Void, Never>?
    private var registered = false

    private init() {}

    // MARK: - Setup

    func configure() {
        registerBackgroundTaskIfNeeded()
        updateBackgroundSchedule()
    }

    private func registerBackgroundTaskIfNeeded() {
        guard !registered else { return }
        registered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: SmartCacheManager.taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                SmartCacheManager.shared.handleBackgroundRefresh(refreshTask)
            }
        }
    }

    /// Submits or cancels the background refresh request to match the Smart Cache setting.
    func updateBackgroundSchedule() {
        guard AppSettings.smartCacheEnabledPreference() else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: SmartCacheManager.taskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: SmartCacheManager.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Diagnostics.shared.record("cache", "Background refresh not scheduled: \(error.localizedDescription)")
        }
    }

    private func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        updateBackgroundSchedule()
        task.expirationHandler = {
            Task { @MainActor in
                SmartCacheManager.shared.cancelBatch()
            }
        }
        guard AppSettings.smartCacheEnabledPreference(), !isRunning else {
            task.setTaskCompleted(success: true)
            return
        }
        let batch = AppSettings.smartCacheBatchSizePreference()
        let items = seeds(limit: batch)
        guard !items.isEmpty else {
            task.setTaskCompleted(success: true)
            return
        }
        startBatch(items: items)
        Task { @MainActor in
            while SmartCacheManager.shared.isRunning {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            task.setTaskCompleted(success: true)
        }
    }

    // MARK: - Files

    var cacheDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("SmartCache", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func fileURL(for key: String, ext: String) -> URL {
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return cacheDirectory.appendingPathComponent(String(format: "%08x", UInt(hash & 0xffff_ffff)) + "." + ext)
    }

    func cachedThumbnailURL(for itemID: String) -> URL? {
        let url = fileURL(for: itemID + "|thumb", ext: "img")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func cachedVideoURL(for itemID: String) -> URL? {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else { return nil }
        let prefix = String(format: "%08x", SmartCacheManager.hash(itemID + "|video"))
        return files.first { $0.lastPathComponent.hasPrefix(prefix + ".") && $0.pathExtension != "img" }
    }

    private static func hash(_ key: String) -> UInt64 {
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return hash & 0xffff_ffff
    }

    /// Total size of the Smart Cache folder in bytes.
    func totalCacheBytes() -> Int64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: - Seeds

    /// Items worth pre-fetching: Favorites, then Watch Later, then recent history, without duplicates.
    func seeds(limit: Int) -> [MediaItem] {
        let store = LibraryStore.shared
        var result: [MediaItem] = []
        var seen = Set<String>()
        func add(_ item: MediaItem) {
            if seen.insert(item.id).inserted {
                result.append(item)
            }
        }
        for record in store.savedItems(list: .favorites) { add(LibraryStore.item(from: record)) }
        for record in store.savedItems(list: .watchLater) { add(LibraryStore.item(from: record)) }
        for record in store.history() { add(LibraryStore.item(from: record)) }
        return Array(result.prefix(max(limit, 0)))
    }

    // MARK: - Batch control

    func startBatch(items: [MediaItem]) {
        guard !isRunning else { return }
        let list = items
        guard !list.isEmpty else { return }
        isRunning = true
        batchDone = 0
        batchTotal = list.count
        currentTitle = nil
        for item in list {
            LibraryStore.shared.upsertCacheEntry(item: item, state: CacheState.queued.rawValue, bytes: 0)
        }
        batchTask = Task { [weak self] in
            for item in list {
                if Task.isCancelled { break }
                await self?.cache(item: item)
                self?.batchDone += 1
            }
            self?.isRunning = false
            self?.currentTitle = nil
            self?.batchTask = nil
        }
    }

    func cancelBatch() {
        batchTask?.cancel()
        batchTask = nil
        let wasRunning = isRunning
        isRunning = false
        currentTitle = nil
        guard wasRunning else { return }
        for entry in LibraryStore.shared.cacheEntries() {
            if entry.stateRaw == CacheState.queued.rawValue || entry.stateRaw == CacheState.running.rawValue {
                LibraryStore.shared.upsertCacheEntry(item: item(from: entry), state: CacheState.canceled.rawValue, bytes: entry.bytes)
            }
        }
    }

    func clearCache() {
        cancelBatch()
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.removeItem(at: file)
            }
        }
        LibraryStore.shared.clearCache()
    }

    private func item(from entry: CacheEntry) -> MediaItem {
        LibraryStore.decode(entry.itemJSON) ?? MediaItem(
            id: entry.itemID,
            title: entry.title,
            thumbnailURL: entry.thumbnailURL,
            sourceID: entry.sourceID,
            sourceName: "",
            kind: .video
        )
    }

    // MARK: - Caching one item

    private func cache(item: MediaItem) async {
        let store = LibraryStore.shared
        currentTitle = item.shortTitle
        store.upsertCacheEntry(item: item, state: CacheState.running.rawValue, bytes: 0)
        var bytes: Int64 = 0

        // 1. Thumbnail
        if let thumb = item.thumbnailURL, let url = URL(string: thumb) {
            let destination = fileURL(for: item.id + "|thumb", ext: "img")
            if FileManager.default.fileExists(atPath: destination.path) {
                bytes += SmartCacheManager.fileSize(destination)
            } else if let size = await SmartCacheManager.fetchToFile(url: url, headers: [:], destination: destination, maxBytes: SmartCacheManager.maxImageBytes) {
                bytes += size
            }
        }
        if Task.isCancelled {
            store.upsertCacheEntry(item: item, state: CacheState.canceled.rawValue, bytes: Double(bytes))
            return
        }

        // 2. Small video copy
        if item.kind == .video, let adapter = SourceRegistry.shared.adapter(id: item.sourceID) {
            do {
                let resolved = try await adapter.resolveMedia(for: item)
                if let video = resolved.first(where: { $0.kind == .video }), let url = URL(string: video.url) {
                    let rawExt = url.pathExtension.lowercased()
                    let ext = (!rawExt.isEmpty && rawExt.count <= 5 && rawExt.allSatisfy { $0.isLetter || $0.isNumber }) ? rawExt : "mp4"
                    let destination = fileURL(for: item.id + "|video", ext: ext)
                    if FileManager.default.fileExists(atPath: destination.path) {
                        bytes += SmartCacheManager.fileSize(destination)
                    } else {
                        var headers = video.headers
                        if headers["Referer"] == nil, let referer = video.referer, !referer.isEmpty {
                            headers["Referer"] = referer
                        }
                        if let size = await SmartCacheManager.fetchToFile(url: url, headers: headers, destination: destination, maxBytes: SmartCacheManager.maxVideoBytes) {
                            bytes += size
                        }
                    }
                }
            } catch is CancellationError {
                store.upsertCacheEntry(item: item, state: CacheState.canceled.rawValue, bytes: Double(bytes))
                return
            } catch {
                Diagnostics.shared.record("cache", "Resolve failed for \(item.sourceID): \(error.localizedDescription)")
            }
        }
        if Task.isCancelled {
            store.upsertCacheEntry(item: item, state: CacheState.canceled.rawValue, bytes: Double(bytes))
            return
        }
        store.upsertCacheEntry(item: item, state: CacheState.cached.rawValue, bytes: Double(bytes))
    }

    private static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Downloads to a temporary file, enforces the size limit, then moves the file into place.
    private nonisolated static func fetchToFile(url: URL, headers: [String: String], destination: URL, maxBytes: Int64) async -> Int64? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        do {
            let (temp, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            let fm = FileManager.default
            let size = ((try? fm.attributesOfItem(atPath: temp.path))?[.size] as? NSNumber)?.int64Value ?? 0
            guard size > 0, size <= maxBytes else {
                try? fm.removeItem(at: temp)
                return nil
            }
            if fm.fileExists(atPath: destination.path) {
                try? fm.removeItem(at: destination)
            }
            try fm.moveItem(at: temp, to: destination)
            return size
        } catch {
            return nil
        }
    }
}
