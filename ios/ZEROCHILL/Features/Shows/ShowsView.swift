import SwiftUI

/// Shows tab shell (collections, categories, episodes and Continue Watching come with the library milestone).
struct ShowsTab: View {
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        NavigationStack {
            ScrollView {
                StateMessageView(
                    icon: "tv",
                    title: "Shows are not connected yet",
                    message: "Collections, categories, episodes and Continue Watching will load here after the source layer is connected."
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Shows")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
