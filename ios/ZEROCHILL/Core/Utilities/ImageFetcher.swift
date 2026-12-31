import UIKit

/// Loads images that may need playback headers (for example a Referer) into memory.
enum ImageFetcher {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 400
        return cache
    }()

    static func cached(url: String) -> UIImage? {
        cache.object(forKey: url as NSString)
    }

    static func load(url: String, headers: [String: String]) async -> UIImage? {
        if let hit = cached(url: url) { return hit }
        guard let target = URL(string: url) else { return nil }
        var request = URLRequest(url: target, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let image = UIImage(data: data) else {
                return nil
            }
            cache.setObject(image, forKey: url as NSString)
            return image
        } catch {
            return nil
        }
    }
}
