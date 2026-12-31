import UIKit

/// Loads images that may need playback headers (for example a Referer) into memory.
/// When the caller passes no headers, a sensible User-Agent and Referer are chosen
/// from the image host so thumbnails load from every source. A denied request is
/// retried once without the Referer (some CDNs reject a mismatched Referer).
enum ImageFetcher {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 600
        return cache
    }()

    private static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    static func cacheKey(url: String, headers: [String: String] = [:]) -> String {
        guard !headers.isEmpty else { return url }
        let part = headers
            .map { "\($0.key.lowercased())=\($0.value)" }
            .sorted()
            .joined(separator: "&")
        return url + "|" + part
    }

    static func cached(url: String, headers: [String: String] = [:]) -> UIImage? {
        cache.object(forKey: cacheKey(url: url, headers: headers) as NSString)
    }

    /// Default headers that make thumbnails work on each source's image hosts.
    static func defaultHeaders(for url: URL) -> [String: String] {
        let host = (url.host ?? "").lowercased()
        var headers: [String: String] = [
            "User-Agent": mobileUA,
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
        ]
        if host.contains("cum.st") {
            headers["Referer"] = "https://cum.st/"
        } else if host.contains("pawchive") {
            headers["Referer"] = "https://pawchive.pw/"
        } else if host.contains("leakgallery") {
            headers["Referer"] = "https://leakgallery.com/"
        } else if host.contains("coomerfans") || host.contains("istorage") {
            headers["Referer"] = "https://coomerfans.com/"
        }
        return headers
    }

    static func load(url: String, headers: [String: String]) async -> UIImage? {
        let key = cacheKey(url: url, headers: headers)
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard let target = URL(string: url) else { return nil }
        let merged = defaultHeaders(for: target).merging(headers) { _, new in new }

        for attempt in 0..<2 {
            if Task.isCancelled { return nil }
            var requestHeaders = merged
            if attempt == 1 {
                // Retry with host defaults only: drops a wrong Referer but keeps UA/Accept.
                requestHeaders = defaultHeaders(for: target)
                if !headers.isEmpty {
                    requestHeaders.merge(headers) { _, new in new }
                }
                requestHeaders.removeValue(forKey: "Referer")
            }
            var request = URLRequest(url: target, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 15)
            for (name, value) in requestHeaders {
                request.setValue(value, forHTTPHeaderField: name)
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if Task.isCancelled { return nil }
                guard let http = response as? HTTPURLResponse else { continue }
                if (200...299).contains(http.statusCode), let image = UIImage(data: data) {
                    cache.setObject(image, forKey: key as NSString)
                    return image
                }
                // 401/403/404 and similar are worth one retry without the Referer.
                if http.statusCode < 500 && http.statusCode != 429 {
                    continue
                }
                return nil
            } catch {
                if Task.isCancelled { return nil }
                let code = (error as NSError).code
                if code == NSURLErrorCancelled { return nil }
                continue
            }
        }
        return nil
    }
}
