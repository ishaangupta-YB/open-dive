import AppKit
import OpenDiveCore
import OpenDiveMac
import Synchronization
import Testing

/// Stops at random moments. The driver is never cancelled, so it has to hold the line by itself. What
/// happened afterwards is read from the fixture's log and from a tap on the session, not from the driver.
extension Live { @Suite struct StopTests {
    static func action(_ i: Int, _ s: Snapshot) throws -> Action {
        switch i % 4 {
        case 0: return .type(String(repeating: "abcdefgh", count: 20))
        case 1: return .click(.element(try s.id("Pad")), count: 3)
        case 2:
            let p = try s.center("Pad")
            return .drag(from: .point(Point(x: p.x - 80, y: p.y)), to: .point(Point(x: p.x + 80, y: p.y)))
        default: return .scroll(.element(try s.id("Page")), dx: 0, dy: 1500)
        }
    }

    struct Outcome { var stops: [Double] = [], midway = 0, late: [String] = [], held = 0, slowest = 0.0 }

    static func run(_ count: Int, freezing: Bool) async throws -> Outcome {
        let desktop = MacDesktop(), tap = try EventRecorder()
        defer { tap.stop() }
        var out = Outcome(), stage: Stage?
        for i in 0..<count {
            // A fresh scene now and then keeps its log short.
            if i % 200 == 0 { stage = try await Stage("controls", in: desktop) }
            guard let stage else { break }
            try await stage.run("reset")
            try await stage.run("pad")
            if i % 200 == 0 { try await stage.settle(in: desktop) }
            let s = try await desktop.observe(.elements), action = try Self.action(i, s), mark = stage.mark
            tap.clear()
            if freezing { stage.send("freeze 400", after: .random(in: 0.1...40)) }
            // The barrier is for what has begun. An action that begins later is stopped by being cancelled, which
            // the runner does first, so the stop must not get in before this one.
            let begun = Atomic(false)
            let work = Task { begun.store(true, ordering: .relaxed); try await desktop.perform(action, in: s) }
            while !begun.load(ordering: .relaxed) { try await Task.sleep(for: .microseconds(100)) }
            try await Task.sleep(for: .microseconds(Int.random(in: 500...130_000)))
            let start = uptime()
            await desktop.releaseAll()
            let end = uptime()
            out.stops.append(Double(end - start) / 1e6)
            if case .failure = await work.result { out.midway += 1 }
            try await stage.run("done") // answers only once it has worked through everything it was sent
            try await Task.sleep(for: .milliseconds(20))
            let sent = stage.records("event", since: mark).filter { UInt64($0.words[0])! > end }.map { "\(action) \($0.words)" }
            let seen = tap.own.filter { $0.posted > end }.map { "\(action) type \($0.type.rawValue)" }
            out.late += sent + seen
            out.slowest = max(out.slowest, tap.own.map { Double($0.arrived) - Double(end) }.max().map { $0 / 1e6 } ?? 0)
            if Hardware.isButtonDown { out.held += 1 }
        }
        return out
    }

    @Test func nothingIsPostedAfterAStop() async throws {
        let count = runs(40, full: 1000), out = try await Self.run(count, freezing: false)
        print("METRIC stop_ms p50=\(percentile(out.stops, 0.5)) p99=\(percentile(out.stops, 0.99)) midway=\(out.midway) of \(count) late=\(out.late.count) held=\(out.held) last_arrival_ms=\(out.slowest)")
        #expect(out.late == [])
        #expect(out.held == 0)
        #expect(percentile(out.stops, 0.99) <= 50)
        #expect(out.midway > count / 4)
    }

    @Test func aFrozenAppCannotDelayAStop() async throws {
        let count = runs(12, full: 100), out = try await Self.run(count, freezing: true)
        print("METRIC frozen_stop_ms p50=\(percentile(out.stops, 0.5)) p99=\(percentile(out.stops, 0.99)) midway=\(out.midway) of \(count) late=\(out.late.count) held=\(out.held)")
        #expect(out.late == [])
        #expect(out.held == 0)
        #expect(percentile(out.stops, 0.99) <= 50)
    }

    /// Text given through accessibility leaves no events, so the field's own changes are what counts.
    @Test func textStopsWithTheCall() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop), text = String(repeating: "abcdefghij", count: 100)
        var after: [Int] = [], stops: [Double] = []
        for i in 0..<runs(12, full: 100) {
            let field = i % 2 == 0 ? "Plain" : "Slow"
            try await stage.run("clear \(field)")
            let s = try await desktop.observe(.elements), id = try s.id(field), mark = stage.mark
            if i % 4 >= 2 { stage.send("freeze 300", after: .random(in: 1...60)) }
            let work = Task { try await desktop.perform(.type(text, into: .element(id)), in: s) }
            try await Task.sleep(for: .milliseconds(.random(in: 10...150)))
            let start = uptime()
            await desktop.releaseAll()
            let end = uptime()
            stops.append(Double(end - start) / 1e6)
            _ = await work.result
            let final = try await stage.value(field).shown
            #expect(text.hasPrefix(final) && final.count < text.count)
            let before = stage.records("text", since: mark).last { $0.at <= end }.flatMap { Int($0.words[1]) } ?? 0
            after.append(final.count - before)
        }
        print("METRIC text_after_stop max=\(after.max() ?? 0) times=\(after.filter { $0 > 0 }.count) of \(after.count) stop_ms_p99=\(percentile(stops, 0.99))")
        // At most the one piece that was already with the app.
        #expect((after.max() ?? 0) <= 32)
        #expect(percentile(stops, 0.99) <= 50)
    }

    @Test func aStoppedDragDropsNothing() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop), tap = try EventRecorder()
        defer { tap.stop() }
        let signals = WatchTests.Signals(), monitor = TakeoverMonitor(onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        _ = try await signals.next(after: 300)
        var finished = 0
        for _ in 0..<runs(6, full: 30) {
            try await stage.run("reset")
            let s = try await desktop.observe(.elements), mark = stage.mark
            let work = Task { try await desktop.perform(.drag(from: .element(s.id("Parcel")), to: .element(s.id("Shelf"))), in: s) }
            try await stage.wait(for: "the parcel being lifted", since: mark) { $0.kind == "lifted" }
            try await Task.sleep(for: .milliseconds(.random(in: 0...120)))
            await desktop.releaseAll()
            let result = await work.result
            try await Task.sleep(for: .milliseconds(300))
            // The fixture says "lifted" late, so now and then the drag was over before the stop.
            if case .success = result { finished += 1 } else { #expect(stage.records("dropped", since: mark).map { $0.words } == []) }
            #expect(!Hardware.isButtonDown)
        }
        #expect(finished <= runs(6, full: 30) / 2)
        print("METRIC stopped_drags=\(runs(6, full: 30) - finished) finished_before=\(finished) called_off_with_escape=\(tap.own.filter { $0.type == .keyDown }.count)")
        #expect(try await signals.next() == [], "our Escape was taken for the person's")
    }

    /// Going back to the start would press the button the drag began on.
    @Test func aStoppedDragFromAButtonDoesNotPressIt() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop), s = try await desktop.observe(.elements)
        let work = Task { try await desktop.perform(.drag(from: .element(s.id("Target")), to: .element(s.id("Pad"))), in: s) }
        try await stage.wait(for: "the drag") { $0.kind == "event" && $0.words[1] == "dragged" || $0.kind == "event" && $0.words[1] == "down" }
        try await Task.sleep(for: .milliseconds(160))
        await desktop.releaseAll()
        _ = await work.result
        try await Task.sleep(for: .milliseconds(100))
        #expect(stage.records("pressed").isEmpty)
        #expect(!Hardware.isButtonDown)
    }

    @Test func aStopDuringAPressNeitherWaitsNorPressesAgain() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop), s = try await desktop.observe(.elements)
        for _ in 0..<runs(5, full: 20) {
            let mark = stage.mark
            stage.send("freeze 400", after: .random(in: 0.1...6))
            let work = Task { try await desktop.perform(.click(.element(s.id("Target"))), in: s) }
            try await Task.sleep(for: .milliseconds(.random(in: 3...30)))
            let start = uptime()
            await desktop.releaseAll()
            #expect(milliseconds(since: start) <= 50)
            _ = await work.result
            try await stage.run("done")
            try await Task.sleep(for: .milliseconds(50))
            #expect(stage.records("pressed", since: mark).count <= 1)
            #expect(stage.records("event", since: mark).filter { $0.words[1] == "down" }.isEmpty)
        }
    }

    @Test func nothingStaysPressedWhenTheTargetCrashes() async throws {
        let desktop = MacDesktop()
        for i in 0..<runs(2, full: 6) {
            let stage = try await Stage("controls", in: desktop), s = try await desktop.observe(.elements)
            stage.send("crash", after: .random(in: 60...150))
            _ = try? await desktop.perform(Self.action(i % 2 + 1, s), in: s)
            try await Task.sleep(for: .milliseconds(100))
            #expect(!Hardware.isButtonDown)
        }
    }
}
}
