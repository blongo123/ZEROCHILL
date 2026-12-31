import SwiftUI
import UIKit

// MARK: - Glass surfaces

/// Glass or solid card surface. Respects the glass setting and strength.
struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 22
    var interactive: Bool = false
    @EnvironmentObject private var theme: AppTheme

    func body(content: Content) -> some View {
        content.background {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if theme.glassEnabled {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(theme.palette.accent.opacity(0.05 * theme.glassStrength))
                    shape.fill(Color.white.opacity((interactive ? 0.05 : 0.03) * theme.glassStrength))
                    shape.strokeBorder(Color.white.opacity(0.10 + 0.05 * theme.glassStrength), lineWidth: 0.8)
                }
            } else {
                ZStack {
                    shape.fill(theme.palette.raised)
                    shape.strokeBorder(theme.palette.divider, lineWidth: 0.8)
                }
            }
        }
    }
}

extension View {
    func glassSurface(_ cornerRadius: CGFloat = 22, interactive: Bool = false) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, interactive: interactive))
    }

    /// Centers page content and limits its width on iPad and in landscape.
    /// On iPhone widths the limit has no effect.
    func readableWidth(_ maxWidth: CGFloat = 760) -> some View {
        frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Small reusable pieces

struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(theme.font(size: 19, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(theme.font(size: 13))
                    .foregroundStyle(theme.palette.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ZChip: View {
    let title: String
    let isSelected: Bool
    var icon: String? = nil
    let action: () -> Void
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        Button {
            theme.tapFeedback()
            action()
        } label: {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(theme.font(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? theme.palette.onAccent : theme.palette.textSecondary)
            .background {
                if isSelected {
                    Capsule(style: .continuous).fill(theme.palette.accent)
                } else {
                    Capsule(style: .continuous)
                        .fill(theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                        )
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct PrimaryActionLabel: View {
    let title: String
    var icon: String? = nil
    var isEnabled: Bool = true
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 8) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
            }
            Text(title).font(theme.font(size: 16, weight: .bold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .foregroundStyle(isEnabled ? theme.palette.onAccent : theme.palette.textMuted)
        .background(
            isEnabled ? theme.palette.accent : theme.palette.raised,
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
    }
}

struct SecondaryActionLabel: View {
    let title: String
    var icon: String? = nil
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 8) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
            }
            Text(title).font(theme.font(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .foregroundStyle(theme.palette.textPrimary)
        .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.palette.divider, lineWidth: 0.8)
        )
    }
}

struct SourceBadge: View {
    let text: String
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.6)
            .foregroundStyle(theme.palette.onAccent)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(theme.palette.accent, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct PillLabel: View {
    let text: String
    var icon: String? = nil
    var tint: Color? = nil
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
            }
            Text(text).font(theme.font(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(tint ?? theme.palette.textPrimary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.55), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
    }
}

// MARK: - Images

/// Remote image with a neutral placeholder. Uses ImageFetcher so thumbnails are
/// cached in memory and a stalled image fails after a short timeout instead of spinning.
struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    /// Headers for the image request (Referer, User-Agent). Empty uses host defaults.
    var headers: [String: String] = [:]
    @State private var image: UIImage?
    @State private var didFail = false

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if url == nil || didFail {
                placeholder(systemImage: "photo")
            } else {
                ZStack {
                    Color.white.opacity(0.05)
                    ProgressView().tint(.white.opacity(0.45))
                }
            }
        }
        .task(id: "\(url?.absoluteString ?? "")|\(ImageFetcher.cacheKey(url: "", headers: headers))|\(headers.count)") {
            await load()
        }
    }

    @MainActor
    private func load() async {
        guard let url = url else {
            image = nil
            didFail = true
            return
        }
        let key = url.absoluteString
        if let hit = ImageFetcher.cached(url: key, headers: headers) {
            image = hit
            didFail = false
            return
        }
        image = nil
        didFail = false
        let loaded = await ImageFetcher.load(url: key, headers: headers)
        if Task.isCancelled { return }
        if let loaded = loaded {
            image = loaded
            didFail = false
        } else {
            didFail = true
        }
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            Color.white.opacity(0.05)
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(.white.opacity(0.28))
        }
    }
}

// MARK: - States

/// Empty or error state with an optional action button.
struct StateMessageView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var isError: Bool = false
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill((isError ? theme.palette.destructive : theme.palette.accent).opacity(0.12))
                    .frame(width: 74, height: 74)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(isError ? theme.palette.destructive : theme.palette.accent)
            }
            Text(title)
                .font(theme.font(size: 18, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(theme.font(size: 14))
                .foregroundStyle(theme.palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(theme.font(size: 14, weight: .bold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .foregroundStyle(theme.palette.onAccent)
                        .background(theme.palette.accent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .glassSurface(24)
    }
}

/// Blocking loading state for first loads.
struct LoadingStateView: View {
    var message: String = "Loading…"
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(theme.palette.accent)
            Text(message)
                .font(theme.font(size: 13, weight: .medium))
                .foregroundStyle(theme.palette.textMuted)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

/// Checkbox row used by the age gate and dialogs.
struct CheckRow: View {
    let title: String
    @Binding var isOn: Bool
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        Button {
            isOn.toggle()
            theme.tapFeedback()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isOn ? theme.palette.accent : theme.palette.textMuted)
                Text(title)
                    .font(theme.font(size: 15, weight: .medium))
                    .foregroundStyle(theme.palette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(16, interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Media row

/// Compact horizontal media row used in Shows, Library and download lists.
struct MediaRow: View {
    let item: MediaItem
    var subtitle: String? = nil
    var trailingText: String? = nil
    var progress: Double? = nil
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: URL(string: item.thumbnailURL ?? ""))
                    .frame(width: 104, height: 66)
                    .clipped()
                if let progress = progress, progress > 0 {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.25))
                            Rectangle().fill(theme.palette.accent)
                                .frame(width: proxy.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(width: 104, height: 3)
                }
            }
            .frame(width: 104, height: 66)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(theme.palette.raised)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.shortTitle)
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(subtitle ?? rowSubtitle)
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let trailingText = trailingText {
                Text(trailingText)
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
            }
        }
        .padding(10)
        .glassSurface(16, interactive: true)
        .contentShape(Rectangle())
    }

    private var rowSubtitle: String {
        [item.sourceName, item.creator].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Web link helper

struct InfoRow: View {
    let title: String
    let value: String
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack {
            Text(title)
                .font(theme.font(size: 14, weight: .medium))
                .foregroundStyle(theme.palette.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(theme.font(size: 14, weight: .semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
