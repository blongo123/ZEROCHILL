import Foundation
import Combine

/// Loads the source configuration in this order:
/// 1. Bundled `source_config_defaults.json`.
/// 2. A newer validated local cache (previous remote override).
/// 3. A remote override in the same JSON format from the app-config endpoint,
///    checked at most once every 2 hours and only activated when it validates
///    and has a newer `configVersion`.
@MainActor
final class SourceConfigStore: ObservableObject {
    static let shared = SourceConfigStore()

    @Published private(set) var config: SourceConfig?
    @Published private(set) var origin: String = "none"
    @Published private(set) var loadError: String?
    @Published private(set) var lastRefreshError: String?
    @Published private(set) var lastRefreshAttempt: Date?
    @Published private(set) var refreshCount = 0

    private let defaults: UserDefaults
    private let client: HTTPClient
    private let cacheURL: URL
    private let lastAttemptKey = "zc.sourceConfig.lastAttempt"
    private static let refreshInterval: TimeInterval = 2 * 60 * 60

    init(defaults: UserDefaults = .standard, client: HTTPClient = .shared, directory: URL? = nil) {
        self.defaults = defaults
        self.client = client
        let base = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("ZEROCHILL", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.cacheURL = folder.appendingPathComponent("source-config-cache.json")
        let stamp = defaults.double(forKey: lastAttemptKey)
        self.lastRefreshAttempt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        loadInitial()
    }

    private func loadInitial() {
        var active: SourceConfig?
        var activeOrigin = "none"
        do {
            active = try SourceConfig.loadBundled()
            activeOrigin = "bundled"
        } catch {
            loadError = error.localizedDescription
            Diagnostics.shared.record("config", "Bundled config failed: \(error.localizedDescription)")
        }
        if let data = try? Data(contentsOf: cacheURL), let cached = try? SourceConfig.parse(data) {
            if let current = active {
                if cached.configVersion > current.configVersion {
                    active = cached
                    activeOrigin = "cached"
                }
            } else {
                active = cached
                activeOrigin = "cached"
            }
        }
        config = active
        origin = activeOrigin
        if let active = active {
            Diagnostics.shared.record("config", "Active config v\(active.configVersion) from \(activeOrigin)")
        }
    }

    var needsRefresh: Bool {
        guard let last = lastRefreshAttempt else { return true }
        return Date().timeIntervalSince(last) >= Self.refreshInterval
    }

    /// Fetches the remote override when the public key and endpoint are configured.
    /// Returns true when the active configuration is current.
    func refreshIfNeeded(force: Bool = false) async -> Bool {
        if !force && !needsRefresh { return true }
        let endpoint = AppConfig.sourceConfigEndpoint
        let key = AppConfig.supabasePublishableKey
        guard !endpoint.isEmpty, let url = URL(string: endpoint) else {
            lastRefreshError = "Remote override endpoint is not configured."
            return false
        }
        guard !key.isEmpty else {
            lastRefreshError = "Remote override is off: add the public Supabase publishable key to AppConfig.plist."
            return false
        }
        var headers: [String: String] = [
            "Accept": "application/json",
            "apikey": key,
            "Cache-Control": "no-cache, no-store",
            "Pragma": "no-cache"
        ]
        if let current = config {
            headers["If-None-Match"] = "\"\(current.configVersion)\""
        }
        let now = Date()
        markAttempt(now)
        do {
            let result = try await client.fetch(url, headers: headers, timeout: 12, retries: 1, minimumInterval: 0)
            if result.statusCode == 304 {
                lastRefreshError = nil
                refreshCount += 1
                Diagnostics.shared.record("config", "Remote override: not modified (v\(config?.configVersion ?? 0))")
                return true
            }
            let candidate = try SourceConfig.parse(result.data)
            if let current = config, candidate.configVersion <= current.configVersion {
                lastRefreshError = nil
                Diagnostics.shared.record("config", "Remote override v\(candidate.configVersion) is not newer; kept v\(current.configVersion)")
                return true
            }
            try? result.data.write(to: cacheURL, options: .atomic)
            config = candidate
            origin = "remote"
            loadError = nil
            lastRefreshError = nil
            refreshCount += 1
            Diagnostics.shared.record("config", "Activated remote config v\(candidate.configVersion)")
            return true
        } catch {
            lastRefreshError = error.localizedDescription
            Diagnostics.shared.record("config", "Remote refresh failed: \(error.localizedDescription)")
            return false
        }
    }

    private func markAttempt(_ date: Date) {
        lastRefreshAttempt = date
        defaults.set(date.timeIntervalSince1970, forKey: lastAttemptKey)
    }
}
