import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case shows
    case onlyfap
    case spotlight
    case library
    case more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .shows: return "Shows"
        case .onlyfap: return "OnlyFap"
        case .spotlight: return "Spotlight"
        case .library: return "Library"
        case .more: return "More"
        }
    }

    var icon: String {
        switch self {
        case .home: return "play.square.stack.fill"
        case .shows: return "tv.fill"
        case .onlyfap: return "person.2.crop.square.stack.fill"
        case .spotlight: return "magnifyingglass"
        case .library: return "bookmark.fill"
        case .more: return "ellipsis.circle.fill"
        }
    }
}

/// Root shell with the six ZEROCHILL tabs and a floating glass tab bar.
/// Tab roots stay alive once opened so navigation and scroll state survive tab switches.
struct MainTabView: View {
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: AppTab = .home
    @State private var visited: Set<AppTab> = [.home]

    var body: some View {
        // The page content and the tab bar are stacked, not overlaid.
        // This keeps the bar below the last item on every page, so nothing
        // is hidden behind it and no extra bottom inset is needed.
        VStack(spacing: 0) {
            ZStack {
                tabRoot(.home) { HomeTab() }
                tabRoot(.shows) { ShowsTab() }
                tabRoot(.onlyfap) { OnlyFapTab() }
                tabRoot(.spotlight) { SpotlightTab() }
                tabRoot(.library) { LibraryTab() }
                tabRoot(.more) { MoreTab() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            tabBar
        }
        .background(theme.palette.background.ignoresSafeArea())
    }

    @ViewBuilder
    private func tabRoot<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        if visited.contains(tab) {
            content()
                .opacity(selected == tab ? 1 : 0)
                .allowsHitTesting(selected == tab)
                .accessibilityHidden(selected != tab)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    select(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: sizeClass == .regular ? 20 : 18, weight: .semibold))
                            .frame(height: 22)
                        Text(tab.title)
                            .font(theme.font(size: sizeClass == .regular ? 11 : 10, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, sizeClass == .regular ? 10 : 9)
                    .foregroundStyle(selected == tab ? theme.palette.accent : theme.palette.textMuted)
                    .background {
                        if selected == tab {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(theme.palette.selection)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected == tab ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .glassSurface(26)
        .frame(maxWidth: sizeClass == .regular ? 620 : .infinity)
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func select(_ tab: AppTab) {
        guard selected != tab else { return }
        theme.tapFeedback()
        visited.insert(tab)
        withAnimation(theme.animation(.easeInOut(duration: 0.18), reduceMotion: reduceMotion)) {
            selected = tab
        }
    }
}
