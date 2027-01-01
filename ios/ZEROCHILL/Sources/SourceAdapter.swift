import Foundation

/// One adapter per source. All source-specific logic stays behind this protocol.
protocol SourceAdapter: AnyObject {
    var id: String { get }
    var displayName: String { get }
    var shortLabel: String { get }
    var isEnabled: Bool { get }
    var capabilities: SourceCapabilities { get }

    /// Creator search (for Spotlight and OnlyFap creator search).
    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem>
    /// Media search (for Spotlight).
    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem>
    /// Listing feeds for Home and Shows (latest / hot / popular).
    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem>
    /// Media for one creator (gallery pages).
    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem>
    /// Page or item detail with playable media URLs.
    func detail(for item: MediaItem) async throws -> SourceDetail
    /// Resolve playable media URLs only (fast path).
    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia]
    /// Resolve a pasted page, album or file URL (Bunkr albums, Bunkr files).
    func fetchLink(_ url: String, page: Int) async throws -> SourcePage<MediaItem>
    /// Creator listing for one category token ("women", "men", "trans_women", "groups", ...).
    func categoryCreators(category: String, page: Int) async throws -> SourcePage<CreatorItem>
    /// Featured creators for sources without category tokens (for example Pawchive).
    func featuredCreators(page: Int) async throws -> SourcePage<CreatorItem>

    /// One page of creator posts with text, tags, dates and media. Used by the
    /// creator gallery, the tag browser and the post page.
    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage
    /// One page of post search results with text, tags, dates and media.
    func searchPosts(query: String, page: Int, request: PostRequest) async throws -> MediaPostPage
    /// Full post details (falls back to the supplied post).
    func postDetail(for post: MediaPost) async throws -> MediaPost
    /// Tag names offered by the source for a creator (for example LeakGallery).
    func creatorTagOptions(creator: CreatorItem) async throws -> [String]
    /// Adds tags, popularity and other details that are missing from listing
    /// rows by reading lighter detail endpoints. Returns the same list order.
    func enrichPosts(_ posts: [MediaPost]) async -> [MediaPost]
    /// Headers needed to load thumbnails and images for this source.
    var imageHeaders: [String: String] { get }
    /// Number of posts a source returns on one page.
    var postsPerPage: Int { get }
    /// True when the source filters by tag itself instead of the client filter.
    var handlesTagFilterServerSide: Bool { get }
    /// How many creator post pages can load at the same time for this source.
    var pageLoadConcurrency: Int { get }
    /// Most creator post pages loaded for one profile from this source.
    var creatorPageLimit: Int { get }
}

extension SourceAdapter {
    var shortLabel: String { displayName }
    var imageHeaders: [String: String] { [:] }
    var postsPerPage: Int { 50 }
    var handlesTagFilterServerSide: Bool { false }
    var pageLoadConcurrency: Int { 1 }
    var creatorPageLimit: Int { 10 }

    func creatorPosts(creator: CreatorItem, request: PostRequest) async throws -> MediaPostPage {
        let page = try await creatorMedia(creator: creator, page: request.page)
        let posts = PostQuery.apply(PostGrouping.group(page.items), request: request, serverTagsHandled: handlesTagFilterServerSide)
        return MediaPostPage(posts: posts, hasMore: page.hasMore, total: nil)
    }

    func searchPosts(query: String, page: Int, request: PostRequest) async throws -> MediaPostPage {
        let result = try await searchMedia(query: query, page: page)
        var adjusted = request
        adjusted.page = page
        let posts = PostQuery.apply(PostGrouping.group(result.items), request: adjusted, serverTagsHandled: handlesTagFilterServerSide)
        return MediaPostPage(posts: posts, hasMore: result.hasMore, total: nil)
    }

    func postDetail(for post: MediaPost) async throws -> MediaPost {
        post
    }

    func creatorTagOptions(creator: CreatorItem) async throws -> [String] {
        []
    }

    func enrichPosts(_ posts: [MediaPost]) async -> [MediaPost] {
        posts
    }

    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func searchCreators(query: String, page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }

    func listMedia(kind: ListKind, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func creatorMedia(creator: CreatorItem, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func detail(for item: MediaItem) async throws -> SourceDetail {
        let media = try await resolveMedia(for: item)
        return SourceDetail(item: item, media: media, related: [], details: nil)
    }

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, !direct.isEmpty {
            return [ResolvedMedia(url: direct, kind: item.kind, headers: [:], referer: item.pageURL, label: nil)]
        }
        throw SourceError.unsupported
    }

    func fetchLink(_ url: String, page: Int) async throws -> SourcePage<MediaItem> {
        throw SourceError.unsupported
    }

    func categoryCreators(category: String, page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }

    func featuredCreators(page: Int) async throws -> SourcePage<CreatorItem> {
        throw SourceError.unsupported
    }
}
