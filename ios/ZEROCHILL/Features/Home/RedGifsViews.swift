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

    static func nicheMeta(_ niche: RedGifsNiche) -> String {
        var parts: [String] = []
        if let gifs = niche.gifs { parts.append(count(gifs) + " GIFs") }
        if let subscribers = niche.subscribers { parts.append(count(subscribers) + " followers") }
        return parts.isEmpty ? "Niche" : parts.joined(separator: " · ")
    }

    static func creatorMeta(_ user: RedGifsUser) -> String {
        var parts: [String] = []
        if let followers = user.followers { parts.append(count(followers) + " followers") }
        if let gifs = user.gifs { parts.append(count(gifs) + " GIFs") }
        return parts.isEmpty ? "RedGifs creator" : parts.joined(separator: " · ")
    }
}

/// Small black header used on pushed RedGifs screens: back button, title and search.
struct RedGifsSubHeader: View {
    let title: String
    var showsSearch: Bool = true

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 8) {
            Button {
                theme.tapFeedback()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 0)

            if showsSearch {
                NavigationLink(value: RedGifsRoute.search) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search RedGifs")
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(RedGifsStyle.background.ignoresSafeArea(edges: .top))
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
                            .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .foregroundStyle(.white)
                .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                if let creator = item.creator, !creator.isEmpty {
                    Text(creator)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(RedGifsStyle.red)
                        .lineLimit(1)
                }
                Text(item.shortTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 3)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
    }
}

/// Creator search row with a Follow button kept inside the Feed tab.
struct RedGifsCreatorRow: View {
    let user: RedGifsUser

    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared

    private var creator: CreatorItem { user.creator }
    private var isFollowing: Bool { accounts.isCreatorFollowed(creator) }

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
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(RedGifsFormat.creatorMeta(user))
                            .font(.system(size: 12))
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
                let following = accounts.toggleCreatorFollowed(creator)
                if following { theme.successFeedback() }
            } label: {
                Text(isFollowing ? "Following" : "Follow")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(isFollowing ? RedGifsStyle.background : RedGifsStyle.red, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(isFollowing ? 0.18 : 0), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Niche row used by search results.
struct RedGifsNicheRow: View {
    let niche: RedGifsNiche

    var body: some View {
        HStack(spacing: 10) {
            RemoteImage(url: URL(string: niche.thumbnail ?? ""), headers: RedGifsStyle.imageHeaders)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background(RedGifsStyle.card)
            VStack(alignment: .leading, spacing: 3) {
                Text(niche.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(RedGifsFormat.nicheMeta(niche))
                    .font(.system(size: 12))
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
}

/// One creator, niche, tag or search listing page inside the Feed tab.
@MainActor
struct RedGifsListingView: View {
    let listing: RedGifsListing

    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @StateObject private var store = RedGifsListingStore()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var watch: RedGifsWatchRequest?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: sizeClass == .regular ? 10 : 6), count: sizeClass == .regular ? 4 : 2)
    }

    private var creatorItem: CreatorItem? {
        guard case .creator(let username) = listing.kind else { return nil }
        return CreatorItem(
            name: username,
            handle: username,
            pageURL: "https://www.redgifs.com/users/" + username,
            sourceID: "redgifs",
            sourceName: "RedGifs"
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            RedGifsSubHeader(title: listing.title)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    headerBlock
                    if !orderChoices.isEmpty {
                        orderBar
                    }
                    content
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: listing) {
            await store.configure(listing)
        }
        .fullScreenCover(item: $watch) { request in
            RedGifsWatchView(request: request)
                .environmentObject(theme)
        }
    }

    @ViewBuilder
    private var headerBlock: some View {
        if let creator = creatorItem {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(RedGifsStyle.red.opacity(0.2)).frame(width: 46, height: 46)
                    Text(String(creator.name.prefix(1)).uppercased())
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundStyle(RedGifsStyle.red)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(creator.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("RedGifs creator")
                        .font(.system(size: 12))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                Spacer(minLength: 0)
                Button {
                    theme.tapFeedback()
                    let following = accounts.toggleCreatorFollowed(creator)
                    if following { theme.successFeedback() }
                } label: {
                    Text(accounts.isCreatorFollowed(creator) ? "Following" : "Follow")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(accounts.isCreatorFollowed(creator) ? RedGifsStyle.card : RedGifsStyle.red, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        } else if let subtitle = listing.subtitle, !subtitle.isEmpty {
            Text(subtitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(RedGifsStyle.textMuted)
                .padding(.horizontal, 4)
        }
    }

    private var orderChoices: [RedGifsOrder] {
        switch listing.kind {
        case .niche: return []
        case .creator: return [.latest, .topWeek]
        case .tag, .search: return RedGifsOrder.feedOptions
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
            HStack(spacing: 18) {
                ForEach(orderChoices) { option in
                    Button {
                        theme.tapFeedback()
                        Task { await store.setOrder(option) }
                    } label: {
                        VStack(spacing: 5) {
                            Text(orderTitle(option))
                                .font(.system(size: 13, weight: store.order == option ? .bold : .medium))
                                .foregroundStyle(store.order == option ? .white : RedGifsStyle.textMuted)
                            Rectangle()
                                .fill(store.order == option ? RedGifsStyle.red : Color.clear)
                                .frame(height: 2)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            if store.isLoading {
                loadingView("Loading RedGIFs…")
            } else if let error = store.errorMessage {
                messageView(icon: "wifi.exclamationmark", title: "RedGifs did not load", message: error, retry: true)
            } else {
                messageView(icon: "flame.fill", title: "No GIFs here", message: "Try another sort or go back.", retry: false)
            }
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(store.items) { item in
                    Button {
                        theme.tapFeedback()
                        watch = RedGifsWatchRequest(
                            listing: listing,
                            order: store.order,
                            items: store.items,
                            startItem: item
                        )
                    } label: {
                        RedGifsGridCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear { store.didAppear(item) }
                }
            }
            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView().tint(RedGifsStyle.red)
                    Spacer()
                }
                .padding(.vertical, 14)
            }
        }
    }

    private func loadingView(_ message: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.large).tint(.white)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
    }

    private func messageView(icon: String, title: String, message: String, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
            if retry {
                Button {
                    Task { await store.reload() }
                } label: {
                    Text("Try again")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 44)
        .padding(.horizontal, 20)
    }
}

/// RedGifs-style video detail page: black header with RG logo, full-width player with
/// right-side views/likes/sound buttons, creator with Follow, title, tags and related GIFs.
@MainActor
struct RedGifsDetailView: View {
    let initialItem: MediaItem

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var accounts = SourceAccountStore.shared
    @StateObject private var playback = RedGifsPlayback()
    @State private var item: MediaItem
    @State private var related: [MediaItem] = []
    @State private var isLoadingRelated = false
    @State private var didLoad = false
    @State private var isMuted = true

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    init(item: MediaItem) {
        self.initialItem = item
        _item = State(initialValue: item)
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

    private var isSaved: Bool {
        accounts.isItemSaved(item.id, sourceID: "redgifs")
    }

    var body: some View {
        VStack(spacing: 0) {
            detailHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    playerPane
                    VStack(alignment: .leading, spacing: 12) {
                        if let creator = creatorItem {
                            creatorRow(creator)
                        }
                        Text(item.shortTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        if !descriptionText.isEmpty {
                            Text(descriptionText)
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        if let tags = item.tags, !tags.isEmpty {
                            tagsRow(tags)
                        }
                        linksRow
                        relatedSection
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .task(id: item.id) {
            await playback.load(item, muted: isMuted)
        }
        .onChange(of: isMuted) { _, newValue in
            playback.setMuted(newValue)
        }
        .onDisappear {
            playback.tearDown()
        }
    }

    private var detailHeader: some View {
        ZStack {
            Text("RG")
                .font(.system(size: 26, weight: .black, design: .rounded))
                .kerning(-2)
                .foregroundStyle(RedGifsStyle.red)
                .accessibilityLabel("RedGifs")
            HStack {
                Button {
                    theme.tapFeedback()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer(minLength: 0)
                if let url = URL(string: item.pageURL ?? "") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share")
                } else {
                    Color.clear.frame(width: 42, height: 42)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(RedGifsStyle.background.ignoresSafeArea(edges: .top))
    }

    private var playerPane: some View {
        ZStack {
            Color.black
            if playback.isReady(for: item) {
                PlayerSurface(player: playback.model.player, model: playback.model, allowsPiP: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                RemoteImage(
                    url: URL(string: item.thumbnailURL ?? ""),
                    contentMode: .fit,
                    headers: RedGifsStyle.imageHeaders
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if playback.isLoading(for: item) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
            if playback.isReady(for: item) && !playback.model.isPlaying {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.5), radius: 8)
                    .allowsHitTesting(false)
            }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    guard playback.isReady(for: item) else { return }
                    theme.tapFeedback()
                    playback.togglePlay()
                }
            if let message = playback.errorMessage {
                VStack(spacing: 8) {
                    Text("Could not load this video")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Button {
                        Task { await playback.load(item, muted: isMuted, force: true) }
                    } label: {
                        Text("Retry")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 34)
            }
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                overlayStat(icon: "eye", text: RedGifsFormat.count(item.views ?? 0))
                Button {
                    theme.tapFeedback()
                    let saved = accounts.toggleItemSaved(item)
                    if saved { theme.successFeedback() }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(isSaved ? RedGifsStyle.red : .white)
                        Text(RedGifsFormat.count(item.popularity ?? 0))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSaved ? "Unlike" : "Like")
                Button {
                    theme.tapFeedback()
                    isMuted.toggle()
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 4)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 12)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 460)
        .background(Color.black)
        .clipped()
    }

    private func overlayStat(icon: String, text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
        .shadow(color: .black.opacity(0.6), radius: 4)
    }

    private func creatorRow(_ creator: CreatorItem) -> some View {
        HStack(spacing: 10) {
            NavigationLink(value: RedGifsRoute.listing(
                RedGifsListing(title: creator.name, subtitle: nil, kind: .creator(creator.name))
            )) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(RedGifsStyle.red.opacity(0.2))
                            .frame(width: 40, height: 40)
                        Text(String(creator.name.prefix(1)).uppercased())
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(RedGifsStyle.red)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(creator.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("RedGifs creator")
                            .font(.system(size: 11))
                            .foregroundStyle(RedGifsStyle.textMuted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button {
                theme.tapFeedback()
                let following = accounts.toggleCreatorFollowed(creator)
                if following { theme.successFeedback() }
            } label: {
                Text(accounts.isCreatorFollowed(creator) ? "Following" : "Follow")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(accounts.isCreatorFollowed(creator) ? RedGifsStyle.card : RedGifsStyle.red, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(accounts.isCreatorFollowed(creator) ? 0.18 : 0), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var linksRow: some View {
        HStack(spacing: 8) {
            if let url = URL(string: item.pageURL ?? "") {
                Link(destination: url) {
                    HStack(spacing: 5) {
                        Image(systemName: "safari")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Open on RedGifs")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var relatedSection: some View {
        if isLoadingRelated && related.isEmpty {
            HStack {
                Spacer()
                ProgressView().tint(RedGifsStyle.red)
                Spacer()
            }
            .padding(.top, 8)
        } else if !related.isEmpty {
            Text("Related GIFs")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 2)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(related) { relatedItem in
                    NavigationLink(value: RedGifsRoute.detail(relatedItem)) {
                        RedGifsGridCard(item: relatedItem)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func load() async {
        guard !didLoad else { return }
        didLoad = true
        if let gifID = RedGifsSource.gifID(from: item),
           let gif = try? await RedGifsService.shared.gif(id: gifID),
           let fresh = RedGifsSource.item(from: gif) {
            item = fresh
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
        var mapped: [MediaItem] = []
        for gif in result.gifs {
            guard let relatedItem = RedGifsSource.item(from: gif) else { continue }
            if relatedItem.kind == .video, relatedItem.id != item.id {
                mapped.append(relatedItem)
            }
        }
        related = Array(mapped.prefix(12))
    }
}

/// RedGifs Likes page inside the Feed tab. Shows liked videos from the
/// signed-in RedGifs account. Data stays inside Feed and never goes into Library.
@MainActor
struct RedGifsLikesView: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var loginSource: SourceLoginDescriptor?
    @State private var watch: RedGifsWatchRequest?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: sizeClass == .regular ? 10 : 6), count: sizeClass == .regular ? 4 : 2)
    }

    private var signedIn: Bool { accounts.isSignedIn("redgifs") }
    private var syncing: Bool { accounts.isSyncing("redgifs") }
    private var items: [MediaItem] { accounts.items(for: "redgifs") }
    private var username: String { accounts.profile("redgifs")?.username ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            RedGifsSubHeader(title: "Likes", showsSearch: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if signedIn {
                        header
                        if items.isEmpty {
                            if syncing {
                                stateView(icon: "arrow.clockwise", title: "Syncing likes…", message: "Loading your liked videos from RedGifs.")
                            } else {
                                stateView(icon: "heart", title: "No likes yet", message: "Tap the heart on a Feed video to like it. Tap Sync to load your likes from RedGifs.")
                            }
                        } else {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(items) { item in
                                    Button {
                                        theme.tapFeedback()
                                        watch = RedGifsWatchRequest(
                                            listing: nil,
                                            order: nil,
                                            items: items,
                                            startItem: item
                                        )
                                    } label: {
                                        RedGifsGridCard(item: item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        signedOut
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $watch) { request in
            RedGifsWatchView(request: request)
                .environmentObject(theme)
        }
        .sheet(item: $loginSource, onDismiss: {
            Task { await accounts.sync("redgifs") }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Likes")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                if !items.isEmpty {
                    Text("(" + RedGifsFormat.count(items.count) + ")")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                Spacer(minLength: 0)
                Button {
                    theme.tapFeedback()
                    Task { await accounts.sync("redgifs") }
                } label: {
                    HStack(spacing: 5) {
                        if syncing {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(syncing ? "Syncing…" : "Sync")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(syncing)
            }
            Text(username.isEmpty ? "Videos you liked on RedGifs." : "Videos " + username + " liked on RedGifs.")
                .font(.system(size: 12))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .padding(.horizontal, 4)
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.red)
                Text("Log in to see your likes")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
            }
            Text("Log in to RedGifs to see your likes inside the Feed tab. Likes stay in Feed and do not go into your ZEROCHILL Library.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("redgifs")
            } label: {
                Text("Log In")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RedGifsStyle.red, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stateView(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !syncing {
                Button {
                    theme.tapFeedback()
                    if signedIn {
                        Task { await accounts.sync("redgifs") }
                    } else {
                        loginSource = SourceAccountStore.shared.descriptor("redgifs")
                    }
                } label: {
                    Text(signedIn ? "Sync now" : "Log In")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 44)
        .padding(.horizontal, 20)
    }
}

/// RedGifs Following page inside the Feed tab. Shows creators followed by the
/// signed-in RedGifs account. Data stays inside Feed and never goes into Library.
@MainActor
struct RedGifsFollowingView: View {
    @EnvironmentObject private var theme: AppTheme
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var loginSource: SourceLoginDescriptor?

    private var signedIn: Bool { accounts.isSignedIn("redgifs") }
    private var syncing: Bool { accounts.isSyncing("redgifs") }
    private var creators: [CreatorItem] { accounts.creators(for: "redgifs") }
    private var username: String { accounts.profile("redgifs")?.username ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            RedGifsSubHeader(title: "Following", showsSearch: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if signedIn {
                        header
                        if creators.isEmpty {
                            if syncing {
                                stateView(icon: "arrow.clockwise", title: "Syncing following…", message: "Loading creators you follow from RedGifs.")
                            } else {
                                stateView(icon: "person.2", title: "No followed creators yet", message: "Follow creators on RedGifs, then tap Sync to see them here.")
                            }
                        } else {
                            ForEach(creators) { creator in
                                row(creator)
                            }
                        }
                    } else {
                        signedOut
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .background(RedGifsStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $loginSource, onDismiss: {
            Task { await accounts.sync("redgifs") }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Following")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                if !creators.isEmpty {
                    Text("(" + RedGifsFormat.count(creators.count) + ")")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(RedGifsStyle.textMuted)
                }
                Spacer(minLength: 0)
                Button {
                    theme.tapFeedback()
                    Task { await accounts.sync("redgifs") }
                } label: {
                    HStack(spacing: 5) {
                        if syncing {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(syncing ? "Syncing…" : "Sync")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(RedGifsStyle.card, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(syncing)
            }
            Text(username.isEmpty ? "Creators you follow on RedGifs." : "Creators " + username + " follows on RedGifs.")
                .font(.system(size: 12))
                .foregroundStyle(RedGifsStyle.textMuted)
        }
        .padding(.horizontal, 4)
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(RedGifsStyle.red)
                Text("Log in to see creators you follow")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
            }
            Text("Log in to RedGifs to see the creators you follow inside the Feed tab. They do not go into your ZEROCHILL Library.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                theme.tapFeedback()
                loginSource = SourceAccountStore.shared.descriptor("redgifs")
            } label: {
                Text("Log In")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RedGifsStyle.red, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ creator: CreatorItem) -> some View {
        HStack(spacing: 10) {
            NavigationLink(value: RedGifsRoute.listing(
                RedGifsListing(title: creator.name, subtitle: nil, kind: .creator(creator.handle ?? creator.name))
            )) {
                HStack(spacing: 10) {
                    RemoteImage(url: URL(string: creator.avatarURL ?? ""), headers: RedGifsStyle.imageHeaders)
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())
                        .background(RedGifsStyle.card)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(creator.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(creator.handle.map { "@" + $0 } ?? "RedGifs creator")
                            .font(.system(size: 12))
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
                let following = accounts.toggleCreatorFollowed(creator)
                if following { theme.successFeedback() }
            } label: {
                Text(accounts.isCreatorFollowed(creator) ? "Following" : "Follow")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(accounts.isCreatorFollowed(creator) ? RedGifsStyle.background : RedGifsStyle.red, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(accounts.isCreatorFollowed(creator) ? 0.18 : 0), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RedGifsStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stateView(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(RedGifsStyle.red)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(RedGifsStyle.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !syncing {
                Button {
                    theme.tapFeedback()
                    if signedIn {
                        Task { await accounts.sync("redgifs") }
                    } else {
                        loginSource = SourceAccountStore.shared.descriptor("redgifs")
                    }
                } label: {
                    Text(signedIn ? "Sync now" : "Log In")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(RedGifsStyle.red, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 44)
        .padding(.horizontal, 20)
    }
}
