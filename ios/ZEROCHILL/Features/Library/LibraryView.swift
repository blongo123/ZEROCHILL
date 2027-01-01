import SwiftUI

/// Sections of the Library tab.
enum LibrarySection: String, CaseIterable, Identifiable {
    case creators
    case favorites
    case watchLater
    case history
    case collections
    case downloads

    var id: String { rawValue }

    var title: String {
        switch self {
        case .creators: return "Creators"
        case .favorites: return "Favorites"
        case .watchLater: return "Watch Later"
        case .history: return "History"
        case .collections: return "Collections"
        case .downloads: return "Downloads"
        }
    }

    var icon: String {
        switch self {
        case .creators: return "star.fill"
        case .favorites: return "heart.fill"
        case .watchLater: return "clock.fill"
        case .history: return "clock.arrow.circlepath"
        case .collections: return "folder.fill"
        case .downloads: return "arrow.down.circle.fill"
        }
    }
}

private func clockLabel(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}

/// Library tab: Favorites, Watch Later, History with resume, Collections, favorite creators and Downloads.
@MainActor
struct LibraryTab: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared

    @State private var section: LibrarySection = .creators
    @State private var playback: PlaybackRequest?
    @State private var viewerItem: MediaItem?
    @State private var openCreator: CreatorItem?
    @State private var openCollection: MediaCollection?
    @State private var showBackup = false
    @State private var showNewCollection = false
    @State private var newCollectionName = ""
    @State private var showClearHistory = false

    var body: some View {
        let _ = library.revision
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sectionPicker
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 20)
                .readableWidth(860)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showBackup = true
                    } label: {
                        Image(systemName: "externaldrive.badge.timemachine")
                            .foregroundStyle(theme.palette.accent)
                    }
                    .accessibilityLabel("Backup and restore")
                }
            }
            .navigationDestination(item: $openCreator) { creator in
                CreatorGalleryView(creator: creator)
            }
            .navigationDestination(item: $openCollection) { collection in
                CollectionDetailView(collection: collection)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zeroChillTabSelected)) { note in
            if (note.object as? String) == AppTab.library.rawValue {
                section = .creators
            }
        }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(request: request)
                .environmentObject(theme)
        }
        .fullScreenCover(item: $viewerItem) { item in
            GalleryViewer(creator: nil, items: [item], initialItem: item)
                .environmentObject(theme)
        }
        .sheet(isPresented: $showBackup) {
            LibraryBackupView()
                .environmentObject(theme)
        }
        .alert("New collection", isPresented: $showNewCollection) {
            TextField("Collection name", text: $newCollectionName)
            Button("Create") {
                if library.createCollection(name: newCollectionName) != nil {
                    theme.successFeedback()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Name your collection. Add items from any player, gallery or feed with Save.")
        }
        .alert("Clear watch history?", isPresented: $showClearHistory) {
            Button("Clear", role: .destructive) {
                library.clearHistory()
                theme.successFeedback()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Watch history and resume positions on this device are removed.")
        }
    }

    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibrarySection.allCases) { item in
                    ZChip(title: item.title, isSelected: section == item, icon: item.icon) {
                        section = item
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .favorites:
            savedSection(list: .favorites)
        case .watchLater:
            savedSection(list: .watchLater)
        case .history:
            historySection
        case .collections:
            collectionsSection
        case .creators:
            creatorsSection
        case .downloads:
            DownloadsSection()
        }
    }

    // MARK: - Saved lists

    @ViewBuilder
    private func savedSection(list: SavedList) -> some View {
        let records = library.savedItems(list: list)
        if records.isEmpty {
            StateMessageView(
                icon: list == .favorites ? "heart" : "clock",
                title: "No \(list.title) yet",
                message: list == .favorites
                    ? "Tap the heart on a feed item or use Save in a player or gallery."
                    : "Use Save in a player, gallery or details page to keep an item for later."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(records) { record in
                    let item = LibraryStore.item(from: record)
                    HStack(spacing: 8) {
                        Button {
                            open(item)
                        } label: {
                            MediaRow(item: item, trailingText: "")
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            theme.tapFeedback()
                            library.removeSaved(record)
                        } label: {
                            trashIcon
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove from \(list.title)")
                    }
                }
            }
        }
    }

    // MARK: - History

    @ViewBuilder
    private var historySection: some View {
        let records = library.history()
        if records.isEmpty {
            StateMessageView(
                icon: "clock.arrow.circlepath",
                title: "No watch history yet",
                message: "Videos you play appear here with their resume position."
            )
        } else {
            HStack {
                SectionTitle(title: "\(records.count) watched", subtitle: "Tap to resume where you stopped")
                Button(role: .destructive) {
                    showClearHistory = true
                } label: {
                    Text("Clear")
                        .font(theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(theme.palette.destructive)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.palette.raised, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
            LazyVStack(spacing: 10) {
                ForEach(records) { record in
                    let item = LibraryStore.item(from: record)
                    let fraction = record.duration > 0 ? record.position / record.duration : 0
                    let subtitle: String = {
                        if record.duration > 0 {
                            return "\(clockLabel(record.position)) / \(clockLabel(record.duration)) · \(item.sourceName)"
                        }
                        return item.sourceName
                    }()
                    HStack(spacing: 8) {
                        Button {
                            open(item)
                        } label: {
                            MediaRow(item: item, subtitle: subtitle, trailingText: "", progress: fraction)
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            theme.tapFeedback()
                            library.removeHistory(record)
                        } label: {
                            trashIcon
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove from history")
                    }
                }
            }
        }
    }

    // MARK: - Collections

    @ViewBuilder
    private var collectionsSection: some View {
        let collections = library.collections()
        Button {
            newCollectionName = ""
            showNewCollection = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
                Text("New collection")
                    .font(theme.font(size: 15, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .glassSurface(16, interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if collections.isEmpty {
            StateMessageView(
                icon: "folder",
                title: "No collections yet",
                message: "Create a named collection and add items from any Save menu."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(collections) { collection in
                    collectionCard(collection)
                }
            }
        }
    }

    private func collectionCard(_ collection: MediaCollection) -> some View {
        Button {
            openCollection = collection
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    if let cover = collection.coverURL, !cover.isEmpty {
                        RemoteImage(url: URL(string: cover))
                    } else {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(theme.palette.accent.opacity(0.75))
                    }
                }
                .frame(width: 74, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .background(theme.palette.raised)

                VStack(alignment: .leading, spacing: 4) {
                    Text(collection.name)
                        .font(theme.font(size: 16, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(1)
                    Text("\(library.entryCount(in: collection.id)) items")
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Favorite creators

    @ViewBuilder
    private var creatorsSection: some View {
        let creators = library.favoriteCreators()
        if creators.isEmpty {
            StateMessageView(
                icon: "star",
                title: "No favorite creators yet",
                message: "Tap the star in a creator gallery to keep the creator here."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(creators) { favorite in
                    HStack(spacing: 8) {
                        Button {
                            openCreator = CreatorItem(
                                id: favorite.id,
                                name: favorite.name,
                                avatarURL: favorite.avatarURL,
                                pageURL: favorite.pageURL,
                                sourceID: favorite.sourceID,
                                sourceName: favorite.sourceName
                            )
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(url: URL(string: favorite.avatarURL ?? ""))
                                    .frame(width: 54, height: 54)
                                    .clipShape(Circle())
                                    .background(theme.palette.raised)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(favorite.name)
                                        .font(theme.font(size: 15, weight: .semibold))
                                        .foregroundStyle(theme.palette.textPrimary)
                                        .lineLimit(1)
                                    Text(favorite.sourceName)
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
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            theme.tapFeedback()
                            library.toggleFavoriteCreator(CreatorItem(
                                id: favorite.id,
                                name: favorite.name,
                                avatarURL: favorite.avatarURL,
                                pageURL: favorite.pageURL,
                                sourceID: favorite.sourceID,
                                sourceName: favorite.sourceName
                            ))
                        } label: {
                            trashIcon
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove favorite creator")
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var trashIcon: some View {
        Image(systemName: "trash")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(theme.palette.textMuted)
            .frame(width: 38, height: 38)
            .background(theme.palette.raised, in: Circle())
    }

    private func open(_ item: MediaItem) {
        theme.tapFeedback()
        if item.kind == .video {
            playback = PlaybackRequest(item: item)
        } else {
            viewerItem = item
        }
    }
}
