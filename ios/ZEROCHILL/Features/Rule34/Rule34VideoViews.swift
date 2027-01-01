import SwiftUI

/// Rule34Video-style video card: 16:9 thumbnail, duration, rating, title and views.
struct Rule34VideoCard: View {
    let post: MediaPost

    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(
                        PostThumbnail(
                            url: post.thumbnailURL,
                            headers: Rule34Style.imageHeaders,
                            fallbackTitle: post.shortTitle,
                            fallbackIcon: "play.rectangle",
                            showProgress: false
                        )
                    )
                VStack {
                    if let rating = post.ratingPercent, rating > 0 {
                        HStack {
                            HStack(spacing: 3) {
                                Image(systemName: "hand.thumbsup.fill")
                                    .font(.system(size: 8, weight: .bold))
                                Text("\(rating)%")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.68), in: Capsule(style: .continuous))
                            Spacer(minLength: 0)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        if let duration = post.durationSeconds, duration > 0 {
                            Text(PostText.durationString(duration))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                }
                .padding(5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
            )

            Text(post.shortTitle)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let views = post.views, views > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 9))
                    Text(Rule34Format.count(views))
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(Rule34Style.textMuted)
            }
        }
    }
}

/// Shared Previous / Page / Next bar used by the R34V root and listing pages.
struct Rule34PagerBar: View {
    let page: Int
    let hasMore: Bool
    let isLoading: Bool
    var show: Bool = true
    let onPrevious: () -> Void
    let onNext: () -> Void

    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        if show {
            HStack(spacing: 8) {
                Button {
                    theme.tapFeedback()
                    onPrevious()
                } label: {
                    pageButton(title: "‹ Prev", enabled: page > 1 && !isLoading)
                }
                .buttonStyle(.plain)
                .disabled(page <= 1 || isLoading)

                Text("Page \(page)")
                    .font(theme.font(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Rule34Style.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Rule34Style.orange.opacity(0.6), lineWidth: 1)
                    )

                Button {
                    theme.tapFeedback()
                    onNext()
                } label: {
                    pageButton(title: "Next ›", enabled: hasMore && !isLoading)
                }
                .buttonStyle(.plain)
                .disabled(!hasMore || isLoading)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
    }

    private func pageButton(title: String, enabled: Bool) -> some View {
        Text(title)
            .font(theme.font(size: 13, weight: .bold))
            .foregroundStyle(enabled ? .white : Rule34Style.textMuted.opacity(0.55))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Rule34Style.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
            )
    }
}

/// Image tile used by the Categories and Top Artists index pages.
struct Rule34TermTile: View {
    let title: String
    let subtitle: String?
    let imageURL: String?
    var circular: Bool = false

    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(spacing: 6) {
            thumbnail
            Text(title)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(theme.font(size: 10, weight: .semibold))
                    .foregroundStyle(Rule34Style.textMuted)
                    .lineLimit(1)
            }
        }
    }

    private var baseThumbnail: some View {
        PostThumbnail(
            url: imageURL,
            headers: Rule34Style.imageHeaders,
            fallbackTitle: title,
            fallbackIcon: "square.grid.2x2",
            showProgress: false
        )
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0, contentMode: .fit)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if circular {
            baseThumbnail
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8))
        } else {
            baseThumbnail
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        }
    }
}

/// Categories or Top Artists index page with pagination.
@MainActor
struct Rule34IndexView: View {
    let title: String
    let content: Rule34PagedContent

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = Rule34PagedStore()

    private let columns = [GridItem(.adaptive(minimum: 118), spacing: 12)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Color.clear.frame(height: 1).id("top")
                    bodyContent
                    Rule34PagerBar(
                        page: store.page,
                        hasMore: store.hasMore,
                        isLoading: store.isLoading,
                        onPrevious: { Task { await store.previousPage() } },
                        onNext: { Task { await store.nextPage() } }
                    )
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
            .onChange(of: store.page) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
            }
        }
        .background(Rule34Style.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Rule34Style.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: content) {
            await store.configure(content)
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if store.isLoading && store.categories.isEmpty && store.models.isEmpty {
            LoadingStateView(message: "Loading \(title)…")
                .padding(.top, 30)
        } else if let error = store.errorMessage, store.categories.isEmpty, store.models.isEmpty {
            StateMessageView(
                icon: "wifi.exclamationmark",
                title: "\(title) did not load",
                message: error,
                actionTitle: "Try again",
                action: { Task { await store.reload() } },
                isError: true
            )
            .padding(.top, 12)
        } else {
            switch content {
            case .categories:
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(store.categories) { category in
                        NavigationLink(value: Rule34Route.category(
                            Rule34CategoryRef(slug: category.slug, name: category.name)
                        )) {
                            Rule34TermTile(
                                title: category.name,
                                subtitle: countText(category.count, word: "videos"),
                                imageURL: category.imageURL
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            case .models:
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(store.models) { model in
                        NavigationLink(value: Rule34Route.model(model)) {
                            Rule34TermTile(
                                title: model.name,
                                subtitle: countText(model.count, word: "videos"),
                                imageURL: model.imageURL,
                                circular: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            case .videos:
                EmptyView()
            }
        }
    }

    private func countText(_ count: Int?, word: String) -> String? {
        guard let count = count else { return nil }
        return Rule34Format.count(count) + " " + word
    }
}

/// Category, artist or tag video listing with pagination.
@MainActor
struct Rule34ListingView: View {
    let title: String
    let subtitle: String?
    let content: Rule34PagedContent

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = Rule34PagedStore()

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 8)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Color.clear.frame(height: 1).id("top")
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(theme.font(size: 12, weight: .semibold))
                            .foregroundStyle(Rule34Style.orange)
                    }
                    bodyContent
                    Rule34PagerBar(
                        page: store.page,
                        hasMore: store.hasMore,
                        isLoading: store.isLoading,
                        show: !store.posts.isEmpty || store.page > 1,
                        onPrevious: { Task { await store.previousPage() } },
                        onNext: { Task { await store.nextPage() } }
                    )
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .readableWidth(1120)
            }
            .scrollIndicators(.hidden)
            .onChange(of: store.page) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
            }
        }
        .background(Rule34Style.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Rule34Style.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: content) {
            await store.configure(content)
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                LoadingStateView(message: "Loading Rule34Video…")
                    .padding(.top, 30)
            } else if let error = store.errorMessage {
                StateMessageView(
                    icon: "wifi.exclamationmark",
                    title: "Rule34Video did not load",
                    message: error,
                    actionTitle: "Try again",
                    action: { Task { await store.reload() } },
                    isError: true
                )
                .padding(.top, 12)
            } else {
                StateMessageView(
                    icon: "film.fill",
                    title: "No videos",
                    message: "Nothing came back for this page.",
                    actionTitle: "Refresh",
                    action: { Task { await store.reload() } }
                )
                .padding(.top, 12)
            }
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(store.posts) { post in
                    NavigationLink(value: Rule34Route.video(post)) {
                        Rule34VideoCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.shortTitle)
                }
            }
        }
    }
}

/// Rule34Video-style video page: inline player, title, views and rating, Favourite,
/// Share, Categories, Artist, Tags, About and Related Videos.
@MainActor
struct Rule34VideoDetailView: View {
    let initialPost: MediaPost

    @EnvironmentObject private var theme: AppTheme
    @State private var post: MediaPost
    @State private var meta = Rule34VideoMeta()
    @State private var related: [MediaPost] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var isSaved = false

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 8)]

    init(post: MediaPost) {
        self.initialPost = post
        _post = State(initialValue: post)
    }

    private enum TermKind {
        case category
        case model
        case tag
    }

    private var item: MediaItem? { post.primaryMedia }

    private var descriptionText: String {
        let text = PostText.displayText(post.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == post.shortTitle { return "" }
        return text
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let item = item {
                    InlineVideoPlayer(item: item, loop: true)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                        )
                }

                Text(post.shortTitle)
                    .font(theme.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                infoRow
                actionRow

                if !meta.categories.isEmpty {
                    termChips("Categories", terms: meta.categories, kind: .category)
                }
                if !meta.models.isEmpty {
                    termChips("Artist", terms: meta.models, kind: .model)
                }
                if !meta.tagTerms.isEmpty {
                    termChips("Tags", terms: meta.tagTerms, kind: .tag)
                } else if !post.allTags.isEmpty {
                    plainTagChips(post.allTags)
                }

                if !descriptionText.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("About")
                            .font(theme.font(size: 13, weight: .bold))
                            .foregroundStyle(Rule34Style.textMuted)
                        Text(descriptionText)
                            .font(theme.font(size: 13))
                            .foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if isLoading && related.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().tint(Rule34Style.orange)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                } else if let error = errorMessage, related.isEmpty {
                    StateMessageView(
                        icon: "wifi.exclamationmark",
                        title: "Details did not load",
                        message: error,
                        actionTitle: "Try again",
                        action: { Task { await load(force: true) } },
                        isError: true
                    )
                }

                if !related.isEmpty {
                    Text("Related Videos")
                        .font(theme.font(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 4)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(related) { relatedPost in
                            NavigationLink(value: Rule34Route.video(relatedPost)) {
                                Rule34VideoCard(post: relatedPost)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 26)
            .readableWidth(980)
        }
        .scrollIndicators(.hidden)
        .background(Rule34Style.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Rule34Style.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await load(force: false) }
        .onAppear { refreshSaved() }
    }

    private var infoRow: some View {
        HStack(spacing: 12) {
            if let views = meta.views ?? post.views, views > 0 {
                infoPill(icon: "eye.fill", text: Rule34Format.count(views) + " views")
            }
            if let rating = meta.ratingPercent ?? post.ratingPercent, rating > 0 {
                infoPill(icon: "hand.thumbsup.fill", text: ratingText(rating))
            }
            if let duration = post.durationSeconds, duration > 0 {
                infoPill(icon: "clock.fill", text: PostText.durationString(duration))
            }
            Spacer(minLength: 0)
        }
    }

    private func ratingText(_ rating: Int) -> String {
        if let votes = meta.votes, votes > 0 {
            return "\(rating)% (\(votes))"
        }
        return "\(rating)%"
    }

    private func infoPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(theme.font(size: 12, weight: .semibold))
        }
        .foregroundStyle(Rule34Style.textMuted)
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button {
                theme.tapFeedback()
                guard let item = item else { return }
                isSaved = LibraryStore.shared.toggleSave(item, list: .favorites)
                if isSaved { theme.successFeedback() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isSaved ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .bold))
                    Text(isSaved ? "Favorited" : "Favourite")
                        .font(theme.font(size: 13, weight: .bold))
                }
                .foregroundStyle(isSaved ? .white : Rule34Style.orange)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSaved ? Rule34Style.orange : Rule34Style.surface, in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Rule34Style.orange.opacity(isSaved ? 0 : 0.7), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            if let url = URL(string: post.pageURL ?? "") {
                Link(destination: url) {
                    HStack(spacing: 5) {
                        Image(systemName: "safari.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("Rule34Video")
                            .font(theme.font(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Rule34Style.surface, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)

                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Rule34Style.surface, in: Circle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func termChips(_ title: String, terms: [Rule34Term], kind: TermKind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(theme.font(size: 12, weight: .bold))
                .foregroundStyle(Rule34Style.textMuted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(terms) { term in
                        NavigationLink(value: route(for: term, kind: kind)) {
                            Text(term.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Rule34Style.surface, in: Capsule(style: .continuous))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Rule34Style.orange.opacity(0.4), lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func plainTagChips(_ tags: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tags")
                .font(theme.font(size: 12, weight: .bold))
                .foregroundStyle(Rule34Style.textMuted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        NavigationLink(value: Rule34Route.tag(Rule34Term(name: tag, slug: tagSlug(tag)))) {
                            Text(tag)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Rule34Style.surface, in: Capsule(style: .continuous))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Rule34Style.orange.opacity(0.4), lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func tagSlug(_ tag: String) -> String {
        tag.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    private func route(for term: Rule34Term, kind: TermKind) -> Rule34Route {
        switch kind {
        case .category:
            return .category(Rule34CategoryRef(slug: term.slug, name: term.name))
        case .model:
            return .model(Rule34Model(slug: term.slug, name: term.name, count: nil, imageURL: nil))
        case .tag:
            return .tag(term)
        }
    }

    private func refreshSaved() {
        if let item = item {
            isSaved = LibraryStore.shared.isSaved(itemID: item.id, list: .favorites)
        }
    }

    private func load(force: Bool) async {
        if didLoad && !force { return }
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let source = Rule34VideoSource()
        do {
            let detail = try await source.videoDetail(for: initialPost)
            post = detail.post
            meta = detail.meta
            related = detail.related
            if let media = detail.post.primaryMedia {
                InterestStore.shared.recordWatch(media)
            }
            refreshSaved()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
