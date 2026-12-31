import Foundation
import SwiftSoup

/// Bunkr adapter: album links, file page resolution (signed CDN path, legacy
/// download API and direct page media) and playback headers.
/// Native Balbums index search stays off, as on Android.
final class BunkrSource: SourceAdapter {
    let id = "bunkr"
    let displayName = "Bunkr"
    let shortLabel = "BUNKR"

    private let config: SourceConfig.Bunkr
    private let global: SourceConfig.GlobalSettings
    private let client: HTTPClient

    init(
        config: SourceConfig.Bunkr,
        global: SourceConfig.GlobalSettings,
        client: HTTPClient = .shared
    ) {
        self.config = config
        self.global = global
        self.client = client
    }

    var isEnabled: Bool {
        global.sourceKillSwitchesEnabled ? config.enabled : true
    }

    var capabilities: SourceCapabilities {
        SourceCapabilities(creatorSearch: false, mediaSearch: false, feeds: false, galleries: false, links: true)
    }

    // MARK: - Helpers

    private var timeout: TimeInterval {
        Double(config.requestTimeoutMs) / 1000.0
    }

    private var origins: [String] {
        (config.pageOrigins + config.fallbackOrigins).map { value in
            value.hasSuffix("/") ? String(value.dropLast()) : value
        }
    }

    private func headers(referer: String? = nil) -> [String: String] {
        var result = config.requestHeaders
        result["User-Agent"] = config.userAgent
        if let referer = referer, !referer.isEmpty {
            result["Referer"] = referer
        } else if !config.refererOverride.isEmpty {
            result["Referer"] = config.refererOverride
        }
        return result
    }

    private func playbackHeaders(referer: String) -> [String: String] {
        var result: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "video/*,image/*,*/*;q=0.8"
        ]
        let ref = config.refererOverride.isEmpty ? referer : config.refererOverride
        if !ref.isEmpty { result["Referer"] = ref }
        return result
    }

    private func originOf(_ raw: String) -> String? {
        guard let url = URL(string: raw), let scheme = url.scheme, let host = url.host else { return nil }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    private func isBunkrLike(_ raw: String) -> Bool {
        guard let host = URL(string: raw)?.host?.lowercased() else { return false }
        if Regex.matches("^(?:[a-z0-9-]+\\.)*bunkr+\\.[a-z0-9-]+$", in: host) { return true }
        for origin in origins {
            if let originHost = URL(string: origin)?.host?.lowercased(), host == originHost || host.hasSuffix("." + originHost) {
                return true
            }
        }
        return config.cdnHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) })
    }

    private func ensureEnabled() throws {
        if !isEnabled { throw SourceError.disabled(displayName) }
    }

    // MARK: - Links and search

    /// Query strings that contain a Bunkr album or file link are resolved as links.
    /// Free-text Bunkr search is not available (Balbums discovery is off).
    func searchMedia(query: String, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = Regex.firstMatch("https?://[^\\s]+", in: trimmed, group: 0), isBunkrLike(link) else {
            return SourcePage.empty()
        }
        return try await fetchLink(link, page: page)
    }

    func fetchLink(_ raw: String, page: Int) async throws -> SourcePage<MediaItem> {
        try ensureEnabled()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let normalized = normalizeURL(trimmed, base: URL(string: config.downloadRoot)), isBunkrLike(normalized) else {
            throw SourceError.parsing("This is not a Bunkr link")
        }
        if let albumID = Regex.firstMatch("/a/([^/?#]+)", in: normalized) {
            return try await fetchAlbum(albumID: albumID, page: max(1, page))
        }
        if let slug = Regex.firstMatch("/(?:f|v|i|d)/([^/?#]+)", in: normalized) {
            let origin = originOf(normalized) ?? origins.first ?? "https://bunkr.cr"
            let pageURL = origin + "/f/" + slug
            let direct = isDirectMediaURL(normalized)
            let kind: MediaKind = isDirectImageURL(normalized) ? .image : .video
            let item = MediaItem(
                title: fileTitle(slug),
                pageURL: pageURL,
                mediaURL: direct ? normalized : nil,
                kind: kind,
                sourceID: id,
                sourceName: displayName
            )
            return SourcePage(items: [item], hasMore: false, nextPage: nil)
        }
        if isDirectMediaURL(normalized) {
            let item = MediaItem(
                title: fileTitle(normalized),
                mediaURL: normalized,
                kind: isDirectVideoURL(normalized) ? .video : .image,
                sourceID: id,
                sourceName: displayName
            )
            return SourcePage(items: [item], hasMore: false, nextPage: nil)
        }
        throw SourceError.parsing("Not a Bunkr album or file link")
    }

    // MARK: - Albums

    private func fetchAlbum(albumID: String, page: Int) async throws -> SourcePage<MediaItem> {
        var lastError: Error = SourceError.notFound
        for origin in origins {
            guard let target = URL(string: origin + "/a/" + albumID + "?page=" + String(page)) else { continue }
            do {
                let result = try await client.fetchText(
                    target,
                    headers: headers(referer: origin + "/"),
                    timeout: timeout,
                    retries: config.retryCount
                )
                let html = result.text
                let finalURL = result.finalURL.absoluteURL
                let originString = originOf(finalURL.absoluteString) ?? origin
                var items = parseAlbumFiles(html: html, origin: originString)
                if items.isEmpty {
                    items = parseAlbumAnchors(html: html, baseURL: finalURL)
                }
                guard !items.isEmpty else {
                    lastError = SourceError.parsing("The album had no readable files")
                    continue
                }
                let hasNext = html.contains("?page=\(page + 1)") || html.contains("page=\(page + 1)") || items.count >= 20
                return SourcePage(items: items, hasMore: hasNext, nextPage: hasNext ? page + 1 : nil)
            } catch let error as SourceError {
                lastError = error
            } catch {
                lastError = SourceError.network(error.localizedDescription)
            }
        }
        throw lastError
    }

    private func parseAlbumFiles(html: String, origin: String) -> [MediaItem] {
        guard let start = html.range(of: "window.albumFiles = [") else { return [] }
        let rest = html[start.upperBound...]
        let end = rest.range(of: "</script>")?.lowerBound ?? rest.endIndex
        let script = String(rest[..<end])
        guard let idRegex = try? NSRegularExpression(pattern: "(?i)\\bid\\s*:\\s*[0-9]+") else { return [] }
        let ns = script as NSString
        let matches = idRegex.matches(in: script, range: NSRange(location: 0, length: ns.length))
        var items: [MediaItem] = []
        var seen = Set<String>()
        for (index, match) in matches.enumerated() {
            let from = match.range.location
            let to = index + 1 < matches.count ? matches[index + 1].range.location : ns.length
            guard to > from else { continue }
            let block = ns.substring(with: NSRange(location: from, length: to - from))
            let slug = jsValue(block, "slug")
            guard !slug.isEmpty else { continue }
            let original = jsValue(block, "original")
            let name = jsValue(block, "name")
            let thumb = jsValue(block, "thumbnail")
            let cdnEndpoint = jsValue(block, "cdnEndpoint")
            let type = jsValue(block, "type").lowercased()
            let ext = jsValue(block, "extension").lowercased()
            let title = !original.isEmpty ? original : (!name.isEmpty ? name : fileTitle(slug))
            let isVideo = isDirectVideoURL(title) || isDirectVideoURL(slug) || isDirectVideoURL("file." + ext)
                || type == "video" || type.hasPrefix("video/")
                || Regex.matches("\\.(?:mkv|ts)$", in: slug)
            let isImage = isDirectImageURL(title) || isDirectImageURL(slug) || isDirectImageURL("file." + ext)
                || type == "image" || type.hasPrefix("image/")
            guard isVideo || isImage else { continue }
            let pageURL = origin + "/f/" + slug
            guard seen.insert(pageURL).inserted else { continue }
            var thumbURL = normalizeURL(thumb, base: URL(string: origin + "/"))
            if thumbURL == nil, !thumb.isEmpty, !cdnEndpoint.isEmpty {
                let base = cdnEndpoint.hasSuffix("/") ? cdnEndpoint : cdnEndpoint + "/"
                thumbURL = normalizeURL(thumb, base: URL(string: base))
            }
            items.append(MediaItem(
                title: title,
                thumbnailURL: thumbURL,
                pageURL: pageURL,
                kind: isVideo ? .video : .image,
                sourceID: id,
                sourceName: displayName
            ))
            if items.count >= 80 { break }
        }
        return items
    }

    private func parseAlbumAnchors(html: String, baseURL: URL) -> [MediaItem] {
        guard let document = HTML.document(html, baseURL: baseURL.absoluteString) else { return [] }
        var items: [MediaItem] = []
        var seen = Set<String>()
        for link in HTML.select(document, "a[href]") {
            let href = HTML.attr(link, "href")
            guard let pageURL = normalizeURL(href, base: baseURL), let slug = Regex.firstMatch("/(?:f|v|i|d)/([^/?#]+)", in: pageURL) else {
                continue
            }
            guard seen.insert(pageURL).inserted else { continue }
            var thumbnail: String?
            if let image = HTML.first(link, "img") {
                for attribute in ["data-src", "src"] {
                    if let resolved = normalizeURL(HTML.attr(image, attribute), base: baseURL) { thumbnail = resolved; break }
                }
            }
            let title = fileTitle(slug)
            let isVideo = isDirectVideoURL(title) || Regex.matches("\\.(?:mp4|m4v|webm|mov|mkv|ts|m3u8|mpd)$", in: title)
            items.append(MediaItem(
                title: title,
                thumbnailURL: thumbnail,
                pageURL: pageURL,
                kind: isVideo ? .video : .image,
                sourceID: id,
                sourceName: displayName
            ))
            if items.count >= 80 { break }
        }
        return items
    }

    // MARK: - Resolution

    func resolveMedia(for item: MediaItem) async throws -> [ResolvedMedia] {
        if let direct = item.mediaURL, isDirectMediaURL(direct) {
            let kind: MediaKind = isDirectVideoURL(direct) ? .video : .image
            let referer = item.pageURL ?? originOf(direct) ?? ""
            return [ResolvedMedia(url: direct, kind: kind, headers: playbackHeaders(referer: referer), referer: referer, label: nil)]
        }
        let detail = try await detail(for: item)
        return detail.media
    }

    func detail(for item: MediaItem) async throws -> SourceDetail {
        try ensureEnabled()
        if let direct = item.mediaURL, isDirectMediaURL(direct) {
            let kind: MediaKind = isDirectVideoURL(direct) ? .video : .image
            let referer = item.pageURL ?? originOf(direct) ?? ""
            let media = ResolvedMedia(url: direct, kind: kind, headers: playbackHeaders(referer: referer), referer: referer, label: nil)
            return SourceDetail(item: item, media: [media], related: [], details: nil)
        }
        guard let rawPage = item.pageURL, let fileSlug = Regex.firstMatch("/(?:f|v|i|d)/([^/?#]+)", in: rawPage) else {
            throw SourceError.notFound
        }
        let pathAndQuery = "/f/" + fileSlug
        var originsToTry = origins
        if let preferred = originOf(rawPage) {
            originsToTry.removeAll { $0 == preferred }
            originsToTry.insert(preferred, at: 0)
        }
        var lastError: Error = SourceError.notFound
        for origin in originsToTry {
            guard let target = URL(string: origin + pathAndQuery) else { continue }
            do {
                let result = try await client.fetchText(
                    target,
                    headers: headers(referer: origin + "/"),
                    timeout: timeout,
                    retries: config.retryCount
                )
                let html = result.text
                let finalURL = result.finalURL.absoluteURL
                let pageString = finalURL.absoluteString
                let pageOrigin = originOf(pageString) ?? origin
                let playHeaders = playbackHeaders(referer: pageString)

                var media: [ResolvedMedia] = []
                var seen = Set<String>()

                func add(_ url: String, kind: MediaKind) {
                    guard seen.insert(url).inserted else { return }
                    media.append(ResolvedMedia(url: url, kind: kind, headers: playHeaders, referer: pageString, label: nil))
                }

                // 1. Signed CDN path (jsCDN + signUrl)
                let jsCDN = Regex.firstMatch("(?is)\\bjsCDN\\s*=\\s*(['\"])(.*?)\\1", in: html, options: [.caseInsensitive, .dotMatchesLineSeparators], group: 2) ?? ""
                let signRaw = Regex.firstMatch("(?is)\\bsignUrl\\s*=\\s*(['\"])(.*?)\\1", in: html, options: [.caseInsensitive, .dotMatchesLineSeparators], group: 2) ?? config.signUrl
                let jsCDNClean = jsCDN.replacingOccurrences(of: "\\/", with: "/")
                if !jsCDNClean.isEmpty, let cdnString = normalizeURL(jsCDNClean, base: finalURL),
                   let cdnURL = URL(string: cdnString),
                   let signed = await signCDN(cdnURL: cdnURL, signURLRaw: signRaw, origin: pageOrigin, referer: pageString) {
                    add(signed, kind: .video)
                }

                // 2. Legacy download API
                if media.isEmpty {
                    let dataID = dataFileID(html)
                    if !dataID.isEmpty {
                        for endpoint in config.apiEndpoints {
                            if let resolved = await legacyDownloadURL(endpoint: endpoint, dataID: dataID, referer: pageString) {
                                add(resolved, kind: .video)
                                break
                            }
                        }
                    }
                }

                // 3. Direct sources in the page
                if let document = HTML.document(html, baseURL: pageString) {
                    let selector = config.selectors.directVideo + "," + config.selectors.directImage
                    for element in HTML.select(document, selector) {
                        for attribute in ["src", "data-src"] {
                            let raw = HTML.attr(element, attribute)
                            guard !raw.isEmpty, !raw.hasPrefix("data:"), let resolved = normalizeURL(raw, base: finalURL), isDirectMediaURL(resolved) else {
                                continue
                            }
                            if resolved.lowercased().contains("maintenance") { continue }
                            add(resolved, kind: isDirectVideoURL(resolved) ? .video : .image)
                        }
                    }
                }

                // 4. Script media URL evidence
                if media.isEmpty {
                    let pattern = "(?i)https?://[^\\s\"'<>]+?\\.(?:mp4|m4v|webm|mov|m3u8|mpd|jpe?g|png|webp|gif)(?:\\?[^\\s\"'<>]*)?"
                    let candidates = Regex.allMatches(pattern, in: html, options: [.caseInsensitive], group: 0)
                    for raw in candidates.prefix(12) {
                        let cleaned = raw.replacingOccurrences(of: "\\/", with: "/")
                        guard let resolved = normalizeURL(cleaned, base: finalURL), isDirectMediaURL(resolved) else { continue }
                        if resolved.lowercased().contains("maintenance") { continue }
                        add(resolved, kind: isDirectVideoURL(resolved) ? .video : .image)
                    }
                }

                guard !media.isEmpty else {
                    lastError = SourceError.parsing("Bunkr did not return a playable media URL")
                    continue
                }

                var updated = item
                let title = firstNonEmpty([metaContent(html, "og:title"), HTML.text(HTML.document(html).flatMap { HTML.first($0, "h1") }), fileTitle(fileSlug)])
                updated.title = title
                updated.kind = media.contains(where: { $0.kind == .video }) ? .video : .image
                if updated.thumbnailURL == nil {
                    let ogImage = metaContent(html, "og:image")
                    updated.thumbnailURL = normalizeURL(ogImage, base: finalURL)
                }
                return SourceDetail(item: updated, media: media, related: [], details: nil)
            } catch let error as SourceError {
                lastError = error
            } catch {
                lastError = SourceError.network(error.localizedDescription)
            }
        }
        throw lastError
    }

    // MARK: - Signing and legacy API

    private func signCDN(cdnURL: URL, signURLRaw: String, origin: String, referer: String) async -> String? {
        let cleaned = signURLRaw.replacingOccurrences(of: "\\/", with: "/")
        guard let signURL = URL(string: cleaned), signURL.scheme?.lowercased() == "https" else { return nil }
        guard isTrustedSignHost(signURL.host?.lowercased() ?? "") else { return nil }
        let path = cdnURL.path
        guard !path.isEmpty, var components = URLComponents(url: signURL, resolvingAgainstBaseURL: false) else { return nil }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "path", value: path))
        components.queryItems = items
        guard let requestURL = components.url else { return nil }
        let signHeaders: [String: String] = [
            "User-Agent": config.userAgent,
            "Accept": "application/json",
            "Origin": origin,
            "Referer": referer
        ]
        do {
            let result = try await client.fetch(
                requestURL,
                headers: signHeaders,
                timeout: Double(config.signTimeoutMs) / 1000.0,
                retries: config.retryCount
            )
            guard let json = result.jsonObject as? [String: Any] else { return nil }
            let token = (json["token"] as? String) ?? ""
            let expiry: String
            if let text = json["ex"] as? String {
                expiry = text
            } else if let number = json["ex"] as? NSNumber {
                expiry = number.stringValue
            } else {
                expiry = ""
            }
            guard !token.isEmpty, !expiry.isEmpty else { return nil }
            return signedMediaURL(cdnURL: cdnURL, token: token, ex: expiry)
        } catch {
            return nil
        }
    }

    private func isTrustedSignHost(_ host: String) -> Bool {
        guard !host.isEmpty else { return false }
        let suffixes = ["cdn.cr", "bunkr.cr", "bunkr.ru", "bunkr.su", "bunkr.site", "bunkr.ph", "bunkr.fi", "bunkrr.su"] + config.cdnHosts
        return suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func signedMediaURL(cdnURL: URL, token: String, ex: String) -> String? {
        guard var components = URLComponents(url: cdnURL, resolvingAgainstBaseURL: false) else { return nil }
        var items = (components.queryItems ?? []).filter { $0.name != "token" && $0.name != "ex" }
        items.append(URLQueryItem(name: "token", value: token))
        items.append(URLQueryItem(name: "ex", value: ex))
        components.queryItems = items
        components.fragment = nil
        return components.url?.absoluteString
    }

    private func legacyDownloadURL(endpoint: String, dataID: String, referer: String) async -> String? {
        guard let url = URL(string: endpoint) else { return nil }
        var requestHeaders = headers(referer: referer)
        requestHeaders["Content-Type"] = "application/json"
        requestHeaders["Accept"] = "application/json"
        let body = "{\"id\":\"\(dataID)\"}".data(using: .utf8)
        do {
            let result = try await client.fetch(url, headers: requestHeaders, method: "POST", body: body, timeout: timeout, retries: 0)
            guard let json = result.jsonObject as? [String: Any] else { return nil }
            if let rawURL = json["url"] as? String, !rawURL.isEmpty {
                if json["encrypted"] as? Bool == true {
                    let timestamp = (json["timestamp"] as? NSNumber)?.doubleValue ?? 0
                    let key = "SECRET_KEY_" + String(Int(timestamp / 3600.0))
                    guard let decrypted = decryptXOR(rawURL, key: key) else { return nil }
                    return normalizeURL(decrypted, base: url)
                }
                return normalizeURL(rawURL, base: url)
            }
            if let mediafiles = json["mediafiles"] as? String, let path = json["path"] as? String,
               !mediafiles.isEmpty, !path.isEmpty {
                let root = config.downloadRoot.hasSuffix("/") ? config.downloadRoot : config.downloadRoot + "/"
                var combined = mediafiles.hasPrefix("/") ? String(mediafiles.dropFirst()) : mediafiles
                let cleanPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
                if !combined.hasSuffix("/") && !cleanPath.isEmpty { combined += "/" }
                combined += cleanPath
                return normalizeURL(root + combined, base: url)
            }
            return nil
        } catch {
            return nil
        }
    }

    private func decryptXOR(_ encrypted: String, key: String) -> String? {
        guard let data = Data(base64Encoded: encrypted, options: [.ignoreUnknownCharacters]) else { return nil }
        let keyBytes = Array(key.utf8)
        guard !keyBytes.isEmpty else { return nil }
        var output = [UInt8]()
        output.reserveCapacity(data.count)
        for (index, byte) in data.enumerated() {
            output.append(byte ^ keyBytes[index % keyBytes.count])
        }
        return String(bytes: output, encoding: .utf8)
    }

    // MARK: - Small parsing helpers

    private func jsValue(_ block: String, _ key: String) -> String {
        let pattern = "(?is)\\b" + NSRegularExpression.escapedPattern(for: key) + "\\s*:\\s*(['\"])(.*?)\\1"
        return Regex.firstMatch(pattern, in: block, options: [.caseInsensitive, .dotMatchesLineSeparators], group: 2) ?? ""
    }

    private func dataFileID(_ html: String) -> String {
        if let document = HTML.document(html) {
            for element in HTML.select(document, "[data-file-id]") {
                let value = HTML.attr(element, "data-file-id")
                if value.range(of: "^[0-9]+$", options: .regularExpression) != nil {
                    return value
                }
            }
        }
        return Regex.firstMatch("data-file-id\\s*=\\s*[\"']?([0-9]+)", in: html) ?? ""
    }

    private func metaContent(_ html: String, _ key: String) -> String {
        guard let document = HTML.document(html) else { return "" }
        let wanted = key.lowercased()
        for meta in HTML.select(document, "meta") {
            let property = HTML.attr(meta, "property").lowercased()
            let name = HTML.attr(meta, "name").lowercased()
            if property == wanted || name == wanted {
                let content = HTML.attr(meta, "content")
                if !content.isEmpty { return content }
            }
        }
        return ""
    }

    private func fileTitle(_ raw: String) -> String {
        let decoded = raw.removingPercentEncoding ?? raw
        return decoded.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private func firstNonEmpty(_ values: [String]) -> String {
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
}
