import SwiftUI

/// Welcome page shown in the content area before the first tab is tapped.
/// It is not a tab itself; the tab bar stays visible so any tab starts the app.
struct WelcomeView: View {
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                DevilMarkView(tint: theme.palette.accent)
                    .frame(width: 92, height: 92)
                    .padding(.top, 18)
                ZeroChillWordmark(size: 34)
                Text("NO LIMITS. ALL CONTENT.")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(2.4)
                    .foregroundStyle(theme.palette.textMuted)
                Text("Welcome to ZEROCHILL")
                    .font(theme.font(size: 22, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Tap any tab below to start. Next time you open ZEROCHILL it goes straight to Shows. This page will not show again.")
                    .font(theme.font(size: 15))
                    .foregroundStyle(theme.palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)

                VStack(alignment: .leading, spacing: 12) {
                    welcomeRow(icon: "tv.fill", title: "Shows", text: "Random picks at first, then made for you as you follow, like and watch.")
                    welcomeRow(icon: "flame.fill", title: "Feed", text: "RedGifs, with Trending, Top, Latest, niches, search and related videos.")
                    welcomeRow(icon: "film.fill", title: "R34V", text: "Rule34Video, with videos, categories, artists, tags and search.")
                    welcomeRow(icon: "person.2.crop.square.stack.fill", title: "OnlyFap", text: "Creator shelves, creator search and post pages.")
                    welcomeRow(icon: "magnifyingglass", title: "Spotlight", text: "Search creators and media across the enabled sources.")
                    welcomeRow(icon: "bookmark.fill", title: "Library", text: "Favorites, creators, history, collections and downloads.")
                    welcomeRow(icon: "ellipsis.circle.fill", title: "More", text: "Settings and source logins to import your favorites and likes.")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(20)

                HStack(spacing: 8) {
                    PillLabel(text: "18+ only", icon: "exclamationmark.triangle.fill", tint: theme.palette.warning)
                    PillLabel(text: "Independent client", icon: "shield.lefthalf.filled")
                }
                .padding(.bottom, 22)
            }
            .padding(.horizontal, 20)
            .readableWidth(620)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
    }

    private func welcomeRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.palette.selection)
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(size: 14, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(text)
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
