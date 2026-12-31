import AVFoundation
import AVKit
import Combine
import Foundation

/// AVPlayer wrapper with play/pause, speed, seeking, resume saving, PiP state
/// and a clear failure state.
@MainActor
final class PlayerViewModel: ObservableObject {
    enum Status: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    let player = AVPlayer()

    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var status: Status = .idle
    @Published var speed: Double = 1.0
    @Published private(set) var isMuted: Bool = false
    @Published private(set) var isPiPActive: Bool = false
    @Published private(set) var isPiPPossible: Bool = false
    @Published private(set) var pipError: String?

    var onEnded: (() -> Void)?
    var onProgress: ((Double, Double) -> Void)?

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?

    private var itemID: String = ""
    private var shouldAutoplay = true
    private var pendingStartTime: Double?
    private var lastSavedTime: Double = -100
    private var pipController: AVPictureInPictureController?

    private var lastURL: URL?
    private var lastHeaders: [String: String] = [:]

    init() {
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true
        addTimeObserver()
    }

    var hasItem: Bool { player.currentItem != nil }

    var canRetry: Bool { lastURL != nil }

    // MARK: - Loading

    func load(
        url: URL,
        headers: [String: String],
        itemID: String,
        startTime: Double?,
        autoplay: Bool,
        muted: Bool
    ) {
        if lastURL == url && status == .ready {
            // Same stream: keep buffering state and just honor the new start/play request.
            if let start = startTime, start > 1, abs(start - currentTime) > 2 {
                pendingStartTime = start
                seek(to: start)
            }
            shouldAutoplay = autoplay
            player.isMuted = muted
            isMuted = muted
            if autoplay {
                play()
            } else {
                pause()
            }
            return
        }

        clearObservers()
        lastURL = url
        lastHeaders = headers
        self.itemID = itemID
        shouldAutoplay = autoplay
        pendingStartTime = startTime
        currentTime = startTime ?? 0
        duration = 0
        lastSavedTime = -100
        pipError = nil
        status = .loading
        isBuffering = autoplay
        isPlaying = false

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: url)
        } else {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        let item = AVPlayerItem(asset: asset)
        observeItem(item)
        player.isMuted = muted
        isMuted = muted
        player.replaceCurrentItem(with: item)
    }

    private func observeItem(_ item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            let newStatus = observed.status
            let message = observed.error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.handleItemStatus(newStatus, errorMessage: message)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEnded()
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            let message = error?.localizedDescription ?? "The stream stopped unexpectedly."
            Task { @MainActor [weak self] in
                self?.fail(message)
            }
        }
    }

    private func handleItemStatus(_ itemStatus: AVPlayerItem.Status, errorMessage: String?) {
        switch itemStatus {
        case .readyToPlay:
            if let item = player.currentItem {
                let seconds = item.duration.seconds
                if seconds.isFinite, seconds > 0 {
                    duration = seconds
                }
            }
            status = .ready
            isBuffering = false
            if let start = pendingStartTime {
                pendingStartTime = nil
                if start > 1 {
                    seek(to: start)
                }
            }
            if shouldAutoplay {
                play()
            } else {
                pause()
            }
        case .failed:
            fail(errorMessage ?? "This stream could not be played.")
        case .unknown:
            status = .loading
        @unknown default:
            status = .loading
        }
    }

    func fail(_ message: String) {
        status = .failed(message)
        isPlaying = false
        isBuffering = false
        Diagnostics.shared.record("player", "Playback failed: \(message)")
    }

    /// Reloads the current stream from the last known position.
    func retry() {
        guard let url = lastURL else { return }
        let resumeAt = currentTime > 1 ? currentTime : pendingStartTime
        lastURL = nil
        load(
            url: url,
            headers: lastHeaders,
            itemID: itemID,
            startTime: resumeAt,
            autoplay: true,
            muted: isMuted
        )
    }

    // MARK: - Transport

    func play() {
        guard status == .ready else {
            shouldAutoplay = true
            return
        }
        shouldAutoplay = true
        player.playImmediately(atRate: Float(speed))
        isPlaying = true
    }

    func pause() {
        shouldAutoplay = false
        player.pause()
        isPlaying = false
        saveNow()
    }

    func togglePlay() {
        if isPlaying {
            pause()
            return
        }
        if case .failed = status { return }
        play()
    }

    func setSpeed(_ value: Double) {
        let clamped = min(max(value, 0.25), 3.0)
        speed = clamped
        if isPlaying {
            player.rate = Float(clamped)
        }
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        player.isMuted = muted
    }

    func skip(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        currentTime = target
        let time = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if self.shouldAutoplay && self.status == .ready && self.player.rate == 0 {
                    self.player.playImmediately(atRate: Float(self.speed))
                    self.isPlaying = true
                }
            }
        }
    }

    func beginScrubbing() {
        // The view controls the preview value while dragging.
    }

    func previewScrub(to seconds: Double) {
        currentTime = seconds
    }

    func endScrubbing(to seconds: Double) {
        seek(to: seconds)
        saveNow()
    }

    // MARK: - Observers

    private func addTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                self?.handleTime(seconds)
            }
        }
    }

    private func handleTime(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = max(0, seconds)
        if duration <= 0, let itemDuration = player.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }
        if abs(seconds - lastSavedTime) >= 2.0 {
            lastSavedTime = seconds
            if !itemID.isEmpty, duration > 0 {
                ResumeStore.save(itemID: itemID, seconds: seconds, duration: duration)
                onProgress?(seconds, duration)
            }
        }
    }

    private func handleEnded() {
        isPlaying = false
        isBuffering = false
        if duration > 0 {
            currentTime = duration
        }
        if !itemID.isEmpty {
            ResumeStore.clear(itemID: itemID)
        }
        lastSavedTime = -100
        if duration > 0 {
            onProgress?(duration, duration)
        }
        onEnded?()
    }

    func saveNow() {
        guard !itemID.isEmpty, duration > 0, currentTime.isFinite else { return }
        ResumeStore.save(itemID: itemID, seconds: currentTime, duration: duration)
        lastSavedTime = currentTime
        onProgress?(currentTime, duration)
    }

    private func clearObservers() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver = endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failObserver = failObserver {
            NotificationCenter.default.removeObserver(failObserver)
            self.failObserver = nil
        }
    }

    /// Stops playback and releases the current item. Call when the player closes.
    func tearDown() {
        saveNow()
        shouldAutoplay = false
        player.pause()
        isPlaying = false
        clearObservers()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Picture in picture

    func setPiPPossible(_ possible: Bool) {
        isPiPPossible = possible
    }

    func attachPiPController(_ controller: AVPictureInPictureController?) {
        pipController = controller
        isPiPPossible = controller != nil
    }

    func togglePiP() {
        guard let controller = pipController else {
            pipError = "Picture in picture is not available for this stream."
            return
        }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        } else {
            pipError = "Picture in picture is not ready yet. Try again in a moment."
        }
    }

    var isPiPControllerActive: Bool {
        pipController?.isPictureInPictureActive ?? false
    }

    func pipDidStart() {
        isPiPActive = true
        pipError = nil
    }

    func pipDidStop() {
        isPiPActive = false
    }

    func pipDidFail(_ message: String) {
        isPiPActive = false
        pipError = message
    }

    func pipRestoreUI() {
        isPiPActive = false
    }
}
