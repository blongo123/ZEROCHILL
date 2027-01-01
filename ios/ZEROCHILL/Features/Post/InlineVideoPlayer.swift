import SwiftUI

/// Inline video player used by the RedGifs and Rule34Video detail pages.
/// Autoplays muted, loops, records watch progress for Shows and plays or pauses on tap.
@MainActor
struct InlineVideoPlayer: View {
    let item: MediaItem
    var loop: Bool = true

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var model = PlayerViewModel()
    @State private var media: ResolvedMedia?
    @State private var resolveError: String?
    @State private var isResolving = false
    @State private var isMuted = true

    var body: some View {
        ZStack {
            Color.black
            if media == nil || model.status != .ready {
                RemoteImage(url: URL(string: item.thumbnailURL ?? ""))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            if media != nil && model.status == .ready {
                PlayerSurface(player: model.player, model: model, allowsPiP: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if isResolving || (media != nil && model.status == .loading) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
            if let message = resolveError {
                errorBox(title: "Could not load this video", message: message) {
                    Task { await load() }
                }
            } else if case .failed(let message) = model.status {
                errorBox(title: "Playback failed", message: message) {
                    model.retry()
                }
            }
            if media != nil && model.status == .ready && !model.isPlaying {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.5), radius: 8)
                    .allowsHitTesting(false)
            }
            if model.isBuffering && model.isPlaying && model.status == .ready {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        isMuted.toggle()
                        model.setMuted(isMuted)
                        theme.tapFeedback()
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.5), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isMuted ? "Unmute" : "Mute")
                }
                .padding(10)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            guard media != nil, model.status == .ready else { return }
            theme.tapFeedback()
            model.togglePlay()
        }
        .task(id: item.id) {
            await load()
        }
        .onDisappear {
            model.tearDown()
        }
    }

    private func errorBox(title: String, message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(theme.palette.destructive)
            Text(title)
                .font(theme.font(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(theme.font(size: 12))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Button(action: retry) {
                Label("Retry", systemImage: "arrow.clockwise")
                    .font(theme.font(size: 13, weight: .bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .foregroundStyle(theme.palette.onAccent)
                    .background(theme.palette.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 24)
    }

    private func load() async {
        isResolving = true
        resolveError = nil
        defer { isResolving = false }
        model.tearDown()
        media = nil
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else {
            resolveError = "The source for this item is not available."
            return
        }
        do {
            let resolved = try await adapter.resolveMedia(for: item)
            try Task.checkCancellation()
            let videos = resolved.filter { $0.kind == .video }
            guard let chosen = videos.first ?? resolved.first, let url = URL(string: chosen.url) else {
                resolveError = "No playable video was found for this item."
                return
            }
            media = chosen
            var headers = chosen.headers
            if headers["Referer"] == nil, let referer = chosen.referer, !referer.isEmpty {
                headers["Referer"] = referer
            }
            let playerModel = model
            playerModel.onProgress = { seconds, duration in
                LibraryStore.shared.recordWatch(item, position: seconds, duration: duration)
            }
            playerModel.onEnded = { [weak playerModel] in
                guard let playerModel = playerModel, loop, playerModel.status == .ready else { return }
                playerModel.seek(to: 0)
                playerModel.play()
            }
            playerModel.load(
                url: url,
                headers: headers,
                itemID: item.id,
                startTime: nil,
                autoplay: true,
                muted: isMuted
            )
        } catch is CancellationError {
            return
        } catch {
            resolveError = error.localizedDescription
            Diagnostics.shared.record("player", "Inline resolve failed for \(item.sourceID): \(error.localizedDescription)")
        }
    }
}
