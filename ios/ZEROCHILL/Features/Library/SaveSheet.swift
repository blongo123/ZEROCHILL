import SwiftUI

/// Sheet for saving an item to Favorites, Watch Later or a named collection.
struct MediaSaveSheet: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared

    @State private var collections: [MediaCollection] = []
    @State private var favoritesOn = false
    @State private var watchLaterOn = false
    @State private var message: String?
    @State private var showNewCollection = false
    @State private var newCollectionName = ""

    var body: some View {
        let _ = library.revision
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    previewRow

                    VStack(spacing: 0) {
                        saveToggle(
                            title: "Favorites",
                            subtitle: "Quick access in Library",
                            icon: "heart.fill",
                            tint: theme.palette.destructive,
                            isOn: favoritesOn
                        ) {
                            toggle(list: .favorites)
                        }
                        divider
                        saveToggle(
                            title: "Watch Later",
                            subtitle: "Keep it for another time",
                            icon: "clock.fill",
                            tint: theme.palette.accent,
                            isOn: watchLaterOn
                        ) {
                            toggle(list: .watchLater)
                        }
                    }
                    .glassSurface(20)

                    SectionTitle(title: "Collections", subtitle: "Add to a named collection")
                    VStack(spacing: 0) {
                        ForEach(collections) { collection in
                            Button {
                                add(to: collection)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isInCollection(collection) ? "checkmark.circle.fill" : "folder")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(isInCollection(collection) ? theme.palette.accent : theme.palette.textSecondary)
                                    Text(collection.name)
                                        .font(theme.font(size: 15, weight: .semibold))
                                        .foregroundStyle(theme.palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Text("\(count(in: collection))")
                                        .font(theme.font(size: 12, weight: .medium))
                                        .foregroundStyle(theme.palette.textMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            divider
                        }
                        Button {
                            newCollectionName = ""
                            showNewCollection = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(theme.palette.accent)
                                Text("New collection")
                                    .font(theme.font(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .glassSurface(20)

                    if let message = message {
                        Text(message)
                            .font(theme.font(size: 13, weight: .semibold))
                            .foregroundStyle(theme.palette.success)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Save")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(theme.font(size: 15, weight: .semibold))
                }
            }
            .alert("New collection", isPresented: $showNewCollection) {
                TextField("Collection name", text: $newCollectionName)
                Button("Create") { createCollection() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Give the collection a name. You can add more items later.")
            }
        }
        .onAppear {
            loadState()
        }
    }

    private var previewRow: some View {
        HStack(spacing: 12) {
            RemoteImage(url: URL(string: item.thumbnailURL ?? ""))
                .frame(width: 56, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background(theme.palette.raised)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.shortTitle)
                    .font(theme.font(size: 15, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(2)
                Text([item.sourceName, item.creator].compactMap { $0 }.joined(separator: " · "))
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassSurface(18)
    }

    private func saveToggle(title: String, subtitle: String, icon: String, tint: Color, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isOn ? theme.palette.accent : tint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(theme.font(size: 15, weight: .semibold))
                        .foregroundStyle(theme.palette.textPrimary)
                    Text(subtitle)
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textMuted)
                }
                Spacer(minLength: 0)
                Text(isOn ? "Saved" : "Save")
                    .font(theme.font(size: 13, weight: .bold))
                    .foregroundStyle(isOn ? theme.palette.accent : theme.palette.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.palette.divider)
            .frame(height: 0.7)
            .padding(.leading, 14)
    }

    private func loadState() {
        collections = library.collections()
        favoritesOn = library.isSaved(itemID: item.id, list: .favorites)
        watchLaterOn = library.isSaved(itemID: item.id, list: .watchLater)
    }

    private func toggle(list: SavedList) {
        theme.tapFeedback()
        let saved = library.toggleSave(item, list: list)
        if list == .favorites { favoritesOn = saved }
        if list == .watchLater { watchLaterOn = saved }
        message = saved ? "Saved to \(list.title)." : "Removed from \(list.title)."
        if saved { theme.successFeedback() }
    }

    private func isInCollection(_ collection: MediaCollection) -> Bool {
        library.entries(in: collection.id).contains { $0.itemID == item.id }
    }

    private func count(in collection: MediaCollection) -> Int {
        library.entryCount(in: collection.id)
    }

    private func add(to collection: MediaCollection) {
        theme.tapFeedback()
        if isInCollection(collection) {
            message = "Already in “\(collection.name)”."
            return
        }
        let added = library.addToCollection(item, collectionID: collection.id)
        message = added ? "Added to “\(collection.name)”." : "Could not add to “\(collection.name)”."
        if added { theme.successFeedback() }
    }

    private func createCollection() {
        let name = newCollectionName
        guard let collection = library.createCollection(name: name) else {
            message = "Enter a collection name."
            return
        }
        collections = library.collections()
        let added = library.addToCollection(item, collectionID: collection.id)
        message = added ? "Created “\(collection.name)” and added this item." : "Created “\(collection.name)”."
        theme.successFeedback()
    }
}
