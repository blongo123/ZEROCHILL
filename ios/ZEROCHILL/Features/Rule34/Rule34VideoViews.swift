import SwiftUI
import UIKit

/// Rule34Video logo recreated with text: white RULE34, small red video tag and red caption.
struct Rule34LogoView: View {
    var body: some View {
        VStack(spacing: -1) {
            ZStack(alignment: .bottomTrailing) {
                HStack(spacing: 0) {
                    Text("RULE")
                        .foregroundStyle(.white)
                    Text("34")
                        .foregroundStyle(.white)
                }
                .font(.system(size: 25, weight: .black, design: .rounded))
                .kerning(-1)

                Text("video")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .offset(x: 4, y: 1)
            }
            Text("RULE34VIDEO.COM")
                .font(.system(size: 6, weight: .bold))
                .tracking(1.8)
                .foregroundStyle(Rule34Style.accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rule34Video")
    }
}

/// Small header with back button, title and search for pushed Rule34Video screens.
struct Rule34PageHeader: View {
    let title: String
    var showsSearch: Bool = true

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 6) {
            Button {
                theme.tapFeedback()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 44)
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
                NavigationLink(value: Rule34Route.search(nil)) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search Rule34Video")
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, 2)
        .background(Rule34Style.header.ignoresSafeArea(edges: .top))
    }
}

/// Rule34Video-style video card: 16:9 thumbnail, speaker, HD, duration, title,
/// upload time, rating with votes, comments and views.
struct Rule34VideoCard: View {
    let post: MediaPost

    private var dateLabel: String {
        if let text = post.addedText, !text.isEmpty { return text }
        if let date = post.publishedAt ?? post.addedAt { return PostText.dateString(date) }
        return ""
    }

    private var ratingLabel: String {
        guard let rating = post.ratingPercent else { return "" }
        if let votes = post.ratingVotes {
            return "\(rating)% (\(votes))"
        }
        return "\(rating)%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                Color.black
                PostThumbnail(
                    url: post.thumbnailURL,
                    headers: Rule34Style.imageHeaders,
                    fallbackTitle: post.shortTitle,
                    fallbackIcon: "play.rectangle",
                    showProgress: false
                )
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topLeading) {
                if post.previewURL != nil {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.75), radius: 2)
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if post.isHD == true {
                    Text("HD")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.75), radius: 2)
                        .padding(6)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let duration = post.durationSeconds, duration > 0 {
                    Text(PostText.durationString(duration))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .padding(5)
                }
            }

            Text(post.shortTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Rule34Style.titleText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

            HStack(spacing: 4) {
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .semibold))
                if !dateLabel.isEmpty {
                    Text(dateLabel)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if post.ratingPercent != nil {
                    HStack(spacing: 3) {
                        Image(systemName: "hand.thumbsup.fill")
                            .font(.system(size: 10))
                        Text(ratingLabel)
                            .font(.system(size: 11, weight: .medium))
                    }
                }
            }
            .foregroundStyle(Rule34Style.muted)

            HStack(spacing: 4) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 9))
                Text(Rule34Format.count(post.comments ?? 0))
                    .font(.system(size: 11, weight: .medium))
                Spacer(minLength: 4)
                Image(systemName: "eye.fill")
                    .font(.system(size: 10))
                Text(Rule34Format.count(post.views ?? 0))
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Rule34Style.muted)
        }
        .contentShape(Rectangle())
    }
}

/// Numbered pagination bar like the Rule34Video mobile site.
struct Rule34PaginationBar: View {
    let page: Int
    let totalPages: Int?
    let hasMore: Bool
    let isLoading: Bool
    var show: Bool = true
    let onSelect: (Int) -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void

    @EnvironmentObject private var theme: AppTheme

    private var numbers: [Int] {
        guard let total = totalPages, total > 1 else { return [] }
        var set = Set<Int>()
        set.insert(1)
        set.insert(total)
        let lower = max(1, page - 1)
        let upper = min(total, page + 1)
        if lower <= upper {
            for number in lower...upper { set.insert(number) }
        }
        if page <= 3 {
            set.insert(2)
            set.insert(3)
        }
        if page >= total - 2 {
            set.insert(total - 1)
            set.insert(total - 2)
        }
        var list: [Int] = []
        for number in set.sorted() where number >= 1 && number <= total {
            list.append(number)
        }
        return list
    }

    var body: some View {
        if show {
            HStack(spacing: 6) {
                arrowButton(icon: "chevron.left", enabled: page > 1 && !isLoading, action: onPrevious)

                if numbers.isEmpty {
                    Text("Page \(page)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Rule34Style.titleText)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(numbers, id: \.self) { number in
                                Button {
                                    theme.tapFeedback()
                                    onSelect(number)
                                } label: {
                                    Text(label(number))
                                        .font(.system(size: 12, weight: number == page ? .bold : .semibold))
                                        .foregroundStyle(number == page ? .white : Rule34Style.titleText)
                                        .frame(minWidth: 32)
                                        .frame(height: 34)
                                        .padding(.horizontal, 3)
                                        .background(number == page ? Rule34Style.button : Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(number == page ? Rule34Style.accentLight.opacity(0.85) : Rule34Style.line, lineWidth: 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(number == page || isLoading)
                            }
                        }
                    }
                }

                arrowButton(icon: "chevron.right", enabled: (hasMore || (totalPages.map { page < $0 } ?? false)) && !isLoading, action: onNext)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
    }

    private func label(_ number: Int) -> String {
        if number >= 1000 { return Rule34Format.full(number) }
        return String(format: "%02d", number)
    }

    private func arrowButton(icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            theme.tapFeedback()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(enabled ? .white : Rule34Style.muted.opacity(0.55))
                .frame(width: 36, height: 34)
                .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Image tile used by the Categories and Top Artists index pages.
struct Rule34TermTile: View {
    let title: String
    let subtitle: String?
    let imageURL: String?
    var circular: Bool = false

    var body: some View {
        VStack(spacing: 6) {
            thumbnail
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Rule34Style.titleText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Rule34Style.muted)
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
                .overlay(Circle().strokeBorder(Rule34Style.line, lineWidth: 0.8))
        } else {
            baseThumbnail
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                )
        }
    }
}

/// Dark empty or error state used inside R34V screens.
struct Rule34MessageView: View {
    let icon: String
    let title: String
    let message: String
    var retryTitle: String? = nil
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Rule34Style.accentLight)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Rule34Style.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let retryTitle = retryTitle, let retry = retry {
                Button {
                    retry()
                } label: {
                    Text(retryTitle)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.horizontal, 22)
    }
}

/// Filter value chosen in the Filter sheet.
struct Rule34Filter {
    var sort: Rule34Sort
    var category: Rule34CategoryRef?
    var query: String
}

/// Reusable Filter and Sort button used on root, search and listing pages.
struct Rule34FilterSortButtons: View {
    let sortTitle: String
    let onFilter: () -> Void
    let onSort: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            button(icon: "line.3.horizontal.decrease", text: "FILTER", action: onFilter)
            button(icon: "arrow.up.arrow.down", text: sortTitle.uppercased(), action: onSort)
        }
        .padding(.horizontal, 2)
    }

    private func button(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(text)
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.6)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Rule34Style.line, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Bottom sheet with the site sort options: Newest, Most viewed, Top rated, Longest, Random.
struct Rule34SortSheet: View {
    let selected: Rule34Sort
    var options: [Rule34Sort] = Rule34Sort.browseCases
    let onSelect: (Rule34Sort) -> Void

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Sort")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Rule34Style.button, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Rectangle().fill(Rule34Style.line).frame(height: 0.5)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(options) { option in
                        Button {
                            theme.tapFeedback()
                            onSelect(option)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selected == option ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(selected == option ? Rule34Style.accentLight : Rule34Style.muted)
                                Text(option.buttonTitle)
                                    .font(.system(size: 15, weight: selected == option ? .bold : .semibold))
                                    .foregroundStyle(selected == option ? .white : Rule34Style.titleText)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(selected == option ? Rule34Style.button : Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.sheet.ignoresSafeArea())
        .presentationDetents([.height(options.count > 5 ? 480 : 430)])
        .presentationBackground(Rule34Style.sheet)
    }
}

/// Filter sheet: sort, category and a tag or artist word.
struct Rule34FilterSheet: View {
    let categories: [Rule34Category]
    let initialSort: Rule34Sort
    var sortOptions: [Rule34Sort] = Rule34Sort.browseCases
    let onApply: (Rule34Filter) -> Void

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @State private var sort: Rule34Sort
    @State private var categorySlug: String?
    @State private var query = ""

    init(categories: [Rule34Category], initialSort: Rule34Sort, sortOptions: [Rule34Sort] = Rule34Sort.browseCases, onApply: @escaping (Rule34Filter) -> Void) {
        self.categories = categories
        self.initialSort = initialSort
        self.sortOptions = sortOptions
        self.onApply = onApply
        _sort = State(initialValue: initialSort)
    }

    private var selectedCategory: Rule34Category? {
        guard let slug = categorySlug else { return nil }
        return categories.first { $0.slug == slug }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Filter")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Rule34Style.button, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Rectangle().fill(Rule34Style.line).frame(height: 0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sectionTitle("Sort")
                    VStack(spacing: 6) {
                        ForEach(sortOptions) { option in
                            Button {
                                theme.tapFeedback()
                                sort = option
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: sort == option ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(sort == option ? Rule34Style.accentLight : Rule34Style.muted)
                                    Text(option.buttonTitle)
                                        .font(.system(size: 14, weight: sort == option ? .bold : .semibold))
                                        .foregroundStyle(sort == option ? .white : Rule34Style.titleText)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(sort == option ? Rule34Style.button : Rule34Style.buttonSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !categories.isEmpty {
                        sectionTitle("Category")
                        FlowLayout(spacing: 6, lineSpacing: 6) {
                            chip(title: "All categories", selected: categorySlug == nil) {
                                theme.tapFeedback()
                                categorySlug = nil
                            }
                            ForEach(Array(categories.prefix(40))) { category in
                                chip(title: category.name, selected: categorySlug == category.slug) {
                                    theme.tapFeedback()
                                    categorySlug = category.slug
                                }
                            }
                        }
                    }

                    sectionTitle("Tags or artist")
                    TextField("Tag or artist name", text: $query)
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .tint(Rule34Style.accentLight)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(Rule34Style.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Rule34Style.line, lineWidth: 0.8)
                        )
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                Button {
                    theme.tapFeedback()
                    sort = initialSort
                    categorySlug = nil
                    query = ""
                } label: {
                    Text("Reset")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    theme.tapFeedback()
                    let filter = Rule34Filter(
                        sort: sort,
                        category: selectedCategory.map { Rule34CategoryRef(slug: $0.slug, name: $0.name) },
                        query: query
                    )
                    dismiss()
                    onApply(filter)
                } label: {
                    Text("Apply filter")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Rule34Style.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .background(Rule34Style.sheet.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationBackground(Rule34Style.sheet)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(selected ? Rule34Style.accent : Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? Rule34Style.accentLight : Rule34Style.line, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }
}

/// Categories or Top Artists index page with pagination.
@MainActor
struct Rule34IndexView: View {
    let title: String
    let content: Rule34PagedContent

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var store = Rule34PagedStore()

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 3)
    }

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: title)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Color.clear.frame(height: 1).id("top")
                        bodyContent
                        Rule34PaginationBar(
                            page: store.page,
                            totalPages: store.totalPages,
                            hasMore: store.hasMore,
                            isLoading: store.isLoading,
                            onSelect: { target in Task { await store.goToPage(target) } },
                            onPrevious: { Task { await store.previousPage() } },
                            onNext: { Task { await store.nextPage() } }
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                    .readableWidth(1120)
                }
                .scrollIndicators(.hidden)
                .onChange(of: store.page) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: content) {
            await store.configure(content)
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if store.isLoading && store.categories.isEmpty && store.models.isEmpty {
            VStack(spacing: 10) {
                ProgressView().controlSize(.large).tint(.white)
                Text("Loading \(title)…")
                    .font(.system(size: 13))
                    .foregroundStyle(Rule34Style.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 44)
        } else if let error = store.errorMessage, store.categories.isEmpty, store.models.isEmpty {
            Rule34MessageView(
                icon: "wifi.exclamationmark",
                title: "\(title) did not load",
                message: error,
                retryTitle: "Try again",
                retry: { Task { await store.reload() } }
            )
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

/// Category, artist or tag video listing with sort and pagination.
@MainActor
struct Rule34ListingView: View {
    let title: String
    let subtitle: String?
    let content: Rule34PagedContent

    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = Rule34PagedStore()
    @State private var sort: Rule34Sort = .latest
    @State private var showSort = false
    @State private var showFilter = false
    @State private var pendingSearch = ""
    @State private var searchPresented = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

    private var listingTitle: String {
        if store.posts.isEmpty { return title }
        if let total = store.total {
            return title + " (" + Rule34Format.full(total) + ")"
        }
        return title
    }

    var body: some View {
        VStack(spacing: 0) {
            Rule34PageHeader(title: title)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Color.clear.frame(height: 1).id("top")
                        if let subtitle = subtitle, !subtitle.isEmpty {
                            Text(subtitle.uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(Rule34Style.accentLight)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(listingTitle)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if store.isLoading && !store.posts.isEmpty {
                                ProgressView().controlSize(.small).tint(.white)
                            }
                        }
                        Rule34FilterSortButtons(
                            sortTitle: sort.buttonTitle,
                            onFilter: { showFilter = true },
                            onSort: { showSort = true }
                        )
                        bodyContent
                        Rule34PaginationBar(
                            page: store.page,
                            totalPages: store.totalPages,
                            hasMore: store.hasMore,
                            isLoading: store.isLoading,
                            show: !store.posts.isEmpty || store.page > 1,
                            onSelect: { target in Task { await store.goToPage(target) } },
                            onPrevious: { Task { await store.previousPage() } },
                            onNext: { Task { await store.nextPage() } }
                        )
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 24)
                    .readableWidth(1120)
                }
                .scrollIndicators(.hidden)
                .onChange(of: store.page) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: content) {
            await store.configure(content)
            if case .videos(let request) = content {
                sort = request.sort
            }
        }
        .sheet(isPresented: $showSort) {
            Rule34SortSheet(selected: sort, onSelect: { next in
                showSort = false
                sort = next
                Task { await store.setSort(next) }
            })
        }
        .sheet(isPresented: $showFilter) {
            Rule34FilterSheet(categories: [], initialSort: sort, onApply: { filter in
                let text = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    pendingSearch = text
                    searchPresented = true
                } else {
                    sort = filter.sort
                    Task { await store.setSort(filter.sort) }
                }
            })
        }
        .navigationDestination(isPresented: $searchPresented) {
            Rule34SearchView(initialQuery: pendingSearch)
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if store.posts.isEmpty {
            if store.isLoading {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Loading Rule34Video…")
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
            } else if let error = store.errorMessage {
                Rule34MessageView(
                    icon: "wifi.exclamationmark",
                    title: "Rule34Video did not load",
                    message: error,
                    retryTitle: "Try again",
                    retry: { Task { await store.reload() } }
                )
            } else {
                Rule34MessageView(
                    icon: "film",
                    title: "No videos",
                    message: "Nothing came back for this page.",
                    retryTitle: "Refresh",
                    retry: { Task { await store.reload() } }
                )
            }
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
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

/// Rule34Video-style video page: inline player, title, meta row, action buttons,
/// Info / Comments tabs, About, Categories, Artist, Tags and Related Videos.
@MainActor
struct Rule34VideoDetailView: View {
    let initialPost: MediaPost

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var post: MediaPost
    @State private var meta = Rule34VideoMeta()
    @State private var favouritePending = false
    @State private var favouriteNote: String?
    @State private var related: [MediaPost] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var selectedTab = 0
    @State private var showSaveSheet = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2)
    }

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

    private var isSaved: Bool {
        guard let item = item else { return false }
        return accounts.isItemSaved(item.id, sourceID: "rule34video")
    }

    private var isLiked: Bool {
        guard let item = item else { return false }
        return accounts.isLiked(item.id, sourceID: "rule34video")
    }

    private var descriptionText: String {
        let text = PostText.displayText(post.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == post.shortTitle { return "" }
        return text
    }

    private var dateLabel: String {
        if let text = meta.addedText, !text.isEmpty { return text }
        if let text = post.addedText, !text.isEmpty { return text }
        if let date = post.publishedAt ?? post.addedAt { return PostText.dateString(date) }
        return ""
    }

    private var viewsLabel: String {
        let value = meta.views ?? post.views
        guard let value = value, value > 0 else { return "" }
        return Rule34Format.count(value)
    }

    private var durationLabel: String {
        let value = meta.duration ?? post.durationSeconds
        guard let value = value, value > 0 else { return "" }
        return PostText.durationString(value)
    }

    private var ratingText: String {
        let rating = meta.ratingPercent ?? post.ratingPercent ?? 0
        if rating <= 0 { return "Like" }
        return "\(rating)%"
    }

    private var commentsCount: Int {
        meta.comments ?? post.comments ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            detailHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    playerArea
                    VStack(alignment: .leading, spacing: 12) {
                        Text(post.shortTitle)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10)
                            .padding(.top, 10)

                        toolsPanel
                            .padding(.horizontal, 10)

                        if let note = favouriteNote, !note.isEmpty {
                            Text(note)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Rule34Style.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 10)
                        }

                        if selectedTab == 0 {
                            infoContent
                                .padding(.horizontal, 10)
                                .padding(.top, 4)
                        } else {
                            commentsContent
                                .padding(.horizontal, 10)
                                .padding(.top, 4)
                        }

                        if let error = errorMessage, related.isEmpty {
                            Rule34MessageView(
                                icon: "wifi.exclamationmark",
                                title: "Details did not load",
                                message: error,
                                retryTitle: "Try again",
                                retry: { Task { await load(force: true) } }
                            )
                        }

                        relatedSection
                            .padding(.horizontal, 8)
                    }
                    .padding(.bottom, 26)
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(Rule34Style.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load(force: false) }
        .sheet(isPresented: $showSaveSheet) {
            if let item = item {
                MediaSaveSheet(item: item)
                    .environmentObject(theme)
            }
        }
    }

    private var detailHeader: some View {
        ZStack {
            Rule34LogoView()
            HStack(spacing: 0) {
                Button {
                    theme.tapFeedback()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")

                Spacer(minLength: 0)

                if let url = URL(string: post.pageURL ?? "") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share")
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, 2)
        .background(Rule34Style.header.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder
    private var playerArea: some View {
        Color.black
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let item = item {
                    InlineVideoPlayer(item: item, loop: true)
                }
            }
            .clipped()
    }

    private var toolsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    if !dateLabel.isEmpty {
                        metaItem(icon: "calendar", text: dateLabel)
                    }
                    if !viewsLabel.isEmpty {
                        metaItem(icon: "eye.fill", text: viewsLabel)
                    }
                    if !durationLabel.isEmpty {
                        metaItem(icon: "clock.fill", text: durationLabel)
                    }
                    if isLoading {
                        ProgressView().controlSize(.small).tint(.white)
                    }
                }
                .padding(.vertical, 1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        theme.tapFeedback()
                        toggleFavorite()
                    } label: {
                        actionLabel(
                            icon: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup",
                            text: ratingText,
                            active: isLiked
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLiked ? "Unlike" : "Like")

                    Button {
                        theme.tapFeedback()
                        Task { await toggleFavourite() }
                    } label: {
                        actionLabel(
                            icon: isSaved ? "heart.fill" : "heart",
                            text: isSaved ? "Favourited" : "Favourite",
                            active: isSaved
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(favouritePending)

                    Button {
                        theme.tapFeedback()
                        showSaveSheet = true
                    } label: {
                        actionLabel(icon: "arrow.down.circle", text: "Download", active: false)
                    }
                    .buttonStyle(.plain)

                    if let url = URL(string: post.pageURL ?? "") {
                        ShareLink(item: url) {
                            actionLabel(icon: "arrowshape.turn.up.right", text: "Share", active: false)
                        }
                        .buttonStyle(.plain)

                        Menu {
                            Link("Open on Rule34Video", destination: url)
                            ShareLink(item: url) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            Button {
                                UIPasteboard.general.string = url.absoluteString
                            } label: {
                                Label("Copy link", systemImage: "doc.on.doc")
                            }
                        } label: {
                            actionLabel(icon: "ellipsis", text: "More", active: false)
                        }
                    }
                }
                .padding(.vertical, 1)
            }

            Rectangle().fill(Rule34Style.softLine).frame(height: 0.6)

            HStack(spacing: 0) {
                tabButton(title: "Info", index: 0)
                tabButton(title: "Comments \(commentsCount)", index: 1)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .background(Rule34Style.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Rule34Style.softLine, lineWidth: 0.8)
        )
    }

    private func metaItem(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(Rule34Style.muted)
    }

    private func actionLabel(icon: String, text: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
            Text(text)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .frame(height: 36)
        .background(active ? Rule34Style.accent : Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(active ? Rule34Style.accentLight : Rule34Style.line, lineWidth: 0.8)
        )
    }

    private func tabButton(title: String, index: Int) -> some View {
        Button {
            theme.tapFeedback()
            selectedTab = index
        } label: {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: selectedTab == index ? .bold : .semibold))
                    .foregroundStyle(selectedTab == index ? .white : Rule34Style.muted)
                Rectangle()
                    .fill(selectedTab == index ? Rule34Style.accentLight : Color.clear)
                    .frame(height: 2)
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    private var infoContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !descriptionText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("About")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(descriptionText)
                        .font(.system(size: 13))
                        .foregroundStyle(Rule34Style.titleText.opacity(0.86))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            if !meta.categories.isEmpty {
                termSection(title: "Categories", terms: meta.categories, kind: .category)
            }
            if !meta.models.isEmpty {
                termSection(title: "Artist", terms: meta.models, kind: .model)
            }
            if !meta.tagTerms.isEmpty {
                termSection(title: "Tags", terms: meta.tagTerms, kind: .tag)
            } else if !post.allTags.isEmpty {
                termsSection(title: "Tags", names: post.allTags)
            }
            if meta.categories.isEmpty && meta.models.isEmpty && meta.tagTerms.isEmpty && post.allTags.isEmpty && descriptionText.isEmpty {
                Text("No extra details are listed for this video yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(Rule34Style.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func termSection(title: String, terms: [Rule34Term], kind: TermKind) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(terms) { term in
                    NavigationLink(value: route(for: term, kind: kind)) {
                        termChip(term.name)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func termsSection(title: String, names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(names, id: \.self) { name in
                    NavigationLink(value: Rule34Route.tag(Rule34Term(name: name, slug: tagSlug(name)))) {
                        termChip(name)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func termChip(_ name: String) -> some View {
        Text(name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Rule34Style.titleText)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Rule34Style.line, lineWidth: 0.7)
            )
    }

    private var commentsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Comments \(commentsCount)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text("Comments are not loaded in ZEROCHILL. Open this video on Rule34Video to read or post comments.")
                .font(.system(size: 13))
                .foregroundStyle(Rule34Style.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let raw = post.pageURL, let url = URL(string: raw.hasSuffix("/") ? raw + "#tab_comments" : raw + "/#tab_comments") {
                Link(destination: url) {
                    Text("Open comments on Rule34Video")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Rule34Style.button, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var relatedSection: some View {
        if isLoading && related.isEmpty {
            HStack {
                Spacer()
                ProgressView().tint(.white)
                Spacer()
            }
            .padding(.vertical, 14)
        } else if !related.isEmpty {
            Text("Related Videos")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 2)
                .padding(.top, 6)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(related) { relatedPost in
                    NavigationLink(value: Rule34Route.video(relatedPost)) {
                        Rule34VideoCard(post: relatedPost)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(relatedPost.shortTitle)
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

    /// Local thumbs-up state kept inside the R34V tab. Never written to Library.
    private func toggleFavorite() {
        guard let item = item else { return }
        let liked = accounts.toggleLiked(item.id, sourceID: "rule34video")
        if liked { theme.successFeedback() }
    }

    /// Toggles the R34V favourite, then updates the signed-in Rule34Video favourites list.
    /// R34V favourites stay inside the R34V tab and never go into ZEROCHILL Library.
    private func toggleFavourite() async {
        guard let item = item else { return }
        guard !favouritePending else { return }
        let wasSaved = accounts.isItemSaved(item.id, sourceID: "rule34video")
        let saved = !wasSaved
        accounts.setItemSaved(item, sourceID: "rule34video", saved: saved)
        if saved { theme.successFeedback() }
        favouriteNote = nil
        guard accounts.isSignedIn("rule34video") else {
            favouriteNote = saved ? "Saved inside the R34V tab on this device." : "Removed from R34V favourites."
            return
        }
        guard let videoID = Rule34VideoSource.videoID(from: post) else {
            favouriteNote = saved ? "Saved inside the R34V tab. This video's Rule34Video id could not be read, so your account was not changed." : "Removed from R34V favourites."
            return
        }
        favouritePending = true
        defer { favouritePending = false }
        do {
            _ = try await Rule34VideoSource().setFavourite(videoID: videoID, add: saved, videoPageURL: post.pageURL)
            favouriteNote = saved ? "Added to your Rule34Video favourites." : "Removed from your Rule34Video favourites."
            await SourceAccountStore.shared.sync("rule34video")
        } catch {
            accounts.setItemSaved(item, sourceID: "rule34video", saved: wasSaved)
            favouriteNote = "Rule34Video did not update that favourite. " + error.localizedDescription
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
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
