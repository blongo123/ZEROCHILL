import Foundation
import SwiftSoup

/// Sort choices for the R34V tab.
enum Rule34Sort: String, CaseIterable, Identifiable {
    case latest
    case popular
    case top

    var id: String { rawValue }

    var title: String {
        switch self {
        case .latest: return "New"
        case .popular: return "Popular"
        case .top: return "Top Rated"
        }
    }

    var path: String {
        switch self {
        case .latest: return "latest-updates"
        case .popular: return "most-popular"
        case .top: return "top-rated"
        }
    }
}

/// Metadata read from one Rule34Video video page.
struct Rule34VideoMeta {
    var title: String?
    var description: String?
    var tags: [String] = []
    var thumbnail: String?
    var duration: Double?
    var publishedAt: Double?
}

/// Rule34Video (rule34video.com) adapter. Reads the public HTML pages for
/// listings, search, video pages and stream URLs. Used only by the R34V tab
/// and by saved items; it is not part of Spotlight or OnlyFap.
final class Rule34VideoSource: SourceAdapter {
    let id = "rule34video"
    let displayName = "R34V"
    let shortLabel = "R34V"
    var isEnabled: Bool { true }
    var capabilities: SourceCapabilities { SourceCapabilities() }

    private let base = "https://rule34video.com"
    private let userAgent = "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0 Mobile Safari/537.36"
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
        let result = try await fetchHTML(base + "/" + sort.path + "/" + suffix)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return MediaPostPage(posts: posts, hasMore: posts.count >= 20, total: nil)
    }

    func searchVideos(query: String, page: Int) async throws -> MediaPostPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return MediaPostPage.empty() }
        let safePage = max(1, page)
        let slug = trimmed.split(whereSeparator: { $0.isWhitespace }).joined(separator: "-").urlEncoded
        let suffix = safePage <= 1 ? "" : "\(safePage)/"
        let result = try await fetchHTML(base + "/search/" + slug + "/" + suffix)
        let posts = Rule34VideoSource.parseCards(from: result.html, baseURL: result.finalURL.absoluteString)
        return MediaPostPage(posts: posts, hasMore: posts.count >= 20, total: nil)
    }

    /// Creator videos when a synced Rule34Video creator is opened from Library.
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
        return MediaPostPage(posts: posts, hasMore: posts.count >= 20, total: nil)
    }

    // MARK: - Post details and playback

    func postDetail(for post: MediaPost) async throws -> MediaPost {
        guard let raw = post.pageURL, let url = URL(string: raw) else { return post }
        let result = try await fetchHTML(url.absoluteString)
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
        var mediaList: [MediaItem] = []
        if var primary = post.primaryMedia {
            if (primary.thumbnailURL ?? "").isEmpty, let thumb = meta.thumbnail {
                primary.thumbnailURL = thumb
            }
            if let value = meta.duration, value > 0 { primary.durationSeconds = value }
            primary.aspectRatio = primary.aspectRatio ?? 16.0 / 9.0
            primary.title = updated.title
            primary.tags = tags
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
                tags: tags
            ))
        }
        updated.media = mediaList
        return updated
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
            var thumb = HTML.absURL(img, "data-original", base: base) ?? HTML.absURL(img, "data-rd-jpg", base: base) ?? HTML.absURL(img, "src", base: base)
            if let value = thumb, value.hasPrefix("data:") {
                thumb = HTML.absURL(img, "data-original", base: base)
            }
            let duration = parseDuration(HTML.text(HTML.first(card, "div.time")))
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
                aspectRatio: 16.0 / 9.0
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
                durationSeconds: duration
            )
            posts.append(post)
        }
        return posts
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
        if let doc = HTML.document(html, baseURL: baseURL) {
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
