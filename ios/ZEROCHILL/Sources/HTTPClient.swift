import Foundation

/// Serializes the start of requests to one host so a source is not flooded.
actor HostRateLimiter {
    private let minimumInterval: TimeInterval
    private var nextAllowed = Date.distantPast

    init(minimumInterval: TimeInterval) {
        self.minimumInterval = minimumInterval
    }

    func waitForSlot() async {
        let now = Date()
        let start = max(now, nextAllowed)
        nextAllowed = start.addingTimeInterval(minimumInterval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }
}

struct HTTPResponse {
    let data: Data
    let response: HTTPURLResponse
    let url: URL

    var statusCode: Int { response.statusCode }

    var text: String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin = String(data: data, encoding: .isoLatin1) {
            return latin
        }
        return ""
    }

    var jsonObject: Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
}

/// URLSession wrapper with retries, backoff, per-host rate limiting and timeouts.
final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession
    private let lock = NSLock()
    private var limiters: [String: HostRateLimiter] = [:]

    init(session: URLSession? = nil) {
        if let session = session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieAcceptPolicy = .never
            config.httpShouldSetCookies = false
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    private func limiter(for host: String, minimumInterval: TimeInterval) -> HostRateLimiter {
        lock.lock()
        defer { lock.unlock() }
        if let existing = limiters[host] {
            return existing
        }
        let created = HostRateLimiter(minimumInterval: minimumInterval)
        limiters[host] = created
        return created
    }

    /// Performs a request and returns the raw response. Retries network errors,
    /// HTTP 429, 401/403 and 5xx responses up to `retries` times.
    func fetch(
        _ url: URL,
        headers: [String: String] = [:],
        method: String = "GET",
        body: Data? = nil,
        timeout: TimeInterval = 15,
        retries: Int = 1,
        minimumInterval: TimeInterval = 0.25
    ) async throws -> HTTPResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        let gate = limiter(for: url.host ?? "default", minimumInterval: minimumInterval)
        let attempts = max(1, min(retries, 3) + 1)
        var lastError: SourceError = .network("The request failed.")

        for attempt in 0..<attempts {
            await gate.waitForSlot()
            if Task.isCancelled { throw CancellationError() }
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastError = .network("The server returned an unexpected response.")
                    break
                }
                switch http.statusCode {
                case 200, 304:
                    return HTTPResponse(data: data, response: http, url: http.url ?? url)
                case 404, 410:
                    throw SourceError.notFound
                case 401, 403:
                    // A challenge or refusal will not change by retrying, so fail fast.
                    throw SourceError.blocked("HTTP \(http.statusCode). The source may be blocking this network or region.")
                case 429:
                    lastError = .rateLimited
                case 500...599:
                    lastError = .http(http.statusCode)
                default:
                    throw SourceError.http(http.statusCode)
                }
            } catch let error as SourceError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                    throw CancellationError()
                }
                lastError = .network(error.localizedDescription)
            }
            if attempt < attempts - 1 {
                let backoff = 0.45 * Double(attempt + 1)
                try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
            }
        }
        throw lastError
    }

    /// Fetches text (HTML or JSON) with the same retry and rate-limit rules.
    func fetchText(
        _ url: URL,
        headers: [String: String] = [:],
        timeout: TimeInterval = 15,
        retries: Int = 1,
        minimumInterval: TimeInterval = 0.35
    ) async throws -> (text: String, finalURL: URL) {
        let result = try await fetch(
            url,
            headers: headers,
            timeout: timeout,
            retries: retries,
            minimumInterval: minimumInterval
        )
        return (result.text, result.url)
    }
}
