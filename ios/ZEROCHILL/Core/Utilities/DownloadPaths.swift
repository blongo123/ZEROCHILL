import Foundation

/// Locations for downloaded media. Files live in Documents/Downloads, which is visible in Files.
enum DownloadPaths {
    static var downloadsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func fileURL(fileName: String) -> URL {
        downloadsDirectory.appendingPathComponent(fileName)
    }

    /// Stable, Files-friendly file name for a downloaded item.
    static func safeFileName(for item: MediaItem, remoteURL: String) -> String {
        let extRaw = URL(string: remoteURL)?.pathExtension.lowercased() ?? ""
        let allowed = CharacterSet.alphanumerics
        let cleanExt = (!extRaw.isEmpty && extRaw.unicodeScalars.allSatisfy { allowed.contains($0) } && extRaw.count <= 5) ? extRaw : "mp4"
        let base = item.shortTitle
            .lowercased()
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let prefix = String(base.prefix(40))
        var hash: UInt64 = 1469598103934665603
        for byte in item.id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        let suffix = String(format: "%08x", UInt(hash & 0xffff_ffff))
        return (prefix.isEmpty ? "zerochill" : prefix) + "-" + suffix + "." + cleanExt
    }
}
