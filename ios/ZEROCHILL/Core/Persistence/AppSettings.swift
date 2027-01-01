import Foundation
import Combine

/// App preferences and onboarding state. Everything is stored in UserDefaults.
final class AppSettings: ObservableObject {
    /// Reads the Wi-Fi only download preference without needing the settings object.
    nonisolated static func wifiOnlyDownloadsEnabled() -> Bool {
        UserDefaults.standard.bool(forKey: "zc.settings.downloadsWifiOnly")
    }

    /// Reads the Smart Cache preference without needing the settings object.
    nonisolated static func smartCacheEnabledPreference() -> Bool {
        UserDefaults.standard.bool(forKey: "zc.settings.smartCacheEnabled")
    }

    /// Reads the Smart Cache batch size without needing the settings object.
    nonisolated static func smartCacheBatchSizePreference() -> Int {
        let batch = UserDefaults.standard.integer(forKey: "zc.settings.smartCacheBatchSize")
        return batch > 0 ? min(max(batch, 4), 30) : 10
    }

    private enum Keys {
        static let ageConfirmed = "zc.settings.ageConfirmed"
        static let ageConfirmedAt = "zc.settings.ageConfirmedAt"
        static let onboardingDone = "zc.settings.onboardingDone"
        static let welcomeSeen = "zc.settings.welcomeSeen"
        static let creatorHiddenSources = "zc.settings.creatorHiddenSources"
        static let gridColumns = "zc.settings.gridColumns"
        static let autoplayFeed = "zc.settings.autoplayFeed"
        static let preloadFeed = "zc.settings.preloadFeed"
        static let gallerySound = "zc.settings.gallerySound"
        static let downloadsWifiOnly = "zc.settings.downloadsWifiOnly"
        static let smartCacheEnabled = "zc.settings.smartCacheEnabled"
        static let smartCacheBatchSize = "zc.settings.smartCacheBatchSize"
        static let activeFeed = "zc.settings.activeFeed"
        static let feedAutoplayMuted = "zc.settings.feedMuted"
        static let hiddenSources = "zc.settings.hiddenSources"
    }

    private let defaults: UserDefaults

    /// True after the user accepts the first-launch 18+ gate.
    @Published var ageConfirmed: Bool {
        didSet { defaults.set(ageConfirmed, forKey: Keys.ageConfirmed) }
    }

    @Published var ageConfirmedAt: Double {
        didSet { defaults.set(ageConfirmedAt, forKey: Keys.ageConfirmedAt) }
    }

    /// True after the onboarding pages are finished.
    @Published var didCompleteOnboarding: Bool {
        didSet { defaults.set(didCompleteOnboarding, forKey: Keys.onboardingDone) }
    }

    /// True after the first tab was tapped on the welcome page.
    @Published var didSeeWelcome: Bool {
        didSet { defaults.set(didSeeWelcome, forKey: Keys.welcomeSeen) }
    }

    /// Sources turned off for one creator only, keyed by creator name key.
    @Published var creatorHiddenSources: [String: [String]] {
        didSet { defaults.set(creatorHiddenSources, forKey: Keys.creatorHiddenSources) }
    }

    /// Gallery grid columns for OnlyFap and Library (2 or 3).
    @Published var gridColumns: Int {
        didSet { defaults.set(gridColumns, forKey: Keys.gridColumns) }
    }

    @Published var autoplayFeed: Bool {
        didSet { defaults.set(autoplayFeed, forKey: Keys.autoplayFeed) }
    }

    @Published var preloadFeed: Bool {
        didSet { defaults.set(preloadFeed, forKey: Keys.preloadFeed) }
    }

    @Published var gallerySound: Bool {
        didSet { defaults.set(gallerySound, forKey: Keys.gallerySound) }
    }

    @Published var downloadsWifiOnly: Bool {
        didSet { defaults.set(downloadsWifiOnly, forKey: Keys.downloadsWifiOnly) }
    }

    /// Smart Cache is opt-in.
    @Published var smartCacheEnabled: Bool {
        didSet { defaults.set(smartCacheEnabled, forKey: Keys.smartCacheEnabled) }
    }

    @Published var smartCacheBatchSize: Int {
        didSet { defaults.set(smartCacheBatchSize, forKey: Keys.smartCacheBatchSize) }
    }

    /// Last selected ShitTok feed id ("chaos", "ladies", "guys", "trans", "groups").
    @Published var activeFeed: String {
        didSet { defaults.set(activeFeed, forKey: Keys.activeFeed) }
    }

    @Published var feedMuted: Bool {
        didSet { defaults.set(feedMuted, forKey: Keys.feedAutoplayMuted) }
    }

    /// Source ids the user turned off everywhere from Settings. The creator
    /// page has its own per-creator list in `creatorHiddenSources`.
    @Published var hiddenSourceIDs: Set<String> {
        didSet { defaults.set(Array(hiddenSourceIDs).sorted(), forKey: Keys.hiddenSources) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ageConfirmed = defaults.bool(forKey: Keys.ageConfirmed)
        ageConfirmedAt = defaults.double(forKey: Keys.ageConfirmedAt)
        didCompleteOnboarding = defaults.bool(forKey: Keys.onboardingDone)
        didSeeWelcome = defaults.bool(forKey: Keys.welcomeSeen)
        let storedCreatorSources = defaults.dictionary(forKey: Keys.creatorHiddenSources) ?? [:]
        creatorHiddenSources = storedCreatorSources.compactMapValues { $0 as? [String] }
        let columns = defaults.integer(forKey: Keys.gridColumns)
        gridColumns = (columns == 2 || columns == 3) ? columns : 2
        autoplayFeed = defaults.object(forKey: Keys.autoplayFeed) as? Bool ?? true
        preloadFeed = defaults.object(forKey: Keys.preloadFeed) as? Bool ?? true
        gallerySound = defaults.object(forKey: Keys.gallerySound) as? Bool ?? true
        downloadsWifiOnly = defaults.bool(forKey: Keys.downloadsWifiOnly)
        smartCacheEnabled = defaults.bool(forKey: Keys.smartCacheEnabled)
        let batch = defaults.integer(forKey: Keys.smartCacheBatchSize)
        smartCacheBatchSize = batch > 0 ? min(max(batch, 4), 30) : 10
        activeFeed = defaults.string(forKey: Keys.activeFeed) ?? FeedKind.chaos.rawValue
        feedMuted = defaults.bool(forKey: Keys.feedAutoplayMuted)
        hiddenSourceIDs = Set(defaults.stringArray(forKey: Keys.hiddenSources) ?? [])
    }

    func isSourceEnabled(_ id: String) -> Bool {
        !hiddenSourceIDs.contains(id)
    }

    /// Turns one source on or off and saves the choice.
    func setSource(_ id: String, enabled: Bool) {
        var next = hiddenSourceIDs
        if enabled {
            next.remove(id)
        } else {
            next.insert(id)
        }
        if next != hiddenSourceIDs {
            hiddenSourceIDs = next
        }
    }

    /// Source ids the user turned off, read without an AppSettings instance.
    static func userHiddenSourceIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Keys.hiddenSources) ?? [])
    }

    /// Stable key for per-creator source choices.
    nonisolated static func creatorKey(for creator: CreatorItem) -> String {
        let key = CreatorItem.nameKey(creator.name)
        return key.isEmpty ? creator.id : key
    }

    /// True when the source is on for this creator's page.
    func isSourceEnabled(_ id: String, forCreator key: String) -> Bool {
        !(creatorHiddenSources[key] ?? []).contains(id)
    }

    /// Turns one source on or off for this creator only.
    func setSource(_ id: String, enabled: Bool, forCreator key: String) {
        var list = creatorHiddenSources[key] ?? []
        if enabled {
            list.removeAll { $0 == id }
        } else if !list.contains(id) {
            list.append(id)
        }
        var next = creatorHiddenSources
        if list.isEmpty {
            next.removeValue(forKey: key)
        } else {
            next[key] = list.sorted()
        }
        if next != creatorHiddenSources {
            creatorHiddenSources = next
        }
    }

    /// Source ids turned off for one creator, read without an AppSettings instance.
    static func userHiddenSourceIDs(forCreator key: String) -> Set<String> {
        let stored = UserDefaults.standard.dictionary(forKey: "zc.settings.creatorHiddenSources") ?? [:]
        guard let list = stored[key] as? [String] else { return [] }
        return Set(list)
    }

    /// Sources with creator or feed browsing that can be switched on and off.
    static let sourceChoices: [SourceChoice] = [
        SourceChoice(id: "pawchive", title: "Pawchive", subtitle: "Creator search, posts and tags"),
        SourceChoice(id: "onlyhaven", title: "OnlyHaven (cum.st)", subtitle: "Creator search, posts and tags"),
        SourceChoice(id: "leakgallery", title: "LeakGallery", subtitle: "Creator search, posts, tags and feeds"),
        SourceChoice(id: "coomerfans", title: "CoomerFans", subtitle: "Creator search and posts")
    ]

    /// Forgets the age gate, onboarding and welcome page, for testing the first launch.
    func resetOnboarding() {
        defaults.removeObject(forKey: Keys.ageConfirmed)
        defaults.removeObject(forKey: Keys.ageConfirmedAt)
        defaults.removeObject(forKey: Keys.onboardingDone)
        defaults.removeObject(forKey: Keys.welcomeSeen)
        ageConfirmed = false
        ageConfirmedAt = 0
        didCompleteOnboarding = false
        didSeeWelcome = false
    }
}

/// One browsing source the user can turn on or off.
struct SourceChoice: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
}

/// The five ShitTok feeds. Raw values are shared with the Android app.
enum FeedKind: String, CaseIterable, Identifiable, Codable {
    case chaos
    case ladies
    case guys
    case trans
    case groups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chaos: return "Chaos"
        case .ladies: return "Straight"
        case .guys: return "Gay"
        case .trans: return "Trans"
        case .groups: return "Groups"
        }
    }

    /// Preference token used by creator categories (same values as Android).
    var categoryToken: String {
        switch self {
        case .chaos: return "all"
        case .ladies: return "women"
        case .guys: return "men"
        case .trans: return "trans_women"
        case .groups: return "groups"
        }
    }

    var symbol: String {
        switch self {
        case .chaos: return "flame.fill"
        case .ladies: return "sparkles"
        case .guys: return "bolt.fill"
        case .trans: return "heart.fill"
        case .groups: return "person.3.fill"
        }
    }
}
