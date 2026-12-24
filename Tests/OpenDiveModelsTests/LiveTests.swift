import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

private let environment = ProcessInfo.processInfo.environment

/// Real providers, only when a key is there and `LIVE_MODELS` names what to run: `all`, or some specs.
/// Each costs well under a cent.
@Suite(.serialized, .enabled(if: environment["LIVE_MODELS"] != nil)) struct LiveTests {
    static let specs: [String] = {
        let wanted = environment["LIVE_MODELS"] ?? ""
        let known = ["openrouter:anthropic/claude-haiku-5.5", "openrouter:openai/gpt-6-luna", "openrouter:deepseek/deepseek-v4.1-flash-1214",
                     "sandbase:openai/gpt-6-luna", "vercel:deepseek/deepseek-v4.1-flash-1214"]
        return wanted == "all" ? known : wanted.split(separator: ",").map(String.init)
    }()

    @Test(arguments: specs) func twoTurnsEndInAFinishedTask(_ spec: String) async throws {
        let client = try ModelFactory.client(spec, environment: environment)
        var history: [HistoryItem] = [.user("Set the title to Shopping and the body to milk, then finish."), .observation(notes(1))]

        let start = ContinuousClock.now
        var firstAction: Duration?
        var first: [ModelEvent] = []
        for try await event in client.next(history) {
            if case .action = event, firstAction == nil { firstAction = ContinuousClock.now - start }
            first.append(event)
        }
        history += first.lastTurn.map { [.modelTurn($0)] } ?? []
        #expect(first.actions.contains(.setValue(ElementID(generation: 1, index: 2), "Shopping")), "\(first)")
        #expect(first.rejections.isEmpty)
        let done = Set(first.actions)
        history += first.actions.map { .result($0, .verified) }
        let body = done.contains(.setValue(ElementID(generation: 1, index: 3), "milk")) ? "milk" : ""
        history.append(.observation(notes(2, title: "Shopping", body: body)))

        let second = try await collect(client.next(history))
        #expect(second.summary != nil || second.actions.contains(.setValue(ElementID(generation: 2, index: 3), "milk")), "\(second)")
        print("METRIC live \(spec) first_action_s=\(firstAction.map { String(format: "%.2f", $0 / .seconds(1)) } ?? "none") actions=\(first.actions.count) turn1=\(first.usage) turn2=\(second.usage)")
    }
}
