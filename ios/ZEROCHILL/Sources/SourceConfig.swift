import Foundation

struct SourceConfigError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Immutable, validated, data-only source configuration.
/// The same JSON format is used by the bundled defaults and the remote override.
struct SourceConfig: Codable {
    static let supportedSchemaVersion = 1
    static let maxJSONBytes = 256 * 1024
    static let allowedHeaders: Set<String> = [
        "Accept", "Accept-Encoding", "Accept-Language", "Cache-Control", "Pragma", "DNT",
        "Origin", "Sec-Fetch-Dest", "Sec-Fetch-Mode", "Sec-Fetch-Site",
        "Upgrade-Insecure-Requests", "X-Requested-With"
    ]
    static let allowedRouteTokens: Set<String> = [
        "query", "limit", "offset", "slug", "page", "service", "id", "category"
    ]

    var schemaVersion: Int
    var configVersion: Int
    var updatedAt: String
    var global: GlobalSettings
    var sources: Sources

    struct GlobalSettings: Codable {
        var sourceKillSwitchesEnabled: Bool
        var fallbacksEnabled: Bool
    }

    struct Sources: Codable {
        var fapello: Fapello
        var bunkr: Bunkr
        var wikifeet: WikiFeet
        var wikifeetx: WikiFeet
        var kaotic: WebVideo
        var onlyhaven: OnlyHaven
        var baddiehub: BaddieHub
        var pawchive: Pawchive
        var leakgallery: LeakGallery
        var coomerfans: CoomerFans
    }

    struct Fapello: Codable {
        var enabled: Bool
        var baseUrl: String
        var fallbackDomains: [String]
        var userAgent: String
        var requestHeaders: [String: String]
        var ajaxHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var ajaxTimeoutMs: Int
        var retryCount: Int
        var routes: Routes
        var selectors: Selectors
        var patterns: Patterns
        var cdnHosts: [String]

        struct Routes: Codable {
            var search: String
            var creatorMedia: String
            var creatorProfileFirst: String
            var creatorProfilePage: String
            var listingNewFirst: String
            var listingNewPage: String
            var listingHotFirst: String
            var listingHotPage: String
            var listingPopularFirst: String
            var listingPopularPage: String
            var popularVideosFirst: String
            var popularVideosPage: String
        }

        struct Selectors: Codable {
            var creatorLinks: String
            var mediaLinks: String
            var videoSources: String
            var images: String
            var nextPageLinks: String
            var playableVideo: String
            var playableImage: String
        }

        struct Patterns: Codable {
            var postPath: String
            var contentUrl: String
            var scriptMediaUrl: String
        }
    }

    struct Bunkr: Codable {
        var enabled: Bool
        var indexUrl: String
        var pageOrigins: [String]
        var fallbackOrigins: [String]
        var apiEndpoints: [String]
        var signUrl: String
        var downloadRoot: String
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var signTimeoutMs: Int
        var retryCount: Int
        var selectors: Selectors
        var cdnHosts: [String]

        struct Selectors: Codable {
            var albumLinks: String
            var directVideo: String
            var directImage: String
        }
    }

    struct WikiFeet: Codable {
        var enabled: Bool
        var baseUrl: String
        var fallbackDomains: [String]
        var pictureHost: String
        var thumbnailHost: String
        var userAgent: String
        var requestHeaders: [String: String]
        var ajaxHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var ajaxTimeoutMs: Int
        var retryCount: Int
        var searchRoute: String
        var searchSelector: String
    }

    struct WebVideo: Codable {
        var enabled: Bool
        var baseUrl: String
        var fallbackDomains: [String]
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var retryCount: Int
        var routes: Routes
        var selectors: Selectors
        var patterns: Patterns

        struct Routes: Codable {
            var feedFirst: String
            var feedPage: String
        }

        struct Selectors: Codable {
            var cardLinks: String
            var playableVideo: String
        }

        struct Patterns: Codable {
            var pageUrl: String
            var scriptMediaUrl: String
        }
    }

    struct OnlyHaven: Codable {
        var enabled: Bool
        var baseUrl: String
        var fallbackDomains: [String]
        var mediaBaseUrl: String
        var imageBaseUrl: String
        var categoryValues: [String: String]?
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var retryCount: Int
        var routes: Routes
        var selectors: Selectors
        var patterns: Patterns

        struct Routes: Codable {
            var creatorSearch: String
            var creatorSearchApi: String
            var creatorCategoryApi: String?
            var creatorCategorySearchApi: String?
            var creatorPage: String
            var creatorPostsApi: String
        }

        struct Selectors: Codable {
            var creatorLinks: String
            var mediaLinks: String
            var playableVideo: String
            var playableImage: String
        }

        struct Patterns: Codable {
            var creatorUrl: String
            var scriptMediaUrl: String
        }
    }

    struct BaddieHub: Codable {
        var enabled: Bool
        var baseUrl: String
        var fallbackDomains: [String]
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var retryCount: Int
        var routes: Routes
        var selectors: Selectors

        struct Routes: Codable {
            var listingFirst: String
            var listingPage: String
            var categoriesFirst: String
            var categoriesPage: String
            var categoryFirst: String
            var categoryPage: String
        }

        struct Selectors: Codable {
            var categoryLinks: String
            var cardLinks: String
            var playableFrame: String
            var playableVideo: String
        }
    }

    struct Pawchive: Codable {
        var enabled: Bool
        var baseUrl: String
        var apiBaseUrl: String
        var fileBaseUrl: String
        var thumbnailBaseUrl: String
        var userAgent: String
        var requestHeaders: [String: String]
        var requestTimeoutMs: Int
        var retryCount: Int
        var pageSize: Int
        var catalogMaxAgeSeconds: Int
    }

    struct LeakGallery: Codable {
        var enabled: Bool
        var baseUrl: String
        var apiBaseUrl: String
        var cdnBaseUrl: String
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var retryCount: Int
    }

    struct CoomerFans: Codable {
        var enabled: Bool
        var baseUrl: String
        var userAgent: String
        var requestHeaders: [String: String]
        var refererOverride: String
        var requestTimeoutMs: Int
        var retryCount: Int
        var pageSize: Int
    }
}

// MARK: - Loading and validation

extension SourceConfig {
    static func loadBundled(bundle: Bundle = .main) throws -> SourceConfig {
        guard let url = bundle.url(forResource: "source_config_defaults", withExtension: "json") else {
            throw SourceConfigError(message: "Bundled source_config_defaults.json is missing.")
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw SourceConfigError(message: "Bundled source configuration could not be read.")
        }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> SourceConfig {
        guard !data.isEmpty else {
            throw SourceConfigError(message: "Configuration was empty.")
        }
        guard data.count <= maxJSONBytes else {
            throw SourceConfigError(message: "Configuration exceeded 256 KB.")
        }
        let config: SourceConfig
        do {
            config = try JSONDecoder().decode(SourceConfig.self, from: data)
        } catch {
            throw SourceConfigError(message: "Malformed configuration: \(shortDecodeError(error))")
        }
        try config.validate()
        return config
    }

    private static func shortDecodeError(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return "invalid JSON" }
        switch decoding {
        case .keyNotFound(let key, _):
            return "missing field \(key.stringValue)"
        case .typeMismatch(_, let context):
            return "wrong type at \(path(context.codingPath))"
        case .valueNotFound(_, let context):
            return "missing value at \(path(context.codingPath))"
        case .dataCorrupted(let context):
            return "invalid value at \(path(context.codingPath))"
        @unknown default:
            return "invalid JSON"
        }
    }

    private static func path(_ codingPath: [CodingKey]) -> String {
        let parts = codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
        return parts.isEmpty ? "root" : parts.joined(separator: ".")
    }

    func validate() throws {
        guard schemaVersion == Self.supportedSchemaVersion else {
            throw SourceConfigError(message: "Unsupported schemaVersion \(schemaVersion).")
        }
        guard configVersion >= 1 else {
            throw SourceConfigError(message: "configVersion must be positive.")
        }
        guard !updatedAt.isEmpty, updatedAt.count <= 80 else {
            throw SourceConfigError(message: "updatedAt must be an ISO-8601 instant.")
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if formatter.date(from: updatedAt) == nil {
            formatter.formatOptions = [.withInternetDateTime]
            if formatter.date(from: updatedAt) == nil {
                throw SourceConfigError(message: "updatedAt must be an ISO-8601 instant.")
            }
        }

        try Self.validateFapello(sources.fapello)
        try Self.validateBunkr(sources.bunkr)
        try Self.validateWikiFeet(sources.wikifeet, field: "sources.wikifeet")
        try Self.validateWikiFeet(sources.wikifeetx, field: "sources.wikifeetx")
        try Self.validateWebVideo(sources.kaotic, field: "sources.kaotic")
        try Self.validateOnlyHaven(sources.onlyhaven)
        try Self.validateBaddieHub(sources.baddiehub)
        try Self.validatePawchive(sources.pawchive)
        try Self.validateLeakGallery(sources.leakgallery)
        try Self.validateCoomerFans(sources.coomerfans)
    }

    private static func validateFapello(_ value: Fapello) throws {
        let p = "sources.fapello"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUrlList(value.fallbackDomains, "\(p).fallbackDomains")
        try checkHostList(value.cdnHosts, "\(p).cdnHosts")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkHeaders(value.ajaxHeaders, "\(p).ajaxHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkTimeout(value.ajaxTimeoutMs, "\(p).ajaxTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkRoute(value.routes.search, "\(p).routes.search")
        try checkRoute(value.routes.creatorMedia, "\(p).routes.creatorMedia")
        try checkRoute(value.routes.creatorProfileFirst, "\(p).routes.creatorProfileFirst")
        try checkRoute(value.routes.creatorProfilePage, "\(p).routes.creatorProfilePage")
        try checkRoute(value.routes.listingNewFirst, "\(p).routes.listingNewFirst")
        try checkRoute(value.routes.listingNewPage, "\(p).routes.listingNewPage")
        try checkRoute(value.routes.listingHotFirst, "\(p).routes.listingHotFirst")
        try checkRoute(value.routes.listingHotPage, "\(p).routes.listingHotPage")
        try checkRoute(value.routes.listingPopularFirst, "\(p).routes.listingPopularFirst")
        try checkRoute(value.routes.listingPopularPage, "\(p).routes.listingPopularPage")
        try checkRoute(value.routes.popularVideosFirst, "\(p).routes.popularVideosFirst")
        try checkRoute(value.routes.popularVideosPage, "\(p).routes.popularVideosPage")
        try checkSelector(value.selectors.creatorLinks, "\(p).selectors.creatorLinks")
        try checkSelector(value.selectors.mediaLinks, "\(p).selectors.mediaLinks")
        try checkSelector(value.selectors.videoSources, "\(p).selectors.videoSources")
        try checkSelector(value.selectors.images, "\(p).selectors.images")
        try checkSelector(value.selectors.nextPageLinks, "\(p).selectors.nextPageLinks")
        try checkSelector(value.selectors.playableVideo, "\(p).selectors.playableVideo")
        try checkSelector(value.selectors.playableImage, "\(p).selectors.playableImage")
        try checkPattern(value.patterns.postPath, "\(p).patterns.postPath")
        try checkPattern(value.patterns.contentUrl, "\(p).patterns.contentUrl")
        try checkPattern(value.patterns.scriptMediaUrl, "\(p).patterns.scriptMediaUrl")
    }

    private static func validateBunkr(_ value: Bunkr) throws {
        let p = "sources.bunkr"
        try checkHttpsBase(value.indexUrl, "\(p).indexUrl")
        try checkUrlList(value.pageOrigins, "\(p).pageOrigins")
        guard !value.pageOrigins.isEmpty else {
            throw SourceConfigError(message: "\(p).pageOrigins must not be empty.")
        }
        try checkUrlList(value.fallbackOrigins, "\(p).fallbackOrigins")
        guard value.pageOrigins.count + value.fallbackOrigins.count <= 16 else {
            throw SourceConfigError(message: "\(p) origins list was too large.")
        }
        try checkUrlList(value.apiEndpoints, "\(p).apiEndpoints")
        guard !value.apiEndpoints.isEmpty else {
            throw SourceConfigError(message: "\(p).apiEndpoints must not be empty.")
        }
        try checkHttps(value.signUrl, "\(p).signUrl")
        try checkHttpsBase(value.downloadRoot, "\(p).downloadRoot")
        try checkHostList(value.cdnHosts, "\(p).cdnHosts")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkTimeout(value.signTimeoutMs, "\(p).signTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkSelector(value.selectors.albumLinks, "\(p).selectors.albumLinks")
        try checkSelector(value.selectors.directVideo, "\(p).selectors.directVideo")
        try checkSelector(value.selectors.directImage, "\(p).selectors.directImage")
    }

    private static func validateWikiFeet(_ value: WikiFeet, field p: String) throws {
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUrlList(value.fallbackDomains, "\(p).fallbackDomains")
        try checkHost(value.pictureHost, "\(p).pictureHost")
        try checkHost(value.thumbnailHost, "\(p).thumbnailHost")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkHeaders(value.ajaxHeaders, "\(p).ajaxHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkTimeout(value.ajaxTimeoutMs, "\(p).ajaxTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkRoute(value.searchRoute, "\(p).searchRoute")
        try checkSelector(value.searchSelector, "\(p).searchSelector")
    }

    private static func validateWebVideo(_ value: WebVideo, field p: String) throws {
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUrlList(value.fallbackDomains, "\(p).fallbackDomains")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkRoute(value.routes.feedFirst, "\(p).routes.feedFirst")
        try checkRoute(value.routes.feedPage, "\(p).routes.feedPage")
        try checkSelector(value.selectors.cardLinks, "\(p).selectors.cardLinks")
        try checkSelector(value.selectors.playableVideo, "\(p).selectors.playableVideo")
        try checkPattern(value.patterns.pageUrl, "\(p).patterns.pageUrl")
        try checkPattern(value.patterns.scriptMediaUrl, "\(p).patterns.scriptMediaUrl")
    }

    private static func validateOnlyHaven(_ value: OnlyHaven) throws {
        let p = "sources.onlyhaven"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUrlList(value.fallbackDomains, "\(p).fallbackDomains")
        try checkHttpsBase(value.mediaBaseUrl, "\(p).mediaBaseUrl")
        try checkHttpsBase(value.imageBaseUrl, "\(p).imageBaseUrl")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkRoute(value.routes.creatorSearch, "\(p).routes.creatorSearch")
        try checkRoute(value.routes.creatorSearchApi, "\(p).routes.creatorSearchApi")
        if let route = value.routes.creatorCategoryApi {
            try checkRoute(route, "\(p).routes.creatorCategoryApi")
        }
        if let route = value.routes.creatorCategorySearchApi {
            try checkRoute(route, "\(p).routes.creatorCategorySearchApi")
        }
        try checkRoute(value.routes.creatorPage, "\(p).routes.creatorPage")
        try checkRoute(value.routes.creatorPostsApi, "\(p).routes.creatorPostsApi")
        try checkSelector(value.selectors.creatorLinks, "\(p).selectors.creatorLinks")
        try checkSelector(value.selectors.mediaLinks, "\(p).selectors.mediaLinks")
        try checkSelector(value.selectors.playableVideo, "\(p).selectors.playableVideo")
        try checkSelector(value.selectors.playableImage, "\(p).selectors.playableImage")
        try checkPattern(value.patterns.creatorUrl, "\(p).patterns.creatorUrl")
        try checkPattern(value.patterns.scriptMediaUrl, "\(p).patterns.scriptMediaUrl")
        if let categories = value.categoryValues {
            for (_, token) in categories {
                guard token.range(of: "^[a-z_]+$", options: .regularExpression) != nil else {
                    throw SourceConfigError(message: "Invalid OnlyHaven category value.")
                }
            }
        }
    }

    private static func validateBaddieHub(_ value: BaddieHub) throws {
        let p = "sources.baddiehub"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUrlList(value.fallbackDomains, "\(p).fallbackDomains")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        try checkRoute(value.routes.listingFirst, "\(p).routes.listingFirst")
        try checkRoute(value.routes.listingPage, "\(p).routes.listingPage")
        try checkRoute(value.routes.categoriesFirst, "\(p).routes.categoriesFirst")
        try checkRoute(value.routes.categoriesPage, "\(p).routes.categoriesPage")
        try checkRoute(value.routes.categoryFirst, "\(p).routes.categoryFirst")
        try checkRoute(value.routes.categoryPage, "\(p).routes.categoryPage")
        try checkSelector(value.selectors.categoryLinks, "\(p).selectors.categoryLinks")
        try checkSelector(value.selectors.cardLinks, "\(p).selectors.cardLinks")
        try checkSelector(value.selectors.playableFrame, "\(p).selectors.playableFrame")
        try checkSelector(value.selectors.playableVideo, "\(p).selectors.playableVideo")
    }

    private static func validatePawchive(_ value: Pawchive) throws {
        let p = "sources.pawchive"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkHttpsBase(value.apiBaseUrl, "\(p).apiBaseUrl")
        try checkHttpsBase(value.fileBaseUrl, "\(p).fileBaseUrl")
        try checkHttpsBase(value.thumbnailBaseUrl, "\(p).thumbnailBaseUrl")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        guard value.pageSize >= 10, value.pageSize <= 60 else {
            throw SourceConfigError(message: "\(p).pageSize must be between 10 and 60.")
        }
        guard value.catalogMaxAgeSeconds >= 60, value.catalogMaxAgeSeconds <= 86400 else {
            throw SourceConfigError(message: "\(p).catalogMaxAgeSeconds must be between 60 and 86400.")
        }
    }

    private static func validateLeakGallery(_ value: LeakGallery) throws {
        let p = "sources.leakgallery"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkHttpsBase(value.apiBaseUrl, "\(p).apiBaseUrl")
        try checkHttpsBase(value.cdnBaseUrl, "\(p).cdnBaseUrl")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
    }

    private static func validateCoomerFans(_ value: CoomerFans) throws {
        let p = "sources.coomerfans"
        try checkHttpsBase(value.baseUrl, "\(p).baseUrl")
        try checkUserAgent(value.userAgent, "\(p).userAgent")
        try checkHeaders(value.requestHeaders, "\(p).requestHeaders")
        try checkOptionalHttps(value.refererOverride, "\(p).refererOverride")
        try checkTimeout(value.requestTimeoutMs, "\(p).requestTimeoutMs")
        try checkRetry(value.retryCount, "\(p).retryCount")
        guard value.pageSize >= 10, value.pageSize <= 60 else {
            throw SourceConfigError(message: "\(p).pageSize must be between 10 and 60.")
        }
    }

    // MARK: Validation helpers

    private static func checkHttps(_ raw: String, _ field: String) throws {
        guard !raw.isEmpty, raw.count <= 2048 else {
            throw SourceConfigError(message: "\(field) must be a safe HTTPS URL.")
        }
        guard let components = URLComponents(string: raw) else {
            throw SourceConfigError(message: "\(field) must be a valid HTTPS URL.")
        }
        guard components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.fragment == nil else {
            throw SourceConfigError(message: "\(field) must be a safe HTTPS URL.")
        }
    }

    private static func checkHttpsBase(_ raw: String, _ field: String) throws {
        let value = raw.hasSuffix("/") ? raw : raw + "/"
        try checkHttps(value, field)
    }

    private static func checkOptionalHttps(_ raw: String, _ field: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return }
        try checkHttps(trimmed, field)
    }

    private static func checkHost(_ raw: String, _ field: String) throws {
        let value = raw.lowercased()
        let pattern = "^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$"
        guard value.range(of: pattern, options: .regularExpression) != nil else {
            throw SourceConfigError(message: "\(field) must be a hostname.")
        }
    }

    private static func checkUrlList(_ list: [String], _ field: String) throws {
        guard list.count <= 16 else {
            throw SourceConfigError(message: "\(field) list was too large.")
        }
        for item in list {
            try checkHttps(item, field)
        }
    }

    private static func checkHostList(_ list: [String], _ field: String) throws {
        guard list.count <= 16 else {
            throw SourceConfigError(message: "\(field) list was too large.")
        }
        for item in list {
            try checkHost(item, field)
        }
    }

    private static func checkUserAgent(_ value: String, _ field: String) throws {
        guard !value.isEmpty, value.count <= 512 else {
            throw SourceConfigError(message: "\(field) had an invalid length.")
        }
    }

    private static func checkHeaders(_ headers: [String: String], _ field: String) throws {
        guard headers.count <= 16 else {
            throw SourceConfigError(message: "\(field) contained too many headers.")
        }
        for (name, value) in headers {
            guard allowedHeaders.contains(name) else {
                throw SourceConfigError(message: "Unsupported header \(name) in \(field).")
            }
            guard !value.isEmpty, value.count <= 1024,
                  !value.contains("\r"), !value.contains("\n") else {
                throw SourceConfigError(message: "Invalid value for header \(name) in \(field).")
            }
            if name == "Origin" {
                try checkHttps(value, "\(field).Origin")
            }
        }
    }

    private static func checkTimeout(_ value: Int, _ field: String) throws {
        guard value >= 1000, value <= 30000 else {
            throw SourceConfigError(message: "\(field) must be between 1000 and 30000 ms.")
        }
    }

    private static func checkRetry(_ value: Int, _ field: String) throws {
        guard value >= 0, value <= 3 else {
            throw SourceConfigError(message: "\(field) must be between 0 and 3.")
        }
    }

    private static func checkRoute(_ raw: String, _ field: String) throws {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= 300 else {
            throw SourceConfigError(message: "\(field) had an invalid length.")
        }
        guard !value.contains("://"), !value.contains("\\"), !value.contains("..") else {
            throw SourceConfigError(message: "\(field) must be a relative route template.")
        }
        // Every {token} must be a supported token and braces must be balanced.
        var remainder = value
        let tokenPattern = "\\{([a-zA-Z][a-zA-Z0-9]*)\\}"
        guard let regex = try? NSRegularExpression(pattern: tokenPattern) else {
            throw SourceConfigError(message: "\(field) could not be checked.")
        }
        let ns = value as NSString
        let matches = regex.matches(in: value, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard match.numberOfRanges > 1 else { continue }
            let token = ns.substring(with: match.range(at: 1))
            guard allowedRouteTokens.contains(token) else {
                throw SourceConfigError(message: "\(field) contained unsupported token \(token).")
            }
        }
        remainder = regex.stringByReplacingMatches(in: remainder, range: NSRange(location: 0, length: (remainder as NSString).length), withTemplate: "")
        guard !remainder.contains("{"), !remainder.contains("}") else {
            throw SourceConfigError(message: "\(field) contained a malformed token.")
        }
    }

    private static func checkSelector(_ raw: String, _ field: String) throws {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 1000 else {
            throw SourceConfigError(message: "\(field) had an invalid length.")
        }
    }

    private static func checkPattern(_ raw: String, _ field: String) throws {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 1500 else {
            throw SourceConfigError(message: "\(field) had an invalid length.")
        }
        for index in 1...9 where value.contains("\\\(index)") {
            throw SourceConfigError(message: "\(field) contained an unsafe regex construct.")
        }
        guard (try? NSRegularExpression(pattern: value)) != nil else {
            throw SourceConfigError(message: "\(field) contained invalid regex.")
        }
    }
}

// MARK: - Route helpers

extension String {
    /// Percent-encodes a value for use in a route template.
    var urlEncoded: String {
        addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? self
    }
}

/// Fills `{token}` placeholders in a route template.
func fillRoute(_ template: String, _ values: [String: String]) -> String {
    var result = template
    for (key, value) in values {
        result = result.replacingOccurrences(of: "{\(key)}", with: value)
    }
    return result
}
