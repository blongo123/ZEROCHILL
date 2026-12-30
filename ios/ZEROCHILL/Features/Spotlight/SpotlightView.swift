import SwiftUI

/// Spotlight tab shell. Unified search over all working sources arrives in Milestone 6.
struct SpotlightTab: View {
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        NavigationStack {
            ScrollView {
                StateMessageView(
                    icon: "magnifyingglass",
                    title: "Spotlight is not connected yet",
                    message: "One search box over every working source will live here after the source layer is connected."
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Spotlight")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
