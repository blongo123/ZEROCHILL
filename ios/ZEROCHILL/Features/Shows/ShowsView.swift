import SwiftUI
import SwiftData
import Combine

/// Navigation routes inside the Shows tab.
enum ShowsRoute: Hashable {
    case detail(MediaItem)
    case creator(CreatorItem)
}

/// Shows tab: Continue Watching, a featured hero, collection rails per source and creator categories.
@MainActor
struct ShowsTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store = ShowsStore()
    @ObservedObject private var library = LibraryStore.shared

    private var heroHeight: CGFloat {
        sizeClass == .regular ? 300 : 210
    }
    @Query(sort: \HistoryItem.watchedAt, order: .reverse) private var history: [HistoryItem]
    @State private var selectedKind: ListKind?

    private let kindFilters: [(kind: ListKind?, title: String, icon: String)] = [
        (nil, "All", "square.grid.2x2.fill"),
        (.latest, "New", "sparkles"),
        (.hot, "Hot", "flame.fill"),
        (.popular, "Popular", "chart.bar.fill")
    ]

    private var continueItems: [MediaItem] {
        history
            .filter { $0.duration > 0 && $0.position > 5 && $0.position < $0.duration * 0.96 }
            .prefix(12)
            .map { LibraryStore.item(from: $0) }
    }

    private var filteredRails: [(key: String, title: String)] {
        let all = store.railTitles()
        guard let kind = selectedKind else { return all }
        return all.filter { $0.key.hasSuffix("|\(kind.rawValue)") }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.isLoading && store.rails.isEmpty {
                        LoadingStateView(message: "Loading Shows…")
                    } else if store.rails.isEmpty, let error = store.errorMessage {
                        StateMessageView(
                            icon: "tv",
                            title: "Shows did not load",
                            message: error,
                            actionTitle: "Try again",
                            action: { Task { await store.reload() } },
                            isError: true
                        )
                    } else {
                        personalizationBanner
                        kindPicker
                        if selectedKind == nil, !continueItems.isEmpty {
                            rail(title: "Continue Watching", subtitle: "Pick up where you left off", items: continueItems)
                        }
                        if selectedKind == nil, let featured = store.featured {
                            heroCard(featured)
                        }
                        ForEach(filteredRails, id: \.key) { rail in
                            railSection(title: rail.title, items: store.rails[rail.key] ?? [])
                        }
                        if selectedKind == nil, !store.creatorShelves.isEmpty {
                            ForEach(store.creatorShelves) { shelf in
                                creatorShelfRow(shelf)
                            }
                        }
                        if store.rails.isEmpty && !store.isLoading && store.errorMessage == nil {
                            StateMessageView(
                                icon: "tv",
                                title: "No collections yet",
                                message: "Show collections from your enabled sources will appear here."
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
                .readableWidth(980)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Shows")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: ShowsRoute.self) { route in
                switch route {
                case .detail(let item):
                    ShowDetailView(item: item)
                case .creator(let creator):
                    CreatorGalleryView(creator: creator)
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .onChange(of: library.revision) { _, _ in
            store.schedulePersonalizationRefresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .zeroChillTabSelected)) { note in
            if (note.object as? String) == AppTab.shows.rawValue {
                store.schedulePersonalizationRefresh()
            }
        }
    }

    private var personalizationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: store.isPersonalized ? "sparkles" : "shuffle")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.palette.accent)
            Text(store.personalizationNote)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .glassSurface(14)
    }

    private var kindPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(kindFilters, id: \.title) { filter in
                    ZChip(title: filter.title, isSelected: selectedKind == filter.kind, icon: filter.icon) {
                        selectedKind = filter.kind
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func heroCard(_ item: MediaItem) -> some View {
        NavigationLink(value: ShowsRoute.detail(item)) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: URL(string: item.thumbnailURL ?? ""))
                    .frame(maxWidth: .infinity)
                    .frame(height: heroHeight)
                    .clipped()
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.88)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        SourceBadge(text: item.sourceName)
                        PillLabel(text: item.kind == .video ? "Video" : "Gallery", icon: item.kind == .video ? "play.fill" : "photo")
                    }
                    Text(item.shortTitle)
                        .font(theme.font(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if let creator = item.creator, !creator.isEmpty {
                        Text(creator)
                            .font(theme.font(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }
                .padding(14)
            }
            .frame(height: heroHeight)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private func railSection(title: String, items: [MediaItem]) -> some View {
        rail(title: title, subtitle: nil, items: items)
    }

    private func rail(title: String, subtitle: String?, items: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title, subtitle: subtitle)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(items) { item in
                        railCard(item)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func railCard(_ item: MediaItem) -> some View {
        NavigationLink(value: ShowsRoute.detail(item)) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .frame(width: 208, height: 117)
                        .overlay(RemoteImage(url: URL(string: item.thumbnailURL ?? "")))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                        )
                    SourceBadge(text: item.sourceName)
                        .padding(8)
                    if let entry = ResumeStore.entry(for: item.id), entry.duration > 0 {
                        progressBar(fraction: entry.seconds / entry.duration)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: item.kind == .video ? "play.fill" : "photo")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(Color.black.opacity(0.55), in: Circle())
                        .padding(8)
                }
                Text(item.shortTitle)
                    .font(theme.font(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: 208, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func progressBar(fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28))
                Capsule()
                    .fill(theme.palette.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(width: 180, height: 3)
        .offset(x: 14, y: 108)
    }

    private func creatorShelfRow(_ shelf: OnlyFapStore.Shelf) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: shelf.title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(shelf.creators) { creator in
                        NavigationLink(value: ShowsRoute.creator(creator)) {
                            VStack(spacing: 8) {
                                RemoteImage(url: URL(string: creator.avatarURL ?? ""))
                                    .frame(width: 84, height: 84)
                                    .clipShape(Circle())
                                    .background(theme.palette.raised)
                                    .overlay(Circle().strokeBorder(theme.palette.divider, lineWidth: 1))
                                Text(creator.name)
                                    .font(theme.font(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 88)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
