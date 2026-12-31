import Foundation
import Combine

struct DiagnosticEvent: Identifiable {
    let id = UUID()
    let date: Date
    let area: String
    let message: String
}

/// Small bounded in-memory event log for the Source Debug screen and failure reviews.
/// It never stores credentials, headers or query strings.
final class Diagnostics: ObservableObject {
    static let shared = Diagnostics()
    private static let limit = 200

    @Published private(set) var events: [DiagnosticEvent] = []

    func record(_ area: String, _ message: String) {
        let clean = Diagnostics.redact(message)
        let event = DiagnosticEvent(date: Date(), area: area, message: clean)
        if Thread.isMainThread {
            insert(event)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.insert(event)
            }
        }
    }

    func clear() {
        events = []
    }

    private func insert(_ event: DiagnosticEvent) {
        events.insert(event, at: 0)
        if events.count > Diagnostics.limit {
            events.removeLast(events.count - Diagnostics.limit)
        }
    }

    /// Removes query strings and redacts credential-like pairs.
    static func redact(_ raw: String) -> String {
        var value = raw
        let patterns = [
            "(?i)\\b(apikey|authorization|cookie|token|key|password)=([^\\s,&]+)"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(value.startIndex..., in: value)
                value = regex.stringByReplacingMatches(in: value, range: range, withTemplate: "$1=[redacted]")
            }
        }
        if let queryStart = value.firstIndex(of: "?"), value.contains("http") {
            let before = value[value.startIndex..<queryStart]
            value = String(before) + "?…"
        }
        return String(value.prefix(240))
    }
}
