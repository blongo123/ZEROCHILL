import Foundation
import SwiftSoup

/// Small SwiftSoup and regex helpers shared by source adapters.
enum HTML {
    static func document(_ html: String, baseURL: String = "") -> Document? {
        do {
            return try SwiftSoup.parse(html, baseURL)
        } catch {
            return nil
        }
    }

    static func select(_ root: Element, _ selector: String) -> [Element] {
        do {
            return Array(try root.select(selector))
        } catch {
            return []
        }
    }

    static func select(_ document: Document, _ selector: String) -> [Element] {
        select(document as Element, selector)
    }

    static func first(_ root: Element, _ selector: String) -> Element? {
        do {
            return try root.select(selector).first()
        } catch {
            return nil
        }
    }

    static func text(_ element: Element?) -> String {
        guard let element = element else { return "" }
        return ((try? element.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func attr(_ element: Element?, _ name: String) -> String {
        guard let element = element else { return "" }
        return ((try? element.attr(name)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func hasAttr(_ element: Element, _ name: String) -> Bool {
        element.hasAttr(name)
    }

    static func absURL(_ element: Element?, _ name: String, base: URL?) -> String? {
        guard let element = element else { return nil }
        let raw = attr(element, name)
        if raw.isEmpty { return nil }
        return normalizeURL(raw, base: base)
    }

    static func data(_ element: Element) -> String {
        if let value = try? element.data(), !value.isEmpty {
            return value
        }
        return ((try? element.html()) ?? "")
    }
}

enum Regex {
    static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    static func firstMatch(_ pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive], group: Int = 1) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > group else {
            return nil
        }
        guard let swiftRange = Range(match.range(at: group), in: text) else { return nil }
        return String(text[swiftRange])
    }

    static func allMatches(_ pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive], group: Int = 1) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        let results = regex.matches(in: text, options: [], range: range)
        return results.compactMap { match in
            guard match.numberOfRanges > group, let swiftRange = Range(match.range(at: group), in: text) else {
                return nil
            }
            return String(text[swiftRange])
        }
    }
}

/// Resolves a relative or protocol-relative URL against a base URL.
func normalizeURL(_ raw: String, base: URL?) -> String? {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.isEmpty { return nil }
    if value.hasPrefix("//") {
        return "https:" + value
    }
    if let url = URL(string: value), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
        return url.absoluteString
    }
    if let base = base, let resolved = URL(string: value, relativeTo: base)?.absoluteURL {
        let scheme = resolved.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            return resolved.absoluteString
        }
    }
    return nil
}

func isDirectVideoURL(_ raw: String) -> Bool {
    let lower = raw.lowercased()
    let path = lower.split(separator: "?").first.map(String.init) ?? lower
    return [".mp4", ".webm", ".m4v", ".mov", ".m3u8", ".mpd"].contains { path.hasSuffix($0) }
}

func isDirectImageURL(_ raw: String) -> Bool {
    let lower = raw.lowercased()
    let path = lower.split(separator: "?").first.map(String.init) ?? lower
    return [".jpg", ".jpeg", ".png", ".webp", ".avif", ".gif", ".jfif"].contains { path.hasSuffix($0) }
}

func isDirectMediaURL(_ raw: String) -> Bool {
    isDirectVideoURL(raw) || isDirectImageURL(raw)
}

func host(of raw: String) -> String {
    URL(string: raw)?.host?.lowercased() ?? ""
}
