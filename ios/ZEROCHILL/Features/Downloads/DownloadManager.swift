import Foundation
import Combine

/// URLSession delegate for the background download session. Runs on a private queue and
/// forwards every event to the main-actor DownloadManager.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
    weak var manager: DownloadManager?

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let recordID = DownloadManager.recordID(from: downloadTask.taskDescription) else { return }
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : 0
        let fraction = expected > 0 ? Double(totalBytesWritten) / Double(expected) : 0
        Task { @MainActor [weak manager] in
            manager?.handleProgress(recordID: recordID, totalBytesExpected: expected, fraction: fraction)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let description = downloadTask.taskDescription else { return }
        let parts = description.split(separator: "|", maxSplits: 1).map(String.init)
        let recordID = parts.first ?? description
        let fileName = parts.count > 1 ? parts[1] : "\(UUID().uuidString).mp4"
        let destination = DownloadPaths.fileURL(fileName: fileName)
        var moved = false
        var failure: String?
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: location, to: destination)
            moved = true
        } catch {
            failure = "The file could not be saved: \(error.localizedDescription)"
        }
        Task { @MainActor [weak manager] in
            manager?.handleFinished(recordID: recordID, fileName: fileName, moved: moved, errorMessage: failure)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let recordID = DownloadManager.recordID(from: task.taskDescription) else { return }
        let message = error?.localizedDescription
        let isCancel = (error as NSError?)?.code == NSURLErrorCancelled
        Task { @MainActor [weak manager] in
            manager?.handleCompletion(recordID: recordID, errorMessage: message, isCancelled: isCancel)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [weak manager] in
            manager?.finishBackgroundEvents()
        }
    }
}

/// Background downloads: one URLSession background task per file, files saved in
/// Documents/Downloads (visible in Files), with progress, cancel, retry and duplicate detection.
@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()
    static let sessionIdentifier = "com.blongo123.zerochill.downloads"

    enum EnqueueResult {
        case started
        case duplicate
        case failed(String)
    }

    /// Live progress per download record ID (0...1).
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var activeTasks = 0

    private var session: URLSession?
    private let delegate = DownloadSessionDelegate()
    private var pendingBackgroundCompletion: (() -> Void)?
    private var lastPersistedProgress: [String: Double] = [:]

    private init() {
        delegate.manager = self
    }

    // MARK: - Task descriptions

    nonisolated static func recordID(from taskDescription: String?) -> String? {
        guard let description = taskDescription, !description.isEmpty else { return nil }
        return description.split(separator: "|", maxSplits: 1).first.map(String.init)
    }

    static func taskDescription(recordID: String, fileName: String) -> String {
        recordID + "|" + fileName
    }

    // MARK: - Session

    /// Creates (or reattaches to) the background session. Safe to call more than once.
    func configure() {
        guard session == nil else { return }
        let config = URLSessionConfiguration.background(withIdentifier: DownloadManager.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = 3
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 60 * 60 * 12
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "zerochill.downloads.delegate"
        session = URLSession(configuration: config, delegate: delegate, delegateQueue: queue)
        refreshActiveCount()
    }

    func handleBackgroundEvents(_ completion: @escaping () -> Void) {
        pendingBackgroundCompletion = completion
    }

    func finishBackgroundEvents() {
        let handler = pendingBackgroundCompletion
        pendingBackgroundCompletion = nil
        if let handler = handler {
            DispatchQueue.main.async { handler() }
        }
    }

    // MARK: - Enqueue

    @discardableResult
    func enqueue(item: MediaItem, media: ResolvedMedia) -> EnqueueResult {
        let store = LibraryStore.shared
        guard let url = URL(string: media.url), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return .failed("This media URL cannot be downloaded.")
        }
        if let existing = store.download(forRemoteURL: media.url) {
            let state = DownloadState(rawValue: existing.stateRaw) ?? .queued
            if state == .completed || state == .running || state == .queued || state == .paused {
                return .duplicate
            }
        }
        if store.downloads().contains(where: { $0.itemID == item.id && $0.stateRaw == DownloadState.completed.rawValue }) {
            return .duplicate
        }
        configure()
        guard let session = session else {
            return .failed("The download session is not ready.")
        }
        let fileName = DownloadPaths.safeFileName(for: item, remoteURL: media.url)
        let id = UUID().uuidString
        guard let record = store.createDownload(id: id, item: item, remoteURL: media.url) else {
            return .failed("The download could not be added to the library.")
        }
        store.updateDownload(record) { record in
            record.localFileName = fileName
            record.stateRaw = DownloadState.running.rawValue
            record.errorMessage = nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60 * 60)
        for (name, value) in media.headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if request.value(forHTTPHeaderField: "Referer") == nil, let referer = media.referer, !referer.isEmpty {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        request.allowsCellularAccess = !AppSettings.wifiOnlyDownloadsEnabled()
        let task = session.downloadTask(with: request)
        task.taskDescription = DownloadManager.taskDescription(recordID: id, fileName: fileName)
        progress[id] = 0
        task.resume()
        refreshActiveCount()
        return .started
    }

    // MARK: - Cancel, retry, delete

    func cancel(recordID: String) {
        if let record = LibraryStore.shared.download(id: recordID) {
            LibraryStore.shared.updateDownload(record) { record in
                record.stateRaw = DownloadState.canceled.rawValue
                record.errorMessage = nil
            }
        }
        progress[recordID] = nil
        guard let session = session else { return }
        session.getAllTasks { tasks in
            for task in tasks where DownloadManager.recordID(from: task.taskDescription) == recordID {
                task.cancel()
            }
            Task { @MainActor [weak self] in
                self?.refreshActiveCount()
            }
        }
    }

    /// Resolves the media again (signed links can expire) and starts a fresh download.
    func retry(record: DownloadedItem) async -> EnqueueResult {
        let item = LibraryStore.decode(record.itemJSON) ?? MediaItem(
            id: record.itemID,
            title: record.title,
            thumbnailURL: record.thumbnailURL,
            pageURL: record.pageURL,
            kind: .video,
            sourceID: record.sourceID,
            sourceName: record.sourceName,
            creator: record.creator
        )
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else {
            return .failed("The source for this item is not available.")
        }
        do {
            let resolved = try await adapter.resolveMedia(for: item)
            let candidates = resolved.filter { $0.kind == .video }
            let chosen = candidates.first(where: { $0.url == record.remoteURL }) ?? candidates.first ?? resolved.first
            guard let media = chosen else {
                return .failed("No downloadable media was found for this item.")
            }
            if let existing = LibraryStore.shared.download(id: record.id) {
                LibraryStore.shared.deleteDownload(existing)
            }
            let result = enqueue(item: item, media: media)
            if case .duplicate = result {
                return .failed("This item is already downloading or downloaded.")
            }
            return result
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func delete(record: DownloadedItem) {
        if let fileName = record.localFileName {
            try? FileManager.default.removeItem(at: DownloadPaths.fileURL(fileName: fileName))
        }
        progress[record.id] = nil
        lastPersistedProgress[record.id] = nil
        if let session = session {
            session.getAllTasks { tasks in
                for task in tasks where DownloadManager.recordID(from: task.taskDescription) == record.id {
                    task.cancel()
                }
            }
        }
        LibraryStore.shared.deleteDownload(record)
    }

    // MARK: - Delegate events (main actor)

    func handleProgress(recordID: String, totalBytesExpected: Int64, fraction: Double) {
        progress[recordID] = fraction
        guard let record = LibraryStore.shared.download(id: recordID),
              record.stateRaw == DownloadState.running.rawValue else { return }
        // Persist the total size at most every 5% so SwiftData is not written for every chunk.
        let last = lastPersistedProgress[recordID] ?? -1
        if totalBytesExpected > 0, abs(fraction - last) >= 0.05 {
            lastPersistedProgress[recordID] = fraction
            LibraryStore.shared.updateDownload(record) { record in
                record.totalBytes = Double(totalBytesExpected)
            }
        }
    }

    func handleFinished(recordID: String, fileName: String, moved: Bool, errorMessage: String?) {
        progress[recordID] = nil
        lastPersistedProgress[recordID] = nil
        guard let record = LibraryStore.shared.download(id: recordID) else { return }
        if moved {
            let path = DownloadPaths.fileURL(fileName: fileName).path
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            let size = (attributes?[.size] as? NSNumber)?.doubleValue ?? 0
            LibraryStore.shared.updateDownload(record) { record in
                record.localFileName = fileName
                record.stateRaw = DownloadState.completed.rawValue
                record.totalBytes = size
                record.errorMessage = nil
            }
            Diagnostics.shared.record("downloads", "Saved \(fileName) (\(Int64(size)) bytes)")
        } else if let errorMessage = errorMessage {
            LibraryStore.shared.updateDownload(record) { record in
                record.stateRaw = DownloadState.failed.rawValue
                record.errorMessage = errorMessage
            }
        }
    }

    func handleCompletion(recordID: String, errorMessage: String?, isCancelled: Bool) {
        refreshActiveCount()
        guard let record = LibraryStore.shared.download(id: recordID) else { return }
        guard let errorMessage = errorMessage else {
            // Success is handled in handleFinished. Keep a running state as is.
            return
        }
        progress[recordID] = nil
        if record.stateRaw == DownloadState.completed.rawValue { return }
        let state: DownloadState = isCancelled ? .canceled : .failed
        LibraryStore.shared.updateDownload(record) { record in
            record.stateRaw = state.rawValue
            record.errorMessage = isCancelled ? nil : errorMessage
        }
        if !isCancelled {
            Diagnostics.shared.record("downloads", "Download failed: \(errorMessage)")
        }
    }

    private func refreshActiveCount() {
        guard let session = session else {
            activeTasks = 0
            return
        }
        session.getAllTasks { tasks in
            let count = tasks.count
            Task { @MainActor [weak self] in
                self?.activeTasks = count
            }
        }
    }
}
