import SwiftUI

/// One custom collection: its saved items with remove, rename and delete.
@MainActor
struct CollectionDetailView: View {
    let collection: MediaCollection

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared
    @State private var playback: PlaybackRequest?
    @State private var viewerItem: MediaItem?
    @State private var showRename = false
    @State private var showDelete = false
    @State private var draftName = ""

    var body: some View {
        let _ = library.revision
        let entries = library.entries(in: collection.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if entries.isEmpty {
                    StateMessageView(
                        icon: "folder",
                        title: "Collection is empty",
                        message: "Add items from any player, gallery or feed with the Save button."
                    )
                } else {
                    SectionTitle(title: "\(entries.count) items", subtitle: "Tap an item to open it")
                    LazyVStack(spacing: 10) {
                        ForEach(entries) { entry in
                            let item = LibraryStore.item(from: entry)
                            HStack(spacing: 8) {
                                Button {
                                    open(item)
                                } label: {
                                    MediaRow(item: item, trailingText: "")
                                }
                                .buttonStyle(.plain)
                                Button(role: .destructive) {
                                    theme.tapFeedback()
                                    library.removeEntry(entry)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(theme.palette.textMuted)
                                        .frame(width: 38, height: 38)
                                        .background(theme.palette.raised, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove from collection")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .readableWidth(860)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle(collection.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        draftName = collection.name
                        showRename = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDelete = true
                    } label: {
                        Label("Delete collection", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(theme.palette.textPrimary)
                }
            }
        }
        .alert("Rename collection", isPresented: $showRename) {
            TextField("Collection name", text: $draftName)
            Button("Save") {
                library.renameCollection(collection, to: draftName)
                theme.successFeedback()
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete collection?", isPresented: $showDelete) {
            Button("Delete", role: .destructive) {
                library.deleteCollection(collection)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The collection and its saved references are removed. The original items stay on their sources.")
        }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(request: request)
                .environmentObject(theme)
        }
        .fullScreenCover(item: $viewerItem) { item in
            GalleryViewer(creator: nil, items: [item], initialItem: item)
                .environmentObject(theme)
        }
    }

    private func open(_ item: MediaItem) {
        if item.kind == .video {
            playback = PlaybackRequest(item: item)
        } else {
            viewerItem = item
        }
    }
}
