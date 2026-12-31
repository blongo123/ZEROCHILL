import SwiftUI
import AVKit

/// Everything the player needs to start playback for one item.
struct PlaybackRequest: Identifiable {
    let id = UUID()
    var item: MediaItem
    var media: ResolvedMedia?
    var queue: [ResolvedMedia]
    var startTime: Double?
    var autoplay: Bool
    var muted: Bool

    init(
        item: MediaItem,
        media: ResolvedMedia? = nil,
        queue: [ResolvedMedia] = [],
        startTime: Double? = nil,
        autoplay: Bool = true,
        muted: Bool = false
    ) {
        self.item = item
        self.media = media
        self.queue = queue
        self.startTime = startTime
        self.autoplay = autoplay
        self.muted = muted
    }
}

/// Full-screen native player with custom controls:
/// play/pause, seek bar, speed, double-tap seek, fullscreen landscape rotation,
/// picture-in-picture, resume position and an error screen with retry.
@MainActor
struct PlayerScreen: View {
    let request: PlaybackRequest
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = PlayerViewModel()

    @State private var playlist: [ResolvedMedia] = []
    @State private var index = 0
    @State private var isPreparing = true
    @State private var prepareError: String?
    @State private var controlsVisible = true
    @State private var isFullscreen = false
    @State private var hideTask: Task<Void, Never>?
    @State private var skipFeedback: String?
    @State private var skipFeedbackTask: Task<Void, Never>?
    @State private var showSave = false
    @State private var downloadAlert: String?

    private let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        GeometryReader { proxy in
            let rotated = isFullscreen && proxy.size.height > proxy.size.width
            let contentWidth = rotated ? proxy.size.height : proxy.size.width
            let contentHeight = rotated ? proxy.size.width : proxy.size.height

            ZStack {
                stage(width: contentWidth, height: contentHeight)
                    .frame(width: contentWidth, height: contentHeight)
                    .rotationEffect(.degrees(rotated ? 90 : 0))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Color.black.ignoresSafeArea())
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSave) {
            MediaSaveSheet(item: request.item)
                .environmentObject(theme)
        }
        .alert("Download", isPresented: Binding(get: { downloadAlert != nil }, set: { if !$0 { downloadAlert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloadAlert ?? "")
        }
        .task {
            await prepare()
        }
        .onDisappear {
            hideTask?.cancel()
            skipFeedbackTask?.cancel()
            model.tearDown()
        }
    }

    // MARK: - Stage

    private func stage(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color.black

            PlayerSurface(player: model.player, model: model)
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, coordinateSpace: .local) { location in
                    handleDoubleTap(location, width: width)
                }
                .onTapGesture {
                    toggleControls()
                }

            if isPreparing {
                loadingOverlay(text: "Preparing playback…")
            } else if let error = prepareError {
                errorOverlay(title: "Could not load this item", message: error) {
                    Task { await prepare() }
                }
            } else if case .failed(let message) = model.status {
                errorOverlay(title: "Playback error", message: message) {
                    retryPlayback()
                }
            } else if model.status == .loading && model.isBuffering {
                loadingOverlay(text: "Buffering…")
            }

            if let feedback = skipFeedback {
                Text(feedback)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.65), in: Capsule(style: .continuous))
                    .transition(.opacity)
            }

            if controlsVisible && !isPreparing && prepareError == nil && !isFailed {
                controlsOverlay(width: width, height: height)
                    .transition(.opacity)
            }
        }
        .clipped()
    }

    private var isFailed: Bool {
        if case .failed = model.status { return true }
        return false
    }

    // MARK: - Controls

    private func controlsOverlay(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.62), Color.black.opacity(0.08), Color.black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                transportControls
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.horizontal, 16)
            .padding(.vertical, isFullscreen ? 12 : 18)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if playlist.count > 1 {
                    Text("\(index + 1) of \(playlist.count)")
                        .font(theme.font(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            Spacer(minLength: 0)
            Button {
                hideTask?.cancel()
                showSave = true
            } label: {
                controlIcon("bookmark", label: "Save item")
            }
            .buttonStyle(.plain)
            if !request.item.sourceName.isEmpty {
                SourceBadge(text: request.item.sourceName)
            }
        }
    }

    private var transportControls: some View {
        HStack(spacing: 34) {
            Button {
                skip(by: -10)
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back 10 seconds")

            Button {
                theme.tapFeedback()
                model.togglePlay()
                scheduleHideControls()
            } label: {
                ZStack {
                    Circle()
                        .fill(theme.palette.accent)
                        .frame(width: 74, height: 74)
                    if model.isBuffering && model.isPlaying {
                        ProgressView()
                            .tint(theme.palette.onAccent)
                    } else {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .heavy))
                            .foregroundStyle(theme.palette.onAccent)
                            .offset(x: model.isPlaying ? 0 : 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isPlaying ? "Pause" : "Play")

            Button {
                skip(by: 10)
            } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Forward 10 seconds")
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text(formatTime(model.currentTime))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(minWidth: 44, alignment: .leading)

                PlayerSeekBar(
                    current: model.currentTime,
                    duration: model.duration,
                    accent: theme.palette.accent,
                    onScrubStart: {
                        model.beginScrubbing()
                        hideTask?.cancel()
                    },
                    onScrub: { value in
                        model.previewScrub(to: value)
                    },
                    onScrubEnd: { value in
                        model.endScrubbing(to: value)
                        scheduleHideControls()
                    }
                )

                Text(formatTime(model.duration))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(minWidth: 44, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Button {
                    model.toggleMute()
                    scheduleHideControls()
                } label: {
                    controlIcon(model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: model.isMuted ? "Unmute" : "Mute")
                }
                .buttonStyle(.plain)

                Button {
                    startDownload()
                } label: {
                    controlIcon("arrow.down.circle", label: "Download video")
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(speeds, id: \.self) { value in
                        Button {
                            model.setSpeed(value)
                            scheduleHideControls()
                        } label: {
                            if abs(model.speed - value) < 0.01 {
                                Label("\(formatSpeed(value))", systemImage: "checkmark")
                            } else {
                                Text(formatSpeed(value))
                            }
                        }
                    }
                } label: {
                    Text(formatSpeed(model.speed))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.45), in: Capsule(style: .continuous))
                }
                .accessibilityLabel("Playback speed")

                Spacer(minLength: 0)

                Button {
                    model.togglePiP()
                    scheduleHideControls()
                } label: {
                    controlIcon("pip.enter", label: "Picture in picture")
                }
                .buttonStyle(.plain)
                .opacity(model.isPiPPossible ? 1 : 0.45)

                Button {
                    toggleFullscreen()
                } label: {
                    controlIcon(isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", label: isFullscreen ? "Exit fullscreen" : "Fullscreen landscape")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func controlIcon(_ name: String, label: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color.black.opacity(0.45), in: Circle())
            .accessibilityLabel(label)
    }

    private var displayTitle: String {
        let title = request.item.shortTitle
        return title
    }

    private func loadingOverlay(text: String) -> some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(theme.palette.accent)
            Text(text)
                .font(theme.font(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(24)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func errorOverlay(title: String, message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(theme.palette.destructive.opacity(0.16))
                    .frame(width: 72, height: 72)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(theme.palette.destructive)
            }
            Text(title)
                .font(theme.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(theme.font(size: 13))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    retry()
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(theme.font(size: 15, weight: .bold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .foregroundStyle(theme.palette.onAccent)
                        .background(theme.palette.accent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    close()
                } label: {
                    Text("Close")
                        .font(theme.font(size: 15, weight: .semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .foregroundStyle(.white)
                        .background(Color.white.opacity(0.14), in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
        )
        .padding(.horizontal, 24)
    }

    // MARK: - Actions

    private func prepare() async {
        isPreparing = true
        prepareError = nil

        if !request.queue.isEmpty {
            playlist = request.queue
            index = 0
            startPlayback(startTime: request.startTime)
            isPreparing = false
            return
        }
        if let media = request.media {
            playlist = [media]
            index = 0
            startPlayback(startTime: request.startTime)
            isPreparing = false
            return
        }
        guard let adapter = SourceRegistry.shared.adapter(id: request.item.sourceID) else {
            prepareError = "The source for this item is not available right now."
            isPreparing = false
            return
        }
        do {
            let media = try await adapter.resolveMedia(for: request.item)
            let playable = media.filter { $0.kind == .video }
            let chosen = playable.isEmpty ? media : playable
            guard !chosen.isEmpty else {
                prepareError = "No playable video was found for this item."
                isPreparing = false
                return
            }
            playlist = chosen
            index = 0
            let start = request.startTime ?? ResumeStore.seconds(for: request.item.id)
            startPlayback(startTime: start)
            isPreparing = false
        } catch {
            prepareError = error.localizedDescription
            Diagnostics.shared.record("player", "Resolve failed: \(error.localizedDescription)")
            isPreparing = false
        }
    }

    private func startPlayback(startTime: Double?) {
        guard index < playlist.count else { return }
        let media = playlist[index]
        guard let url = URL(string: media.url) else {
            model.fail("The media URL was not valid.")
            return
        }
        var headers = media.headers
        if headers["Referer"] == nil, let referer = media.referer, !referer.isEmpty {
            headers["Referer"] = referer
        }
        let start = startTime ?? ResumeStore.seconds(for: request.item.id)
        model.onEnded = {
            handlePlaybackEnded()
        }
        model.onProgress = { seconds, duration in
            LibraryStore.shared.recordWatch(request.item, position: seconds, duration: duration)
        }
        model.load(
            url: url,
            headers: headers,
            itemID: request.item.id,
            startTime: start,
            autoplay: request.autoplay || start != nil,
            muted: request.muted
        )
        controlsVisible = true
        scheduleHideControls()
    }

    private func handlePlaybackEnded() {
        if index + 1 < playlist.count {
            index += 1
            startPlayback(startTime: nil)
        } else {
            hideTask?.cancel()
            controlsVisible = true
        }
    }

    private func retryPlayback() {
        if model.canRetry {
            model.retry()
            controlsVisible = true
            scheduleHideControls()
        } else {
            Task { await prepare() }
        }
    }

    private func close() {
        model.tearDown()
        dismiss()
    }

    private func startDownload() {
        hideTask?.cancel()
        guard index < playlist.count else {
            downloadAlert = "No video is loaded yet. Try again in a moment."
            return
        }
        let media = playlist[index]
        guard let url = URL(string: media.url), url.scheme?.lowercased() != "file" else {
            downloadAlert = "This file is already stored on this device."
            return
        }
        switch DownloadManager.shared.enqueue(item: request.item, media: media) {
        case .started:
            theme.successFeedback()
            downloadAlert = "Download started. Track it in Library › Downloads."
        case .duplicate:
            downloadAlert = "This video is already downloading or downloaded."
        case .failed(let message):
            downloadAlert = message
        }
        scheduleHideControls()
    }

    private func toggleControls() {
        withAnimation(theme.animation(.easeInOut(duration: 0.18), reduceMotion: reduceMotion)) {
            controlsVisible.toggle()
        }
        if controlsVisible {
            scheduleHideControls()
        } else {
            hideTask?.cancel()
        }
    }

    private func scheduleHideControls() {
        hideTask?.cancel()
        guard model.isPlaying else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled, model.isPlaying else { return }
            withAnimation(theme.animation(.easeInOut(duration: 0.25), reduceMotion: reduceMotion)) {
                controlsVisible = false
            }
        }
    }

    private func skip(by delta: Double) {
        model.skip(by: delta)
        showSkipFeedback(delta)
        scheduleHideControls()
    }

    private func handleDoubleTap(_ location: CGPoint, width: CGFloat) {
        if location.x < width / 3 {
            skip(by: -10)
        } else if location.x > width * 2 / 3 {
            skip(by: 10)
        } else {
            model.togglePlay()
            scheduleHideControls()
        }
    }

    private func showSkipFeedback(_ delta: Double) {
        theme.tapFeedback()
        skipFeedback = delta < 0 ? "−\(Int(abs(delta)))s" : "+\(Int(delta))s"
        skipFeedbackTask?.cancel()
        skipFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                skipFeedback = nil
            }
        }
    }

    private func toggleFullscreen() {
        theme.tapFeedback()
        withAnimation(theme.animation(.easeInOut(duration: 0.25), reduceMotion: reduceMotion)) {
            isFullscreen.toggle()
        }
        scheduleHideControls()
    }

    private func formatSpeed(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.01 {
            return "\(Int(value.rounded()))×"
        }
        return String(format: "%.2g×", value)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

/// Seek bar with drag scrubbing and a large touch target.
struct PlayerSeekBar: View {
    let current: Double
    let duration: Double
    let accent: Color
    let onScrubStart: () -> Void
    let onScrub: (Double) -> Void
    let onScrubEnd: (Double) -> Void

    @State private var dragValue: Double?

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(duration, 0.001)
            let shown = dragValue ?? current
            let progress = min(max(shown / total, 0), 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.24))
                    .frame(height: 4)
                Capsule(style: .continuous)
                    .fill(accent)
                    .frame(width: max(width * progress, 0), height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(x: min(max(width * progress - 7, -7), width - 7))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let fraction = min(max(gesture.location.x / width, 0), 1)
                        if dragValue == nil {
                            onScrubStart()
                        }
                        dragValue = fraction * total
                        onScrub(fraction * total)
                    }
                    .onEnded { gesture in
                        let fraction = min(max(gesture.location.x / width, 0), 1)
                        let target = fraction * total
                        dragValue = nil
                        onScrubEnd(target)
                    }
            )
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int(current)) seconds of \(Int(duration)) seconds")
    }
}
