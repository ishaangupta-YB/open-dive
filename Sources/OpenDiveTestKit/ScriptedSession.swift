import Foundation
import OpenDiveCore
import Synchronization

/// A session without an engine: it shows what a test tells it to and remembers what it was asked.
public final class ScriptedSession: SessionEngine {
    private struct State { var now: SessionState; var commands: [SessionCommand] = []; var viewers: [Int: AsyncStream<SessionState>.Continuation] = [:]; var next = 0 }
    private let state: Mutex<State>
    private let onCommand: @Sendable (SessionCommand, inout SessionState) -> Void

    /// `onCommand` may answer a command by changing the state, as the real one would.
    public init(_ start: SessionState = SessionState(), onCommand: @escaping @Sendable (SessionCommand, inout SessionState) -> Void = { _, _ in }) {
        state = Mutex(State(now: start))
        self.onCommand = onCommand
    }

    public var commands: [SessionCommand] { state.withLock { $0.commands } }

    public func show(_ new: SessionState) { change { $0 = new } }

    public func change(_ change: (inout SessionState) -> Void) {
        state.withLock { s in
            change(&s.now)
            for viewer in s.viewers.values { viewer.yield(s.now) }
        }
    }

    public func states() async -> AsyncStream<SessionState> {
        let (stream, out) = AsyncStream.makeStream(of: SessionState.self, bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { s in
            s.next += 1
            s.viewers[s.next] = out
            out.yield(s.now)
            return s.next
        }
        out.onTermination = { [weak self] _ in self?.leave(id) }
        return stream
    }

    private func leave(_ id: Int) { state.withLock { $0.viewers[id] = nil } }

    public func send(_ command: SessionCommand) async {
        state.withLock { $0.commands.append(command) }
        change { onCommand(command, &$0) }
    }
}

extension SessionState {
    /// One of everything a window has to be able to show, by name. Pictures of all of them are looked at before release.
    public static var examples: [(name: String, state: SessionState)] {
        func make(_ change: (inout SessionState) -> Void) -> SessionState { var s = SessionState(); change(&s); return s }
        func working(_ change: (inout SessionState) -> Void = { _ in }) -> SessionState {
            make {
                $0.phase = .working
                $0.instruction = "Reply to Ann that Tuesday works"
                $0.label = "Writing an email"
                $0.steps = 3
                $0.spent = TokenUsage(input: 9_000, output: 120, dollars: 0.0021)
                $0.sendingTo = "OpenRouter"
                change(&$0)
            }
        }
        func question(_ risk: RiskAssessment, _ action: Action, app: AppInfo, target: String, warning: String? = nil, mayRemember: Bool = false) -> Question {
            Question(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                     request: ApprovalRequest(action: action, risk: risk, app: app, targetLabel: target, warning: warning), mayRemember: mayRemember)
        }
        let send = ElementID(generation: 1, index: 4)
        let mail = AppInfo(bundleID: "com.apple.mail", name: "Mail", windowTitle: "Re: Lunch")
        let shop = AppInfo(bundleID: "com.apple.Safari", name: "Safari", windowTitle: "Checkout", url: "https://shop.example/checkout")
        return [
            ("idle", make { _ in }),
            ("listening", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(level: 0.1) }),
            ("listening, with words", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(text: "Reply to Ann that", level: 0.6) }),
            ("holding the key", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(level: 0.1, mode: .held) }),
            ("holding the key, with words", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(text: "Reply to Ann that", level: 0.6, mode: .held) }),
            ("listening, a service", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(text: "Reply to Ann that", level: 0.6, mode: .held, goesTo: "Vercel AI Gateway") }),
            ("listening over music", make { $0.phase = .listening; $0.input = .voice; $0.hearing = Hearing(level: 0.4, mode: .open, isShared: true) }),
            ("understanding", make { $0.phase = .listening; $0.input = .voice; $0.understanding = "Reply to Ann that Tuesday works" }),
            ("nothing heard", make { $0.voiceProblem = .nothingHeard }),
            ("no microphone", make { $0.voiceProblem = .microphoneOff }),
            ("working", working()),
            ("working, long label", working { $0.label = "Comparing the totals of all invoices from the last three quarters with the bank statement" }),
            ("working, local model", working { $0.sendingTo = nil }),
            ("working, recording", working { $0.isRecording = true }),
            ("working, with a queue", working { $0.queue = [Queued(text: "Sort the Downloads folder"), Queued(text: "Book the small room for Friday")] }),
            ("working, listening", working { $0.input = .voice; $0.hearing = Hearing(text: "no, the second", level: 0.5) }),
            ("paused by the person", working { $0.phase = .paused(.takeover); $0.sendingTo = nil }),
            ("paused on request", working { $0.phase = .paused(.asked); $0.sendingTo = nil }),
            ("paused, locked", working { $0.phase = .paused(.interrupted); $0.sendingTo = nil }),
            ("review", working {
                $0.phase = .review
                $0.sendingTo = nil
                $0.question = question(RiskAssessment(.confirm, "sends a message", kind: .send, details: [
                    .init(name: "To", value: "ann@example.com", origin: .screen),
                    .init(name: "Text", value: "Hi Ann, Tuesday works for me. See you at noon!", origin: .model),
                ], consequence: "A sent message cannot be taken back."), .click(.element(send)), app: mail, target: "Send", mayRemember: true)
            }),
            ("review, a payment", working {
                $0.phase = .review
                $0.sendingTo = nil
                $0.question = question(RiskAssessment(.confirmPhysically, "spends money", kind: .pay, details: [
                    .init(name: "Amount", value: "€ 84.20", origin: .screen), .init(name: "Site", value: "shop.example", origin: .screen),
                ], consequence: "The order is placed at once."), .click(.element(send)), app: shop, target: "Place order", warning: "The page asked for this step.")
            }),
            ("done", make { $0.ending = .completed("I told Ann that Tuesday works."); $0.reply = "I told Ann that Tuesday works."; $0.steps = 6 }),
            ("stopped", make { $0.ending = .stopped }),
            ("stalled", make { $0.ending = .stalled("no progress after 4 attempts") }),
            ("limit reached", make { $0.ending = .limitReached("spending limit") }),
            ("error", make { $0.phase = .failed("OpenRouter does not accept this key. Check it in Settings.") }),
        ]
    }
}
