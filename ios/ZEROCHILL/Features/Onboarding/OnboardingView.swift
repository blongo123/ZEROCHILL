import SwiftUI

/// Short onboarding after the age gate. Remembers the 18+ notice and shows the main features.
struct OnboardingView: View {
    let onFinish: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private let pageCount = 3

    var body: some View {
        ZStack {
            theme.palette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        finish()
                    } label: {
                        Text("Skip")
                            .font(theme.font(size: 14, weight: .semibold))
                            .foregroundStyle(theme.palette.textMuted)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)

                TabView(selection: $page) {
                    noticePage.tag(0)
                    featuresPage.tag(1)
                    appearancePage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 7) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        Capsule(style: .continuous)
                            .fill(index == page ? theme.palette.accent : theme.palette.divider)
                            .frame(width: index == page ? 22 : 7, height: 7)
                    }
                }
                .padding(.bottom, 18)

                Button {
                    if page < pageCount - 1 {
                        withAnimation(theme.animation(.easeInOut(duration: 0.25), reduceMotion: reduceMotion)) {
                            page += 1
                        }
                        theme.tapFeedback()
                    } else {
                        finish()
                    }
                } label: {
                    PrimaryActionLabel(
                        title: page < pageCount - 1 ? "Next" : "Get started",
                        icon: page < pageCount - 1 ? "arrow.right" : "checkmark"
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: 680)
        }
    }

    // MARK: - Pages

    private var noticePage: some View {
        ScrollView {
            VStack(spacing: 18) {
                DevilMarkView(tint: theme.palette.accent)
                    .frame(width: 96, height: 96)
                    .padding(.top, 8)
                ZeroChillWordmark(size: 34)
                Text("Adults only. Independent client.")
                    .font(theme.font(size: 21, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .multilineTextAlignment(.center)
                Text("You confirmed that you are 18 or older. Connected sources may show explicit, graphic, violent or sensitive material. ZEROCHILL does not host any of that content.")
                    .font(theme.font(size: 15))
                    .foregroundStyle(theme.palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    PillLabel(text: "18+ only", icon: "exclamationmark.triangle.fill", tint: theme.palette.warning)
                    PillLabel(text: "Independent client", icon: "shield.lefthalf.filled")
                    PillLabel(text: "No bundled content", icon: "tray")
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
        }
        .scrollIndicators(.hidden)
    }

    private var featuresPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Your media. Your feed. Your way.")
                    .font(theme.font(size: 24, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .padding(.top, 14)
                Text("One native client for feeds, shows, creator galleries, search and your personal library.")
                    .font(theme.font(size: 15))
                    .foregroundStyle(theme.palette.textSecondary)

                featureRow(icon: "play.square.stack.fill", title: "Feeds", text: "Five independent ShitTok feeds: Chaos, Straight, Gay, Trans and Groups. Each feed remembers its position.")
                featureRow(icon: "tv.fill", title: "Shows", text: "Collections, categories, episodes and Continue Watching in the native player.")
                featureRow(icon: "person.2.crop.square.stack.fill", title: "OnlyFap", text: "Creator shelves, creator search, adaptive grids and a gallery viewer.")
                featureRow(icon: "magnifyingglass", title: "Spotlight", text: "One search box over every working source, with source labels and load more.")
                featureRow(icon: "bookmark.fill", title: "Library", text: "Favorites, Watch Later, history, collections, downloads and JSON backup.")
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
    }

    private var appearancePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Make it yours.")
                    .font(theme.font(size: 24, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .padding(.top, 14)
                Text("OLED black, white and cool-gray text, and one accent color across the app. Cyan is the default.")
                    .font(theme.font(size: 15))
                    .foregroundStyle(theme.palette.textSecondary)

                HStack(spacing: 10) {
                    ForEach(AppAccent.allCases) { accent in
                        Button {
                            theme.accent = accent
                            theme.tapFeedback()
                        } label: {
                            Circle()
                                .fill(accent.color)
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: theme.accent == accent ? 2.5 : 0)
                                        .padding(-3)
                                )
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(accent.title) accent")
                        .accessibilityAddTraits(theme.accent == accent ? [.isButton, .isSelected] : .isButton)
                    }
                }

                VStack(spacing: 0) {
                    infoLine(icon: "sparkles", title: "Glass surfaces", text: "Adjustable glass on cards, chips and the tab bar.")
                    divider
                    infoLine(icon: "wind", title: "Motion", text: "Animations follow your motion setting and iOS Reduce Motion.")
                    divider
                    infoLine(icon: "hand.tap", title: "Haptics", text: "Light touch feedback where supported.")
                }
                .glassSurface(20)

                Text("You can change all of this later in More → Settings.")
                    .font(theme.font(size: 13))
                    .foregroundStyle(theme.palette.textMuted)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func featureRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.palette.selection)
                    .frame(width: 42, height: 42)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(theme.font(size: 16, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(text)
                    .font(theme.font(size: 13))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(18)
    }

    private func infoLine(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.palette.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(text)
                    .font(theme.font(size: 13))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.palette.divider)
            .frame(height: 0.7)
            .padding(.leading, 50)
    }

    private func finish() {
        theme.successFeedback()
        settings.didCompleteOnboarding = true
        onFinish()
    }
}
