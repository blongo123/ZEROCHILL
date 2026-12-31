import SwiftUI
import AVFoundation

/// One full-screen ShitTok feed cell. Owns its own AVPlayer so the next item can
/// be preloaded while the current item plays.
@MainActor
struct FeedCell: View {
    let item: MediaItem
    let isActive: Bool
    let isNeighbor: Bool
    var onProgress: ((Double, Double) -> Void)? = nil

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var model = PlayerViewModel()
    @State private var media: ResolvedMedia?
    @State private var resolveError: String?
    @State private var isResolving = false
    @State private var isSaved = false

    private var thumbnailURL: URL? {
        guard let raw = item.thumbnailURL else { return nil }
        return URL(string: raw)
    }

    private var stateKey: String {
        "\(item.id)|\(isActive ? 1 : 0)|\(isNeighbor ? 1 : 0)|\(settings.preloadFeed ? 1 : 0)|\(media?.url ?? "")"
    }

    var body: some View {
        ZStack {
            Color.black
            RemoteImage(url: thumbnailURL)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            if isActive && model.status == .ready {
                PlayerSurface(player: model.player, model: model, allowsPiP: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if isActive && model.status == .loading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            if isActive, let error = resolveError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(theme.palette.destructive)
                    Text("Could not load this video")
                        .font(theme.font(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text(error)
                        .font(theme.font(size: 13))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                    Button {
                        Task { await retryResolve() }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(theme.font(size: 14, weight: .bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .foregroundStyle(theme.palette.onAccent)
                            .background(theme.palette.accent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 30)
            } else if isActive, case .failed(let message) = model.status {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(theme.palette.destructive)
                    Text("Playback failed")
                        .font(theme.font(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(theme.font(size: 12))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Button {
                        model.retry()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(theme.font(size: 14, weight: .bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .foregroundStyle(theme.palette.onAccent)
                            .background(theme.palette.accent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 30)
            }

            if isActive && !model.isPlaying && model.status == .ready {
                Image(systemName: "play.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.5), radius: 8)
                    .allowsHitTesting(false)
            }

            if isActive && model.isBuffering && model.isPlaying && model.status == .ready {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    SourceBadge(text: item.sourceName)
                    Spacer(minLength: 0)
                    Button {
                        toggleFavorite()
                    } label: {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(isSaved ? theme.palette.accent : .white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSaved ? "Remove from favorites" : "Add to favorites")

                    Button {
                        settings.feedMuted.toggle()
                        model.setMuted(settings.feedMuted)
                        theme.tapFeedback()
                    } label: {
                        Image(systemName: settings.feedMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(settings.feedMuted ? "Unmute" : "Mute")
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)

                Spacer(minLength: 0)

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let creator = item.creator, !creator.isEmpty {
                            Text(creator)
                                .font(theme.font(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        Text(item.title)
                            .font(theme.font(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 26)
                .padding(.bottom, 16)
                .background(
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.72)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .frame(maxWidth: 680)
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            guard isActive, model.status == .ready else { return }
            theme.tapFeedback()
            model.togglePlay()
        }
        .onAppear {
            isSaved = LibraryStore.shared.isSaved(itemID: item.id, list: .favorites)
        }
        .task(id: stateKey) {
            await handleState()
        }
        .onDisappear {
            model.tearDown()
        }
    }

    // MARK: - State handling

    private func handleState() async {
        if isActive {
            if media == nil {
                await resolve()
            }
            guard let media = media, let url = URL(string: media.url) else { return }
            let headers = playerHeaders(for: media)
            let start = ResumeStore.seconds(for: item.id)
            model.onProgress = { seconds, duration in
                onProgress?(seconds, duration)
            }
            model.load(
                url: url,
                headers: headers,
                itemID: item.id,
                startTime: start,
                autoplay: settings.autoplayFeed || start != nil,
                muted: settings.feedMuted
            )
        } else if isNeighbor && settings.preloadFeed {
            if media == nil {
                await resolve()
            }
            guard let media = media, let url = URL(string: media.url) else { return }
            let headers = playerHeaders(for: media)
            model.load(
                url: url,
                headers: headers,
                itemID: item.id,
                startTime: nil,
                autoplay: false,
                muted: true
            )
        } else {
            model.pause()
        }
    }

    private func playerHeaders(for media: ResolvedMedia) -> [String: String] {
        var headers = media.headers
        if headers["Referer"] == nil, let referer = media.referer, !referer.isEmpty {
            headers["Referer"] = referer
        }
        return headers
    }

    private func resolve() async {
        guard !isResolving, media == nil else { return }
        isResolving = true
        resolveError = nil
        defer { isResolving = false }
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else {
            resolveError = "The source for this item is not available."
            return
        }
        do {
            let list = try await adapter.resolveMedia(for: item)
            let videos = list.filter { $0.kind == .video }
            if let chosen = videos.first ?? list.first {
                media = chosen
            } else {
                resolveError = "No playable video was found for this item."
            }
        } catch is CancellationError {
            return
        } catch {
            resolveError = error.localizedDescription
            Diagnostics.shared.record("feed", "Resolve failed for \(item.sourceID): \(error.localizedDescription)")
        }
    }

    private func retryResolve() async {
        media = nil
        resolveError = nil
        await resolve()
        await handleState()
    }

    private func toggleFavorite() {
        theme.tapFeedback()
        isSaved = LibraryStore.shared.toggleSave(item, list: .favorites)
        if isSaved { theme.successFeedback() }
    }
}
