import Foundation

/// Text, tag and date helpers shared by every source adapter that builds posts.
enum PostText {
    /// Converts post HTML (Pawchive content and others) into readable plain text.
    /// Web links in the HTML (`<a href="...">label</a>`) become `[label](url)`.
    /// The post page shows `label` as tappable text, like the source website.
    static func plain(fromHTML raw: String, baseURL: String? = nil) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if !trimmed.contains("<") { return decodeEntities(trimmed) }
        var text = raw
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        text = text.replacingOccurrences(of: "(?is)<script[^>]*>.*?</script>", with: "", options: options)
        text = text.replacingOccurrences(of: "(?is)<style[^>]*>.*?</style>", with: "", options: options)
        text = replacingAnchors(in: text, baseURL: baseURL)
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: options)
        text = text.replacingOccurrences(of: "(?i)</p\\s*>", with: "\n\n", options: options)
        text = text.replacingOccurrences(of: "(?i)</(div|h[1-6]|blockquote|section)\\s*>", with: "\n", options: options)
        text = text.replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: options)
        text = text.replacingOccurrences(of: "(?i)</li\\s*>", with: "\n", options: options)
        text = text.replacingOccurrences(of: "(?is)<[^>]+>", with: "", options: options)
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines).map { line -> String in
            line.replacingOccurrences(of: "[\\t ]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        var joined = lines.joined(separator: "\n")
        joined = joined.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Replaces every `<a href="...">label</a>` with `[label](url)`. Anchors
    /// with a non-web or missing link keep only their label text.
    private static func replacingAnchors(in raw: String, baseURL: String?) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?is)<a\\b([^>]*)>(.*?)</a\\s*>") else { return raw }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return raw }
        let base = baseURL.flatMap { URL(string: $0) }
        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let attrs = ns.substring(with: match.range(at: 1))
            let inner = ns.substring(with: match.range(at: 2))
            output += anchorText(attrs: attrs, inner: inner, base: base)
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    private static func anchorText(attrs: String, inner: String, base: URL?) -> String {
        var label = inner
        label = label.replacingOccurrences(of: "(?i)<br\\s*/?>", with: " ", options: .regularExpression)
        label = label.replacingOccurrences(of: "(?s)<[^>]+>", with: "", options: .regularExpression)
        label = decodeEntities(label)
        label = label.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let href = decodeEntities(attribute("href", in: attrs))
        guard let url = normalizeURL(href, base: base) else { return label }
        if label.isEmpty {
            let hasImage = inner.range(of: "(?i)<img\\b", options: .regularExpression) != nil
            return hasImage ? "" : url
        }
        let escaped = label
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        return "[" + escaped + "](" + url + ")"
    }

    private static func attribute(_ name: String, in attrs: String) -> String {
        let pattern = "(?i)(?:^|\\s)" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)) else { return "" }
        for group in 1...3 where group < match.numberOfRanges {
            let range = match.range(at: group)
            if range.location != NSNotFound {
                return ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    /// One piece of post text. A segment with a URL came from a `[label](url)`
    /// web link and is shown as tappable `label` text.
    struct Segment {
        let text: String
        let url: URL?
    }

    /// Splits stored post text into display text and markdown web links.
    static func segments(from raw: String) -> [Segment] {
        let ns = raw as NSString
        let length = ns.length
        var result: [Segment] = []
        var plainStart = 0
        var index = 0
        while index < length {
            if ns.character(at: index) == 0x5B, let link = markdownLink(in: ns, at: index) {
                if index > plainStart {
                    result.append(Segment(
                        text: ns.substring(with: NSRange(location: plainStart, length: index - plainStart)),
                        url: nil
                    ))
                }
                result.append(Segment(text: link.label, url: link.url))
                index = link.end
                plainStart = index
                continue
            }
            index += 1
        }
        if plainStart < length {
            result.append(Segment(text: ns.substring(from: plainStart), url: nil))
        }
        if result.isEmpty {
            result.append(Segment(text: raw, url: nil))
        }
        return result
    }

    /// Text for compact places (post cards, titles): markdown links show only
    /// their label, not the URL.
    static func displayText(_ raw: String) -> String {
        segments(from: raw).map(\.text).joined()
    }

    private static func markdownLink(in ns: NSString, at start: Int) -> (label: String, url: URL?, end: Int)? {
        let length = ns.length
        guard start < length, ns.character(at: start) == 0x5B else { return nil }
        var label = ""
        var index = start + 1
        var closed = false
        while index < length {
            let ch = ns.character(at: index)
            if ch == 0x5C, index + 1 < length {
                let next = ns.substring(with: NSRange(location: index + 1, length: 1))
                if next == "\\" || next == "[" || next == "]" {
                    label += next
                } else {
                    label += "\\" + next
                }
                index += 2
                continue
            }
            if ch == 0x5D {
                closed = true
                break
            }
            if ch == 0x0A || ch == 0x0D || ch == 0x5B { return nil }
            label += ns.substring(with: NSRange(location: index, length: 1))
            index += 1
        }
        guard closed, index + 1 < length, ns.character(at: index + 1) == 0x28 else { return nil }
        var cursor = index + 2
        let urlStart = cursor
        var depth = 1
        while cursor < length {
            let ch = ns.character(at: cursor)
            if ch == 0x0A || ch == 0x0D { return nil }
            if ch == 0x28 { depth += 1 }
            if ch == 0x29 {
                depth -= 1
                if depth == 0 { break }
            }
            cursor += 1
        }
        guard depth == 0, cursor < length else { return nil }
        let rawURL = decodeEntities(ns.substring(with: NSRange(location: urlStart, length: cursor - urlStart)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let labelText = decodeEntities(label).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !labelText.isEmpty, !rawURL.isEmpty else { return nil }
        let end = cursor + 1
        let lower = rawURL.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"),
           let url = URL(string: rawURL),
           let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
           url.host != nil {
            return (labelText, url, end)
        }
        return (labelText, nil, end)
    }

    static func decodeEntities(_ raw: String) -> String {
        var value = raw
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&hellip;", "…"), ("&mdash;", "—"), ("&ndash;", "–"),
            ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"),
            ("&copy;", "©"), ("&trade;", "™")
        ]
        for pass in 0..<2 {
            for (entity, replacement) in named {
                value = value.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
            }
            value = decodeNumericEntities(value)
            if pass == 1 { break }
        }
        return value
    }

    private static func decodeNumericEntities(_ raw: String) -> String {
        guard raw.contains("&#") else { return raw }
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]{1,7});") else { return raw }
        let mutable = NSMutableString(string: raw)
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: mutable.length))
        for match in matches.reversed() where match.numberOfRanges > 1 {
            let body = mutable.substring(with: match.range(at: 1))
            let scalars: UInt32?
            if body.hasPrefix("x") || body.hasPrefix("X") {
                scalars = UInt32(body.dropFirst(), radix: 16)
            } else {
                scalars = UInt32(body, radix: 10)
            }
            guard let code = scalars, let scalar = Unicode.Scalar(code) else { continue }
            mutable.replaceCharacters(in: match.range, with: String(Character(scalar)))
        }
        return mutable as String
    }

    /// Hashtags such as "#belly" in captions and titles. Returned without the #.
    static func hashtags(in text: String) -> [String] {
        guard text.contains("#") else { return [] }
        let found = Regex.allMatches("#([\\p{L}\\p{N}_]{2,48})", in: text, options: [.caseInsensitive], group: 1)
        return normalizedTags(found)
    }

    static func tagKey(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("#") { value.removeFirst() }
        return value.lowercased()
    }

    /// Lowercased letters and digits only, used to compare names and captions.
    static func matchKey(_ raw: String) -> String {
        raw.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }.map { String($0) }.joined()
    }

    /// Parses counts like "1,234", "12.5K" or "3M" into a whole number.
    static func compactIntValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        guard let raw = value as? String else { return nil }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: ",", with: "")
        var multiplier = 1.0
        if text.hasSuffix("k") {
            multiplier = 1_000
            text.removeLast()
        } else if text.hasSuffix("m") {
            multiplier = 1_000_000
            text.removeLast()
        } else if text.hasSuffix("b") {
            multiplier = 1_000_000_000
            text.removeLast()
        }
        let numberText = text.split(whereSeparator: { !($0.isNumber || $0 == ".") }).first.map(String.init) ?? ""
        guard let parsed = Double(numberText) else { return nil }
        return Int((parsed * multiplier).rounded())
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in raw {
            var value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            while value.hasPrefix("#") { value.removeFirst() }
            value = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            guard !value.isEmpty, value.count <= 60 else { continue }
            let key = value.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(value)
            if result.count >= 120 { break }
        }
        return result
    }

    /// Parses tags from a Postgres text array ("{a,\"b c\"}"), a JSON array or text.
    static func parseTags(_ value: Any?) -> [String] {
        if let list = value as? [Any] {
            return normalizedTags(list.compactMap { $0 as? String })
        }
        if let list = value as? [String] {
            return normalizedTags(list)
        }
        guard let text = value as? String else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "null" || trimmed == "{}" || trimmed == "[]" { return [] }
        if trimmed.hasPrefix("["), let data = trimmed.data(using: .utf8),
           let array = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            return normalizedTags(array.compactMap { $0 as? String })
        }
        var body = trimmed
        if body.hasPrefix("{") && body.hasSuffix("}") {
            body = String(body.dropFirst().dropLast())
        }
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for character in body {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                escaped = true
                continue
            }
            if character == "\"" {
                inQuotes.toggle()
                continue
            }
            if character == "," && !inQuotes {
                parts.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        parts.append(current)
        return normalizedTags(parts)
    }

    static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String {
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
            return Int(cleaned)
        }
        return nil
    }

    static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    /// Parses ISO-8601 text, unix seconds/milliseconds or common date strings to unix seconds.
    static func parseDate(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            let seconds = number.doubleValue
            guard seconds > 0 else { return nil }
            return seconds > 1_000_000_000_000 ? seconds / 1000.0 : seconds
        }
        guard let raw = value as? String else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let number = Double(text) {
            guard number > 0 else { return nil }
            return number > 1_000_000_000_000 ? number / 1000.0 : number
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date.timeIntervalSince1970 }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date.timeIntervalSince1970 }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "MMMM d, yyyy",
            "MMM d, yyyy",
            "d MMMM yyyy",
            "MM/dd/yyyy"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date.timeIntervalSince1970 }
        }
        // "Added 2026-12-31 09:00:00" or "12/31/2026 09:00"
        let datePart = text.replacingOccurrences(of: "Added", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ").prefix(2).joined(separator: " ")
        if datePart != text {
            for format in formats {
                formatter.dateFormat = format
                if let date = formatter.date(from: datePart) { return date.timeIntervalSince1970 }
            }
        }
        return nil
    }

    static func dateString(_ timestamp: Double) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMMM d, yyyy"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp))
    }

    static func dateTimeString(_ timestamp: Double) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMMM d, yyyy HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp))
    }

    static func durationString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func aspectRatioLabel(_ ratio: Double?) -> String? {
        guard let ratio = ratio, ratio.isFinite, ratio > 0.2, ratio < 5 else { return nil }
        let orientation: String
        if ratio > 1.15 { orientation = "Landscape" }
        else if ratio < 0.87 { orientation = "Portrait" }
        else { orientation = "Square" }
        let known: [(Double, String)] = [
            (16.0 / 9.0, "16:9"), (9.0 / 16.0, "9:16"), (4.0 / 3.0, "4:3"), (3.0 / 4.0, "3:4"),
            (1.0, "1:1"), (3.0 / 2.0, "3:2"), (2.0 / 3.0, "2:3"), (21.0 / 9.0, "21:9")
        ]
        var ratioText = String(format: "%.2g:1", ratio)
        for (value, label) in known where abs(ratio - value) < 0.06 {
            ratioText = label
            break
        }
        return ratioText + " · " + orientation
    }

    static func isAudioURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        return [".mp3", ".m4a", ".wav", ".aac", ".ogg", ".opus", ".flac"].contains { path.hasSuffix($0) }
    }
}

/// Client-side filtering and sorting that works for every source.
enum PostQuery {
    static func apply(_ posts: [MediaPost], request: PostRequest, serverTagsHandled: Bool = false) -> [MediaPost] {
        let filtered = posts.filter { matches($0, request: request, serverTagsHandled: serverTagsHandled) }
        return sort(filtered, by: request.sort)
    }

    static func matches(_ post: MediaPost, request: PostRequest, serverTagsHandled: Bool) -> Bool {
        guard post.matches(type: request.type) else { return false }
        let query = request.normalizedQuery
        if !query.isEmpty {
            let haystack = (post.title + " " + post.text + " " + post.allTags.joined(separator: " ")).lowercased()
            if request.exactMatch {
                if !haystack.contains(query.lowercased()) { return false }
            } else {
                let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if !tokens.isEmpty, !tokens.allSatisfy({ haystack.contains($0) }) { return false }
            }
        }
        if request.hasDurationFilter {
            guard let duration = post.durationSeconds, duration > 0 else { return false }
            if let min = request.minDuration, min > 0, duration < min { return false }
            if let max = request.maxDuration, max > 0, max < 7200, duration > max { return false }
        }
        if let tag = request.tag, !PostText.tagKey(tag).isEmpty, !serverTagsHandled {
            let wanted = PostText.tagKey(tag)
            if !post.allTags.contains(where: { PostText.tagKey($0) == wanted }) { return false }
        }
        return true
    }

    static func sort(_ posts: [MediaPost], by order: PostSortOrder) -> [MediaPost] {
        switch order {
        case .bestMatch, .mostRecent:
            return posts.sorted { lhs, rhs in
                let l = lhs.publishedAt ?? lhs.addedAt ?? 0
                let r = rhs.publishedAt ?? rhs.addedAt ?? 0
                if l != r { return l > r }
                return lhs.id < rhs.id
            }
        case .oldest:
            return posts.sorted { lhs, rhs in
                let l = lhs.publishedAt ?? lhs.addedAt ?? Double.greatestFiniteMagnitude
                let r = rhs.publishedAt ?? rhs.addedAt ?? Double.greatestFiniteMagnitude
                if l != r { return l < r }
                return lhs.id < rhs.id
            }
        case .importDate:
            return posts.sorted { lhs, rhs in
                let l = lhs.addedAt ?? lhs.publishedAt ?? 0
                let r = rhs.addedAt ?? rhs.publishedAt ?? 0
                if l != r { return l > r }
                return lhs.id < rhs.id
            }
        case .popular:
            return posts.sorted { lhs, rhs in
                let l = lhs.popularity ?? -1
                let r = rhs.popularity ?? -1
                if l != r { return l > r }
                let ld = lhs.publishedAt ?? lhs.addedAt ?? 0
                let rd = rhs.publishedAt ?? rhs.addedAt ?? 0
                if ld != rd { return ld > rd }
                return lhs.id < rhs.id
            }
        case .attachments:
            return posts.sorted { lhs, rhs in
                if lhs.mediaCount != rhs.mediaCount { return lhs.mediaCount > rhs.mediaCount }
                let l = lhs.publishedAt ?? lhs.addedAt ?? 0
                let r = rhs.publishedAt ?? rhs.addedAt ?? 0
                if l != r { return l > r }
                return lhs.id < rhs.id
            }
        case .duration:
            return posts.sorted { lhs, rhs in
                let l = lhs.durationSeconds ?? -1
                let r = rhs.durationSeconds ?? -1
                if l != r { return l > r }
                return lhs.id < rhs.id
            }
        }
    }
}

/// Groups flat media items into posts. Used as a fallback by sources without
/// a post-level API and for existing Spotlight/Library results.
enum PostGrouping {
    static func group(_ items: [MediaItem]) -> [MediaPost] {
        var order: [String] = []
        var buckets: [String: [MediaItem]] = [:]
        for item in items {
            let key = item.postID ?? item.pageURL ?? item.id
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            if !(buckets[key]?.contains(where: { $0.id == item.id }) ?? false) {
                buckets[key]?.append(item)
            }
        }
        return order.compactMap { key in
            guard let media = buckets[key], let first = media.first else { return nil }
            let text = first.postText ?? ""
            let tags = PostText.normalizedTags((first.tags ?? []) + PostText.hashtags(in: first.title + " " + PostText.displayText(text)))
            var duration: Double?
            for item in media {
                if let value = item.durationSeconds, value > (duration ?? 0) { duration = value }
            }
            return MediaPost(
                id: first.postID ?? "post|\(first.sourceID)|\(key)",
                sourceID: first.sourceID,
                sourceName: first.sourceName,
                creator: first.creator,
                creatorID: first.creatorID,
                title: first.title,
                text: text,
                pageURL: first.pageURL,
                publishedAt: first.publishedAt,
                addedAt: first.addedAt,
                tags: tags,
                media: media,
                durationSeconds: duration,
                popularity: first.popularity
            )
        }
    }
}
