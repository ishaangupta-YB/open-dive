import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

/// S-16 and F-48.
@Suite(.timeLimit(.minutes(1))) struct SessionLimitTests {
    static let typing: ScriptedModel.Turn = { h in [.usage(TokenUsage(input: 10, dollars: 0.1)), .action(.type("a", into: h.find("Body")))] }

    @Test func everyLimitEndsATask() async {
        let steps = Bench(Array(repeating: Self.typing, count: 99), items: LiveSessionTests.page) { $0.maxSteps = 3; $0.maxTaskDollars = nil }
        #expect(await steps.run("x").ending == .limitReached("step limit") && steps.last.steps == 3)
        let task = Bench(Array(repeating: Self.typing, count: 99), items: LiveSessionTests.page) { $0.maxTaskDollars = 0.25 }
        #expect(await task.run("x").ending == .limitReached("spending limit"))
        #expect(await task.desk.performed.count == 2)
        let unknown = Bench([{ _ in [.usage(TokenUsage(dollars: nil)), .finished(summary: "x")] }])
        guard case .limitReached(let why) = await unknown.run("x").ending else { Issue.record("no limit"); return }
        #expect(why.contains("price is unknown"))
    }

    @Test func minutesEndATaskThatHangs() async {
        var timing = Bench.quick
        timing.minute = .milliseconds(50)
        let bench = Bench([{ _ in try await hang() }], timing: timing) { $0.maxMinutes = 2 }
        #expect(await bench.run("x").ending == .limitReached("time limit"))
    }

    @Test func theSessionHasALimitOfItsOwn() async {
        let bench = Bench(Array(repeating: Self.typing, count: 99), items: LiveSessionTests.page) { $0.maxTaskDollars = 0.25; $0.maxSessionDollars = 0.45 }
        _ = await bench.run("x")
        #expect(await bench.run("y").ending == .limitReached("spending limit"))
        #expect(await bench.desk.performed.count == 3) // two in the first task, and the second may only spend what is left
        let end = await bench.run("z")
        #expect(end.phase == .failed("This session has reached its spending limit of $0.45. Raise it in Settings to go on."))
        #expect(abs(end.sessionDollars! - 0.5) < 0.001)
    }

    @Test func aStoppedTaskIsPaidForToo() async {
        let bench = Bench([Self.typing, { _ in try await hang() }], items: LiveSessionTests.page)
        await bench.session.send(.submit("x"))
        await bench.until { $0.steps == 1 && $0.sendingTo != nil }
        await bench.session.send(.stop)
        #expect(bench.last.sessionDollars == 0.1 && bench.last.spent.dollars == 0.1)
        _ = bench.model([{ _ in [.usage(TokenUsage(dollars: 0.2)), .finished(summary: "ok")] }])
        #expect(abs(await bench.run("y").sessionDollars! - 0.3) < 0.0001)
    }

    // MARK: One session on a Mac

    @Test func aSecondSessionIsRefusedUntilTheFirstIsGone() async {
        let folder = MemoryTests.folder()
        var first: Bench? = Bench([finish("ok")], folder: folder)
        _ = await first!.run("x")
        let second = Bench([finish("ok")], folder: folder)
        guard case .failed(let why) = await second.run("x").phase else { Issue.record("two sessions"); return }
        #expect(why.contains("already running"))
        #expect(await second.desk.observations == 0)
        first = nil
        #expect(await second.run("x").ending == .completed("ok"))
    }

    /// The lock dies with the process, however it ends.
    @Test func aSessionInAnotherProcessIsRefusedToo() async throws {
        let folder = PrivateFolder(url: MemoryTests.folder())
        try folder.make()
        let other = Process(), out = Pipe()
        other.executableURL = URL(filePath: "/usr/bin/perl")
        other.arguments = ["-e", "use Fcntl ':flock'; $| = 1; open(F, '>>', $ARGV[0]) or die; flock(F, LOCK_EX | LOCK_NB) or die; print 'held'; sleep 60", folder.path("session.lock")]
        other.standardOutput = out
        try other.run()
        #expect(out.fileHandleForReading.availableData == Data("held".utf8))
        let bench = Bench([finish("ok")], folder: folder.url)
        guard case .failed = await bench.run("x").phase else { Issue.record("two sessions"); return }
        kill(other.processIdentifier, SIGKILL)
        other.waitUntilExit()
        #expect(await bench.run("x").ending == .completed("ok"))
    }

    // MARK: The stronger model

    static let stuck: ScriptedModel.Turn = { h in [.usage(TokenUsage(dollars: 0.01)), .action(.openApp("Nowhere"))] }

    @Test func itTakesOverWithTheWholeHistoryAndItsPriceCounts() async {
        let opus = "openrouter:anthropic/claude-opus-5.6"
        let bench = Bench(Array(repeating: Self.stuck, count: 9)) { $0.strongerModel = opus }
        let strong = bench.model([{ _ in [.usage(TokenUsage(dollars: 0.2)), .finished(summary: "There is no such app.")] }], for: opus)
        let end = await bench.run("get the thing")
        #expect(end.ending == .completed("There is no such app.") && abs(end.spent.dollars! - 0.22) < 0.0001)
        #expect(strong.calls[0].userWords == ["get the thing"] && strong.calls[0].count { if case .result = $0 { true } else { false } } == 2)
        #expect(bench.shelf.states.withLock { $0.contains { $0.label == "Trying a stronger model" } })
    }

    /// A switch for measuring (P3B-F): first more thinking, which costs little, then the stronger model.
    @Test func theSameModelThinksHarderBeforeTheStrongerOneIsAsked() async {
        let opus = "openrouter:anthropic/claude-opus-5.6"
        for solves in [true, false] {
            let harder = ScriptedModel(solves ? [finish("I could not find it.")] : Array(repeating: Self.stuck, count: 9))
            let bench = Bench(Array(repeating: Self.stuck, count: 9), harder: harder) { $0.strongerModel = opus }
            let strong = bench.model([finish("There is no such app.")], for: opus)
            let end = await bench.run("get the thing")
            #expect(end.ending == .completed(solves ? "I could not find it." : "There is no such app."))
            #expect(harder.calls.count == (solves ? 1 : 2) && strong.calls.count == (solves ? 0 : 1))
            #expect(harder.calls[0].contains { if case .note(let n) = $0 { n.hasPrefix("You are stuck.") } else { false } })
            #expect(bench.shelf.states.withLock { $0.contains { $0.label == "Thinking harder" } && $0.contains { $0.label == "Trying a stronger model" } == !solves })
        }
    }

    @Test func withoutAKeyOrConsentItSaysSoAndStays() async {
        for (spec, words) in [("openrouter:anthropic/claude-opus-5.6", "No API key"), ("anthropic:claude-opus-5.6", "not agreed that Anthropic"), ("openrouter:somebody/new", "price is unknown")] {
            let bench = Bench(Array(repeating: Self.stuck, count: 9)) { $0.strongerModel = spec }
            if spec.hasPrefix("anthropic") { _ = bench.model([finish("must not be asked")], for: spec) }
            let end = await bench.run("get the thing")
            #expect(end.ending == .stalled("no progress after 4 attempts") && end.reply.answer.isEmpty && end.reply.notice.map { $0.contains("stronger model cannot help") && $0.contains(words) } == true, "\(end.reply)")
        }
    }

    /// 25,000 tokens a turn cost $0.10 there, so four turns need more than is left of $0.40.
    @Test func itIsNotAskedWhenTheMoneyIsNearlyGone() async {
        let opus = "openrouter:anthropic/claude-opus-5.6"
        for (cap, comes) in [(0.4, false), (0.6, true)] {
            let bench = Bench(Array(repeating: { _ in [.usage(TokenUsage(input: 25_000, dollars: 0.01)), .action(.openApp("Nowhere"))] }, count: 9)) { $0.strongerModel = opus; $0.maxTaskDollars = cap }
            let strong = bench.model([finish("There is no such app.")], for: opus)
            let end = await bench.run("get the thing")
            #expect(strong.calls.count == (comes ? 1 : 0) && end.reply.remarks.contains { $0.contains("not enough") } == !comes, "\(end)")
        }
    }
}
