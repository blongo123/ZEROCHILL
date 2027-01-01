import SwiftUI
import UIKit

/// Thumbnail with a text fallback. Loads through ImageFetcher with the source's
/// headers so images show even when the host needs a Referer.
struct PostThumbnail: View {
    let url: String?
    let headers: [String: String]
    let fallbackTitle: String
    var fallbackIcon: String = "text.alignleft"
    var showProgress: Bool = true
    @State private var image: UIImage?
    @State private var loadState: LoadState = .idle

    private enum LoadState: Equatable { case idle, loading, loaded, failed }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [Color(hex: 0x1D232C), Color(hex: 0x11151B)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    if (loadState == .idle || loadState == .loading) && showProgress {
                        ProgressView().tint(.white.opacity(0.5))
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: fallbackIcon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.42))
                            Text(fallbackTitle)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(3)
                                .multilineTextAlignment(.center)
                        }
                        .padding(8)
                    }
                }
            }
        }
        .task(id: "\(url ?? "")|\(ImageFetcher.cacheKey(url: url ?? "", headers: headers))") {
            image = nil
            guard let url = url, !url.isEmpty, URL(string: url) != nil else {
                loadState = .failed
                return
            }
            if let hit = ImageFetcher.cached(url: url, headers: headers) {
                image = hit
                loadState = .loaded
                return
            }
            loadState = .loading
            let loaded = await ImageFetcher.load(url: url, headers: headers)
            if Task.isCancelled { return }
            if let loaded = loaded {
                image = loaded
                loadState = .loaded
            } else {
                loadState = .failed
            }
        }
    }
}

/// Grid card for one post: thumbnail (or text preview), play/type badge,
/// attachment count and video length. Tapping opens the post page.
struct PostCardView: View {
    let post: MediaPost
    var headers: [String: String] = [:]
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay(
                PostThumbnail(
                    url: post.thumbnailURL,
                    headers: headers,
                    fallbackTitle: post.shortTitle,
                    fallbackIcon: post.isTextOnly ? "text.alignleft" : (post.hasVideo ? "play.rectangle" : "photo")
                )
            )
            .overlay(alignment: .topTrailing) { topBadges }
            .overlay(alignment: .bottomLeading) { bottomBadge }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7)
            )
    }

    @ViewBuilder private var topBadges: some View {
        HStack(spacing: 4) {
            if post.media.count > 1 {
                PillLabel(text: "\(post.media.count)", icon: "square.stack.fill")
            }
            if post.hasVideo {
                badge(icon: "play.fill")
            } else if post.hasAudio {
                badge(icon: "waveform")
            } else if post.hasImage {
                badge(icon: "photo.fill")
            } else if post.isTextOnly {
                badge(icon: "text.alignleft")
            }
        }
        .padding(6)
    }

    private func badge(icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Color.black.opacity(0.58), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
    }

    @ViewBuilder private var bottomBadge: some View {
        if let duration = post.durationSeconds, duration > 0, post.hasVideo {
            Text(PostText.durationString(duration))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.62), in: Capsule(style: .continuous))
                .padding(6)
        }
    }
}

/// List row for one post, used by the list layout toggle.
struct PostListRow: View {
    let post: MediaPost
    var headers: [String: String] = [:]
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PostThumbnail(
                url: post.thumbnailURL,
                headers: headers,
                fallbackTitle: post.shortTitle,
                fallbackIcon: post.isTextOnly ? "text.alignleft" : (post.hasVideo ? "play.rectangle" : "photo")
            )
            .frame(width: 104, height: 82)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                if let duration = post.durationSeconds, duration > 0, post.hasVideo {
                    Text(PostText.durationString(duration))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.62), in: Capsule(style: .continuous))
                        .padding(4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SourceBadge(text: post.sourceName)
                    if let date = post.publishedAt ?? post.addedAt {
                        Text(PostText.dateString(date))
                            .font(theme.font(size: 11, weight: .medium))
                            .foregroundStyle(theme.palette.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Text(post.shortTitle)
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !previewText.isEmpty, previewText != post.title {
                    Text(previewText)
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    if !post.media.isEmpty {
                        Label("\(post.media.count)", systemImage: "paperclip")
                            .font(theme.font(size: 11, weight: .semibold))
                            .foregroundStyle(theme.palette.textMuted)
                    }
                    ForEach(previewTags, id: \.self) { tag in
                        Text("#" + tag)
                            .font(theme.font(size: 11, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .glassSurface(16, interactive: true)
        .contentShape(Rectangle())
    }

    private var previewText: String {
        PostText.displayText(post.text)
    }

    private var previewTags: [String] {
        Array(post.allTags.prefix(2))
    }
}
