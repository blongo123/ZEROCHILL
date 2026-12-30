import Foundation

struct ResumeEntry: Codable, Hashable {
    var itemID: String
    var seconds: Double
    var duration: Double
    var updatedAt: Double
}

/// Local playback positions. Stored in UserDefaults so resume works before
/// and independent of the SwiftData library.
enum ResumeStore {
    private static let defaults = UserDefaults.standard
    private static let indexKey = "zc.resume.index"
    private static let entryPrefix = "zc.resume.entry."

    private static func key(_ itemID: String) -> String {
        entryPrefix + itemID
    }

    static func save(itemID: String, seconds: Double, duration: Double) {
        guard !itemID.isEmpty, seconds.isFinite, duration.isFinite, duration > 0 else { return }
        if seconds < 5 || seconds > duration - 10 {
            clear(itemID: itemID)
            return
        }
        let entry = ResumeEntry(
            itemID: itemID,
            seconds: seconds,
            duration: duration,
            updatedAt: Date().timeIntervalSince1970
        )
        if let data = try? JSONEncoder().encode(entry) {
            defaults.set(data, forKey: key(itemID))
        }
        var index = defaults.stringArray(forKey: indexKey) ?? []
        index.removeAll { $0 == itemID }
        index.insert(itemID, at: 0)
        if index.count > 400 {
            index = Array(index.prefix(400))
        }
        defaults.set(index, forKey: indexKey)
    }

    static func entry(for itemID: String) -> ResumeEntry? {
        guard let data = defaults.data(forKey: key(itemID)) else { return nil }
        return try? JSONDecoder().decode(ResumeEntry.self, from: data)
    }

    /// Saved position in seconds when it is worth resuming (at least 5 seconds in).
    static func seconds(for itemID: String) -> Double? {
        guard let entry = entry(for: itemID), entry.seconds >= 5 else { return nil }
        return entry.seconds
    }

    static func clear(itemID: String) {
        defaults.removeObject(forKey: key(itemID))
        var index = defaults.stringArray(forKey: indexKey) ?? []
        index.removeAll { $0 == itemID }
        defaults.set(index, forKey: indexKey)
    }

    static func clearAll() {
        let index = defaults.stringArray(forKey: indexKey) ?? []
        for id in index {
            defaults.removeObject(forKey: key(id))
        }
        defaults.removeObject(forKey: indexKey)
    }

    static func recent(limit: Int = 50) -> [ResumeEntry] {
        let index = defaults.stringArray(forKey: indexKey) ?? []
        var result: [ResumeEntry] = []
        for id in index.prefix(limit) {
            if let entry = entry(for: id) {
                result.append(entry)
            }
        }
        return result
    }
}
