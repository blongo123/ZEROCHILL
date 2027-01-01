import Foundation
import Combine

/// Weighted taste profile built from likes, follows, watches, downloads and searches.
/// Scores are read by Shows to rank posts and creators once the user has used the app.
struct TasteProfile {
    var creatorScores: [String: Double] = [:]
    var tagScores: [String: Double] = [:]
    var termScores: [String: Double] = [:]
    var sourceScores: [String: Double] = [:]
    var interactions: Int = 0

    var isCold: Bool { interactions == 0 }

    /// 0 = random mix, 1 = full personalization. Grows slowly with use.
    var confidence: Double {
        guard interactions > 0 else { return 0 }
        return min(1.0, 0.2 + Double(interactions) / 24.0 * 0.8)
    }

    var topTags: [String] {
        tagScores.sorted { $0.value > $1.value }.prefix(6).map { $0.key }
    }

    var topCreators: [String] {
        creatorScores.sorted { $0.value > $1.value }.prefix(6).map { $0.key }
    }

    func score(creator: String?, tags: [String]?, title: String? = nil, sourceID: String? = nil) -> Double {
        var total = 0.0
        if let creator = creator, !creator.isEmpty {
            total += (creatorScores[CreatorItem.nameKey(creator)] ?? 0) * 1.4
        }
        if let tags = tags {
            for tag in tags {
                total += tagScores[tag.lowercased()] ?? 0
            }
        }
        if let title = title, !title.isEmpty {
            for word in TasteProfile.words(in: title) {
                total += (termScores[word] ?? 0) * 0.8
            }
        }
        if let sourceID = sourceID {
            total += (sourceScores[sourceID] ?? 0) * 0.25
        }
        return total
    }

    func score(item: MediaItem) -> Double {
        score(creator: item.creator, tags: item.tags, title: item.title, sourceID: item.sourceID)
    }

    func score(creator: CreatorItem) -> Double {
        let key = CreatorItem.nameKey(creator.name)
        var total = (creatorScores[key] ?? 0) * 1.4
        for word in TasteProfile.words(in: creator.name + " " + (creator.handle ?? "")) {
            total += (termScores[word] ?? 0) * 0.8
        }
        return total + (sourceScores[creator.sourceID] ?? 0) * 0.25
    }

    static func words(in text: String) -> [String] {
        let lowered = text.lowercased()
        let parts = lowered.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return parts.filter { $0.count >= 4 && !stopWords.contains($0) }
    }

    static let stopWords: Set<String> = [
        "with", "from", "this", "that", "have", "your", "video", "videos",
        "photo", "photos", "onlyfans", "only", "fans", "porn", "nude", "nudes",
        "full", "part", "more", "best", "free", "https", "http", "www", "com",
        "html", "collection", "compilation"
    ]
}

/// Stores taste weights in UserDefaults. LibraryStore informs it about likes,
/// follows, watches, downloads and searches so Shows learns from every action.
@MainActor
final class InterestStore: ObservableObject {
    static let shared = InterestStore()

    private enum Keys {
        static let profile = "zc.interest.profile.v1"
        static let seeded = "zc.interest.seeded.v1"
    }

    private struct Stored: Codable {
        var creators: [String: Double] = [:]
        var tags: [String: Double] = [:]
        var terms: [String: Double] = [:]
        var sources: [String: Double] = [:]
        var likedIDs: [String] = []
        var watchedIDs: [String] = []
        var downloadedIDs: [String] = []
        var followedKeys: [String] = []
        var interactions: Int = 0
    }

    @Published private(set) var revision = 0
    private var stored: Stored
    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Keys.profile),
           let decoded = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = decoded
        } else {
            stored = Stored()
        }
    }

    // MARK: - Snapshot

    func profile() -> TasteProfile {
        TasteProfile(
            creatorScores: stored.creators,
            tagScores: stored.tags,
            termScores: stored.terms,
            sourceScores: stored.sources,
            interactions: stored.interactions
        )
    }

    // MARK: - Signals

    func recordLike(_ item: MediaItem) {
        guard !stored.likedIDs.contains(item.id) else { return }
        stored.likedIDs.append(item.id)
        apply(item: item, creatorWeight: 4, tagWeight: 2, termWeight: 0.8, sourceWeight: 1)
        stored.interactions += 1
        persist()
    }

    func removeLike(_ item: MediaItem) {
        guard stored.likedIDs.contains(item.id) else { return }
        stored.likedIDs.removeAll { $0 == item.id }
        apply(item: item, creatorWeight: -4, tagWeight: -2, termWeight: -0.8, sourceWeight: -1)
        stored.interactions = max(0, stored.interactions - 1)
        persist()
    }

    func recordWatch(_ item: MediaItem) {
        guard !stored.watchedIDs.contains(item.id) else { return }
        stored.watchedIDs.append(item.id)
        apply(item: item, creatorWeight: 2.5, tagWeight: 1.2, termWeight: 0.5, sourceWeight: 0.5)
        stored.interactions += 1
        persist()
    }

    func recordDownload(_ item: MediaItem) {
        guard !stored.downloadedIDs.contains(item.id) else { return }
        stored.downloadedIDs.append(item.id)
        apply(item: item, creatorWeight: 3, tagWeight: 1.5, termWeight: 0.6, sourceWeight: 0.5)
        stored.interactions += 1
        persist()
    }

    func recordFollow(_ creator: CreatorItem) {
        let key = CreatorItem.nameKey(creator.name)
        guard !key.isEmpty, !stored.followedKeys.contains(key) else { return }
        stored.followedKeys.append(key)
        adjust(&stored.creators, key: key, delta: 8)
        for term in TasteProfile.words(in: creator.name + " " + (creator.handle ?? "")) {
            adjust(&stored.terms, key: term, delta: 1)
        }
        adjust(&stored.sources, key: creator.sourceID, delta: 2)
        stored.interactions += 1
        persist()
    }

    func removeFollow(_ creator: CreatorItem) {
        let key = CreatorItem.nameKey(creator.name)
        guard stored.followedKeys.contains(key) else { return }
        stored.followedKeys.removeAll { $0 == key }
        adjust(&stored.creators, key: key, delta: -8)
        for term in TasteProfile.words(in: creator.name + " " + (creator.handle ?? "")) {
            adjust(&stored.terms, key: term, delta: -1)
        }
        adjust(&stored.sources, key: creator.sourceID, delta: -2)
        stored.interactions = max(0, stored.interactions - 1)
        persist()
    }

    func recordSearch(_ query: String) {
        let words = TasteProfile.words(in: query)
        guard !words.isEmpty else { return }
        for word in words {
            adjust(&stored.terms, key: word, delta: 1.5)
        }
        stored.interactions += 1
        persist()
    }

    // MARK: - One-time seed from existing library data

    func seed(from library: LibraryStore) {
        guard !defaults.bool(forKey: Keys.seeded) else { return }
        defaults.set(true, forKey: Keys.seeded)
        for favorite in library.favoriteCreators() {
            recordFollow(CreatorItem(
                id: favorite.id,
                name: favorite.name,
                avatarURL: favorite.avatarURL,
                pageURL: favorite.pageURL,
                sourceID: favorite.sourceID,
                sourceName: favorite.sourceName
            ))
        }
        for saved in library.savedItems(list: .favorites) {
            let item = LibraryStore.decode(saved.itemJSON) ?? LibraryStore.item(from: saved)
            recordLike(item)
        }
        for entry in library.history() {
            recordWatch(LibraryStore.item(from: entry))
        }
        for download in library.downloads() {
            if let item = LibraryStore.decode(download.itemJSON) {
                recordDownload(item)
            }
        }
    }

    // MARK: - Helpers

    private func apply(item: MediaItem, creatorWeight: Double, tagWeight: Double, termWeight: Double, sourceWeight: Double) {
        if let creator = item.creator, !creator.isEmpty {
            adjust(&stored.creators, key: CreatorItem.nameKey(creator), delta: creatorWeight)
        }
        for tag in (item.tags ?? []).prefix(12) {
            let key = tag.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { adjust(&stored.tags, key: key, delta: tagWeight) }
        }
        for word in TasteProfile.words(in: item.title) {
            adjust(&stored.terms, key: word, delta: termWeight)
        }
        adjust(&stored.sources, key: item.sourceID, delta: sourceWeight)
    }

    private func adjust(_ map: inout [String: Double], key: String, delta: Double) {
        guard !key.isEmpty else { return }
        let next = min(max((map[key] ?? 0) + delta, 0), 80)
        if next <= 0.001 {
            map.removeValue(forKey: key)
        } else {
            map[key] = next
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Keys.profile)
        }
        revision += 1
    }
}
