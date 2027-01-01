import SwiftUI
import UIKit

/// Hashable target for opening the posts of one tag from a post page.
struct TagTarget: Hashable, Identifiable {
    var id: String { post.id + "|" + tag.lowercased() }
    let tag: String
    let post: MediaPost
}

/// Full post page, like pawchive.pw / cum.st: Previous/Next, media area,
/// date and aspect ratio, Bookmark, creator line, linkable caption and tags.
/// Videos and audio never start on their own: the poster waits for a tap.
@MainActor
struct PostDetailView: View {
    let initialPost: MediaPost
    let posts: [MediaPost]

    @EnvironmentObject private var theme: AppTheme
    @State private var currentPost: MediaPost
    @State private var mediaIndex = 0
    @State private var isSaved = false
    @State private var browserTarget: BrowserTarget?
    @State private var tagTarget: TagTarget?
    @State private var isLoadingDetail = false
    @State private var imageHeaders: [String: String] = [:]
    @State private var contentWidth: CGFloat = 0

    init(post: MediaPost, posts: [MediaPost] = []) {
        self.initialPost = post
        self.posts = posts.contains(where: { $0.id == post.id }) ? posts : [post]
        self._currentPost = State(initialValue: post)
    }

    private var queue: [MediaPost] {
        posts.isEmpty ? [initialPost] : posts
    }

    private var queueIndex: Int? {
        queue.firstIndex(where: { $0.id == currentPost.id })
    }

    private var previousPost: MediaPost? {
        guard let index = queueIndex, index > 0 else { return nil }
        return queue[index - 1]
    }

    private var nextPost: MediaPost? {
        guard let index = queueIndex, index + 1 < queue.count else { return nil }
        return queue[index + 1]
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Color.clear.frame(height: 1).id("postTop")
                    prevNextBar(proxy: proxy)
                    mediaSection
                    if currentPost.media.count > 1 { mediaSelector }
                    infoBar
                    titleAndText
                    metaRow
                    if !currentPost.allTags.isEmpty { tagSection }
                    openSourceButton
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 30)
                .readableWidth(880)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
        }
        .navigationTitle(currentPost.creator ?? "Post")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) {
            if isLoadingDetail {
                ProgressView()
                    .tint(theme.palette.accent)
                    .padding(.top, 8)
            }
        }
        .task(id: currentPost.id) { await prepare() }
        .onAppear { refreshSaved() }
        .fullScreenCover(item: $browserTarget) { target in
            InAppBrowserView(url: target.url)
                .environmentObject(theme)
        }
        .navigationDestination(
            isPresented: Binding(
                get: { tagTarget != nil },
                set: { if !$0 { tagTarget = nil } }
            )
        ) {
            if let target = tagTarget {
                TagPostsView(tag: target.tag, post: target.post)
            }
        }
    }

    // MARK: - Previous / Next

    private func prevNextBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            navButton(title: "Previous", icon: "chevron.left", leading: true, enabled: previousPost != nil) {
                if let previous = previousPost { switchPost(previous, proxy: proxy) }
            }
            Spacer(minLength: 0)
            if let index = queueIndex {
                Text("\(index + 1) / \(queue.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.palette.textMuted)
            }
            Spacer(minLength: 0)
            navButton(title: "Next", icon: "chevron.right", leading: false, enabled: nextPost != nil) {
                if let next = nextPost { switchPost(next, proxy: proxy) }
            }
        }
    }

    private func navButton(title: String, icon: String, leading: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            theme.tapFeedback()
            action()
        } label: {
            HStack(spacing: 5) {
                if leading { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
                Text(title).font(theme.font(size: 13, weight: .bold))
                if !leading { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
            }
            .foregroundStyle(theme.palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7)
            )
            .opacity(enabled ? 1 : 0.36)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func switchPost(_ post: MediaPost, proxy: ScrollViewProxy) {
        currentPost = post
        mediaIndex = 0
        refreshSaved()
        withAnimation(theme.animation(.easeInOut(duration: 0.2))) {
            proxy.scrollTo("postTop", anchor: .top)
        }
    }

    // MARK: - Media

    @ViewBuilder private var mediaSection: some View {
        if currentPost.media.isEmpty {
            textOnlyCard
        } else {
            ZStack(alignment: .bottomTrailing) {
                TabView(selection: $mediaIndex) {
                    ForEach(Array(currentPost.media.enumerated()), id: \.element.id) { index, item in
                        PostMediaPane(item: item, headers: imageHeaders, isActive: mediaIndex == index)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .id(currentPost.id)
                if currentPost.media.count > 1 {
                    Text("\(min(mediaIndex + 1, currentPost.media.count)) / \(currentPost.media.count)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.62), in: Capsule(style: .continuous))
                        .padding(10)
                }
            }
            .frame(height: mediaHeight(for: contentWidth))
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { contentWidth = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newValue in contentWidth = newValue }
                }
            )
        }
    }

    private func mediaHeight(for width: CGFloat) -> CGFloat {
        let safeWidth = width > 0 ? width : 340
        let ratio: Double
        if let aspect = currentPost.aspectRatio, aspect > 0.4, aspect < 2.5 {
            ratio = aspect
        } else if let primary = currentPost.primaryMedia, primary.isVideoVisual || primary.isAudioFile {
            ratio = 16.0 / 9.0
        } else {
            ratio = 3.0 / 4.0
        }
        let raw = safeWidth / CGFloat(ratio)
        return min(max(raw, 230), 580)
    }

    private var mediaSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(currentPost.media.enumerated()), id: \.element.id) { index, item in
                    Button {
                        theme.tapFeedback()
                        mediaIndex = index
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.isVideoVisual ? "play.fill" : (item.isAudioFile ? "waveform" : "photo"))
                                .font(.system(size: 10, weight: .bold))
                            Text("\(index + 1)")
                                .font(theme.font(size: 12, weight: .bold))
                        }
                        .foregroundStyle(mediaIndex == index ? theme.palette.onAccent : theme.palette.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            mediaIndex == index ? theme.palette.accent : theme.palette.raised,
                            in: Capsule(style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Attachment \(index + 1)")
                    .accessibilityAddTraits(mediaIndex == index ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }

    private var textOnlyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.palette.accent)
                Text("Text post")
                    .font(theme.font(size: 11, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            if currentPost.text.isEmpty {
                Text(currentPost.shortTitle)
                    .font(theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LinkablePostText(
                    text: currentPost.text,
                    onOpenURL: { url in browserTarget = BrowserTarget(url: url) },
                    onTag: { tag in openTag(tag) }
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(16)
    }

    // MARK: - Info

    private var infoBar: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(theme.palette.raised)
                Text(creatorInitial)
                    .font(theme.font(size: 16, weight: .bold))
                    .foregroundStyle(theme.palette.accent)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    SourceBadge(text: currentPost.sourceName)
                    if let date = currentPost.publishedAt ?? currentPost.addedAt {
                        Text(PostText.dateString(date))
                            .font(theme.font(size: 11, weight: .semibold))
                            .foregroundStyle(theme.palette.textMuted)
                            .lineLimit(1)
                    }
                }
                Text("Post from \(currentPost.creator ?? currentPost.sourceName)")
                    .font(theme.font(size: 13, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                theme.tapFeedback()
                toggleBookmark()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .bold))
                    Text(isSaved ? "Bookmarked" : "Bookmark")
                        .font(theme.font(size: 12, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(isSaved ? theme.palette.onAccent : theme.palette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    isSaved ? theme.palette.accent : theme.palette.raised,
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(isSaved ? 0 : 0.1), lineWidth: 0.7)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSaved ? "Remove bookmark" : "Bookmark post")
        }
        .padding(12)
        .glassSurface(16)
    }

    @ViewBuilder private var titleAndText: some View {
        if !currentPost.media.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(currentPost.shortTitle)
                    .font(theme.font(size: 18, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !currentPost.text.isEmpty {
                    LinkablePostText(
                        text: currentPost.text,
                        onOpenURL: { url in browserTarget = BrowserTarget(url: url) },
                        onTag: { tag in openTag(tag) }
                    )
                }
            }
        } else if !currentPost.title.isEmpty, currentPost.title != currentPost.text {
            Text(currentPost.shortTitle)
                .font(theme.font(size: 18, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var metaRow: some View {
        FlowLayout(spacing: 6) {
            if let date = currentPost.publishedAt ?? currentPost.addedAt {
                metaPill(icon: "calendar", text: PostText.dateString(date))
            }
            if let aspect = PostText.aspectRatioLabel(currentPost.aspectRatio) {
                metaPill(icon: "aspectratio", text: aspect)
            }
            if !currentPost.media.isEmpty {
                metaPill(icon: "paperclip", text: "\(currentPost.media.count) attachment\(currentPost.media.count == 1 ? "" : "s")")
            }
            if let duration = currentPost.durationSeconds, duration > 0, currentPost.hasVideo {
                metaPill(icon: "timer", text: PostText.durationString(duration))
            }
            if let popularity = currentPost.popularity, popularity > 0 {
                metaPill(icon: "flame", text: "\(popularity)")
            }
        }
    }

    private func metaPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .font(theme.font(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(theme.palette.textSecondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(theme.glassEnabled ? Color.white.opacity(0.05) : theme.palette.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
        )
    }

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TAGS")
                .font(theme.font(size: 11, weight: .heavy))
                .tracking(0.8)
                .foregroundStyle(theme.palette.textMuted)
            FlowLayout(spacing: 6) {
                ForEach(currentPost.allTags, id: \.self) { tag in
                    Button {
                        theme.tapFeedback()
                        openTag(tag)
                    } label: {
                        Text("#" + tag)
                            .font(theme.font(size: 12, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(theme.palette.accent.opacity(0.12), in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(theme.palette.accent.opacity(0.35), lineWidth: 0.7)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Posts tagged \(tag)")
                }
            }
        }
    }

    @ViewBuilder private var openSourceButton: some View {
        if let raw = currentPost.pageURL, let url = URL(string: raw) {
            Button {
                theme.tapFeedback()
                browserTarget = BrowserTarget(url: url)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "safari")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Open on \(currentPost.sourceName)")
                        .font(theme.font(size: 14, weight: .bold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.palette.textMuted)
                }
                .foregroundStyle(theme.palette.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(14, interactive: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open on \(currentPost.sourceName) in the in-app browser")
        }
    }

    private var creatorInitial: String {
        let name = currentPost.creator ?? currentPost.sourceName
        return String(name.prefix(1)).uppercased()
    }

    // MARK: - Actions

    private func openTag(_ tag: String) {
        let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        tagTarget = TagTarget(tag: clean, post: currentPost)
    }

    private var bookmarkItem: MediaItem? {
        if let primary = currentPost.primaryMedia { return primary }
        return MediaItem(
            id: currentPost.id,
            title: currentPost.shortTitle,
            pageURL: currentPost.pageURL,
            kind: .image,
            sourceID: currentPost.sourceID,
            sourceName: currentPost.sourceName,
            creator: currentPost.creator,
            creatorID: currentPost.creatorID,
            postID: currentPost.id,
            postText: currentPost.text,
            publishedAt: currentPost.publishedAt,
            addedAt: currentPost.addedAt,
            tags: currentPost.tags
        )
    }

    private func refreshSaved() {
        guard let item = bookmarkItem else {
            isSaved = false
            return
        }
        isSaved = LibraryStore.shared.isSaved(itemID: item.id, list: .favorites)
    }

    private func toggleBookmark() {
        guard let item = bookmarkItem else { return }
        let saved = LibraryStore.shared.toggleSave(item, list: .favorites)
        isSaved = saved
        if saved { theme.successFeedback() }
    }

    private func prepare() async {
        let targetID = currentPost.id
        imageHeaders = SourceRegistry.shared.adapter(id: currentPost.sourceID)?.imageHeaders ?? [:]
        refreshSaved()
        guard let adapter = SourceRegistry.shared.adapter(id: currentPost.sourceID) else { return }
        isLoadingDetail = true
        defer { isLoadingDetail = false }
        guard let full = try? await adapter.postDetail(for: currentPost), full.id == targetID else { return }
        guard currentPost.id == targetID else { return }
        var merged = full
        if merged.media.isEmpty { merged.media = currentPost.media }
        if merged.text.isEmpty { merged.text = currentPost.text }
        if merged.tags.isEmpty { merged.tags = currentPost.tags }
        if merged.pageURL == nil { merged.pageURL = currentPost.pageURL }
        if merged.creatorID == nil { merged.creatorID = currentPost.creatorID }
        if (merged.durationSeconds ?? 0) <= 0 { merged.durationSeconds = currentPost.durationSeconds }
        if let existing = currentPost.popularity, merged.popularity == nil { merged.popularity = existing }
        if currentPost.id == targetID {
            currentPost = merged
        }
        if (merged.durationSeconds ?? 0) <= 0, merged.hasVideo,
           let seconds = await MediaDurationProbe.shared.duration(for: merged, adapter: adapter) {
            guard currentPost.id == targetID else { return }
            var updated = currentPost
            updated.durationSeconds = seconds
            for index in updated.media.indices where updated.media[index].isVideoVisual && (updated.media[index].durationSeconds ?? 0) <= 0 {
                updated.media[index].durationSeconds = seconds
            }
            currentPost = updated
        }
        refreshSaved()
    }
}

// MARK: - One media pane inside the post page

/// One attachment of a post: images load on view, video and audio wait on a
/// poster until the user taps play. Switching posts or pages pauses playback.
@MainActor
struct PostMediaPane: View {
    let item: MediaItem
    let headers: [String: String]
    let isActive: Bool

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var model = PlayerViewModel()
    @State private var resolved: ResolvedMedia?
    @State private var isPreparing = false
    @State private var playerError: String?
    @State private var image: UIImage?
    @State private var imageError: String?
    @State private var didRequestImage = false
    @State private var showFullscreen = false

    private var isVideo: Bool { item.isVideoVisual }
    private var isAudio: Bool { item.isAudioFile }

    var body: some View {
        ZStack {
            Color.black
            if isVideo || isAudio {
                playerContent
            } else {
                imageContent
            }
        }
        .task(id: "\(item.id)|\(isActive ? 1 : 0)") {
            if !isActive {
                model.pause()
                return
            }
            if isVideo || isAudio { return }
            await loadImageIfNeeded()
        }
        .onDisappear {
            model.tearDown()
            resolved = nil
            isPreparing = false
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            if let resolved = resolved {
                PlayerScreen(
                    request: PlaybackRequest(
                        item: item,
                        media: resolved,
                        queue: [resolved],
                        startTime: model.currentTime > 1 ? model.currentTime : nil,
                        autoplay: true,
                        muted: false
                    )
                )
                .environmentObject(theme)
            }
        }
    }

    // MARK: Video / audio

    @ViewBuilder private var playerContent: some View {
        if resolved != nil {
            ZStack {
                PlayerSurface(player: model.player, model: model, allowsPiP: false)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard model.status == .ready else { return }
                        theme.tapFeedback()
                        model.togglePlay()
                    }
                switch model.status {
                case .loading:
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                case .ready:
                    if !model.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .allowsHitTesting(false)
                    }
                case .failed(let message):
                    errorOverlay(message) {
                        model.retry()
                    }
                case .idle:
                    EmptyView()
                }
            }
            .overlay(alignment: .bottom) {
                transportBar.padding(10)
            }
        } else {
            posterContent
        }
    }

    private var posterContent: some View {
        ZStack {
            if let thumb = item.thumbnailURL, !thumb.isEmpty {
                PostThumbnail(
                    url: thumb,
                    headers: headers,
                    fallbackTitle: item.shortTitle,
                    fallbackIcon: isAudio ? "waveform" : "play.rectangle"
                )
            } else {
                LinearGradient(
                    colors: [Color(hex: 0x1D232C), Color(hex: 0x0B0E12)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if isAudio {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                        Text(item.shortTitle)
                            .font(theme.font(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
            }
            Color.black.opacity(0.34)
            if isPreparing {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else if let error = playerError {
                errorOverlay(error) {
                    startPlayback()
                }
            } else {
                VStack(spacing: 10) {
                    Button {
                        theme.tapFeedback()
                        startPlayback()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 66, height: 66)
                            .background(Color.black.opacity(0.6), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isAudio ? "Play audio" : "Play video")
                    Text(isAudio ? "Tap to play audio" : "Tap to play video")
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    if let duration = item.durationSeconds, duration > 0 {
                        Text(PostText.durationString(duration))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
        }
    }

    private var transportBar: some View {
        VStack(spacing: 4) {
            Slider(
                value: scrubBinding,
                in: 0...max(model.duration, 0.1),
                onEditingChanged: { editing in
                    if editing {
                        model.beginScrubbing()
                    } else {
                        model.endScrubbing(to: scrubBinding.wrappedValue)
                    }
                }
            )
            .tint(theme.palette.accent)
            HStack(spacing: 10) {
                Button {
                    theme.tapFeedback()
                    model.togglePlay()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                Text(timeLabel)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    model.toggleMute()
                } label: {
                    Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isMuted ? "Unmute" : "Mute")
                Button {
                    model.pause()
                    showFullscreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Full screen player")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var timeLabel: String {
        let total = model.duration > 0 ? model.duration : (item.durationSeconds ?? 0)
        return PostText.durationString(model.currentTime) + " / " + PostText.durationString(total)
    }

    private var scrubBinding: Binding<Double> {
        Binding(
            get: { min(max(model.currentTime, 0), max(model.duration, 0.1)) },
            set: { newValue in
                model.previewScrub(to: newValue)
            }
        )
    }

    private func startPlayback() {
        guard !isPreparing else { return }
        isPreparing = true
        playerError = nil
        Task { await prepareAndPlay() }
    }

    private func prepareAndPlay() async {
        guard let media = await resolveCurrent() else {
            playerError = "This media could not be prepared. Try again."
            isPreparing = false
            return
        }
        guard let url = URL(string: media.url) else {
            playerError = "This media link is not valid."
            isPreparing = false
            return
        }
        var requestHeaders = media.headers
        if requestHeaders["Referer"] == nil, let referer = media.referer, !referer.isEmpty {
            requestHeaders["Referer"] = referer
        }
        if requestHeaders["Referer"] == nil, requestHeaders.isEmpty {
            requestHeaders = headers
        }
        resolved = media
        model.load(
            url: url,
            headers: requestHeaders,
            itemID: item.id,
            startTime: nil,
            autoplay: true,
            muted: false
        )
        isPreparing = false
    }

    // MARK: Image

    @ViewBuilder private var imageContent: some View {
        if let image = image {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = imageError {
            errorOverlay(error) {
                image = nil
                imageError = nil
                didRequestImage = false
                Task { await loadImageIfNeeded() }
            }
        } else {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
        }
    }

    private func loadImageIfNeeded() async {
        guard !didRequestImage else { return }
        didRequestImage = true
        imageError = nil
        guard let media = await resolveCurrent(), let url = URL(string: media.url) else {
            if imageError == nil { imageError = "No viewable image was found for this item." }
            return
        }
        var requestHeaders = media.headers
        if requestHeaders["Referer"] == nil, let referer = media.referer, !referer.isEmpty {
            requestHeaders["Referer"] = referer
        }
        if requestHeaders["Referer"] == nil, requestHeaders.isEmpty {
            requestHeaders = headers
        }
        let loaded = await ImageFetcher.load(url: url.absoluteString, headers: requestHeaders)
        if Task.isCancelled { return }
        if let loaded = loaded {
            image = loaded
        } else {
            imageError = "The image could not be loaded."
        }
    }

    // MARK: Resolve + overlays

    private func resolveCurrent() async -> ResolvedMedia? {
        if let direct = item.mediaURL, !direct.isEmpty {
            let kind: MediaKind
            if isVideo || isAudio {
                kind = .video
            } else if item.kind == .animated {
                kind = .animated
            } else {
                kind = .image
            }
            var requestHeaders = headers
            if requestHeaders["Referer"] == nil, let referer = item.pageURL, !referer.isEmpty {
                requestHeaders["Referer"] = referer
            }
            return ResolvedMedia(url: direct, kind: kind, headers: requestHeaders, referer: item.pageURL, label: nil)
        }
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else { return nil }
        do {
            let list = try await adapter.resolveMedia(for: item)
            return list.first(where: { $0.kind == .video }) ?? list.first
        } catch {
            return nil
        }
    }

    private func errorOverlay(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.palette.warning)
            Text(message)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .lineLimit(4)
            Button(action: retry) {
                Label("Retry", systemImage: "arrow.clockwise")
                    .font(theme.font(size: 12, weight: .bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(theme.palette.onAccent)
                    .background(theme.palette.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 20)
    }
}
