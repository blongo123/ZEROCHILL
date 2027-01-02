import Foundation
import SwiftSoup

/// Sort choices for the R34V tab. These match the Rule34Video site filter list.
enum Rule34Sort: String, CaseIterable, Identifiable, Hashable {
    case relevance
    case bestMatch
    case latest
    case popular
    case top
    case longest
    case random

    var id: String { rawValue }

    /// Sorts shown on home, category, artist, tag and favourites lists.
    static let browseCases: [Rule34Sort] = [.latest, .popular, .top, .longest, .random]

    /// Sorts shown on the site search page, including Most relevant.
    static let searchCases: [Rule34Sort] = [.relevance, .latest, .popular, .top, .longest, .random]

    var title: String {
        switch self {
        case .relevance: return "Most relevant"
        case .bestMatch: return "Best match"
        case .latest: return "Newest"
        case .popular: return "Most Viewed"
        case .top: return "Top Rated"
        case .longest: return "Longest"
        case .random: return "Random"
        }
    }

    /// Sort button label, like the site's "NEWEST" button.
    var buttonTitle: String {
        switch self {
        case .relevance: return "Most relevant"
        case .bestMatch: return "Best match"
        case .latest: return "Newest"
        case .popular: return "Most viewed"
        case .top: return "Top rated"
        case .longest: return "Longest"
        case .random: return "Random"
        }
    }

    /// Value used by the site's ?sort_by= query parameter.
    var queryValue: String {
        switch self {
        case .relevance, .bestMatch: return ""
        case .latest: return "post_date"
        case .popular: return "video_viewed"
        case .top: return "rating"
        case .longest: return "duration"
        case .random: return "pseudo_rand"
        }
    }

    var path: String {
        switch self {
        case .relevance, .bestMatch, .latest, .longest, .random: return "latest-updates"
        case .popular: return "most-popular"
        case .top: return "top-rated"
        }
    }
}

/// One taste pill from the Rule34Video For you "Your taste" card.
struct Rule34TastePill: Identifiable, Hashable {
    let id: String
    let letter: String
    let name: String
    let detail: String
}

/// Summary of the signed-in Rule34Video taste used for For you recommendations.
struct Rule34TasteSummary: Hashable {
    var totalActions: Int?
    var subscriptions: Int?
    var likes: Int?
    var favourites: Int?
    var pills: [Rule34TastePill] = []
}

/// One category, artist or tag link found on a Rule34Video video page.
struct Rule34Term: Hashable, Identifiable {
    let name: String
    let slug: String
    var id: String { slug + "|" + name.lowercased() }
}

/// One category from the Rule34Video categories index.
struct Rule34Category: Identifiable, Hashable {
    let slug: String
    let name: String
    let count: Int?
    let imageURL: String?
    var id: String { slug }
}

/// One artist from the Rule34Video Top Artists page.
struct Rule34Model: Identifiable, Hashable {
    let slug: String
    let name: String
    let count: Int?
    let imageURL: String?
    var id: String { slug }
}

/// Metadata read from one Rule34Video video page.
struct Rule34VideoMeta {
    var title: String?
    var description: String?
    var tags: [String] = []
    var tagTerms: [Rule34Term] = []
    var categories: [Rule34Term] = []
    var models: [Rule34Term] = []
    var thumbnail: String?
    var duration: Double?
    var publishedAt: Double?
    var views: Int?
    var ratingPercent: Int?
    var votes: Int?
    var addedText: String?
    var comments: Int?
}

/// Full detail for one Rule34Video video page: post info, metadata and related videos.
struct Rule34VideoDetail {
    var post: MediaPost
    var meta: Rule34VideoMeta
    var related: [MediaPost]
}

/// One artist row in the Rule34Video search landing list.
struct Rule34LandingArtist: Identifiable, Hashable {
    let slug: String
    let name: String
    let ratingPercent: Int?
    let imageURL: String?
    var id: String { slug }
}

/// Search landing data shown before a search: trending searches, top categories and top artists.
struct Rule34SearchLanding {
    var trendingSearches: [Rule34Term] = []
    var topCategories: [Rule34Category] = []
    var topArtists: [Rule34LandingArtist] = []
}

/// One live search suggestion from the Rule34Video header search.
struct Rule34Suggestion: Identifiable, Hashable {
    let id: String
    let title: String
    let total: Int?
    let slug: String
}

/// Tags, categories and artists that match typed search text.
struct Rule34Suggestions {
    var tags: [Rule34Suggestion] = []
    var categories: [Rule34Suggestion] = []
    var artists: [Rule34Suggestion] = []

    var isEmpty: Bool { tags.isEmpty && categories.isEmpty && artists.isEmpty }
}

/// Rule34Video (rule34video.com) adapter. Reads the public HTML pages for
/// listings, search, categories, artists, tags, video pages and stream URLs.
/// Used only by the R34V tab and by saved items; it is not part of Spotlight or OnlyFap.
final class Rule34VideoSource: SourceAdapter {
    let id = "rule34video"
    let displayName = "R34V"
    let shortLabel = "R34V"
    var isEnabled: Bool { true }
    var capabilities: SourceCapabilities { SourceCapabilities() }

    static let userAgent = "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36"
    private let base = "https://rule34video.com"
    private let userAgent = Rule34VideoSource.userAgent
    private let client = HTTPClient.shared

    var imageHeaders: [String: String] {
        ["User-Agent": userAgent, "Referer": base + "/"]
    }

    var postsPerPage: Int { 24 }

    private func requestHeaders() -> [String: String] {
        [
            "User-Agent": userAgent,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
            "Referer": base + "/"
        ]
    }

    private func fetchHTML(_ rawURL: String) async throws -> (html: String, finalURL: URL) {
        guard let url = URL(string: rawURL) else { throw SourceError.parsing("Rule34Video link") }
        let result = try await client.fetchText(url, headers: requestHeaders(), timeout: 20, retries: 1)
        return (html: result.text, finalURL: result.finalURL)
    }

    // MARK: - Listings and search

    func listVideos(sort: Rule34Sort, page: Int) async throws -> MediaPostPage {
        let safePage = max(1, page)
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        var url = base + "/" + sort.path + "/" + suffix
        if sort == .longest || sort == .random {
            url += "?sort_by=" + sort.queryValue
        }
        let result = try await fetchHTML(url)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
    }

    func searchVideos(query: String, page: Int, sort: Rule34Sort = .relevance) async throws -> MediaPostPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return MediaPostPage.empty() }
        let safePage = max(1, page)
        let slug = trimmed.split(whereSeparator: { $0.isWhitespace }).joined(separator: "-").urlEncoded
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        var url = base + "/search/" + slug + "/" + suffix
        if sort != .relevance {
            url += "?sort_by=" + sort.queryValue
        }
        let result = try await fetchHTML(url)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
    }

    // MARK: - Account pages and actions

    /// Numeric Rule34Video video id from a post id or /video/ link.
    static func videoID(from post: MediaPost) -> String? {
        let prefix = "rule34video|post|"
        if post.id.hasPrefix(prefix) {
            let raw = String(post.id.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty { return raw }
        }
        if let raw = post.pageURL, let range = raw.range(of: "/video/") {
            let rest = raw[range.upperBound...]
            var digits = ""
            for character in rest {
                if character.isNumber { digits.append(character) } else { break }
            }
            if !digits.isEmpty { return digits }
        }
        if let media = post.primaryMedia, let page = media.pageURL, let range = page.range(of: "/video/") {
            let rest = page[range.upperBound...]
            var digits = ""
            for character in rest {
                if character.isNumber { digits.append(character) } else { break }
            }
            if !digits.isEmpty { return digits }
        }
        return nil
    }

    /// Reads the signed-in member id from a Rule34Video member page.
    static func parseMemberID(from html: String) -> String? {
        Regex.firstMatch("/members/([0-9]+)", in: html) ?? Regex.firstMatch("rule34video\\.com/members/([0-9]+)", in: html)
    }

    /// Reads the member name, avatar and page from a member profile page.
    static func parseProfile(from html: String, baseURL: String, memberID: String) -> SourceAccountProfile? {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return nil }
        var username = ""
        let nameEl = HTML.first(doc, "#rdp-name") ?? HTML.first(doc, "h1")
        username = HTML.text(nameEl).trimmingCharacters(in: .whitespacesAndNewlines)
        if username.isEmpty {
            let title = HTML.text(HTML.first(doc, "title"))
            let lower = title.lowercased()
            if let range = lower.range(of: "'s page") {
                username = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard !username.isEmpty || HTML.first(doc, "#rdp-name") != nil else { return nil }
        if username.isEmpty { username = "R34V member " + memberID }
        var avatar: String?
        if let hero = HTML.first(doc, "section.ma-hero") ?? HTML.first(doc, ".ma-hero") {
            avatar = HTML.absURL(HTML.first(hero, "img"), "src", base: base)
        }
        if avatar == nil {
            let og = HTML.first(doc, "meta[property=\"og:image\"]")
            let raw = HTML.attr(og, "content")
            if !raw.isEmpty { avatar = normalizeURL(raw, base: base) }
        }
        var pageURL = baseURL
        if let url = URL(string: baseURL) {
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if parts.count >= 2, parts[0] == "members" {
                pageURL = "https://rule34video.com/members/\(memberID)/"
            } else {
                pageURL = "https://rule34video.com/members/\(memberID)/"
            }
        }
        return SourceAccountProfile(
            sourceID: "rule34video",
            memberID: memberID,
            username: username,
            avatarURL: avatar,
            pageURL: pageURL,
            favoritesCount: nil,
            subscriptionsCount: nil,
            updatedAt: Date().timeIntervalSince1970
        )
    }

    /// Candidate links for page 2 and later of a KVS listing or member zone page.
    static func pageCandidates(base: String, page: Int) -> [String] {
        guard page > 1 else { return [base] }
        guard var components = URLComponents(string: base) else { return [base] }
        var urls: [String] = []
        for name in ["from", "page"] {
            var copy = components
            var items = copy.queryItems ?? []
            items.removeAll { $0.name == "from" || $0.name == "page" }
            items.append(URLQueryItem(name: name, value: String(page)))
            copy.queryItems = items
            if let value = copy.url?.absoluteString, !urls.contains(value) {
                urls.append(value)
            }
        }
        let path = components.path.hasSuffix("/") ? components.path : components.path + "/"
        components.path = path + String(page) + "/"
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "from" || $0.name == "page" }
        if items.isEmpty {
            components.queryItems = nil
        } else {
            components.queryItems = items
        }
        if let value = components.url?.absoluteString, !urls.contains(value) {
            urls.append(value)
        }
        return urls
    }

    /// Candidate links for page 2 and later of a member-zone page
    /// (favourites use ?from_fav_videos=N, videos use ?from_videos=N).
    static func memberPageCandidates(base: String, page: Int) -> [String] {
        guard page > 1 else { return [base] }
        guard var components = URLComponents(string: base) else { return [base] }
        var urls: [String] = []
        for name in ["from_fav_videos", "from_videos", "from_subscriptions", "from_members", "from", "page"] {
            var copy = components
            var items = copy.queryItems ?? []
            items.removeAll { $0.name == "from_fav_videos" || $0.name == "from_videos" || $0.name == "from_subscriptions" || $0.name == "from_members" || $0.name == "from" || $0.name == "page" }
            items.append(URLQueryItem(name: name, value: String(page)))
            copy.queryItems = items
            if let value = copy.url?.absoluteString, !urls.contains(value) {
                urls.append(value)
            }
        }
        let path = components.path.hasSuffix("/") ? components.path : components.path + "/"
        components.path = path + String(page) + "/"
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "from_fav_videos" || $0.name == "from_videos" || $0.name == "from_subscriptions" || $0.name == "from_members" || $0.name == "from" || $0.name == "page" }
        components.queryItems = items.isEmpty ? nil : items
        if let value = components.url?.absoluteString, !urls.contains(value) {
            urls.append(value)
        }
        return urls
    }

    /// First anchor whose rel tokens include "next" (the site uses rel="next nofollow").
    static func nextAnchor(in doc: Document, root: Element? = nil, allowDocumentFallback: Bool = false) -> Element? {
        let scope: Element = root ?? doc
        for anchor in HTML.select(scope, "a[rel][href]") {
            let tokens = HTML.attr(anchor, "rel").lowercased().split(whereSeparator: { $0.isWhitespace })
            if tokens.contains("next") { return anchor }
        }
        if allowDocumentFallback, root != nil {
            for anchor in HTML.select(doc, "nav.fs-pager a[rel][href]") {
                let tokens = HTML.attr(anchor, "rel").lowercased().split(whereSeparator: { $0.isWhitespace })
                if tokens.contains("next") { return anchor }
            }
        }
        return nil
    }

    /// The rel="next" link on a Rule34Video listing, member or pager page.
    static func nextPageURL(from html: String, baseURL: String) -> String? {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return nil }
        guard let anchor = nextAnchor(in: doc) else { return nil }
        if HTML.hasAttr(anchor, "disabled") { return nil }
        let href = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
        guard let url = URL(string: href), let host = url.host?.lowercased(), host.contains("rule34video.com") else { return nil }
        let path = url.path.lowercased()
        guard !path.contains("login") && !path.contains("signup") else { return nil }
        return url.absoluteString
    }

    /// Request headers with the saved Rule34Video account cookies.
    private func accountHeaders(cookie: String, referer: String? = nil) -> [String: String] {
        var headers = requestHeaders()
        headers["Cookie"] = cookie
        headers["Origin"] = base
        headers["X-Requested-With"] = "XMLHttpRequest"
        if let referer = referer, !referer.isEmpty {
            headers["Referer"] = referer
        }
        return headers
    }

    private func accountCookie() async -> String {
        await SourceAccountStore.shared.cookieHeader(forSourceID: "rule34video")
    }

    private func accountFetchHTML(_ urlString: String) async throws -> (html: String, finalURL: URL) {
        let cookie = await accountCookie()
        guard !cookie.isEmpty else { throw SourceError.blocked("Sign in to R34V first.") }
        guard let url = URL(string: urlString) else { throw SourceError.parsing("Rule34Video link") }
        let result = try await client.fetchText(url, headers: accountHeaders(cookie: cookie), timeout: 20, retries: 1)
        let lower = result.finalURL.absoluteString.lowercased()
        if lower.contains("login") || result.text.contains("id=\"login_pass\"") {
            throw SourceError.blocked("Sign in to R34V first.")
        }
        return (result.text, result.finalURL)
    }

    /// Signed-in favourites list at /my/favourites/videos/ with sorting and paging.
    func accountFavourites(page: Int, sort: Rule34Sort = .latest) async throws -> MediaPostPage {
        let safePage = max(1, page)
        var baseURL = base + "/my/favourites/videos/"
        if sort != .relevance, sort != .bestMatch, sort != .latest {
            baseURL += "?sort_by=" + sort.queryValue
        }
        var lastError: Error = SourceError.parsing("Rule34Video favourites")
        let candidates = safePage <= 1 ? [baseURL] : Rule34VideoSource.memberPageCandidates(base: baseURL, page: safePage)
        for candidate in candidates {
            do {
                let result = try await accountFetchHTML(candidate)
                let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
                if safePage > 1 && posts.isEmpty { continue }
                let info = Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
                let hasMore = info.hasMore || (info.totalPages == nil && posts.count >= 20)
                return MediaPostPage(posts: posts, hasMore: hasMore && !posts.isEmpty, total: info.total, totalPages: info.totalPages, notice: info.notice)
            } catch {
                lastError = error
                if let sourceError = error as? SourceError, case .blocked = sourceError { throw error }
            }
        }
        throw lastError
    }

    /// The signed-in For you page. Logged out it returns the site's popular this week list.
    func accountForYou(page: Int = 1) async throws -> MediaPostPage {
        let safePage = max(1, page)
        let baseURL = base + "/for-you/"
        let cookie = await accountCookie()
        var lastError: Error = SourceError.parsing("Rule34Video For you")
        for candidate in Rule34VideoSource.pageCandidates(base: baseURL, page: safePage) {
            do {
                let result: (html: String, finalURL: URL)
                if cookie.isEmpty {
                    let fetched = try await fetchHTML(candidate)
                    result = (fetched.html, fetched.finalURL)
                } else {
                    result = try await accountFetchHTML(candidate)
                }
                let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
                if safePage > 1 && posts.isEmpty { continue }
                let info = Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
                let taste = Rule34VideoSource.parseForYouTaste(from: result.html)
                return MediaPostPage(posts: posts, hasMore: info.hasMore && !posts.isEmpty, total: info.total, totalPages: info.totalPages, notice: info.notice, taste: taste)
            } catch {
                lastError = error
                if let sourceError = error as? SourceError, case .blocked = sourceError { throw error }
            }
        }
        throw lastError
    }

    /// Adds or removes one video from the signed-in Rule34Video favourites list.
    func setFavourite(videoID: String, add: Bool, videoPageURL: String? = nil) async throws -> Bool {
        let cookie = await accountCookie()
        guard !cookie.isEmpty else { throw SourceError.blocked("Sign in to R34V first.") }
        let action = add ? "add_to_favourites" : "delete_from_favourites"
        var candidates: [String] = []
        candidates.append(base + "/my/?mode=async&format=json&action=\(action)&fav_type=0&video_id=\(videoID.urlEncoded)")
        if let raw = videoPageURL, let url = URL(string: raw) {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let query = "mode=async&format=json&action=\(action)&fav_type=0&video_id=\(videoID.urlEncoded)"
            let existing = components?.query ?? ""
            components?.query = existing.isEmpty ? query : existing + "&" + query
            if let built = components?.url?.absoluteString { candidates.append(built) }
        }
        var lastError: Error = SourceError.parsing("Rule34Video favourite")
        for urlString in candidates {
            guard let url = URL(string: urlString) else { continue }
            do {
                let response = try await client.fetch(
                    url,
                    headers: accountHeaders(cookie: cookie, referer: videoPageURL),
                    method: "GET",
                    timeout: 20,
                    retries: 0
                )
                if let object = response.jsonObject as? [String: Any] {
                    if let status = object["status"] as? String {
                        if status == "success" { return true }
                        lastError = SourceError.parsing("Rule34Video favourite") 
                    } else if object["errors"] == nil {
                        return true
                    }
                } else if response.statusCode == 200 {
                    return true
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Live suggestions for the Rule34Video search bar.
    func searchSuggestions(query: String) async throws -> Rule34Suggestions {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return Rule34Suggestions() }
        let encoded = trimmed.urlEncoded
        async let tagsTask = suggestionList(endpoint: "tags_json.php", query: encoded)
        async let categoriesTask = suggestionList(endpoint: "categories_json.php", query: encoded)
        async let modelsTask = suggestionList(endpoint: "models_json.php", query: encoded)
        var result = Rule34Suggestions()
        result.tags = (try? await tagsTask) ?? []
        result.categories = (try? await categoriesTask) ?? []
        result.artists = (try? await modelsTask) ?? []
        return result
    }

    private func suggestionList(endpoint: String, query: String) async throws -> [Rule34Suggestion] {
        let urlString = base + "/" + endpoint + "?q=\(query)&advanced_search=true"
        guard let url = URL(string: urlString) else { return [] }
        var headers = requestHeaders()
        headers["X-Requested-With"] = "XMLHttpRequest"
        headers["Accept"] = "application/json"
        let response = try await client.fetch(url, headers: headers, timeout: 15, retries: 0)
        guard let root = response.jsonObject as? [String: Any], let items = root["items"] as? [[String: Any]] else { return [] }
        var result: [Rule34Suggestion] = []
        var seen = Set<String>()
        for row in items {
            let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { continue }
            let rawID = (row["id"] as? NSNumber)?.stringValue ?? (row["id"] as? String) ?? title
            let key = rawID + "|" + title.lowercased()
            guard seen.insert(key).inserted else { continue }
            let slug = (row["dir"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? title.lowercased().replacingOccurrences(of: " ", with: "-")
            let total = (row["total"] as? NSNumber)?.intValue ?? Int((row["total"] as? String) ?? "")
            result.append(Rule34Suggestion(id: key, title: title, total: total, slug: slug))
            if result.count >= 8 { break }
        }
        return result
    }

    func categoryVideos(slug: String, page: Int, sort: Rule34Sort = .latest) async throws -> MediaPostPage {
        try await listingPage(path: "/categories/" + slug + "/", page: page, sort: sort)
    }

    func modelVideos(slug: String, page: Int, sort: Rule34Sort = .latest) async throws -> MediaPostPage {
        try await listingPage(path: "/models/" + slug + "/", page: page, sort: sort)
    }

    func tagVideos(slug: String, page: Int, sort: Rule34Sort = .latest) async throws -> MediaPostPage {
        try await listingPage(path: "/tags/" + slug + "/", page: page, sort: sort)
    }

    private func listingPage(path: String, page: Int, sort: Rule34Sort) async throws -> MediaPostPage {
        let safePage = max(1, page)
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        var url = base + path + suffix
        if sort != .latest {
            url += "?sort_by=" + sort.queryValue
        }
        let result = try await fetchHTML(url)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
    }

    func listCategories(page: Int) async throws -> (items: [Rule34Category], hasMore: Bool) {
        let safePage = max(1, page)
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        let result = try await fetchHTML(base + "/categories/" + suffix)
        let items = Rule34VideoSource.parseCategories(from: result.html, baseURL: result.finalURL.absoluteString)
        return (items, items.count >= 20)
    }

    func listModels(page: Int) async throws -> (items: [Rule34Model], hasMore: Bool) {
        let safePage = max(1, page)
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        let result = try await fetchHTML(base + "/models/" + suffix)
        let items = Rule34VideoSource.parseModels(from: result.html, baseURL: result.finalURL.absoluteString)
        return (items, items.count >= 20)
    }

    /// Trending searches, top categories and top artists shown on the site search screen.
    func searchLanding() async throws -> Rule34SearchLanding {
        let result = try await fetchHTML(base + "/search/")
        return Rule34VideoSource.parseSearchLanding(from: result.html, baseURL: result.finalURL.absoluteString)
    }

    /// Tags listed on the site Tags page.
    func popularTags() async throws -> [Rule34Term] {
        let result = try await fetchHTML(base + "/tags/")
        return Rule34VideoSource.parsePopularTags(from: result.html, baseURL: result.finalURL.absoluteString)
    }

    /// Any artist page (models, channels or members) with sort and paging.
    func pageVideos(urlString: String, page: Int, sort: Rule34Sort = .latest) async throws -> MediaPostPage {
        let safePage = max(1, page)
        guard var components = URLComponents(string: urlString), components.scheme != nil else {
            throw SourceError.parsing("Rule34Video artist link")
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "from" || $0.name == "page" || $0.name == "sort_by" }
        if sort != .latest && sort != .relevance {
            items.append(URLQueryItem(name: "sort_by", value: sort.queryValue))
        }
        components.queryItems = items.isEmpty ? nil : items
        let baseURL = components.url?.absoluteString ?? urlString
        var bases: [String] = [baseURL]
        if let url = URL(string: baseURL), !url.path.contains("/videos") {
            var videos = components
            videos.path = (url.path.hasSuffix("/") ? url.path : url.path + "/") + "videos/"
            if let value = videos.url?.absoluteString { bases.append(value) }
        }
        var lastError: Error = SourceError.parsing("Rule34Video artist videos")
        var emptyPage: MediaPostPage?
        for base in bases {
            for candidate in Rule34VideoSource.pageCandidates(base: base, page: safePage) {
                do {
                    let result = try await fetchHTML(candidate)
                    let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
                    let info = Rule34VideoSource.parsePageInfo(from: result.html, page: safePage, posts: posts)
                    if posts.isEmpty {
                        if emptyPage == nil { emptyPage = info }
                        if safePage == 1 { break }
                        continue
                    }
                    return info
                } catch {
                    lastError = error
                }
            }
        }
        if let emptyPage = emptyPage { return emptyPage }
        throw lastError
    }

    /// Artist videos when a synced Rule34Video creator is opened from Library.
    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage {
        let page = max(1, request.page)
        let raw = creator.pageURL
        let root = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        let listing: String
        if root.contains("/videos") {
            listing = root + "/" + (page > 1 ? "\(page)/" : "")
        } else {
            listing = root + "/videos/" + (page > 1 ? "\(page)/" : "")
        }
        let result = try await fetchHTML(listing)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return Rule34VideoSource.parsePageInfo(from: result.html, page: page, posts: posts)
    }

    // MARK: - Video details and playback

    /// Reads one video page and returns the updated post, full metadata and related videos.
    func videoDetail(for post: MediaPost) async throws -> Rule34VideoDetail {
        guard let raw = post.pageURL, URL(string: raw) != nil else {
            throw SourceError.parsing("Rule34Video link")
        }
        let result = try await fetchHTML(raw)
        let html = result.html
        let finalURL = result.finalURL.absoluteString
        let meta = Rule34VideoSource.parseVideoMeta(html: html, baseURL: finalURL)
        var updated = post
        if let title = meta.title, !title.isEmpty { updated.title = title }
        if let description = meta.description, !description.isEmpty { updated.text = description }
        let tags = PostText.normalizedTags(post.tags + meta.tags)
        updated.tags = tags
        if let published = meta.publishedAt { updated.publishedAt = published }
        if let duration = meta.duration { updated.durationSeconds = duration }
        updated.views = meta.views ?? post.views
        updated.ratingPercent = meta.ratingPercent ?? post.ratingPercent
        updated.addedText = meta.addedText ?? post.addedText
        updated.comments = meta.comments ?? post.comments
        updated.ratingVotes = meta.votes ?? post.ratingVotes
        if let views = meta.views { updated.popularity = views }
        var mediaList: [MediaItem] = []
        if var primary = post.primaryMedia {
            if (primary.thumbnailURL ?? "").isEmpty, let thumb = meta.thumbnail {
                primary.thumbnailURL = thumb
            }
            if let value = meta.duration, value > 0 { primary.durationSeconds = value }
            primary.aspectRatio = primary.aspectRatio ?? 16.0 / 9.0
            primary.title = updated.title
            primary.tags = tags
            primary.views = updated.views
            mediaList.append(primary)
        } else {
            let mediaID = post.media.first?.id ?? ("rule34video|media|" + post.id)
            mediaList.append(MediaItem(
                id: mediaID,
                title: updated.title,
                thumbnailURL: meta.thumbnail,
                pageURL: finalURL,
                kind: .video,
                sourceID: id,
                sourceName: displayName,
                durationSeconds: meta.duration,
                aspectRatio: 16.0 / 9.0,
                tags: tags,
                views: meta.views
            ))
        }
        updated.media = mediaList
        let related = Rule34VideoSource.parseRelated(html: html, baseURL: finalURL, excluding: post.id)
        return Rule34VideoDetail(post: updated, meta: meta, related: related)
    }

    func postDetail(for post: MediaPost) async throws -> MediaPost {
        let detail = try await videoDetail(for: post)
        return detail.post
    }

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, !direct.isEmpty, isDirectVideoURL(direct) {
            let referer = item.pageURL ?? base + "/"
            return [
                ResolvedMedia(
                    url: direct,
                    kind: item.kind,
                    headers: ["User-Agent": userAgent, "Referer": referer],
                    referer: referer,
                    label: nil
                )
            ]
        }
        guard let raw = item.pageURL, let url = URL(string: raw) else {
            throw SourceError.unsupported
        }
        let result = try await fetchHTML(url.absoluteString)
        let streams = Rule34VideoSource.flashvarStreams(from: result.html, pageURL: result.finalURL.absoluteString)
        guard !streams.isEmpty else {
            throw SourceError.parsing("Rule34Video video links")
        }
        return streams
    }

    // MARK: - HTML parsing

    /// Parses video cards from a listing or search page.
    static func parseCards(from html: String, baseURL: String) -> [MediaPost] {
        guard let doc = HTML.document(html, baseURL: baseURL) else { return [] }
        let base = URL(string: baseURL)
        var posts: [MediaPost] = []
        var seen = Set<String>()
        for card in HTML.select(doc, "div.item.thumb") {
            let link = HTML.first(card, "a.th") ?? HTML.first(card, "a[href]")
            guard let link = link else { continue }
            let href = HTML.absURL(link, "href", base: base) ?? HTML.attr(link, "href")
            guard let pageURL = URL(string: href), pageURL.path.contains("/video/") else { continue }
            let videoID = Regex.firstMatch("/video/(\\d+)", in: pageURL.path) ?? pageURL.lastPathComponent
            guard !videoID.isEmpty, seen.insert(videoID).inserted else { continue }
            var title = HTML.attr(link, "title")
            if title.isEmpty { title = HTML.text(HTML.first(card, "div.thumb_title")) }
            if title.isEmpty { title = "Rule34Video #" + videoID }
            let img = HTML.first(card, "img.thumb") ?? HTML.first(card, "img")
            var thumb = HTML.absURL(img, "data-original", base: base)
                ?? HTML.absURL(img, "data-rd-src", base: base)
                ?? HTML.absURL(img, "data-rd-jpg", base: base)
                ?? HTML.absURL(img, "src", base: base)
            if let value = thumb, value.hasPrefix("data:") {
                thumb = HTML.absURL(img, "data-original", base: base) ?? HTML.absURL(img, "data-rd-src", base: base)
            }
            let duration = parseDuration(HTML.text(HTML.first(card, "div.time")))
            let views = parseCardViews(card)
            let rating = parseCardRating(card)
            let ratingVotes = parseCardRatingVotes(card)
            let comments = parseCardComments(card)
            let addedText = parseCardAddedText(card)
            let isHD = HTML.first(card, ".quality") != nil
            let previewURL = HTML.absURL(HTML.first(card, ".img"), "data-preview", base: base)
            let postID = "rule34video|post|" + videoID
            let mediaID = "rule34video|media|" + videoID
            let page = pageURL.absoluteString
            let media = MediaItem(
                id: mediaID,
                title: title,
                thumbnailURL: thumb,
                pageURL: page,
                kind: .video,
                sourceID: "rule34video",
                sourceName: "R34V",
                durationSeconds: duration,
                aspectRatio: 16.0 / 9.0,
                views: views,
                ratingPercent: rating,
                ratingVotes: ratingVotes,
                comments: comments,
                addedText: addedText,
                isHD: isHD,
                previewURL: previewURL
            )
            let post = MediaPost(
                id: postID,
                sourceID: "rule34video",
                sourceName: "R34V",
                title: title,
                text: "",
                pageURL: page,
                tags: [],
                media: [media],
                durationSeconds: duration,
                popularity: views,
                views: views,
                ratingPercent: rating,
                addedText: addedText,
                comments: comments,
                ratingVotes: ratingVotes,
                isHD: isHD,
                previewURL: previewURL
            )
            posts.append(post)
        }
        for card in HTML.select(doc, "div.item.ma-v") {
            guard let post = parseMemberCard(card, base: base) else { continue }
            let videoID = post.id.replacingOccurrences(of: "rule34video|post|", with: "")
            guard seen.insert(videoID).inserted else { continue }
            posts.append(post)
        }
        return posts
    }

    /// Parses one member-zone card (favourites, subscriptions, member videos).
    private static func parseMemberCard(_ card: Element, base: URL?) -> MediaPost? {
        let link = HTML.first(card, "a.ma-thumb") ?? HTML.first(card, "a.ma-v__t") ?? HTML.first(card, "a[href]")
        var href = HTML.absURL(link, "href", base: base) ?? ""
        if href.isEmpty || !href.contains("/video/") {
            let raw = HTML.attr(card, "data-url")
            if !raw.isEmpty { href = normalizeURL(raw, base: base) ?? href }
        }
        guard let pageURL = URL(string: href), pageURL.path.contains("/video/") else { return nil }
        var videoID = HTML.attr(card, "data-video-card-id")
        if videoID.isEmpty { videoID = HTML.attr(card, "data-id") }
        if videoID.isEmpty {
            videoID = Regex.firstMatch("/video/(\\d+)", in: pageURL.path) ?? pageURL.lastPathComponent
        }
        guard !videoID.isEmpty else { return nil }

        var title = HTML.text(HTML.first(card, ".ma-v__t"))
        if title.isEmpty { title = HTML.attr(card, "data-title") }
        if title.isEmpty { title = HTML.attr(link, "title") }
        if title.isEmpty { title = "Rule34Video #" + videoID }

        let img = HTML.first(card, "img.thumb") ?? HTML.first(card, "img")
        var thumb = HTML.absURL(img, "data-rd-src", base: base)
            ?? HTML.absURL(img, "data-original", base: base)
            ?? HTML.absURL(img, "data-rd-jpg", base: base)
            ?? HTML.absURL(img, "data-src", base: base)
            ?? HTML.absURL(img, "src", base: base)
        if let value = thumb, value.hasPrefix("data:") { thumb = nil }

        var duration = parseDuration(HTML.text(HTML.first(card, ".ma-dur")))
        if duration == nil, let raw = Double(HTML.attr(card, "data-dur")), raw > 0 { duration = raw }

        var views: Int?
        var rating: Int?
        var comments: Int?
        var addedText: String?
        var metaTexts = HTML.select(card, ".ma-v__m span").map { HTML.text($0) }
        if metaTexts.isEmpty { metaTexts = HTML.select(card, ".ma-v__m").map { HTML.text($0) } }
        for rawText in metaTexts {
            let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let lower = text.lowercased()
            if text.contains("%") {
                if rating == nil, let raw = Regex.firstMatch("([0-9]+)%", in: text), let value = Int(raw) { rating = value }
            } else if lower.contains("view") {
                if views == nil { views = parseCompactCount(text) }
            } else if lower.contains("comment") {
                if comments == nil { comments = parseCompactCount(text) }
            } else if lower.contains("ago") || lower.contains("today") || lower.contains("yesterday") || Regex.matches("\\b(19|20)[0-9]{2}\\b", in: text) {
                if addedText == nil { addedText = text }
            }
        }
        if views == nil { views = parseCompactCount(HTML.attr(card, "data-views")) }
        if views == nil { views = parseCardViews(card) }
        if rating == nil, let raw = Double(HTML.attr(card, "data-rating")), raw > 0 {
            rating = raw <= 5 ? Int((raw * 20).rounded()) : Int(raw.rounded())
        }
        if addedText == nil { addedText = parseCardAddedText(card) }
        if comments == nil { comments = parseCardComments(card) }
        let isHD = HTML.first(card, ".ma-hd") != nil || HTML.first(card, ".quality") != nil
        let previewURL = HTML.absURL(link, "data-preview", base: base)
            ?? HTML.absURL(HTML.first(card, ".img"), "data-preview", base: base)
        let page = pageURL.absoluteString
        let media = MediaItem(
            id: "rule34video|media|" + videoID,
            title: title,
            thumbnailURL: thumb,
            pageURL: page,
            kind: .video,
            sourceID: "rule34video",
            sourceName: "R34V",
            durationSeconds: duration,
            aspectRatio: 16.0 / 9.0,
            views: views,
            ratingPercent: rating,
            comments: comments,
            addedText: addedText,
            isHD: isHD,
            previewURL: previewURL
        )
        return MediaPost(
            id: "rule34video|post|" + videoID,
            sourceID: "rule34video",
            sourceName: "R34V",
            title: title,
            text: "",
            pageURL: page,
            tags: [],
            media: [media],
            durationSeconds: duration,
            popularity: views,
            views: views,
            ratingPercent: rating,
            addedText: addedText,
            comments: comments,
            isHD: isHD,
            previewURL: previewURL
        )
    }

    /// Reads the "Your taste" card from the signed-in Rule34Video For you page.
    static func parseForYouTaste(from html: String) -> Rule34TasteSummary? {
        guard let doc = HTML.document(html, baseURL: "https://rule34video.com/") else { return nil }
        var summary = Rule34TasteSummary()
        let bodyText = HTML.text(doc)
        if let range = bodyText.range(of: "things you did", options: .caseInsensitive) {
            let start = bodyText.index(range.lowerBound, offsetBy: -40, limitedBy: bodyText.startIndex) ?? bodyText.startIndex
            let end = bodyText.index(range.upperBound, offsetBy: 150, limitedBy: bodyText.endIndex) ?? bodyText.endIndex
            let snippet = String(bodyText[start..<end])
            if let raw = Regex.firstMatch("From\\s+([0-9,]+)\\s+things you did", in: snippet) {
                summary.totalActions = Int(raw.replacingOccurrences(of: ",", with: ""))
            }
            if let raw = Regex.firstMatch("things you did:\\s*([0-9,]+)\\s+subscriptions?", in: snippet) {
                summary.subscriptions = Int(raw.replacingOccurrences(of: ",", with: ""))
            }
            if let raw = Regex.firstMatch("([0-9,]+)\\s+likes?", in: snippet) {
                summary.likes = Int(raw.replacingOccurrences(of: ",", with: ""))
            }
            if let raw = Regex.firstMatch("([0-9,]+)\\s+(?:favourites?|favorites?)", in: snippet) {
                summary.favourites = Int(raw.replacingOccurrences(of: ",", with: ""))
            }
        }
        let inside = HTML.select(doc, "[data-fy-taste-list] .rec-pill")
        let candidates = inside.isEmpty ? HTML.select(doc, ".rec-pill") : inside
        var pills: [Rule34TastePill] = []
        var seen = Set<String>()
        for pill in candidates {
            let className = HTML.attr(pill, "class")
            if className.contains("rec-pill--ctl") { continue }
            let name = HTML.attr(pill, "data-fy-name")
            guard !name.isEmpty else { continue }
            let kindRaw = HTML.attr(pill, "data-fy-t").lowercased()
            var letter: String
            switch kindRaw {
            case "tag": letter = "T"
            case "category": letter = "C"
            case "artist": letter = "A"
            case "channel": letter = "Ch"
            default: letter = "T"
            }
            let kindText = HTML.text(HTML.first(pill, ".rec-kind"))
            if !kindText.isEmpty { letter = kindText }
            var detail = HTML.text(pill)
            if !kindText.isEmpty { detail = detail.replacingOccurrences(of: kindText, with: "") }
            detail = detail.replacingOccurrences(of: name, with: "")
            detail = detail.replacingOccurrences(of: "×", with: "")
            detail = detail.replacingOccurrences(of: "Muted", with: "")
            detail = detail.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if detail.count > 40 { detail = String(detail.prefix(40)) }
            let key = kindRaw + "|" + name.lowercased()
            guard seen.insert(key).inserted else { continue }
            pills.append(Rule34TastePill(id: key, letter: letter, name: name, detail: detail))
            if pills.count >= 14 { break }
        }
        summary.pills = pills
        if summary.totalActions == nil && summary.pills.isEmpty { return nil }
        return summary
    }

    private static func parseCardViews(_ card: Element) -> Int? {
        let element = HTML.first(card, ".video-views-count")
        let title = HTML.attr(element, "title")
        let raw = title.isEmpty ? HTML.text(element) : title
        return parseCompactCount(raw)
    }

    private static func parseCardRating(_ card: Element) -> Int? {
        let element = HTML.first(card, ".video-card-meta__rating")
        let text = HTML.text(element)
        guard let raw = Regex.firstMatch("([0-9]+)%", in: text) else { return nil }
        return Int(raw)
    }

    private static func parseCardRatingVotes(_ card: Element) -> Int? {
        let element = HTML.first(card, ".video-card-meta__rating")
        let text = HTML.text(element)
        guard let raw = Regex.firstMatch("\\(([0-9]+)\\)", in: text) else { return nil }
        return Int(raw)
    }

    private static func parseCardComments(_ card: Element) -> Int? {
        let element = HTML.first(card, ".video-card-meta__comments") ?? HTML.first(card, ".video-comments-count")
        guard element != nil else { return nil }
        let text = HTML.text(element)
        return parseCompactCount(text)
    }

    private static func parseCardAddedText(_ card: Element) -> String? {
        let element = HTML.first(card, ".video-card-meta__date") ?? HTML.first(card, ".added")
        var text = HTML.text(element)
        if text.isEmpty { text = HTML.attr(element, "title") }
        if text.lowercased().hasPrefix("submitted:") {
            text = String(text.dropFirst("submitted:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Reads total results, total pages, current page and the site notice from a listing page.
    static func parsePageInfo(from html: String, page: Int, posts: [MediaPost]) -> MediaPostPage {
        var total: Int?
        var totalPages: Int?
        var notice: String?
        var hasNextLink = false
        if let doc = HTML.document(html, baseURL: "https://rule34video.com/") {
            if let fs = HTML.first(doc, "div.fs-ui.fs-list") {
                let totalRaw = HTML.attr(fs, "data-total").replacingOccurrences(of: ",", with: "")
                let pagesRaw = HTML.attr(fs, "data-pages").replacingOccurrences(of: ",", with: "")
                if let value = Int(totalRaw), value > 0 { total = value }
                if let value = Int(pagesRaw), value > 0 { totalPages = value }
            }
            if total == nil, let block = HTML.first(doc, "[data-rdm-total]") {
                let raw = HTML.attr(block, "data-rdm-total").replacingOccurrences(of: ",", with: "")
                if let value = Int(raw), value > 0 { total = value }
            }
            if totalPages == nil, let jump = HTML.first(doc, "[data-rd-jump-pages]") {
                let raw = HTML.attr(jump, "data-rd-jump-pages").replacingOccurrences(of: ",", with: "")
                if let value = Int(raw), value > 0 { totalPages = value }
            }
            if total == nil {
                let results = HTML.text(HTML.first(doc, "span.total_results"))
                let digits = results.filter { $0.isNumber }
                if let value = Int(digits), value > 0 { total = value }
            }
            if total == nil {
                let results = HTML.text(HTML.first(doc, ".ma-count"))
                let digits = results.filter { $0.isNumber }
                if let value = Int(digits), value > 0 { total = value }
            }
            hasNextLink = nextAnchor(in: doc) != nil
            let noticeText = HTML.text(HTML.first(doc, "#emergency-response-opt .txt"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !noticeText.isEmpty { notice = noticeText }
        }
        let hasMore: Bool
        if let pages = totalPages, pages > 0 {
            hasMore = page < pages || hasNextLink
        } else if hasNextLink {
            hasMore = true
        } else {
            hasMore = !posts.isEmpty && posts.count >= 20
        }
        return MediaPostPage(posts: posts, hasMore: hasMore && !posts.isEmpty, total: total, totalPages: totalPages, notice: notice)
    }

    /// Parses the Trendding searches, Top Categories and Top Artists blocks on the site search screen.
    static func parseSearchLanding(from html: String, baseURL: String) -> Rule34SearchLanding {
        var landing = Rule34SearchLanding()
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return landing }
        var trending: [Rule34Term] = []
        var seenTrending = Set<String>()
        for anchor in HTML.select(doc, "div.search-cloud a.button[href]") {
            let href = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
            guard let url = URL(string: href) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2, parts[0] == "tags" else { continue }
            let slug = parts[1]
            let name = HTML.text(anchor)
            guard !name.isEmpty, seenTrending.insert(slug).inserted else { continue }
            trending.append(Rule34Term(name: name, slug: slug))
            if trending.count >= 24 { break }
        }
        var categories: [Rule34Category] = []
        var artists: [Rule34LandingArtist] = []
        var seenCategories = Set<String>()
        var seenArtists = Set<String>()
        for card in HTML.select(doc, "div.box a.item[href]") {
            let href = HTML.absURL(card, "href", base: base) ?? HTML.attr(card, "href")
            guard let url = URL(string: href) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2 else { continue }
            let group = parts[0]
            let slug = parts[1]
            guard !slug.isEmpty else { continue }
            let name = parseCardName(card, fallback: slug.replacingOccurrences(of: "-", with: " "))
            let image = HTML.absURL(HTML.first(card, "img"), "src", base: base)
                ?? HTML.absURL(HTML.first(card, "img"), "data-src", base: base)
            if group == "categories" {
                guard seenCategories.insert(slug).inserted else { continue }
                let count = parseCardCount(card)
                categories.append(Rule34Category(slug: slug, name: name, count: count, imageURL: image))
            } else if group == "models" {
                guard seenArtists.insert(slug).inserted else { continue }
                let ratingRaw = Regex.firstMatch("([0-9]+)%", in: HTML.text(card))
                let rating = ratingRaw.flatMap { Int($0) }
                artists.append(Rule34LandingArtist(slug: slug, name: name, ratingPercent: rating, imageURL: image))
            }
        }
        landing.trendingSearches = Array(trending.prefix(24))
        landing.topCategories = Array(categories.prefix(10))
        landing.topArtists = Array(artists.prefix(10))
        return landing
    }

    /// Parses tag rows from the site Tags page.
    static func parsePopularTags(from html: String, baseURL: String) -> [Rule34Term] {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return [] }
        var tags: [Rule34Term] = []
        var seen = Set<String>()
        for row in HTML.select(doc, "article.twt-row") {
            let anchor = HTML.first(row, "a.twt-row__n[href]") ?? HTML.first(row, "a[href]")
            guard let anchor = anchor else { continue }
            let href = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
            guard let url = URL(string: href) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2, parts[0] == "tags" else { continue }
            let slug = parts[1]
            let name = HTML.text(anchor)
            guard !name.isEmpty, name.count <= 60, seen.insert(slug).inserted else { continue }
            tags.append(Rule34Term(name: name, slug: slug))
            if tags.count >= 80 { break }
        }
        return tags
    }

    /// Parses the categories index cards.
    static func parseCategories(from html: String, baseURL: String) -> [Rule34Category] {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return [] }
        var result: [Rule34Category] = []
        var seen = Set<String>()
        for card in HTML.select(doc, "a.item[href]") {
            let href = HTML.absURL(card, "href", base: base) ?? HTML.attr(card, "href")
            guard let url = URL(string: href) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2, parts[0] == "categories" else { continue }
            let slug = parts[1]
            guard !slug.isEmpty, seen.insert(slug).inserted else { continue }
            let name = parseCardName(card, fallback: slug.replacingOccurrences(of: "-", with: " "))
            let count = parseCardCount(card)
            let image = HTML.absURL(HTML.first(card, "img"), "src", base: base)
                ?? HTML.absURL(HTML.first(card, "img"), "data-src", base: base)
            result.append(Rule34Category(slug: slug, name: name, count: count, imageURL: image))
        }
        return result
    }

    /// Parses the Top Artists index cards.
    static func parseModels(from html: String, baseURL: String) -> [Rule34Model] {
        guard let doc = HTML.document(html, baseURL: baseURL), let base = URL(string: baseURL) else { return [] }
        var result: [Rule34Model] = []
        var seen = Set<String>()
        for card in HTML.select(doc, "a.item[href]") {
            let href = HTML.absURL(card, "href", base: base) ?? HTML.attr(card, "href")
            guard let url = URL(string: href) else { continue }
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            guard parts.count >= 2, parts[0] == "models" else { continue }
            let slug = parts[1]
            guard !slug.isEmpty, seen.insert(slug).inserted else { continue }
            let name = parseCardName(card, fallback: slug.replacingOccurrences(of: "-", with: " "))
            let count = parseCardCount(card)
            let image = HTML.absURL(HTML.first(card, "img"), "src", base: base)
                ?? HTML.absURL(HTML.first(card, "img"), "data-src", base: base)
            result.append(Rule34Model(slug: slug, name: name, count: count, imageURL: image))
        }
        return result
    }

    private static func parseCardName(_ card: Element, fallback: String) -> String {
        let nameEl = HTML.first(card, "div.name")
        var name = HTML.text(nameEl)
        let countText = HTML.text(HTML.first(card, "div.count"))
        if let nameEl = nameEl, let countEl = HTML.first(nameEl, "div.count"), !countText.isEmpty {
            let suffix = HTML.text(countEl)
            if !suffix.isEmpty, name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if name.isEmpty {
            name = HTML.attr(HTML.first(card, "img"), "alt")
        }
        return name.isEmpty ? fallback.capitalized : name
    }

    private static func parseCardCount(_ card: Element) -> Int? {
        let countEl = HTML.first(card, "div.name div.count") ?? HTML.first(card, "div.count")
        let text = HTML.text(countEl)
        let digits = text.filter { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    static func parseVideoMeta(html: String, baseURL: String) -> Rule34VideoMeta {
        var meta = Rule34VideoMeta()
        if let raw = jsonStringField("name", in: html), !raw.isEmpty {
            meta.title = raw
        } else if let doc = HTML.document(html, baseURL: baseURL) {
            let heading = HTML.text(HTML.first(doc, "h1"))
            if !heading.isEmpty { meta.title = heading }
        }
        if let raw = jsonStringField("description", in: html), !raw.isEmpty {
            meta.description = PostText.plain(fromHTML: raw, baseURL: baseURL)
        } else if let doc = HTML.document(html, baseURL: baseURL) {
            let about = HTML.text(HTML.first(doc, "div.vp-desc"))
            if !about.isEmpty { meta.description = about }
        }
        if let raw = jsonStringField("thumbnailUrl", in: html), !raw.isEmpty {
            meta.thumbnail = normalizeURL(raw, base: URL(string: baseURL))
        } else if let doc = HTML.document(html, baseURL: baseURL) {
            let img = HTML.first(doc, "meta[property=\"og:image\"]")
            let raw = HTML.attr(img, "content")
            if !raw.isEmpty { meta.thumbnail = normalizeURL(raw, base: URL(string: baseURL)) }
        }
        if let raw = jsonStringField("duration", in: html) {
            meta.duration = parseISODuration(raw)
        }
        if let raw = jsonStringField("uploadDate", in: html) {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) {
                meta.publishedAt = date.timeIntervalSince1970
            } else {
                formatter.formatOptions = [.withInternetDateTime]
                if let date = formatter.date(from: raw) {
                    meta.publishedAt = date.timeIntervalSince1970
                }
            }
        }
        if let raw = Regex.firstMatch("custom-eye[\\s\\S]{0,300}?<span>([^<]+)</span>", in: html) {
            let cleaned = raw.replacingOccurrences(of: ",", with: "")
            if let exact = Regex.firstMatch("\\(([0-9]+)\\)", in: cleaned), let value = Int(exact) {
                meta.views = value
            } else {
                meta.views = parseCompactCount(cleaned)
            }
        }
        let ratingText = Regex.firstMatch("Like, ([0-9]+)%", in: html) ?? Regex.firstMatch("vp-score\">([0-9]+)%", in: html)
        if let ratingText = ratingText, let value = Int(ratingText) {
            meta.ratingPercent = value
        }
        if let votes = Regex.firstMatch("Like, [0-9]+% of ([0-9]+) votes", in: html), let value = Int(votes) {
            meta.votes = value
        } else if let votes = Regex.firstMatch("vp-voters[^>]*>([0-9]+)% \\(([0-9]+)\\)", in: html, group: 2), let value = Int(votes) {
            meta.votes = value
        }
        if let doc = HTML.document(html, baseURL: baseURL) {
            let spans = HTML.select(doc, ".vp-meta .item_info span")
            if spans.count >= 1 {
                let first = HTML.text(spans[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !first.isEmpty { meta.addedText = first }
            }
            if meta.views == nil, spans.count >= 2 {
                meta.views = parseCompactCount(HTML.text(spans[1]))
            }
            if meta.duration == nil, spans.count >= 3 {
                meta.duration = parseDuration(HTML.text(spans[2]))
            }
            if let raw = Regex.firstMatch("Comments\\s+([0-9][0-9,.]*[KkMm]?)", in: html) {
                meta.comments = parseCompactCount(raw)
            }
        }

        // Read Categories, Artist and Tags groups from the video info tab only,
        // so sidebar links and download buttons are not mixed in.
        var infoSegment = html
        if let start = html.range(of: "id=\"tab_video_info\"") {
            let tail = html[start.lowerBound...]
            if let end = tail.range(of: "id=\"tab_comments\"") {
                infoSegment = String(tail[..<end.lowerBound])
            } else {
                infoSegment = String(tail.prefix(80000))
            }
        }
        if let infoDoc = HTML.document(infoSegment, baseURL: baseURL), let base = URL(string: baseURL) {
            var categories: [Rule34Term] = []
            var models: [Rule34Term] = []
            var tags: [Rule34Term] = []
            var categorySeen = Set<String>()
            var modelSeen = Set<String>()
            var tagSeen = Set<String>()
            for anchor in HTML.select(infoDoc, "a[href]") {
                let href = HTML.absURL(anchor, "href", base: base) ?? HTML.attr(anchor, "href")
                guard let url = URL(string: href) else { continue }
                let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
                guard parts.count >= 2 else { continue }
                let group = parts[0]
                guard group == "categories" || group == "models" || group == "tags" else { continue }
                let slug = parts[1]
                guard !slug.isEmpty else { continue }
                let name = HTML.text(anchor)
                guard !name.isEmpty, name.count <= 80 else { continue }
                let item = Rule34Term(name: name, slug: slug)
                switch group {
                case "categories":
                    if categorySeen.insert(slug).inserted { categories.append(item) }
                case "models":
                    if modelSeen.insert(slug).inserted { models.append(item) }
                default:
                    if tagSeen.insert(slug).inserted { tags.append(item) }
                }
            }
            meta.categories = categories
            meta.models = models
            meta.tagTerms = tags
            if !tags.isEmpty {
                meta.tags = PostText.normalizedTags(tags.map { $0.name })
            }
        }
        if meta.tags.isEmpty, let doc = HTML.document(html, baseURL: baseURL) {
            var tags: [String] = []
            for element in HTML.select(doc, "a.tag_item") {
                // Player download links also use "tag_item", so keep only real tag links.
                let href = HTML.attr(element, "href").lowercased()
                guard href.contains("/tags/") else { continue }
                let text = HTML.text(element)
                if !text.isEmpty { tags.append(text) }
            }
            meta.tags = PostText.normalizedTags(tags)
        }
        return meta
    }

    /// Parses cards from the Related Videos block on a video page.
    static func parseRelated(html: String, baseURL: String, excluding postID: String) -> [MediaPost] {
        guard let start = html.range(of: "id=\"custom_list_videos_related_videos_items\"") else { return [] }
        let tail = html[start.upperBound...]
        var segment = String(tail.prefix(160000))
        if let next = tail.range(of: "class=\"row_container") {
            segment = String(tail[..<next.lowerBound])
        }
        let posts = parseCards(from: segment, baseURL: baseURL).filter { $0.id != postID }
        return Array(posts.prefix(16))
    }

    /// Reads the mp4 stream URLs from the player flashvars on a video page.
    static func flashvarStreams(from html: String, pageURL: String) -> [ResolvedMedia] {
        let base = URL(string: pageURL)
        let keys: [(url: String, text: String)] = [
            ("video_url", "video_url_text"),
            ("video_alt_url", "video_alt_url_text"),
            ("video_alt_url2", "video_alt_url2_text"),
            ("video_alt_url3", "video_alt_url3_text"),
            ("video_alt_url4", "video_alt_url4_text"),
            ("video_alt_url5", "video_alt_url5_text")
        ]
        var found: [(media: ResolvedMedia, rank: Int, order: Int)] = []
        var seen = Set<String>()
        var order = 0
        for key in keys {
            guard let raw = flashValue(key.url, in: html), !raw.isEmpty else { continue }
            guard let absolute = normalizeURL(raw, base: base) else { continue }
            guard seen.insert(absolute).inserted else { continue }
            let label = flashValue(key.text, in: html) ?? "Video"
            let stream = ResolvedMedia(
                url: absolute,
                kind: .video,
                headers: ["User-Agent": "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36", "Referer": pageURL],
                referer: pageURL,
                label: label
            )
            found.append((stream, qualityValue(label) ?? 0, order))
            order += 1
        }
        if found.isEmpty, let raw = jsonStringField("contentUrl", in: html), let absolute = normalizeURL(raw, base: base) {
            found.append((
                ResolvedMedia(
                    url: absolute,
                    kind: .video,
                    headers: ["User-Agent": "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36", "Referer": pageURL],
                    referer: pageURL,
                    label: nil
                ),
                0,
                0
            ))
        }
        found.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
            return lhs.order < rhs.order
        }
        return found.map { $0.media }
    }

    static func qualityValue(_ label: String?) -> Int? {
        guard let label = label else { return nil }
        let digits = label.filter { $0.isNumber }
        return Int(digits)
    }

    /// Turns "8.8K", "1.2M" or "Views: 8.8K" into a number.
    static func parseCompactCount(_ raw: String) -> Int? {
        let text = raw.replacingOccurrences(of: ",", with: "")
        guard let numberRaw = Regex.firstMatch("([0-9]+(?:\\.[0-9]+)?)", in: text), let number = Double(numberRaw) else {
            return nil
        }
        let lower = text.lowercased()
        if lower.contains("m") { return Int(number * 1_000_000) }
        if lower.contains("k") { return Int(number * 1_000) }
        return Int(number)
    }

    private static func flashValue(_ key: String, in html: String) -> String? {
        guard let raw = Regex.firstMatch("\\b" + key + "\\s*:\\s*'([^']*)'", in: html) else { return nil }
        return unescapeJS(raw)
    }

    private static func jsonStringField(_ key: String, in text: String) -> String? {
        let pattern = "\"" + key + "\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\""
        guard let raw = Regex.firstMatch(pattern, in: text) else { return nil }
        let wrapped = "\"" + raw + "\""
        if let data = wrapped.data(using: .utf8),
           let decoded = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? String {
            return decoded
        }
        return unescapeJS(raw)
    }

    private static func unescapeJS(_ raw: String) -> String {
        var value = raw
        value = value.replacingOccurrences(of: "\\/", with: "/")
        value = value.replacingOccurrences(of: "\\u0026", with: "&")
        value = value.replacingOccurrences(of: "\\u003d", with: "=")
        value = value.replacingOccurrences(of: "\\u003f", with: "?")
        value = value.replacingOccurrences(of: "&amp;", with: "&")
        return value
    }

    static func parseDuration(_ raw: String) -> Double? {
        let parts = raw.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard !parts.isEmpty else { return nil }
        if parts.count == 2 { return Double(parts[0] * 60 + parts[1]) }
        if parts.count == 3 { return Double(parts[0] * 3600 + parts[1] * 60 + parts[2]) }
        return nil
    }

    static func parseISODuration(_ raw: String) -> Double? {
        let hours = Regex.firstMatch("PT(?:([0-9]+)H)", in: raw).flatMap { Double($0) } ?? 0
        let minutes = Regex.firstMatch("(?:([0-9]+)M)", in: raw).flatMap { Double($0) } ?? 0
        let seconds = Regex.firstMatch("(?:([0-9]+(?:\\.[0-9]+)?)S)", in: raw).flatMap { Double($0) } ?? 0
        let total = hours * 3600 + minutes * 60 + seconds
        return total > 0 ? total : nil
    }
}
