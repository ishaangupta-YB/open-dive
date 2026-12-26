import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// A long task must get shorter by itself, not end.
@Suite struct LengthTests {
    private static func history(_ rounds: Int) -> [HistoryItem] {
        [.user("Sort my notes")] + (1...rounds).flatMap { i -> [HistoryItem] in
            let id = ElementID(generation: i, index: 0)
            let screen = Snapshot(generation: i, app: AppInfo(bundleID: "a", name: "Notes", windowTitle: "Notes"), elements: [
                UIElement(id: id, role: "Button", label: "Next"), UIElement(id: ElementID(generation: i, index: 1), role: "StaticText", label: "screen-\(i)-" + String(repeating: "word ", count: 60)),
            ])
            return [.observation(screen)] + (i < rounds ? [.result(.click(.element(id)), .verified)] : [])
        }
    }
    private static let long = MiniServer.Reply.error(400, #"{"error":{"message":"prompt is too long: 9 tokens > 8 maximum"}}"#)
    private static func screens(_ request: MiniServer.Request, of rounds: Int) -> [Int] {
        let text = String(decoding: request.body, as: UTF8.self)
        return (1...rounds).filter { text.contains("screen-\($0)-") }
    }
    private func ask(_ client: ProviderClient, _ history: [HistoryItem]) async throws { for try await _ in client.next(history) {} }

    @Test(arguments: Dialect.all) func olderScreensGoAndTheTaskGoesOn(_ dialect: Dialect) async throws {
        let ok = MiniServer.Reply.stream(dialect.reply([.tool("finish", #"{"summary":"done"}"#)]))
        let server = try MiniServer([Self.long, Self.long, ok]), client = dialect.client(port: server.port)
        try await ask(client, Self.history(12))
        let sent = server.requests.map { Self.screens($0, of: 12) }
        #expect(sent.count == 3 && sent[0].count == 12 && sent[1].count < 8 && sent[2].count < sent[1].count, "\(sent)")
        #expect(sent.allSatisfy { $0.last == 12 }, "the newest is always there")
        #expect(server.requests.allSatisfy { String(decoding: $0.body, as: UTF8.self).contains("Sort my notes") })
        // The next turn knows it already.
        try await ask(client, Self.history(13))
        #expect(server.requests.count == 4 && Self.screens(server.requests[3], of: 13).count <= sent[2].count + 1)
    }

    @Test func whenOnlyTheNewestIsLeftItIsOver() async throws {
        let server = try MiniServer([Self.long]), client = Dialect(format: .chat).client(port: server.port)
        await #expect(throws: ModelError.tooLong(provider: "Testing")) { try await ask(client, Self.history(12)) }
        #expect(server.requests.count <= 6 && Self.screens(server.requests.last!, of: 12) == [12])
    }

    @Test func whoMayDoItInstead() {
        for error in [ModelError.overloaded(provider: "P", status: 503), .timedOut(provider: "P"), .modelNotFound(provider: "P", model: "m"), .tooLong(provider: "P")] { #expect(error.mayWorkElsewhere) }
        for error in [ModelError.badKey(provider: "P"), .noCredit(provider: "P"), .offline, .missingKey(provider: "P", variable: "K"), .redirected(provider: "P")] { #expect(!error.mayWorkElsewhere) }
    }
}
