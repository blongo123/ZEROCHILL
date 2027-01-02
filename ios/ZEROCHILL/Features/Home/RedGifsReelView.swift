import SwiftUI

/// Owns one AVPlayer for RedGifs full-screen playback. Used by the vertical feed
/// and by the video detail page so only one stream plays at a time.
@MainActor
final class RedGifsPlayback: ObservableObject {
    let model = PlayerViewModel()
    @Published private(set) var loadedItemID: String?
    @Published private(set) var media: ResolvedMedia?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isResolving = false

    private var muted = true
    private var generation = 0

    init() {
        model.onEnded = { [weak model] in
            guard let model = model, model.status == .ready else { return }
            model.seek(to: 0)
            model.play()
        }
    }

    func isReady(for item: MediaItem) -> Bool {
        loadedItemID == item.id && media != nil && model.status == .ready
    }

    func isLoading(for item: MediaItem) -> Bool {
        loadedItemID == item.id && (isResolving || model.status == .loading)
    }

    func load(_ item: MediaItem, muted: Bool, force: Bool = false) async {
        if !force, loadedItemID == item.id {
            self.muted = muted
            model.setMuted(muted)
            if model.status == .ready && !model.isPlaying {
                model.play()
            }
            return
        }
        generation += 1
        let started = generation
        self.muted = muted
        media = nil
        errorMessage = nil
        isResolving = true
        loadedItemID = item.id
        model.tearDown()
        defer { if generation == started { isResolving = false } }
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else {
            if generation == started { errorMessage = "This source is not available." }
            return
        }
        do {
            let resolved = try await adapter.resolveMedia(for: item)
            guard generation == started else { return }
            let videos = resolved.filter { $0.kind == .video }
            guard let chosen = videos.first ?? resolved.first, let url = URL(string: chosen.url) else {
                if generation == started { errorMessage = "No playable video was found." }
                return
            }
            var headers = chosen.headers
            if headers["Referer"] == nil, let referer = chosen.referer, !referer.isEmpty {
                headers["Referer"] = referer
            }
            media = chosen
            let playerModel = model
            playerModel.onProgress = { seconds, duration in
                LibraryStore.shared.recordWatch(item, position: seconds, duration: duration)
            }
            playerModel.load(
                url: url,
                headers: headers,
                itemID: item.id,
                startTime: nil,
                autoplay: true,
                muted: muted
            )
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            errorMessage = error.localizedDescription
        }
    }

    func setMuted(_ value: Bool) {
        muted = value
        model.setMuted(value)
    }

    func togglePlay() {
        model.togglePlay()
    }

    func tearDown() {
        generation += 1
        loadedItemID = nil
        media = nil
        errorMessage = nil
        isResolving = false
        model.tearDown()
    }
}

/// RedGifs mobile-style vertical paging feed. One video fills the screen; swipe up
/// or down for the next one. Uses one shared player and shows the site's right-side
/// views, likes and sound buttons on top of the video.
@MainActor
struct RedGifsReelFeed: View {
    @ObservedObject var store: RedGifsFeedStore
    let onOpen: (MediaItem) -> Void

    @StateObject private var playback = RedGifsPlayback()
    @State private var currentID: String?
    @State private var isMuted = true

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(store.items) { item in
                        RedGifsReelPage(
                            item: item,
                            isCurrent: item.id == currentID,
                            playback: playback,
                            isMuted: $isMuted,
                            onOpen: onOpen,
                            onRetry: { Task { await playback.load(item, muted: isMuted, force: true) } }
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentID)
            .background(Color.black)
        }
        .background(Color.black)
        .task(id: store.items.first?.id) {
            syncInitialItem()
        }
        .onChange(of: currentID) { _, newValue in
            handleCurrentChange(newValue)
        }
        .onChange(of: isMuted) { _, newValue in
            playback.setMuted(newValue)
        }
        .onDisappear {
            playback.tearDown()
        }
    }

    private func syncInitialItem() {
        guard let first = store.items.first else { return }
        let stillValid = currentID.map { id in store.items.contains(where: { $0.id == id }) } ?? false
        if !stillValid {
            currentID = first.id
        }
        let target = stillValid ? (currentID ?? first.id) : first.id
        handleCurrentChange(target)
    }

    private func handleCurrentChange(_ id: String?) {
        guard let id = id, let item = store.items.first(where: { $0.id == id }) else { return }
        Task { await playback.load(item, muted: isMuted) }
        if let index = store.items.firstIndex(where: { $0.id == id }), index >= store.items.count - 4 {
            store.loadMore()
        }
    }
}

/// One full-screen page inside the RedGifs vertical feed.
@MainActor
struct RedGifsReelPage: View {
    let item: MediaItem
    let isCurrent: Bool
    @ObservedObject var playback: RedGifsPlayback
    @Binding var isMuted: Bool
    let onOpen: (MediaItem) -> Void
    let onRetry: () -> Void

    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared

    private var isSaved: Bool {
        accounts.isItemSaved(item.id, sourceID: "redgifs")
    }

    var body: some View {
        ZStack {
            Color.black

            if isCurrent && playback.isReady(for: item) {
                PlayerSurface(player: playback.model.player, model: playback.model, allowsPiP: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                RemoteImage(
                    url: URL(string: item.thumbnailURL ?? ""),
                    contentMode: .fit,
                    headers: RedGifsStyle.imageHeaders
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onOpen(item)
                }

            if isCurrent && playback.isLoading(for: item) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            if isCurrent, let message = playback.errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(RedGifsStyle.red)
                    Text("Could not load this video")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Button("Retry", action: onRetry)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                        .buttonStyle(.plain)
                }
                .padding(14)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 40)
            }

            VStack(spacing: 20) {
                Spacer(minLength: 0)
                statIcon(icon: "eye", text: RedGifsFormat.count(item.views ?? 0))
                Button {
                    theme.tapFeedback()
                    let saved = accounts.toggleItemSaved(item)
                    if saved { theme.successFeedback() }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(isSaved ? RedGifsStyle.red : .white)
                        Text(RedGifsFormat.count(item.popularity ?? 0))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSaved ? "Unlike" : "Like")

                Button {
                    theme.tapFeedback()
                    isMuted.toggle()
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 4)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 12)
            .padding(.bottom, 30)

            if isCurrent && playback.isReady(for: item) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    RedGifsReelProgressBar(model: playback.model)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                }
            }
        }
        .clipped()
    }

    private func statIcon(icon: String, text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
        .shadow(color: .black.opacity(0.6), radius: 4)
    }
}

/// Thin RedGifs-style progress bar at the bottom of a Feed video. Drag or tap
/// to move forward and back through the video.
@MainActor
private struct RedGifsReelProgressBar: View {
    @ObservedObject var model: PlayerViewModel
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0

    private var total: Double {
        model.duration > 0 ? model.duration : 0.1
    }

    private var current: Double {
        let value = isScrubbing ? scrubTime : model.currentTime
        return min(max(value, 0), total)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = min(max(current / total, 0), 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 3.5)
                Capsule(style: .continuous)
                    .fill(Color.white)
                    .frame(width: max(3.5, width * progress), height: 3.5)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard model.duration > 0 else { return }
                        if !isScrubbing {
                            isScrubbing = true
                            model.beginScrubbing()
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        scrubTime = ratio * model.duration
                        model.previewScrub(to: scrubTime)
                    }
                    .onEnded { value in
                        guard model.duration > 0 else {
                            isScrubbing = false
                            return
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        let target = isScrubbing ? scrubTime : ratio * model.duration
                        isScrubbing = false
                        model.previewScrub(to: target)
                        model.endScrubbing(to: target)
                    }
            )
        }
        .frame(height: 22)
        .accessibilityElement()
        .accessibilityLabel("Video progress")
        .accessibilityValue(PostText.durationString(current) + " of " + PostText.durationString(model.duration))
    }
}
