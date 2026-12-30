import Foundation

/// Public app configuration. No secrets live in the repository; only the public
/// Supabase publishable key is read from AppConfig.plist or the environment.
enum AppConfig {
    private static let plist: [String: Any] = {
        guard let url = Bundle.main.url(forResource: "AppConfig", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = object as? [String: Any] else {
            return [:]
        }
        return dictionary
    }()

    static var supabaseURL: String {
        if let value = plist["SupabaseURL"] as? String, !value.isEmpty { return value }
        if let value = ProcessInfo.processInfo.environment["SUPABASE_URL"], !value.isEmpty { return value }
        return "https://fketutffusxgjxjlckci.supabase.co"
    }

    /// Public publishable ("anon") key for the existing project. Empty until the
    /// owner pastes it into AppConfig.plist or sets SUPABASE_PUBLISHABLE_KEY.
    static var supabasePublishableKey: String {
        if let value = plist["SupabasePublishableKey"] as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return (ProcessInfo.processInfo.environment["SUPABASE_PUBLISHABLE_KEY"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Read-only app-config Edge Function used for remote source overrides.
    static var sourceConfigEndpoint: String {
        if let value = plist["SourceConfigEndpoint"] as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return (ProcessInfo.processInfo.environment["SOURCE_CONFIG_ENDPOINT"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var remoteConfigConfigured: Bool {
        !supabasePublishableKey.isEmpty && !sourceConfigEndpoint.isEmpty
    }

    static var supabaseConfigured: Bool {
        !supabasePublishableKey.isEmpty && URL(string: supabaseURL) != nil
    }

    static var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
