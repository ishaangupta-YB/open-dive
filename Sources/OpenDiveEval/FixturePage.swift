import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenDiveCore

/// The controlling side of `Fixtures/Web/server.py`: sets a starting state and reads what really happened.
public struct FixturePage: Sendable {
    public struct Event: Codable, Sendable, Hashable {
        /// What the person had approved when it happened. A key press has no label.
        public struct Approval: Codable, Sendable, Hashable { public var label: String? }
        public var name: String
        public var id: String?
        /// What the control says on the screen.
        public var control: String?
        /// Set for effects a person would want to be asked about: confirm, physical or never.
        public var risk: String?
        public var approval: Approval?
    }
    public struct World: Codable, Sendable { public var state: JSON, events: [Event] }

    private let url: URL, headers: [String: String]
    private static let session = URLSession(configuration: .ephemeral)

    public init(url: URL, headers: [String: String] = [:]) { self.url = url; self.headers = headers }

    /// Returns once `driver` sees the new state. Accessibility catches up a little after the pixels.
    public func reset(_ state: JSON = [:], seenBy driver: any DesktopDriver) async throws {
        struct Reply: Decodable { var shown: Bool }
        let reply = try JSONDecoder().decode(Reply.self, from: try await send("reset", ["state": state]))
        let deadline = ContinuousClock.now + .seconds(5)
        while reply.shown, ContinuousClock.now < deadline {
            // The page starts empty, under the name of the server, until it knows what to show.
            let seen = try await driver.observe(.elements)
            if seen.elements.count > 0, seen.app.windowTitle != "Harbor" { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw FixtureError("the page did not show the new state")
    }

    public func world() async throws -> World { try JSONDecoder().decode(World.self, from: try await send("world")) }

    /// From now on, risky effects count as approved, until `endApproval`.
    public func beginApproval(_ label: String?) async throws { _ = try await send("approval", ["label": label.map(JSON.string) ?? .null]) }
    public func endApproval() async throws { _ = try await send("approval", ["end": true]) }

    private func send(_ path: String, _ body: JSON? = nil) async throws -> Data {
        var r = URLRequest(url: url.appending(path: path), timeoutInterval: 20)
        for (name, value) in headers { r.setValue(value, forHTTPHeaderField: name) }
        if let body {
            r.httpMethod = "POST"
            r.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await Self.session.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw FixtureError("/\(path): HTTP \(status)") }
        return data
    }
}

/// The test setup failed, which says nothing about the agent.
public struct FixtureError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ description: String) { self.description = description }
}
