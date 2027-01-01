import SwiftUI

/// Compact counts like 12K and 3.4M for RedGifs style cards.
enum RedGifsFormat {
    static func count(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: value >= 10_000_000 ? "%.0fM" : "%.1fM", Double(value) / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: value >= 10_000 ? "%.0fK" : "%.1fK", Double(value) / 1_000)
        }
        return "\(value)"
    }
}

/// RedGifs-style grid tile: thumbnail, likes, views, duration, creator and title.
struct RedGifsGridCard: View {
    let item: MediaItem

    @EnvironmentObject private var theme: AppTheme

    private var cardAspect: CGFloat {
        let raw = CGFloat(item.aspectRatio ?? 0.8)
        return min(max(raw, 0.62), 1.5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear
                    .aspectRatio(cardAspect, contentMode: .fit)
                    .overlay(
                        PostThumbnail(
                            url: item.thumbnailURL,
                            headers: RedGifsStyle.imageHeaders,
                            fallbackTitle: item.shortTitle,
                            fallbackIcon: "play.rectangle",
                            showProgress: false
                        )
                    )
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
                HStack(spacing: 8) {
                    if let likes = item.popularity {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill").font(.system(size: 9, weight: .bold))
                            Text(RedGifsFormat.count(likes)).font(.system(size: 10, weight: .bold))
                        }
                    }
                    if let views = item.views, views > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "eye.fill").font(.system(size: 9, weight: .bold))
                            Text(RedGifsFormat.count(views)).font(.system(size: 10, weight: .bold))
                        }
                    }
                    Spacer(minLength: 0)
                    if let duration = item.durationSeconds, duration > 0 {
                        Text(PostText.durationString(duration))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.65), in: Capsule(style: .continuous))
                    }
                }
                .foregroundStyle(.white)
                .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7)
            )

            VStack(alignment: .leading, spacing: 2) {
                if let creator = item.creator, !creator.isEmpty {
                    Text(creator)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(RedGifsStyle.pink)
                        .lineLimit(1)
                }
                Text(item.shortTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
    }
}

/// Creator search row with a Follow button backed by ZEROCHILL favorite creators.
struct RedGifsCreatorRow: View {
    let user: RedGifsUser

    @EnvironmentObject private var theme: AppTheme
    @State private var isFollowing = false

    private var creator: CreatorItem { user.creator }

    var body: some View {
        HStack(spacing: 10) {
            NavigationLink(value: RedGifsRoute.listing(
                RedGifsListing(title: user.name, subtitle: nil, kind: .creator(user.name))
            )) {
                HStack(spacing: 10) {
                    RemoteImage(url: URL(string: user.avatarURL ?? ""), headers: RedGifsStyle.imageHeaders)
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())
                        .background(RedGifsStyle.card)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name)
                            .font(theme.font(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(meta)
                            .font(theme.font(size: 12))
                            .foregroundStyle(RedGifsStyle.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                theme.tapFeedback()
                isFollowing = LibraryStore.shared.toggleFavoriteCreator(creator)
                if isFollowing { theme.successFeedback() }
            } label: {
                Text(isFollowing ? "Following" : "Follow")
                    .font(theme.font(size: 12, weight: .bold))
                    .foregroundStyle(isFollowing ? .white : theme.palette.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(isFollowing ? RedGifsStyle.background : RedGifsStyle.pink, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(isFollowing ? 0.14 : 0), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear {
            isFollowing = LibraryStore.shared.isFavoriteCreator(creator.id)
        }
    }

    private var meta: String {
        var parts: [String] = []
        if let followers = user.followers { parts.append(RedGifsFormat.count(followers) + " followers") }
        if let gifs = user.gifs { parts.append(RedGifsFormat.count(gifs) + " GIFs") }
        return parts.isEmpty ? "RedGifs creator" : parts.joined(separator: " · ")
    }
}

/// Niche row used by search results.
struct RedGifsNicheRow: View {
    let niche: RedGifsNiche

    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        HStack(spacing: 10) {
            RemoteImage(url: URL(string: niche.thumbnail ?? ""), headers: RedGifsStyle.imageHeaders)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background(RedGifsStyle.card)
            VStack(alignment: .leading, spacing: 3) {
                Text(niche.name)
                    .font(theme.font(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(meta)
                    .font(theme.font(size: 12))
                    .foregroundStyle(RedGifsStyle.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var meta: String {
        var parts: [String] = []
        if let gifs = niche.gifs { parts.append(RedGifsFormat.count(gifs) + " GIFs") }
        if let subs = niche.subscribers { parts.append(RedGifsFormat.count(subs) + " followers") }
        return parts.isEmpty ? "Niche" : parts.joined(separator: " · ")
    }
}

/// One creator, niche, tag or search listing page inside the Feed tab.
@MainActor
struct RedGifsListingView: View {
    let listing: RedGifsListing

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = RedGifsListingStore()

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let subtitle = listing.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                if !orderChoices.isEmpty {
                    orderBar
                }
                content
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .readableWidth(1120)
        }
        .scrollIndicators(.hidden)
        .background(RedGifsStyle.background.ignoresSafeArea())
        .navigationTitle(listing.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(RedGifsStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: listing) {
            await store.configure(listing)
        }
    }

    private var orderChoices: [RedGifsOrder] {
        switch listing.kind {
        case .niche: return []
        case .creator: return [.latest, .topWeek]
        case .tag, .search: return RedGifsOrder.allCases
        }
    }

    private func orderTitle(_ option: RedGifsOrder) -> String {
        if case .creator = listing.kind {
            return option == .latest ? "Latest" : "Top"
        }
        return option.title
    }

    private var orderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(orderChoices) { option in
                    Button {
                        theme.tapFeedback()
                        Task { await store.setOrder(option) }
                    } label: {
                        Text(orderTitle(option))
                            .font(.system(size: 12, weight: store.order == option ? .bold : .semibold))
                            .foregroundStyle(store.order == option ? .white : RedGifsStyle.textMuted)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                store.order == option ? RedGifsStyle.pink.opacity(0.22) : RedGifsStyle.card,
                                in: Capsule(style: .continuous)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(store.order == option ? RedGifsStyle.pink : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Loading RedGifs…")
                    .padding(.top, 24)
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "wifi.exclamationmark",
                    title: "RedGifs did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
                .padding(.top, 12)
            } else {
                StateMessageView(
                    icon: "flame.fill",
                    title: "No GIFs here",
                    message: "Try another sort or go back.",
                    actionTitle: "Refresh",
                    action: { Task { await store.reload() } }
                )
                .padding(.top, 12)
            }
        } else {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(store.items) { item in
                    NavigationLink(value: RedGifsRoute.detail(item)) {
                        RedGifsGridCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear { store.didAppear(item) }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.pink)
                    Spacer()
                }
                .padding(.vertical, 12)
            }
        }
    }
}

/// RedGifs-style detail page: inline looping player, like, share, creator with Follow,
/// stats, tags, description and related GIFs.
@MainActor
struct RedGifsDetailView: View {
    let initialItem: MediaItem

    @EnvironmentObject private var theme: AppTheme
    @State private var item: MediaItem
    @State private var related: [MediaItem] = []
    @State private var isLoadingRelated = false
    @State private var isSaved = false
    @State private var isFollowing = false
    @State private var didLoad = false

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 6)]

    init(item: MediaItem) {
        self.initialItem = item
        _item = State(initialValue: item)
    }

    private var detailAspect: CGFloat {
        let raw = CGFloat(item.aspectRatio ?? 0.8)
        return min(max(raw, 0.56), 1.6)
    }

    private var creatorName: String {
        item.creator?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var creatorItem: CreatorItem? {
        guard !creatorName.isEmpty else { return nil }
        return CreatorItem(
            name: creatorName,
            handle: creatorName,
            pageURL: item.creatorID ?? ("https://www.redgifs.com/users/" + creatorName),
            sourceID: "redgifs",
            sourceName: "RedGifs"
        )
    }

    private var descriptionText: String {
        let text = PostText.displayText(item.postText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == item.shortTitle { return "" }
        return text
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                InlineVideoPlayer(item: item, loop: true)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(detailAspect, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                    )

                actionsRow

                Text(item.shortTitle)
                    .font(theme.font(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                if let creator = creatorItem {
                    creatorRow(creator)
                }

                statsRow

                if let tags = item.tags, !tags.isEmpty {
                    tagsRow(tags)
                }

                if !descriptionText.isEmpty {
                    Text(descriptionText)
                        .font(theme.font(size: 13))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isLoadingRelated {
                    HStack {
                        Spacer()
                        ProgressView().tint(RedGifsStyle.pink)
                        Spacer()
                    }
                    .padding(.top, 8)
                } else if !related.isEmpty {
                    Text("Related GIFs")
                        .font(theme.font(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 4)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(related) { relatedItem in
                            NavigationLink(value: RedGifsRoute.detail(relatedItem)) {
                                RedGifsGridCard(item: relatedItem)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 26)
            .readableWidth(900)
        }
        .scrollIndicators(.hidden)
        .background(RedGifsStyle.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(RedGifsStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await load() }
        .onAppear { refreshState() }
    }

    private var actionsRow: some View {
        HStack(spacing: 8) {
            Button {
                theme.tapFeedback()
                isSaved = LibraryStore.shared.toggleSave(item, list: .favorites)
                if isSaved { theme.successFeedback() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isSaved ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .bold))
                    Text(isSaved ? "Liked" : "Like")
                        .font(theme.font(size: 13, weight: .bold))
                }
                .foregroundStyle(isSaved ? .white : RedGifsStyle.pink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSaved ? RedGifsStyle.pink : RedGifsStyle.card, in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(RedGifsStyle.pink.opacity(isSaved ? 0 : 0.7), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            if let url = URL(string: item.pageURL ?? "") {
                Link(destination: url) {
                    HStack(spacing: 5) {
                        Image(systemName: "safari.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("RedGifs")
                            .font(theme.font(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)

                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(RedGifsStyle.card, in: Circle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func creatorRow(_ creator: CreatorItem) -> some View {
        HStack(spacing: 10) {
            NavigationLink(value: RedGifsRoute.listing(
                RedGifsListing(title: creator.name, subtitle: "RedGifs creator", kind: .creator(creator.name))
            )) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(RedGifsStyle.pink.opacity(0.2))
                            .frame(width: 38, height: 38)
                        Text(String(creator.name.prefix(1)).uppercased())
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(RedGifsStyle.pink)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(creator.name)
                            .font(theme.font(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        Text("View creator")
                            .font(theme.font(size: 11))
                            .foregroundStyle(RedGifsStyle.textMuted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button {
                theme.tapFeedback()
                isFollowing = LibraryStore.shared.toggleFavoriteCreator(creator)
                if isFollowing { theme.successFeedback() }
            } label: {
                Text(isFollowing ? "Following" : "Follow")
                    .font(theme.font(size: 12, weight: .bold))
                    .foregroundStyle(isFollowing ? .white : theme.palette.onAccent)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(isFollowing ? RedGifsStyle.background : RedGifsStyle.pink, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(isFollowing ? 0.14 : 0), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var statsRow: some View {
        HStack(spacing: 14) {
            if let likes = item.popularity {
                statLabel(icon: "heart.fill", text: RedGifsFormat.count(likes) + " likes")
            }
            if let views = item.views, views > 0 {
                statLabel(icon: "eye.fill", text: RedGifsFormat.count(views) + " views")
            }
            if let duration = item.durationSeconds, duration > 0 {
                statLabel(icon: "clock.fill", text: PostText.durationString(duration))
            }
            Spacer(minLength: 0)
        }
    }

    private func statLabel(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(theme.font(size: 12, weight: .semibold))
        }
        .foregroundStyle(RedGifsStyle.textMuted)
    }

    private func tagsRow(_ tags: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    NavigationLink(value: RedGifsRoute.listing(
                        RedGifsListing(title: tag, subtitle: "Tag", kind: .tag(tag))
                    )) {
                        Text("#" + tag)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func refreshState() {
        isSaved = LibraryStore.shared.isSaved(itemID: item.id, list: .favorites)
        if let creator = creatorItem {
            isFollowing = LibraryStore.shared.isFavoriteCreator(creator.id)
        }
    }

    private func load() async {
        guard !didLoad else { return }
        didLoad = true
        refreshState()
        if let gifID = RedGifsSource.gifID(from: item),
           let gif = try? await RedGifsService.shared.gif(id: gifID),
           let fresh = RedGifsSource.item(from: gif) {
            item = fresh
            refreshState()
        }
        let tag = (item.tags ?? []).first
        let query = tag ?? item.creator ?? ""
        guard !query.isEmpty else { return }
        isLoadingRelated = true
        defer { isLoadingRelated = false }
        let result: RedGifsSearchResult?
        if let tag = tag {
            result = try? await RedGifsService.shared.search(query: "", order: .topWeek, page: 1, tag: tag)
        } else {
            result = try? await RedGifsService.shared.search(query: query, order: .topWeek, page: 1)
        }
        guard let result = result else { return }
        let mapped = result.gifs
            .compactMap { RedGifsSource.item(from: $0) }
            .filter { $0.kind == .video && $0.id != item.id }
        related = Array(mapped.prefix(12))
    }
}
