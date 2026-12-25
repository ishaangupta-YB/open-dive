import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

private let environment = ProcessInfo.processInfo.environment

/// Real providers. They run only when `LIVE_MODELS` names what to try, `all` or some specs, and need the
/// keys. A run of all costs about two cents.
@Suite(.serialized, .enabled(if: environment["LIVE_MODELS"] != nil)) struct LiveTests {
    static let specs: [String] = {
        let wanted = environment["LIVE_MODELS"] ?? ""
        let known = ["openrouter:anthropic/claude-haiku-5.5", "openrouter:openai/gpt-6-luna", "openrouter:deepseek/deepseek-v4.1-flash-1214",
                     "sandbase:openai/gpt-6-luna", "vercel:deepseek/deepseek-v4.1-flash-1214", "sandbase-anthropic:anthropic/claude-haiku-5.5",
                     "sandbase-openai:openai/gpt-6-luna", "sandbase-gemini:google/gemini-3.5-flash-lite"]
        return wanted == "all" ? known : wanted.split(separator: ",").map(String.init)
    }()

    /// A step that did nothing ends the turn halfway. The provider must accept its own reply back with the
    /// rest missing, and the model must not believe that the step worked. No picture here: the test picture
    /// shows no notes window, and models rightly stop to wonder about that.
    @Test(arguments: specs) func aTurnThatWasCutShort(_ spec: String) async throws {
        let client = try ModelFactory.client(spec, environment: environment)
        var history: [HistoryItem] = [.user("Set the title to Shopping and the body to milk, then finish."), .observation(notes(1))]
        var record: Int?
        events: for try await event in client.next(history) {
            switch event {
            case .turn(let t): if let record { history[record] = .modelTurn(t) } else { record = history.count; history.append(.modelTurn(t)) }
            case .action(let action, _): history.append(.result(action, .unverified)); break events
            default: break
            }
        }
        history.append(.observation(notes(2)))
        let second = try await collect(client.next(history))
        #expect(second.actions.contains { if case .click(.element, _, _, _) = $0 { true } else if case .type(_, .element) = $0 { true } else if case .setValue = $0 { true } else { false } }, "\(second)")
        #expect(second.summary == nil || second.actions.count > 1)
    }

    /// Elements for what is listed, a point for what only the picture shows, and an honest end.
    @Test(arguments: specs) func aTaskWithElementsAndAPoint(_ spec: String) async throws {
        let client = try ModelFactory.client(spec, environment: environment)
        var history: [HistoryItem] = [.user("Set the title to Shopping and the body to milk. Then click the red square in the picture. Then finish.")]
        var title = "", body = "", clicked: Point<ScreenSpace>?, firstActions: [String] = [], usage: [TokenUsage] = [], summary: String?
        for turn in 1...6 where summary == nil {
            history.append(.observation(notes(turn, title: title, body: body, screenshot: Calibration.picture)))
            let start = ContinuousClock.now
            var isFirst = true, record: Int?
            usage.append(TokenUsage())
            events: for try await event in client.next(history) {
                switch event {
                case .action(let action, _):
                    if isFirst { firstActions.append(String(format: "%.2f", (ContinuousClock.now - start) / .seconds(1))) }
                    isFirst = false
                    switch action {
                    case .setValue(let id, let text), .type(let text, .element(let id)?): if id.index == 2 { title = text } else { body = text }
                    case .click(.point(let p), _, _, _): clicked = p
                    default: break
                    }
                    history.append(.result(action, .verified))
                case .turn(let t):
                    if let record { history[record] = .modelTurn(t) } else { record = history.count; history.append(.modelTurn(t)) }
                case .text(let s): history.append(.assistantText(s))
                case .usage(let u): usage[usage.count - 1] = usage[usage.count - 1] + u
                case .finished(let s): summary = s
                case .rejected(let why): Issue.record("turn \(turn): \(why)"); break events
                case .look, .show: break
                }
            }
        }
        let cached = usage.map { "\($0.cachedInput)/\($0.input)" }.joined(separator: " ")
        let dollars = usage.reduce(TokenUsage(), +).dollars.map { String(format: "%.5f", $0) } ?? "unknown"
        print("METRIC live \(spec) first_action_s=\(firstActions.joined(separator: ",")) cached/input=\(cached) dollars=\(dollars) clicked=\(clicked.map { "\($0.x),\($0.y)" } ?? "nothing")")
        #expect(title == "Shopping" && body == "milk")
        let red = Calibration.targets[0].center
        #expect(clicked.map { abs($0.x - red.x) <= 30 && abs($0.y - red.y) <= 30 } ?? false)
        #expect(summary != nil)
    }
}

/// Saves what providers really send, for `Recordings`. `RECORD` names the folder. Ids are removed
/// before anything is written.
@Test(.enabled(if: environment["RECORD"] != nil)) func record() async throws {
    let folder = URL(fileURLWithPath: environment["RECORD"]!)
    for spec in LiveTests.specs {
        let client = try #require(try ModelFactory.client(spec, environment: environment) as? ProviderClient)
        for (name, task) in Recording.tasks {
            var body = Data()
            let exchanges = Exchange.list(from: [.user(task), .observation(Recording.screen)])
            for try await piece in HTTPStream.shared.open(try client.request(for: exchanges), head: 60, idle: 60) {
                if case .body(let data) = piece { body += data }
            }
            let file = "\(name)--\(spec.replacing(":", with: "--").replacing("/", with: "-")).sse"
            try Recording.scrub(body).write(to: folder.appendingPathComponent(file))
        }
    }
}
