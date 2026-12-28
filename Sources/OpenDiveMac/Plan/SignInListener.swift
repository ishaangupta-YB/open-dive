import Foundation
import Network
import OpenDiveCore
import OpenDiveModels

/// Waits on this Mac for the answer of the browser, while somebody signs in at OpenAI. Nobody outside of this Mac can reach it, it is open
/// only for as long as that takes, and it says the same to everybody: whether an answer is ours is for `PlanSignIn` to decide.
final class SignInListener: Sendable {
    let port: UInt16
    private let listener: NWListener
    private let answers: AsyncStream<URL>

    init() async throws {
        let parameters = NWParameters.tcp, ready = AsyncStream<Bool>.makeStream(), found = AsyncStream<URL>.makeStream()
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        listener.stateUpdateHandler = { switch $0 { case .ready: ready.continuation.yield(true); case .failed, .cancelled: ready.continuation.yield(false); default: break } }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let url = Self.address(in: data ?? Data(), port: listener.port?.rawValue ?? 0)
                connection.send(content: Self.reply(isOurs: url != nil), isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                if let url { found.continuation.yield(url) }
            }
        }
        listener.start(queue: .global())
        guard await ready.stream.first(where: { _ in true }) == true, let port = listener.port?.rawValue else {
            listener.cancel()
            try Task.checkCancellation()
            throw PlanProblem.cannotReach
        }
        (self.listener, self.port, answers) = (listener, port, found.stream)
    }
    deinit { listener.cancel() }

    /// The first request that is an answer to a sign-in. A browser also asks for an icon, and others may knock too.
    func answer(within limit: Duration = .seconds(600)) async throws -> URL {
        defer { listener.cancel() }
        return try await withThrowingTaskGroup(of: URL?.self) { group in
            group.addTask { [answers] in await answers.first { _ in true } }
            group.addTask { try await Task.sleep(for: limit); return nil }
            defer { group.cancelAll() }
            guard let url = try await group.next() ?? nil else { try Task.checkCancellation(); throw PlanProblem.callbackTimedOut }
            return url
        }
    }

    /// "GET /auth/callback?code=… HTTP/1.1", and nothing else.
    static func address(in data: Data, port: UInt16) -> URL? {
        let line = String(decoding: data.prefix { $0 != 13 && $0 != 10 }, as: UTF8.self).split(separator: " ")
        guard line.count == 3, line[0] == "GET", line[1].hasPrefix("/auth/callback?") else { return nil }
        return URL(string: "http://127.0.0.1:\(port)\(line[1])")
    }

    private static func reply(isOurs: Bool) -> Data {
        let words = isOurs ? "You can close this page and go back to \(Brand.name)." : "Nothing here."
        let page = "<!doctype html><meta charset=utf-8><title>\(Brand.name)</title><body style=\"font:17px -apple-system;margin:20vh auto;max-width:26em;text-align:center\">\(words)</body>"
        return Data("HTTP/1.1 \(isOurs ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nReferrer-Policy: no-referrer\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n\(page)".utf8)
    }
}

public enum SignInBrowser: Sendable, Hashable { case system, chrome }

extension ChatGPTAccount {
    /// Opens OpenAI's page in the person's own browser and waits until they are done there. Cancelling closes the door again.
    public func signIn(using browser: SignInBrowser = .system) async throws {
        try await signIn(using: browser, open: Permissions.open(_:using:))
    }

    func signIn(using browser: SignInBrowser, open: @MainActor @Sendable (PlanSignIn, SignInBrowser) async -> Bool) async throws {
        let listener = try await SignInListener(), signIn = try begin(port: listener.port)
        try Task.checkCancellation()
        guard await open(signIn, browser) else { throw PlanProblem.browserUnavailable }
        try await finish(signIn, with: try await listener.answer())
    }
}
