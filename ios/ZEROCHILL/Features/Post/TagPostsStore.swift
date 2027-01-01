import Foundation
import Combine

/// Posts that carry one tag, opened from a hashtag or a tag chip on a post page.
/// Every page from the source is collected once, filtered by tag and sorted as
/// one list, then split into fixed pages so the order continues across pages.
@MainActor
final class TagPostsStore: ObservableObject {
    static let pageSize = 50
    private static let maxPagesPerSource = 200

    @Published private(set) var posts: [MediaPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var page = 1
    @Published private(set) var totalPages = 1
    @Published private(set) var total: Int?

    let tag: String
    let sourceName: String
    let imageHeaders: [String: String]

    private let adapter: SourceAdapter?
    private let creator: CreatorItem?
    private var allPosts: [MediaPost] = []
    private var loaded = false
    private var generation = 0

    init(tag: String, post: MediaPost, registry: SourceRegistry = .shared) {
        self.tag = PostText.tagKey(tag)
        self.sourceName = post.sourceName
        let adapter = registry.adapter(id: post.sourceID)
        self.adapter = adapter
        self.imageHeaders = adapter?.imageHeaders ?? [:]
        if let pageURL = post.creatorID, !pageURL.isEmpty {
            self.creator = CreatorItem(
                name: post.creator ?? post.sourceName,
                pageURL: pageURL,
                sourceID: post.sourceID,
                sourceName: post.sourceName
            )
        } else {
            self.creator = nil
        }
    }

    func loadIfNeeded() async {
        guard !loaded, !isLoading else { return }
        await loadAll()
    }

    func goTo(page number: Int) async {
        guard loaded else { return }
        show(page: number)
    }

    func reload() async {
        await loadAll()
    }

    private func show(page number: Int) {
        let size = TagPostsStore.pageSize
        let pages = max(1, Int(ceil(Double(allPosts.count) / Double(size))))
        let safe = min(max(1, number), pages)
        page = safe
        totalPages = pages
        total = allPosts.count
        let start = (safe - 1) * size
        if start < allPosts.count {
            posts = Array(allPosts[start..<min(start + size, allPosts.count)])
        } else {
            posts = []
        }
    }

    private func loadAll() async {
        generation += 1
        let started = generation
        guard let adapter = adapter else {
            errorMessage = "The source for this post is not available."
            return
        }
        isLoading = true
        errorMessage = nil
        defer { if generation == started { isLoading = false } }

        // Only sources that filter by tag themselves get the tag in the request.
        // Other sources load all posts and the tag is matched locally.
        let serverHandles = adapter.handlesTagFilterServerSide
        let tagRequest = PostRequest(tag: serverHandles ? tag : nil)
        do {
            var collected: [MediaPost] = []
            var seen = Set<String>()
            var number = 1
            while number <= TagPostsStore.maxPagesPerSource {
                if Task.isCancelled { return }
                let result: MediaPostPage
                if let creator = creator {
                    result = try await adapter.creatorPosts(creator: creator, request: tagRequest.page(number))
                } else {
                    result = try await adapter.searchPosts(query: "", page: number, request: tagRequest.page(number))
                }
                guard generation == started else { return }
                for post in result.posts where seen.insert(post.id).inserted {
                    collected.append(post)
                }
                if !result.hasMore || result.posts.isEmpty { break }
                number += 1
            }
            let enriched = await adapter.enrichPosts(collected)
            let unique = PostIdentity.deduplicated(enriched)
            let filtered: [MediaPost]
            if serverHandles {
                filtered = unique
            } else {
                let matchRequest = PostRequest(tag: tag)
                filtered = unique.filter {
                    PostQuery.matches($0, request: matchRequest, serverTagsHandled: false)
                }
            }
            guard generation == started else { return }
            allPosts = PostQuery.sort(filtered, by: .mostRecent)
            loaded = true
            show(page: 1)
            errorMessage = nil
        } catch let error as SourceError {
            guard generation == started else { return }
            if case .disabled = error {
                errorMessage = error.localizedDescription
            } else {
                errorMessage = "\(adapter.displayName): \(error.localizedDescription)"
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == started else { return }
            errorMessage = "\(adapter.displayName): \(error.localizedDescription)"
        }
    }
}
