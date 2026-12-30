import SwiftUI

/// Library tab shell. Favorites, Watch Later, history, collections, downloads and backup come in Milestone 5.
struct LibraryTab: View {
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        NavigationStack {
            ScrollView {
                StateMessageView(
                    icon: "bookmark",
                    title: "Your Library is empty",
                    message: "Favorites, Watch Later, history, collections, downloads and backup tools will appear here after the library milestone."
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
