import SwiftUI

/// OnlyFap tab shell. Creator shelves, search and grids come with the source layer.
struct OnlyFapTab: View {
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        NavigationStack {
            ScrollView {
                StateMessageView(
                    icon: "person.2.crop.square.stack",
                    title: "OnlyFap is not connected yet",
                    message: "Creator shelves, creator search and galleries will load here after the source layer is connected."
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("OnlyFap")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
