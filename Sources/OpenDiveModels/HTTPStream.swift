import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Streams a reply as it arrives, on Linux too, where URLSession has no `bytes(for:)`.
/// One session for the whole process, so a turn does not pay for a new TLS connection.
final class HTTPStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Piece: Sendable { case head(status: Int, retryAfter: Double?), body(Data) }

    static let shared = HTTPStream()

    private struct Reply {
        var out: AsyncThrowingStream<Piece, any Error>.Continuation
        /// Pieces received so far, for noticing silence.
        var pieces = 0
    }
    private let lock = NSLock()
    private var replies: [Int: Reply] = [:]
    private var session: URLSession!

    override init() {
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 600
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    /// `head` limits the wait for the first byte, `idle` the silence after it. Ending the stream or
    /// cancelling its task closes the connection at once.
    func open(_ request: URLRequest, head: Double, idle: Double) -> AsyncThrowingStream<Piece, any Error> {
        AsyncThrowingStream { out in
            var request = request
            request.timeoutInterval = max(head, idle)
            let task = session.dataTask(with: request)
            let id = task.taskIdentifier
            lock.withLock { replies[id] = Reply(out: out) }
            let clock = Task { [weak self] in
                var last = ContinuousClock.now, seen = 0
                while let self, let count = self.progress(of: id) {
                    if count != seen { seen = count; last = .now }
                    if ContinuousClock.now - last > .seconds(count == 0 ? head : idle) { return self.finish(id, URLError(.timedOut)) }
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            out.onTermination = { [weak self] _ in
                clock.cancel()
                task.cancel()
                self?.lock.withLock { self?.replies[id] = nil }
            }
            task.resume()
        }
    }

    /// Asks for the front page of that address and nothing else, so that a connection is there for the next request.
    func greet(_ url: URL) async {
        guard let front = URL(string: "/", relativeTo: url)?.absoluteURL else { return }
        var request = URLRequest(url: front)
        request.httpMethod = "HEAD"
        do { for try await _ in open(request, head: 3, idle: 3) {} } catch {}
    }

    /// A short question with a short answer, as sign-ins ask them. Reads at most 256 kB.
    func send(form: [String: String], to address: String) async throws -> (status: Int, body: Data) {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = Data(form.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
        return try await fetch(address, posting: body, as: "application/x-www-form-urlencoded")
    }

    func fetch(_ address: String, posting form: Data? = nil, as type: String? = nil, limit: Int = 262_144, _ change: (inout URLRequest) throws -> Void = { _ in }) async throws -> (status: Int, body: Data) {
        guard let url = URL(string: address), url.isPrivateTransport else { throw ModelError.insecureAddress(address) }
        var request = URLRequest(url: url), status = 0, body = Data()
        if let form { (request.httpMethod, request.httpBody) = ("POST", form) }
        if let type { request.setValue(type, forHTTPHeaderField: "content-type") }
        try change(&request)
        for try await piece in open(request, head: 20, idle: 20) {
            switch piece {
            case .head(let code, _): status = code
            case .body(let data):
                guard data.count <= limit - body.count else { throw URLError(.dataLengthExceedsMaximum) }
                body += data
            }
        }
        try Task.checkCancellation()
        return (status, body)
    }

    /// Nil once the reply has ended.
    private func progress(of id: Int) -> Int? { lock.withLock { replies[id]?.pieces } }

    private func yield(_ task: URLSessionTask, _ piece: Piece) {
        let out = lock.withLock {
            replies[task.taskIdentifier]?.pieces += 1
            return replies[task.taskIdentifier]?.out
        }
        out?.yield(piece)
    }

    private func finish(_ id: Int, _ error: (any Error)?) {
        lock.withLock { replies.removeValue(forKey: id) }?.out.finish(throwing: error)
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            yield(dataTask, .head(status: http.statusCode, retryAfter: Self.wait { http.value(forHTTPHeaderField: $0) }))
        }
        completionHandler(.allow)
    }

    /// Seconds. Free models at OpenRouter name only the moment their limit ends, in milliseconds since 1970.
    static func wait(now: Date = .now, _ header: (String) -> String?) -> Double? {
        if let wait = header("retry-after").flatMap(Double.init) { return wait }
        guard let end = header("x-ratelimit-reset").flatMap(Double.init), end > 1e12 else { return nil }
        return max(0, end / 1000 - now.timeIntervalSince1970)
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { yield(dataTask, .body(data)) }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) { finish(task.taskIdentifier, error) }

    /// Never followed. The body holds the person's screen and the headers their key, and no provider
    /// redirects its API. The caller sees the 3xx reply and reports it.
    func urlSession(_: URLSession, task: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

extension HTTPStream: CustomReflectable {
    /// Requests in flight carry keys, so printing one must not show them.
    var customMirror: Mirror { Mirror(self, children: []) }
}
