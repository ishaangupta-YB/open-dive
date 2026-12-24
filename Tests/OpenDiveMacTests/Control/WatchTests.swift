import AppKit
import Carbon.HIToolbox
import OpenDiveCore
@testable import OpenDiveMac
import Synchronization
import Testing

extension Live { @Suite struct WatchTests {
    final class Signals: Sendable {
        private let list = Mutex<[TakeoverDetector.Signal]>([])
        func add(_ s: TakeoverDetector.Signal) { list.withLock { $0.append(s) } }
        /// What has arrived since the last time, after giving it a moment.
        func next(after ms: Int = 60) async throws -> [TakeoverDetector.Signal] {
            try await Task.sleep(for: .milliseconds(ms))
            return list.withLock { l in defer { l = [] }; return l }
        }
    }

    /// Changeable by the test, for what a hosted machine cannot really do: lock, sleep, lose a permission.
    final class World: Sendable {
        let now = Mutex(Surroundings.now())
        func change(_ f: (inout Surroundings) -> Void) { now.withLock { f(&$0) } }
        func look() -> Surroundings { now.withLock { s in s.clock = .now; s.awake = .now; return s } }
    }

    @Test func thePersonAlwaysWins() async throws {
        let signals = Signals(), monitor = TakeoverMonitor(onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Plain")
        #expect(monitor.isWatching)
        _ = try await signals.next(after: 300)

        // Everything we do ourselves, first.
        #expect(try await desktop.attempt { .type("our own text", into: .element(try $0.id("Plain"))) } == nil)
        #expect(try await desktop.attempt { .click(.element(try $0.id("Slow")), count: 2, modifiers: .shift) } == nil)
        #expect(try await desktop.attempt { .scroll(.element(try $0.id("Correcting")), dx: 0, dy: 50) } == nil)
        #expect(try await desktop.attempt { _ in .key(.escape) } == nil)
        #expect(try await signals.next() == [])

        // Escape twice, with a text field focused.
        try await stage.run("focus Plain")
        Hardware.key(kVK_Escape)
        #expect(try await signals.next() == [.pause])
        Hardware.key(kVK_Escape)
        #expect(try await signals.next() == [.stop])
        let p = Hardware.pointer
        Hardware.move(to: CGPoint(x: p.x + 5, y: p.y))
        #expect(try await signals.next(after: 300) == [], "a bumped desk")
        for i in 1...4 { Hardware.move(to: CGPoint(x: p.x + Double(i) * 10, y: p.y)) }
        #expect(try await !signals.next().isEmpty)
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        #expect(try await signals.next() == [.pause])
        Hardware.key(kVK_Shift)
        #expect(try await !signals.next().isEmpty)
    }

    /// The panel stands in for our own bar, with its text field focused.
    @Test @MainActor func escapeWorksInOurOwnBar() async throws {
        let signals = Signals(), monitor = TakeoverMonitor(onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        final class Bar: NSPanel { override var canBecomeKey: Bool { true } }
        let app = NSApplication.shared, bar = Bar(contentRect: NSRect(x: 300, y: 500, width: 300, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        app.setActivationPolicy(.accessory)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        bar.contentView?.addSubview(field)
        bar.isReleasedWhenClosed = false
        defer { bar.close() }
        bar.makeKeyAndOrderFront(nil)
        bar.makeFirstResponder(field)
        func pump(_ seconds: Double) -> [UInt16] {
            var keys: [UInt16] = []
            let end = Date(timeIntervalSinceNow: seconds)
            while let e = app.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
                if e.type == .keyDown { keys.append(e.keyCode) }
                app.sendEvent(e)
            }
            return keys
        }
        _ = pump(0.3)
        _ = try await signals.next()
        Hardware.key(kVK_Escape)
        Hardware.key(kVK_Escape)
        #expect(pump(0.3) == [UInt16(kVK_Escape), UInt16(kVK_Escape)], "the bar itself had the keyboard")
        #expect(try await signals.next() == [.pause, .stop])
    }

    @Test func losingSightOfThePersonPauses() async throws {
        let signals = Signals(), world = World(), monitor = TakeoverMonitor(look: world.look, onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        #expect(try await signals.next(after: 400) == [])
        #expect(monitor.isWatching)
        let losses: [(String, @Sendable (inout Surroundings) -> Void)] = [
            ("locked or another user", { $0.isAway = true }), ("asleep", { $0.isAsleep = true }), ("password field", { $0.isSecureInput = true }),
            ("access taken away", { $0.access = .none }), ("access narrowed", { $0.access = .scoped }),
        ]
        for (name, lose) in losses {
            let before = world.now.withLock { $0 }
            world.change(lose)
            #expect(try await signals.next(after: 600) == [.pause], "\(name)")
            #expect(!monitor.isWatching && !monitor.mayResume(after: .run, sameApp: true), "\(name)")
            world.change { $0 = before }
            #expect(try await signals.next(after: 600) == [], "\(name): coming back is not a reason to pause")
        }
        world.change { $0.displays.append(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        #expect(try await signals.next(after: 600) == [.pause], "display change")
        monitor.disableTap()
        #expect(try await signals.next(after: 600) == [.pause], "tap disabled")
        #expect(monitor.isWatching, "and it is switched on again")
    }

    @Test func aRealPasswordFieldPausesAndRealSurroundingsAreCheap() async throws {
        let now = Surroundings.now()
        #expect(!now.needsPause, "\(now)")
        let times = (0..<40).map { _ in let t = uptime(); _ = Surroundings.now(); return milliseconds(since: t) }
        print("METRIC watch_ms p50=\(percentile(times, 0.5)) max=\(times.max() ?? 0)")
        #expect(percentile(times, 0.5) < 5) // four times a second, so under 2% of one core
        let signals = Signals(), monitor = TakeoverMonitor(onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        let stage = try await Stage("fields", in: MacDesktop())
        _ = try await signals.next(after: 300)
        try await stage.run("focus Secret")
        #expect(try await signals.next(after: 600) == [.pause])
    }
}
}

@Suite struct SurroundingsTests {
    @Test func sleepShowsAsTimeThatPassedUnseen() {
        let old = Surroundings.now()
        var now = old
        now.clock += .seconds(5)
        now.awake += .seconds(5)
        #expect(!now.isWorse(than: old))
        now.clock += .seconds(60)
        #expect(now.isWorse(than: old))
    }
}
