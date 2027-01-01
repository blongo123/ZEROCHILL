import AVFoundation
import Foundation

/// Reads a video's length from the stream itself when a source does not
/// provide one (for example Pawchive). AVFoundation reads only the file
/// header through HTTP range requests, so the video is not downloaded.
/// Results are cached in memory and on disk by media URL.
actor MediaDurationProbe {
    static let shared = MediaDurationProbe()

    private var cache: [String: Double] = [:]
    private var didLoadDisk = false
    private let maxEntries = 4000
    private let timeoutNanoseconds: UInt64 = 5_000_000_000

    /// Returns the length in seconds for the first video of a post.
    func duration(for post: MediaPost, adapter: SourceAdapter) async -> Double? {
        guard post.hasVideo else { return nil }
        guard let item = post.media.first(where: { $0.isVideoVisual }) ?? post.primaryMedia else { return nil }
        if let known = item.durationSeconds, known > 0 { return known }
        if let known = post.durationSeconds, known > 0 { return known }

        var probedURL = ""
        if let resolved = try? await adapter.resolveMedia(for: item),
           let first = resolved.first(where: { $0.kind == .video }) ?? resolved.first,
           !first.url.isEmpty {
            probedURL = first.url
            var headers = first.headers
            if let referer = first.referer, !referer.isEmpty, headers["Referer"] == nil {
                headers["Referer"] = referer
            }
            if let value = await duration(url: first.url, headers: headers) {
                return value
            }
        }
        if let direct = item.mediaURL, !direct.isEmpty, direct != probedURL {
            var headers = adapter.imageHeaders
            if let referer = item.pageURL, !referer.isEmpty, headers["Referer"] == nil {
                headers["Referer"] = referer
            }
            if let value = await duration(url: direct, headers: headers) {
                return value
            }
        }
        return nil
    }

    func duration(url: String, headers: [String: String]) async -> Double? {
        guard let target = URL(string: url) else { return nil }
        await loadDiskIfNeeded()
        let key = cacheKey(url)
        if let hit = cache[key], hit > 0 { return hit }

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: target)
        } else {
            asset = AVURLAsset(url: target, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        guard let seconds = await Self.loadDuration(asset, timeoutNanoseconds: timeoutNanoseconds) else {
            return nil
        }
        guard seconds.isFinite, seconds > 0.2 else { return nil }
        cache[key] = seconds
        if cache.count > maxEntries {
            cache.removeAll(keepingCapacity: true)
            cache[key] = seconds
        }
        saveDisk()
        return seconds
    }

    private static func loadDuration(_ asset: AVURLAsset, timeoutNanoseconds: UInt64) async -> Double? {
        await withTaskGroup(of: Double?.self) { group in
            group.addTask {
                do {
                    let time = try await asset.load(.duration)
                    let value = time.seconds
                    return value.isFinite && value > 0 ? value : nil
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                return nil
            }
            if let first = await group.next() {
                group.cancelAll()
                return first
            }
            group.cancelAll()
            return nil
        }
    }

    private func cacheKey(_ url: String) -> String {
        let noQuery = url.split(separator: "?").first.map(String.init) ?? url
        return noQuery.split(separator: "#").first.map(String.init) ?? noQuery
    }

    private var diskURL: URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let folder = base?.appendingPathComponent("ZEROCHILL", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("media-durations.json")
    }

    private func loadDiskIfNeeded() async {
        guard !didLoadDisk else { return }
        didLoadDisk = true
        guard let url = diskURL, let data = try? Data(contentsOf: url) else { return }
        if let stored = try? JSONDecoder().decode([String: Double].self, from: data) {
            for (key, value) in stored where value.isFinite && value > 0 {
                if cache[key] == nil { cache[key] = value }
            }
        }
    }

    private func saveDisk() {
        guard let url = diskURL, let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
