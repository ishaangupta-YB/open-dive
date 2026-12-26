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

    /// The panel stands in for our own bar, which takes the keyboard while another app stays in front.
    @Test func escapeWorksInTheBar() async throws {
        let signals = Signals(), monitor = TakeoverMonitor(onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        let desktop = MacDesktop(), other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        try await other.run("bar")
        _ = try await signals.next(after: 300)
        let mark = other.mark
        Hardware.key(kVK_Escape)
        Hardware.key(kVK_Escape)
        #expect(try await signals.next(after: 200) == [.pause, .stop])
        #expect(other.records("event", since: mark).filter { $0.words[1] == "keyDown" }.map { $0.words[2] } == ["53", "53"], "the bar had the keyboard")
        _ = stage
    }

    /// The panel stands in for the bar again. A click on it steers the agent; one beside it is the person at work.
    @Test func clicksOnOurOwnWindowsAreNotATakeover() async throws {
        let signals = Signals(), ours = OwnWindows(), monitor = TakeoverMonitor(look: { .now() }, ours: ours, onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        let stage = try await Stage("other", in: MacDesktop())
        try await stage.run("bar")
        // A window reaches the screen a little later than its app asks for it.
        _ = try await signals.next(after: 300)
        let panel = try #require(WindowServer.windows().first { $0.processID == stage.app.processID && $0.frame.size.width == 300 })
        func click(_ p: Point<ScreenSpace>) {
            for type in [CGEventType.leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: p.x, y: p.y), mouseButton: .left)?.post(tap: .cghidEventTap) }
        }
        _ = try await signals.next(after: 300)
        click(panel.frame.center)
        #expect(try await signals.next() == [.pause], "it was not named as ours")
        ours.set([panel.id], haveKeyboard: true)
        click(panel.frame.center)
        Hardware.move(to: CGPoint(x: panel.frame.center.x + 200, y: panel.frame.center.y + 200))
        Hardware.key(kVK_Return)
        #expect(try await signals.next() == [])
        Hardware.key(kVK_ANSI_A)
        // The first of perhaps two: with several keyboards macOS passes a key on through its keyboard menu.
        #expect(try await signals.next().first == .pause, "typing in the bar")
        click(Point(x: panel.frame.maxX + 5, y: panel.frame.maxY + 5))
        #expect(try await signals.next() == [.pause])
        ours.set([panel.id], haveKeyboard: false)
        Hardware.key(kVK_Return)
        #expect(try await signals.next().first == .pause, "this Return was for the app")
    }

    /// Every task starts it anew. One that went on would report to a task that is over.
    @Test func aNewStartEndsTheOldOne() async throws {
        let old = Signals(), new = Signals(), watcher = MacWatcher()
        try #require(watcher.start { old.add($0) } && watcher.start { new.add($0) })
        defer { watcher.stop() }
        _ = try await new.next(after: 300)
        func press(_ button: CGMouseButton, _ types: [CGEventType]) { for t in types { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: Hardware.pointer, mouseButton: button)?.post(tap: .cghidEventTap) } }
        press(.center, [.otherMouseDown, .otherMouseUp])
        #expect(try await new.next() == [.pause])
        #expect(try await old.next(after: 0) == [])
        watcher.stop()
        press(.center, [.otherMouseDown, .otherMouseUp])
        #expect(try await new.next() == [])
        #expect(!watcher.isWatching)
    }

    /// Without a tap. The key is asked for, which a hosted machine can show for ordinary access only.
    @Test func scopedModeStillWatches() async throws {
        let signals = Signals(), world = World()
        world.change { $0.access = .scoped }
        let monitor = TakeoverMonitor(look: world.look, onSignal: signals.add)
        try #require(monitor.start())
        defer { monitor.stop() }
        let desktop = MacDesktop(access: { .scoped }), stage = try await Stage("fields", in: MacDesktop())
        try await stage.run("clear Plain")
        #expect(monitor.isWatching)
        for _ in 0..<2 { #expect(try await desktop.attempt { _ in .key(.escape) } == nil) }
        #expect(try await signals.next(after: 200) == [], "our own Escape")
        for expected in [[], [TakeoverDetector.Signal.stop]] {
            try await Hardware.hold(kVK_Escape, milliseconds: 80)
            #expect(try await signals.next(after: 100) == expected)
        }
        world.change { $0.isAway = true }
        #expect(try await signals.next(after: 600) == [.pause])
        #expect(!monitor.isWatching)
        world.change { $0.isAway = false }
        #expect(try await signals.next(after: 600) == [])
        #expect(monitor.isWatching)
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

/// A task may end in the moment it begins. A monitor that went on looking after that would do so until the app ends.
@Suite struct MonitorTests {
    private final class Weak { weak var it: TakeoverMonitor?; init(_ it: TakeoverMonitor) { self.it = it } }

    @Test(arguments: [ControlAccess.scoped, .full]) func stoppingAtOnceLeavesNothingBehind(_ access: ControlAccess) async throws {
        var now = Surroundings.now()
        now.access = access
        var all: [Weak] = [], began = 0
        for i in 0..<800 {
            let monitor = TakeoverMonitor(look: { [now] in now }, onSignal: { _ in })
            if monitor.start() { began += 1 }
            usleep(UInt32(i % 400)) // its thread gets a little further each time
            monitor.stop()
            all.append(Weak(monitor))
        }
        // Without permission there is no tap, and nothing to test.
        guard began > 0 else { return }
        try await Task.sleep(for: .milliseconds(700))
        #expect(all.filter { $0.it != nil }.count == 0, "of \(began)")
    }
}

@Suite struct PersonInputTests {
    /// Only an event that no process posted counts. Built here, because hardware cannot be had on a hosted Mac.
    @Test func onlyHardwareIsThePerson() throws {
        func event(pid: Int64, state: CGEventSourceStateID, tag: Int64 = 0) throws -> CGEvent {
            let e = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left))
            e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
            e.setIntegerValueField(.eventSourceStateID, value: Int64(state.rawValue))
            e.setIntegerValueField(.eventSourceUserData, value: tag)
            return e
        }
        #expect(PersonInput.isHardware(try event(pid: 0, state: .hidSystemState)))
        #expect(!PersonInput.isHardware(try event(pid: 624, state: .hidSystemState)))
        #expect(!PersonInput.isHardware(try event(pid: 0, state: .combinedSessionState)))
        #expect(!PersonInput.isHardware(try event(pid: 0, state: .privateState)))
        #expect(!PersonInput.isHardware(try event(pid: 0, state: .hidSystemState, tag: InputPoster.tag)))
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
