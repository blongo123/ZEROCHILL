import SwiftUI

/// OnlyFap tab: creator shelves by category, creator search and a favorite creators shelf.
@MainActor
struct OnlyFapTab: View {
    @EnvironmentObject private var theme: AppTheme
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var store = OnlyFapStore()
    @State private var searchText = ""
    @State private var openCreator: CreatorItem?
    @State private var searchTask: Task<Void, Never>?
    @State private var showSources = false

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !trimmedSearch.isEmpty {
                        searchSection
                    } else {
                        shelfContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .readableWidth(1040)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("OnlyFap")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search creators")
            .onChange(of: searchText) { _, newValue in
                scheduleSearch(newValue)
            }
            .onAppear { store.refreshFavorites() }
            .task { await store.loadIfNeeded() }
            .navigationDestination(item: $openCreator) { creator in
                CreatorGalleryView(creator: creator)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSources = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(theme.palette.textPrimary)
                    }
                    .accessibilityLabel("Choose sources")
                }
            }
            .onChange(of: settings.hiddenSourceIDs) { _, _ in
                Task {
                    await store.reload()
                    store.refreshFavorites()
                    if trimmedSearch.count >= 2 {
                        await store.search(query: trimmedSearch)
                    }
                }
            }
            .sheet(isPresented: $showSources) {
                sourcesSheet
            }
        }
    }

    private var sourcesSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Turn off a source to hide its creators, posts and feeds. Turned-off sources are skipped everywhere.")
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    SourceToggleList()
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showSources = false }
                        .font(theme.font(size: 15, weight: .semibold))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environmentObject(theme)
        .environmentObject(settings)
    }

    @ViewBuilder
    private var shelfContent: some View {
        if !store.favorites.isEmpty {
            creatorShelf(title: "Favorite Creators", creators: store.favorites, icon: "star.fill")
        }
        if store.isLoading && store.shelves.isEmpty {
            LoadingStateView(message: "Loading creator shelves…")
        } else if let error = store.errorMessage, store.shelves.isEmpty {
            StateMessageView(
                icon: "person.2.crop.square.stack",
                title: "Creators did not load",
                message: error,
                actionTitle: "Try again",
                action: { Task { await store.reload() } },
                isError: true
            )
        } else {
            ForEach(store.shelves) { shelf in
                creatorShelf(title: shelf.title, creators: shelf.creators, icon: nil)
            }
            if store.shelves.isEmpty && !store.isLoading && store.errorMessage == nil {
                StateMessageView(
                    icon: "person.2",
                    title: "No creators yet",
                    message: "Creator shelves from your enabled sources will appear here."
                )
            }
        }
    }

    private func creatorShelf(title: String, creators: [CreatorItem], icon: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.palette.accent)
                }
                SectionTitle(title: title)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(creators) { creator in
                        Button {
                            openCreator = creator
                        } label: {
                            VStack(spacing: 8) {
                                RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                                    .frame(width: 92, height: 92)
                                    .clipShape(Circle())
                                    .background(theme.palette.raised)
                                    .overlay(Circle().strokeBorder(theme.palette.divider, lineWidth: 1))
                                Text(creator.name)
                                    .font(theme.font(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 96)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(creator.name), \(creator.sourceName)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        if store.isSearching && store.searchResults.isEmpty {
            LoadingStateView(message: "Searching creators…")
        } else if store.searchResults.isEmpty, let error = store.searchError {
            StateMessageView(
                icon: "wifi.exclamationmark",
                title: "Creator search failed",
                message: error,
                actionTitle: "Try again",
                action: { Task { await store.search(query: trimmedSearch) } },
                isError: true
            )
        } else if store.searchResults.isEmpty {
            if trimmedSearch.count >= 2 {
                StateMessageView(
                    icon: "person.crop.circle.badge.questionmark",
                    title: "No creators found",
                    message: "No creator matched “\(trimmedSearch)”. Try another name."
                )
            } else {
                Text("Type at least 2 characters to search creators.")
                    .font(theme.font(size: 14))
                    .foregroundStyle(theme.palette.textMuted)
            }
        } else {
            SectionTitle(title: "Creators", subtitle: "\(store.searchResults.count) results for “\(trimmedSearch)”")
            LazyVStack(spacing: 10) {
                ForEach(store.searchResults) { creator in
                    Button {
                        openCreator = creator
                    } label: {
                        HStack(spacing: 12) {
                            RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                                .frame(width: 54, height: 54)
                                .clipShape(Circle())
                                .background(theme.palette.raised)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(creator.name)
                                    .font(theme.font(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                    .lineLimit(1)
                                Text(creator.sourceNames.joined(separator: " · "))
                                    .font(theme.font(size: 12))
                                    .foregroundStyle(theme.palette.textMuted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                        .padding(10)
                        .glassSurface(16, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 {
            store.clearSearch()
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await store.search(query: trimmed)
            if !Task.isCancelled, !store.searchResults.isEmpty {
                LibraryStore.shared.recordSearch(trimmed)
            }
        }
    }
}
