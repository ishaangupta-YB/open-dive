import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Everything a session publishes and everything that reaches the desktop, in the one order it happened.
final class Timeline: Sendable {
    enum Moment { case state(SessionState), effect(Action), note(String) }
    let moments = Mutex<[Moment]>([])
    func add(_ moment: Moment) { moments.withLock { $0.append(moment) } }

    /// What must never happen, in any order of commands. Nil when all is well.
    func fault(approvals: Int) -> String? {
        let moments = moments.withLock { $0 }
        var now = SessionState(), task: String?, sent = 0, fromQueue: [String] = []
        for (i, moment) in moments.enumerated() {
            switch moment {
            case .state(let s):
                if (s.question != nil) != (s.phase == .review) { return "\(i): a question outside review, or the reverse: \(s)" }
                if case .paused = s.phase, s.sendingTo != nil { return "\(i): sending while paused" }
                if !s.hasTask, s.sendingTo != nil || !s.label.isEmpty || s.instruction != nil || s.cursor != nil { return "\(i): something is left of a task that is over: \(s)" }
                if s.label == "Getting ready", now.label != s.label || !now.hasTask {
                    task = s.instruction
                    if let task, task.hasPrefix("q") { fromQueue.append(task) }
                }
                if !s.hasTask { task = nil }
                now = s
            case .effect(let action):
                if now.phase != .working { return "\(i): \(action) while \(now.phase)" }
                if case .type(let text, _) = action, text != task { return "\(i): a step of \(text) during \(task ?? "nothing")" }
                if case .click = action { sent += 1 }
            case .note: break
            }
        }
        if sent > approvals { return "\(sent) sent, \(approvals) approved" }
        if fromQueue != fromQueue.sorted(by: { Int($0.dropFirst())! < Int($1.dropFirst())! }) { return "the queue ran in the order \(fromQueue)" }
        return nil
    }
}

/// Slow at random places, and like the real ones it lets nothing through once `releaseAll` has returned.
actor SlowDesk: DesktopDriver {
    let timeline: Timeline
    var rng: SplitMix, round = 0, generation = 0, count = 0, isCalm = false
    init(_ timeline: Timeline, seed: UInt64) { self.timeline = timeline; rng = SplitMix(seed: seed) }
    func calm() { isCalm = true }
    private func dawdle() async throws { if !isCalm, Bool.random(using: &rng) { try await Task.sleep(for: .microseconds(Int.random(in: 0...300, using: &rng))) } }

    func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        try await dawdle()
        generation += 1
        return Snapshot(generation: generation, app: AppInfo(bundleID: "a", name: "A"), elements: [
            UIElement(id: .init(generation: generation, index: 0), role: "TextArea", label: "Body", value: "\(count)"),
            UIElement(id: .init(generation: generation, index: 1), role: "Button", label: "Send", frame: Rect(x: 0, y: 0, width: 10, height: 10)),
        ])
    }
    func perform(_ action: Action, in snapshot: Snapshot) async throws {
        let mine = round
        for _ in 0..<3 {
            try await dawdle()
            try Task.checkCancellation()
            guard mine == round else { throw CancellationError() }
        }
        count += 1
        timeline.add(.effect(action))
    }
    func releaseAll() { round += 1 }
}

/// Writes the name of its task, so that a step can be told from one of another task.
final class MoodyModel: ModelClient {
    let profile = ModelProfile(id: "moody", trust: .standard)
    let rng: Mutex<SplitMix>, isCalm = Mutex(false)
    init(seed: UInt64) { rng = Mutex(SplitMix(seed: seed)) }

    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        let mood = isCalm.withLock { $0 } ? 0 : rng.withLock { Int.random(in: 0..<20, using: &$0) }, task = history.userWords[0]
        return AsyncThrowingStream { out in
            let work = Task {
                switch mood {
                case 0...2: out.yield(.finished(summary: "ok"))
                case 3...10: for _ in 0..<(mood % 3 + 1) { out.yield(.action(.type(task, into: history.find("Body")))) }
                case 11...15: out.yield(.action(.click(history.find("Send"))))
                case 16: out.yield(.show(.mark(.arrow, at: history.find("Send"), text: "x")))
                case 17: return out.finish(throwing: ModelError.offline)
                case 18: out.yield(.action(.openApp("Nowhere")))
                default: try? await Task.sleep(for: .seconds(3600))
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
}

@Suite(.timeLimit(.minutes(2))) struct RandomTests {
    static let runs = Int(ProcessInfo.processInfo.environment["SESSION_RUNS"] ?? "") ?? 4000

    /// Any commands at any moment, several at once: what must never happen does not, and the session never gets stuck.
    @Test func noOrderOfCommandsBreaksIt() async {
        await withTaskGroup(of: String?.self) { group in
            var next = 0
            func start() { let seed = UInt64(next); next += 1; group.addTask { await Self.run(seed).map { "run \(seed), \($0)" } } }
            for _ in 0..<min(16, Self.runs) { start() }
            for await fault in group {
                if let fault { Issue.record("\(fault)") }
                if next < Self.runs { start() }
            }
        }
    }

    static func run(_ seed: UInt64) async -> String? {
        var rng = SplitMix(seed: seed)
        let timeline = Timeline(), desk = SlowDesk(timeline, seed: seed &+ 1_000_000), model = MoodyModel(seed: seed &+ 2_000_000)
        var timing = Bench.quick
        (timing.settle, timing.settlePoll, timing.rest, timing.quietCheck) = (.milliseconds(1), .microseconds(100), .zero, .microseconds(200))
        let bench = Bench(driver: desk, timing: timing, { $0.logDays = 0; $0.resume = seed % 2 == 0 ? .automatic : .ask; $0.maxSteps = 200; $0.strongerModel = nil }, onChange: { timeline.add(.state($0)) })
        bench.shelf.models.withLock { $0[Preferences().model] = model }
        bench.watcher.state.withLock { $0.mayResume = true }
        var approvals = 0, names = 0
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Int.random(in: 4...14, using: &rng) {
                let command: SessionCommand?
                switch Int.random(in: 0..<20, using: &rng) {
                case 0...4: names += 1; command = .submit("t\(names)")
                case 5: names += 1; command = .showMe("t\(names)")
                case 6...7: names += 1; command = .enqueue("q\(names)")
                case 8: command = bench.last.queue.randomElement(using: &rng).map { .dequeue($0.id) }
                case 9...10: command = .stop
                case 11: command = .pause
                case 12...13: command = .resume
                case 14...16:
                    let isYes = Bool.random(using: &rng)
                    command = bench.last.question.map { .answer($0.id, isYes ? .approved(.click) : .denied) }
                    if isYes, command != nil { approvals += 1 }
                case 17: command = .erase(nil)
                case 18: command = nil; bench.watcher.signal(.pause)
                default: command = nil; bench.watcher.signal(Bool.random(using: &rng) ? .stop : .pause)
                }
                if let command {
                    // Queueing has an order only when each is sent after the one before.
                    var isAlone = Bool.random(using: &rng)
                    if case .enqueue = command { isAlone = true }
                    if isAlone { await bench.session.send(command) } else { group.addTask { await bench.session.send(command) } }
                    if command == .stop, isAlone { timeline.add(.note("stopped")) }
                }
                if Bool.random(using: &rng) { try? await Task.sleep(for: .microseconds(Int.random(in: 0...1500, using: &rng))) }
            }
        }
        // Whatever state it is in, the person can go on from there.
        model.isCalm.withLock { $0 = true }
        await desk.calm()
        await bench.session.send(.stop)
        if bench.last.hasTask { return "stop did not stop: \(bench.last)" }
        for item in bench.last.queue { await bench.session.send(.dequeue(item.id)) }
        await bench.session.send(.stop)
        await bench.session.send(.submit("t0"))
        let end = ContinuousClock.now + .seconds(10)
        while bench.last.ending != .completed("ok") {
            if ContinuousClock.now > end { return "it is stuck: \(bench.last)" }
            try? await Task.sleep(for: .microseconds(500))
        }
        return timeline.fault(approvals: approvals)
    }
}
