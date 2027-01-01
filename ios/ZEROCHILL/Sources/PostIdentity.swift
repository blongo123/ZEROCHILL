import Foundation

/// Finds the same post on different sources and keeps only one copy.
/// Mirrored posts usually share their caption text and date, and sometimes
/// keep the same file name. When two copies match, the richer copy is kept
/// and missing fields (length, popularity, tags) are filled from the other.
enum PostIdentity {
    private static let genericTitles: Set<String> = [
        "untitled", "untitledpost", "video", "image", "photo", "media",
        "original", "preview", "thumb", "thumbnail"
    ]

    static func deduplicated(_ posts: [MediaPost]) -> [MediaPost] {
        var kept: [MediaPost] = []
        var indexByID: [String: Int] = [:]
        var indexByFile: [String: Int] = [:]
        var indexesByText: [String: [Int]] = [:]
        var indexesByDuration: [String: [Int]] = [:]

        for post in posts {
            var match: Int?
            if let exact = indexByID[post.id] {
                match = exact
            }
            if match == nil {
                for key in fileKeys(post) {
                    if let found = indexByFile[key] {
                        match = found
                        break
                    }
                }
            }
            let textKey = contentKey(post)
            // Posts on a creator page all belong to the same creator. Do not put
            // the creator name in the key: sources use different spellings
            // (handle vs display name) for the same person.
            let groupKey = textKey
            if match == nil, let groupKey = groupKey, let list = indexesByText[groupKey] {
                for candidate in list where isLikelySame(kept[candidate], post, textLength: textKey?.count ?? 0) {
                    match = candidate
                    break
                }
            }
            let postDurationKey = durationKey(post)
            if match == nil, let key = postDurationKey, let list = indexesByDuration[key] {
                for candidate in list where hasSameDurationAndDate(kept[candidate], post) {
                    match = candidate
                    break
                }
            }
            if let index = match {
                let merged = merge(kept[index], post)
                kept[index] = merged
                indexByID[merged.id] = index
                indexByID[post.id] = index
                for key in fileKeys(merged) { indexByFile[key] = index }
                if let key = durationKey(merged) { indexesByDuration[key, default: []].append(index) }
            } else {
                let index = kept.count
                kept.append(post)
                indexByID[post.id] = index
                for key in fileKeys(post) { indexByFile[key] = index }
                if let groupKey = groupKey {
                    indexesByText[groupKey, default: []].append(index)
                }
                if let key = postDurationKey { indexesByDuration[key, default: []].append(index) }
            }
        }
        return kept
    }

    /// Normalized caption or title used to spot mirrored posts.
    private static func contentKey(_ post: MediaPost) -> String? {
        let text = PostText.matchKey(post.text)
        if text.count >= 12, !genericTitles.contains(text) {
            return text
        }
        let title = PostText.matchKey(post.title)
        if title.count >= 12, !genericTitles.contains(title) {
            return title
        }
        if text.count >= 6, !genericTitles.contains(text) {
            return text
        }
        return nil
    }

    private static func fileKeys(_ post: MediaPost) -> [String] {
        var keys: [String] = []
        for item in post.media {
            guard let raw = item.mediaURL ?? item.thumbnailURL, !raw.isEmpty else { continue }
            let withoutQuery = raw.split(separator: "?").first.map(String.init) ?? raw
            let withoutFragment = withoutQuery.split(separator: "#").first.map(String.init) ?? withoutQuery
            guard let last = withoutFragment.split(separator: "/").last else { continue }
            var base = String(last)
            if let dot = base.lastIndex(of: ".") {
                base = String(base[..<dot])
            }
            base = base.lowercased()
            guard base.count >= 8, !genericTitles.contains(base) else { continue }
            let hasDigit = base.contains(where: { $0.isNumber })
            let hasLetter = base.contains(where: { $0.isLetter })
            guard hasDigit && hasLetter else { continue }
            if !keys.contains(base) { keys.append(base) }
        }
        return keys
    }

    private static func isLikelySame(_ lhs: MediaPost, _ rhs: MediaPost, textLength: Int) -> Bool {
        let lhsCount = lhs.mediaCount
        let rhsCount = rhs.mediaCount
        if lhsCount > 0, rhsCount > 0, abs(lhsCount - rhsCount) > 1 { return false }
        let lhsDate = lhs.publishedAt ?? lhs.addedAt
        let rhsDate = rhs.publishedAt ?? rhs.addedAt
        if let a = lhsDate, let b = rhsDate {
            return abs(a - b) <= 172_800
        }
        // Without dates, only trust a long, specific caption.
        return textLength >= 28
    }

    /// Groups video posts by creator and length bucket (5 second steps).
    /// Mirrored videos keep their exact length even when titles differ.
    private static func durationKey(_ post: MediaPost) -> String? {
        guard post.hasVideo, let duration = post.durationSeconds, duration >= 3 else { return nil }
        let bucket = Int((duration / 5.0).rounded())
        let videos = post.media.filter { $0.isVideoVisual }.count
        return "d|" + String(videos) + "|" + String(bucket)
    }

    private static func hasSameDurationAndDate(_ lhs: MediaPost, _ rhs: MediaPost) -> Bool {
        guard lhs.hasVideo, rhs.hasVideo,
              let a = lhs.durationSeconds, let b = rhs.durationSeconds,
              a >= 3, b >= 3, abs(a - b) <= 1.0 else { return false }
        let lhsVideos = lhs.media.filter { $0.isVideoVisual }.count
        let rhsVideos = rhs.media.filter { $0.isVideoVisual }.count
        guard lhsVideos == rhsVideos else { return false }
        let lhsDate = lhs.publishedAt ?? lhs.addedAt
        let rhsDate = rhs.publishedAt ?? rhs.addedAt
        if let x = lhsDate, let y = rhsDate {
            return abs(x - y) <= 21_600
        }
        return false
    }

    private static func richness(_ post: MediaPost) -> Int {
        var score = min(post.mediaCount, 10)
        if (post.durationSeconds ?? 0) > 0 { score += 4 }
        if post.popularity != nil { score += 3 }
        if !post.tags.isEmpty { score += 2 }
        if post.thumbnailURL != nil { score += 2 }
        if !post.text.isEmpty { score += 1 }
        return score
    }

    private static func merge(_ first: MediaPost, _ second: MediaPost) -> MediaPost {
        let firstWins = richness(first) >= richness(second)
        var merged = firstWins ? first : second
        let other = firstWins ? second : first
        merged.tags = PostText.normalizedTags(merged.tags + other.tags)
        if (merged.durationSeconds ?? 0) <= 0 { merged.durationSeconds = other.durationSeconds }
        if let value = other.popularity {
            merged.popularity = max(merged.popularity ?? 0, value)
        }
        if merged.publishedAt == nil { merged.publishedAt = other.publishedAt }
        if merged.addedAt == nil { merged.addedAt = other.addedAt }
        if merged.text.isEmpty { merged.text = other.text }
        if merged.title.isEmpty || merged.title == "Untitled post" { merged.title = other.title }
        if merged.pageURL == nil { merged.pageURL = other.pageURL }
        if merged.creatorID == nil { merged.creatorID = other.creatorID }
        if merged.media.isEmpty {
            merged.media = other.media
        } else if !other.media.isEmpty {
            for index in merged.media.indices where index < other.media.count {
                if merged.media[index].thumbnailURL == nil, let thumb = other.media[index].thumbnailURL {
                    merged.media[index].thumbnailURL = thumb
                }
                if (merged.media[index].durationSeconds ?? 0) <= 0 {
                    merged.media[index].durationSeconds = other.media[index].durationSeconds
                }
                if merged.media[index].tags == nil || merged.media[index].tags?.isEmpty == true {
                    merged.media[index].tags = merged.tags
                }
                if merged.media[index].postText == nil || merged.media[index].postText?.isEmpty == true {
                    merged.media[index].postText = merged.text
                }
            }
        }
        let mergedTags = merged.tags
        let mergedText = merged.text
        for index in merged.media.indices {
            if merged.media[index].tags == nil || merged.media[index].tags?.isEmpty == true {
                merged.media[index].tags = mergedTags
            }
            if merged.media[index].postText == nil || merged.media[index].postText?.isEmpty == true {
                merged.media[index].postText = mergedText
            }
        }
        return merged
    }
}
