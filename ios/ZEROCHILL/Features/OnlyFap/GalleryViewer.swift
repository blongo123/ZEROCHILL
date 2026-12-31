import SwiftUI
import UIKit

/// Full-screen gallery viewer: pager over images and videos with save support.
@MainActor
struct GalleryViewer: View {
    let creator: CreatorItem?
    let items: [MediaItem]
    let initialItem: MediaItem

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @State private var currentID: String
    @State private var showSave = false

    init(creator: CreatorItem?, items: [MediaItem], initialItem: MediaItem) {
        self.creator = creator
        self.items = items
        self.initialItem = initialItem
        _currentID = State(initialValue: initialItem.id)
    }

    private var pages: [MediaItem] {
        if items.contains(where: { $0.id == initialItem.id }) { return items }
        return [initialItem] + items
    }

    private var currentIndex: Int {
        pages.firstIndex(where: { $0.id == currentID }) ?? 0
    }

    private var currentItem: MediaItem {
        let list = pages
        let index = currentIndex
        return index < list.count ? list[index] : initialItem
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentID) {
                ForEach(pages) { item in
                    GalleryPage(item: item, isActive: currentID == item.id)
                        .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomBar
            }
        }
        .statusBarHidden(true)
        .sheet(isPresented: $showSave) {
            MediaSaveSheet(item: currentItem)
                .environmentObject(theme)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close gallery")

            Spacer(minLength: 0)

            Text("\(currentIndex + 1) / \(max(pages.count, 1))")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.45), in: Capsule(style: .continuous))

            Spacer(minLength: 0)

            Button {
                showSave = true
            } label: {
                Image(systemName: "bookmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save item")
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SourceBadge(text: currentItem.sourceName)
                if let creator = creator ?? currentItem.creator.map({ name in
                    CreatorItem(name: name, pageURL: currentItem.creatorID ?? "", sourceID: currentItem.sourceID, sourceName: currentItem.sourceName)
                }) {
                    Text(creator.name)
                        .font(theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(currentItem.shortTitle)
                .font(theme.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

/// One page of the gallery: image with double-tap zoom, or a looping-style video page.
@MainActor
struct GalleryPage: View {
    let item: MediaItem
    let isActive: Bool

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var model = PlayerViewModel()
    @State private var media: ResolvedMedia?
    @State private var image: UIImage?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var didRequest = false
    @State private var zoomed = false

    var body: some View {
        ZStack {
            Color.black

            if let media = media, media.kind == .video {
                PlayerSurface(player: model.player, model: model, allowsPiP: false)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard model.status == .ready else { return }
                        theme.tapFeedback()
                        model.togglePlay()
                    }
                if model.status == .loading {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                } else if !model.isPlaying && model.status == .ready {
                    Image(systemName: "play.fill")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .allowsHitTesting(false)
                }
                if case .failed(let message) = model.status {
                    errorOverlay(message) { model.retry() }
                }
            } else if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(zoomed ? 2.0 : 1.0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .onTapGesture(count: 2) {
                        withAnimation(theme.animation(.easeInOut(duration: 0.2))) {
                            zoomed.toggle()
                        }
                    }
                    .accessibilityLabel(item.shortTitle)
            } else if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else if let error = errorMessage {
                errorOverlay(error) {
                    Task { await load(force: true) }
                }
            } else if isActive && didRequest {
                Image(systemName: "photo")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.white.opacity(0.28))
            }
        }
        .task(id: "\(item.id)|\(isActive ? 1 : 0)") {
            guard isActive else {
                model.pause()
                return
            }
            await load(force: false)
        }
        .onDisappear {
            model.tearDown()
        }
    }

    private func errorOverlay(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.palette.destructive)
            Text("Could not load this item")
                .font(theme.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(theme.font(size: 13))
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .lineLimit(4)
            Button(action: retry) {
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
        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 28)
    }

    private func load(force: Bool) async {
        guard isActive else { return }
        if didRequest && !force {
            if media?.kind == .video, model.status == .ready, !model.isPlaying {
                model.play()
            }
            return
        }
        didRequest = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let adapter = SourceRegistry.shared.adapter(id: item.sourceID)
        var resolvedList: [ResolvedMedia] = []
        if let adapter = adapter {
            do {
                resolvedList = try await adapter.resolveMedia(for: item)
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
                Diagnostics.shared.record("gallery", "Resolve failed: \(error.localizedDescription)")
                return
            }
        } else if let direct = item.mediaURL, !direct.isEmpty {
            let kind: MediaKind = isDirectVideoURL(direct) ? .video : (direct.lowercased().contains(".gif") ? .animated : .image)
            resolvedList = [ResolvedMedia(url: direct, kind: kind, headers: [:], referer: item.pageURL, label: nil)]
        } else {
            errorMessage = "The source for this item is not available."
            return
        }
        guard isActive else { return }

        if let video = resolvedList.first(where: { $0.kind == .video }), let url = URL(string: video.url) {
            media = video
            var headers = video.headers
            if headers["Referer"] == nil, let referer = video.referer, !referer.isEmpty {
                headers["Referer"] = referer
            }
            model.load(
                url: url,
                headers: headers,
                itemID: item.id,
                startTime: nil,
                autoplay: true,
                muted: !settings.gallerySound
            )
            model.onProgress = { seconds, duration in
                LibraryStore.shared.recordWatch(item, position: seconds, duration: duration)
            }
            return
        }
        if let picture = resolvedList.first(where: { $0.kind == .image || $0.kind == .animated }) {
            media = picture
            var headers = picture.headers
            if headers["Referer"] == nil, let referer = picture.referer, !referer.isEmpty {
                headers["Referer"] = referer
            }
            if let loaded = await ImageFetcher.load(url: picture.url, headers: headers) {
                image = loaded
            } else {
                errorMessage = "The image could not be loaded."
            }
            return
        }
        errorMessage = "No viewable media was found for this item."
    }
}
