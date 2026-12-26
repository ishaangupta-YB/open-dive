import Foundation
import OpenDiveCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Talks to one model. Keeps no task state: everything comes from the history.
struct ProviderClient: ModelClient {
    struct Patience: Sendable {
        var attempts = 4
        /// Seconds before the first retry. Doubles each time.
        var firstPause = 0.5
        /// Longer than this and the person is told instead of being left waiting.
        var longestPause = 15.0
        /// The same when the provider says how long. Limits per minute, as free models have them, are over by then.
        var longestWait = 65.0
        /// Seconds until the reply starts, and of silence after that.
        var head = 45.0, idle = 45.0
    }

    let profile: ModelProfile
    let format: any WireFormat
    let key: APIKey?
    var patience = Patience()
    var http = HTTPStream.shared

    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    try await reply(to: Exchange.list(from: history), emit: { out.yield($0) }, finish: { out.finish() })
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            // After a normal end the connection is left to close by itself, which lets the next turn use it.
            out.onTermination = { if case .cancelled = $0 { task.cancel() } }
        }
    }

    private func reply(to exchanges: [Exchange], emit: (ModelEvent) -> Void, finish: () -> Void) async throws {
        let request = try request(for: exchanges)
        var waited = 0.0
        for attempt in 1... {
            var reader = format.reader(for: exchanges)
            var hasDecided = false
            do {
                try await stream(request) { data in
                    for event in try reader.read(data) {
                        hasDecided = hasDecided || event.isDecision
                        emit(event)
                    }
                    if reader.isOver { finish() }
                }
                if !reader.isComplete { throw ModelError.dropped(provider: name) }
                return
            } catch let error as ModelError where error.isRetryable {
                // What was decided may already be happening. Asking again could do it twice, so the turn
                // ends here and the next one starts from a fresh look at the screen.
                if hasDecided || reader.isComplete { return }
                var pause = patience.firstPause * pow(2, Double(attempt - 1)) * .random(in: 0.75...1.25)
                if let wait = error.wait { pause += wait }
                waited += pause
                guard attempt < patience.attempts, waited <= (error.wait == nil ? patience.longestPause : patience.longestWait) else { throw error }
                try await Task.sleep(for: .seconds(pause))
            }
        }
    }

    private var name: String { format.settings.provider.name }

    func request(for exchanges: [Exchange]) throws -> URLRequest {
        guard let url = URL(string: format.settings.provider.url), url.isPrivateTransport else { throw ModelError.insecureAddress(format.settings.provider.url) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")
        if format.settings.provider.format == .anthropic { request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        try key?.attach(to: &request)
        request.httpBody = format.body(for: exchanges).data
        return request
    }

    private func stream(_ request: URLRequest, onEvent: (Data) throws -> Void) async throws {
        var parser = SSEParser(), status = 200, retryAfter: Double?, failure = Data()
        do {
            for try await piece in http.open(request, head: patience.head, idle: patience.idle) {
                try Task.checkCancellation()
                switch piece {
                case .head(let code, let wait): (status, retryAfter) = (code, wait)
                case .body(let bytes) where status == 200: for event in parser.read(bytes) { try onEvent(redact(event)) }
                case .body(let bytes): if failure.count < 65_536 { failure += bytes }
                }
            }
        } catch { throw ModelError.from(error, provider: name, isLocal: format.settings.provider.isLocal) }
        // A cancelled stream just ends, which must not look like a dropped connection and be retried.
        try Task.checkCancellation()
        if (300..<400).contains(status) { throw ModelError.redirected(provider: name) }
        if status != 200 {
            throw ModelError.from(status: status, body: redact(failure), retryAfter: retryAfter, provider: name, model: format.settings.model)
        }
    }

    /// Providers quote bad keys in their errors, also inside a reply that began well. Done to the raw
    /// bytes, before anything can shorten a message in the middle of the key.
    private func redact(_ data: Data) -> Data {
        guard let secret = key.map({ Data($0.value.utf8) }), !secret.isEmpty else { return data }
        var out = Data(), rest = data[...]
        while let found = rest.range(of: secret) {
            out += rest[..<found.lowerBound] + Data("[key]".utf8)
            rest = rest[found.upperBound...]
        }
        return out + rest
    }
}

extension ModelEvent {
    /// Usage and the raw turn can be repeated without harm. Everything else changes the task.
    fileprivate var isDecision: Bool {
        switch self {
        case .usage, .turn: false
        case .text, .action, .look, .show, .rejected, .finished: true
        }
    }
}
