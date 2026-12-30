import SwiftUI

/// Home tab. Milestone 1 shell: five feed chips and a placeholder.
/// The ShitTok feed itself is connected to the source layer in a later milestone.
struct HomeTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    feedPicker
                    StateMessageView(
                        icon: "play.rectangle.on.rectangle",
                        title: "Feeds are not connected yet",
                        message: "The ShitTok feeds for Chaos, Straight, Gay, Trans and Groups will load here after the source layer is connected."
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var feedPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FeedKind.allCases) { feed in
                    ZChip(
                        title: feed.title,
                        isSelected: currentFeed == feed,
                        icon: feed.symbol
                    ) {
                        settings.activeFeed = feed.rawValue
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var currentFeed: FeedKind {
        FeedKind(rawValue: settings.activeFeed) ?? .chaos
    }
}
