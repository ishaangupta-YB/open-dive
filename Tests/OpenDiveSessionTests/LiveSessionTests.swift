import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

@Suite(.timeLimit(.minutes(1))) struct LiveSessionTests {
    static let page: [FakeDesktop.Item] = [.init("TextArea", "Body", value: "", isFocused: true), .init("Button", "Send", frame: Rect(x: 10, y: 10, width: 80, height: 20)), .init("Link", "Next")]

    @Test func aTaskFromBeginningToEnd() async throws {
        let bench = Bench([{ h in [.usage(TokenUsage(input: 100, dollars: 0.01)), .text("Writing."), .action(.type("milk", into: h.find("Body")))] }, finish("I wrote the list.")], items: Self.page)
        let end = await bench.run("write a list")
        #expect(end.ending == .completed("I wrote the list.") && end.phase == .idle && end.instruction == nil && end.label.isEmpty)
        #expect(end.reply == Reply(answer: "I wrote the list.", remarks: ["Writing."]) && end.steps == 1 && end.spent.dollars == 0.01 && end.sessionDollars == 0.01)
        #expect(await bench.desk.items[0].value == "milk")
        let labels = bench.shelf.states.withLock { $0.map(\.label) }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        // "Looking at the screen" may be over before it could be said.
        #expect(labels.filter { $0 != "Looking at the screen" } == ["Getting ready", "Thinking", "Writing in Notes", "Thinking", ""])
        #expect([1, nil].contains(labels.firstIndex(of: "Looking at the screen")))
        #expect(bench.watcher.state.withLock { $0.onSignal == nil })
    }

    // MARK: Consent (S-29)

    @Test func withoutConsentNothingIsLookedAtOrSent() async {
        let refusals: [(Preferences.Consent?, String)] = [(nil, "openrouter:x"), (.init(provider: "anthropic"), "openrouter:x"), (nil, "ollama:x"), (.init(provider: "openrouter"), "nobody:x")]
        for (consent, spec) in refusals {
            let bench = Bench([finish("no")]) { $0.consent = consent; $0.model = spec }
            let end = await bench.run("open Notes")
            guard case .failed(let why) = end.phase else { Issue.record("\(end)"); continue }
            #expect(why.contains(spec.hasPrefix("nobody") ? "nobody" : spec.hasPrefix("ollama") ? "Ollama on this Mac" : "OpenRouter"))
            let looks = await bench.desk.observations, steps = await bench.desk.performed
            #expect(looks == 0 && steps.isEmpty)
            #expect(bench.shelf.asked.withLock { $0 }.isEmpty)
        }
    }

    @Test func withoutAKeyNothingIsLookedAt() async {
        let bench = Bench()
        bench.shelf.models.withLock { $0 = [:] }
        let end = await bench.run("write a list")
        #expect(end.phase == .failed("No API key for OpenRouter. Add one in settings, or set OPENROUTER_API_KEY."))
        #expect(await bench.desk.observations == 0)
        await bench.session.send(.dismiss)
        #expect(bench.last.phase == .idle)
    }

    @Test func aRefusedKeyIsForThePersonAndABadConnectionIsNot() async {
        let refused = Bench([{ _ in throw ModelError.badKey(provider: "OpenRouter") }])
        #expect(await refused.run("x").phase == .failed("OpenRouter did not accept the API key. Check that it is complete and still active."))
        let dropped = Bench([{ _ in throw ModelError.offline }])
        let end = await dropped.run("x")
        #expect(end.phase == .idle && end.ending == .failed("this Mac is not connected to the internet"))
    }

    /// Named exactly while a request is open. The model here looks at the state from inside the request.
    @Test func itSaysWhoReceivesTheScreen() async {
        for (spec, name) in [("openrouter:x", "OpenRouter"), ("ollama:x", nil)] as [(String, String?)] {
            let bench = Bench(items: Self.page) { $0.model = spec; $0.consent = .init(provider: String(spec.prefix { $0 != ":" })) }
            let inside = Mutex<[String?]>([])
            let ask: @Sendable () -> Void = { [weak bench] in inside.withLock { $0.append(bench?.last.sendingTo) } }
            _ = bench.model([{ h in ask(); return [.action(.type("a", into: h.find("Body")))] }, { _ in ask(); return [.finished(summary: "ok")] }])
            let end = await bench.run("write")
            #expect(inside.withLock { $0 } == [name, name] && end.sendingTo == nil)
            let changes = bench.shelf.states.withLock { $0.map(\.sendingTo) }.reduce(into: [String?]()) { if $0.last != $1 { $0.append($1) } }
            #expect(changes == (name == nil ? [nil] : [nil, name, nil, name, nil]))
        }
    }

    /// Ollama passes a cloud model on to its own servers. The yes was to "nothing leaves this Mac".
    @Test func aYesToThisMacIsNoYesToTheCloud() async {
        for (consent, isAllowed) in [("ollama", false), ("ollama-cloud", true)] {
            let bench = Bench(items: Self.page) { $0.model = "ollama:qwen3-vl:235b-cloud"; $0.consent = .init(provider: consent) }
            let receiver = Mutex<String?>(nil)
            _ = bench.model([{ [weak bench] _ in receiver.withLock { $0 = bench?.last.sendingTo }; return [.finished(summary: "ok")] }])
            let end = await bench.run("write"), looks = await bench.desk.observations
            if isAllowed { #expect(end.ending == .completed("ok") && receiver.withLock { $0 } == "Ollama Cloud") } else {
                guard case .failed(let why) = end.phase else { Issue.record("\(end)"); continue }
                #expect(why.contains("Ollama Cloud") && !why.contains("this Mac") && looks == 0)
            }
        }
    }

    /// The bar names what happens now, and not the step before.
    @Test func theLineSaysThinkingWhileTheModelThinks() async {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ h in [.action(.type("milk", into: h.find("Body")))] }, { _ in try await hang() }])
        await bench.session.send(.submit("write milk"))
        await bench.until { $0.steps == 1 }
        while model.calls.count < 2 { try? await Task.sleep(for: .milliseconds(1)) }
        await bench.until("it thinks") { $0.label == "Thinking" && $0.steps == 1 }
        let labels = bench.shelf.states.withLock { $0.map(\.label).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } } }
        #expect(labels.contains { $0.hasPrefix("Writing") } && labels.last == "Thinking", "\(labels)")
        await bench.session.send(.stop)
    }
}
