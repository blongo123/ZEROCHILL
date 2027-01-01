import SwiftUI

extension Notification.Name {
    /// Posted when a tab is tapped, with the tab raw value as the object.
    static let zeroChillTabSelected = Notification.Name("zc.tabSelected")
}

enum AppTab: String, CaseIterable, Identifiable {
    case feed
    case r34v
    case shows
    case onlyfap
    case spotlight
    case library
    case more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: return "Feed"
        case .r34v: return "R34V"
        case .shows: return "Shows"
        case .onlyfap: return "OnlyFap"
        case .spotlight: return "Spotlight"
        case .library: return "Library"
        case .more: return "More"
        }
    }

    var icon: String {
        switch self {
        case .feed: return "flame.fill"
        case .r34v: return "film.fill"
        case .shows: return "tv.fill"
        case .onlyfap: return "person.2.crop.square.stack.fill"
        case .spotlight: return "magnifyingglass"
        case .library: return "bookmark.fill"
        case .more: return "ellipsis.circle.fill"
        }
    }
}

/// Root shell with the ZEROCHILL tabs and a floating glass tab bar.
/// Tab roots stay alive once opened so navigation and scroll state survive tab switches.
/// On a first launch the welcome page takes the content area; tapping any tab opens
/// that tab and the welcome page never comes back. After that the app opens on Shows.
struct MainTabView: View {
    @EnvironmentObject private var theme: AppTheme
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: AppTab?
    @State private var visited: Set<AppTab> = []
    @State private var didStart = false

    var body: some View {
        // The page content and the tab bar are stacked, not overlaid.
        // This keeps the bar below the last item on every page, so nothing
        // is hidden behind it and no extra bottom inset is needed.
        VStack(spacing: 0) {
            ZStack {
                if let current = selected {
                    tabRoot(.feed, current: current) { RedGifsTab() }
                    tabRoot(.r34v, current: current) { Rule34VideoTab() }
                    tabRoot(.shows, current: current) { ShowsTab() }
                    tabRoot(.onlyfap, current: current) { OnlyFapTab() }
                    tabRoot(.spotlight, current: current) { SpotlightTab() }
                    tabRoot(.library, current: current) { LibraryTab() }
                    tabRoot(.more, current: current) { MoreTab() }
                } else {
                    WelcomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            tabBar
        }
        .background(theme.palette.background.ignoresSafeArea())
        .onAppear {
            guard !didStart else { return }
            didStart = true
            if settings.didSeeWelcome {
                visited = [.shows]
                selected = .shows
            }
        }
    }

    @ViewBuilder
    private func tabRoot<Content: View>(_ tab: AppTab, current: AppTab, @ViewBuilder content: () -> Content) -> some View {
        if visited.contains(tab) {
            content()
                .opacity(current == tab ? 1 : 0)
                .allowsHitTesting(current == tab)
                .accessibilityHidden(current != tab)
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
                            .minimumScaleFactor(0.62)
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
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .glassSurface(26)
        .frame(maxWidth: sizeClass == .regular ? 660 : .infinity)
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func select(_ tab: AppTab) {
        let wasSelected = selected == tab
        theme.tapFeedback()
        visited.insert(tab)
        if !wasSelected {
            withAnimation(theme.animation(.easeInOut(duration: 0.18), reduceMotion: reduceMotion)) {
                selected = tab
            }
        }
        if !settings.didSeeWelcome {
            settings.didSeeWelcome = true
        }
        NotificationCenter.default.post(name: .zeroChillTabSelected, object: tab.rawValue)
    }
}
