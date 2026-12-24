import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Synchronization
import OpenDiveCore

/// The only file allowed to post input events. Every event carries our tag so the takeover monitor can
/// tell it from a person's. Keys go down and up in one breath, so only a mouse button is ever held, and
/// it is remembered so it can always be released.
final class InputPoster: Sendable {
    static let tag: Int64 = 0x0D17E

    enum Route: Sendable, Hashable {
        /// The way hardware events travel: to whatever is in front, or under the pointer.
        case session
        /// Straight to one app, so it cannot land in another that comes to the front meanwhile.
        case process(pid_t)
    }

    /// Runs right before an event goes out, and throws when the target is no longer the one that was meant.
    typealias Check = () throws -> Void

    private struct Press { var button: CGMouseButton, at: CGPoint, home: CGPoint, clicks: Int, flags: CGEventFlags }
    /// `round` goes up on every release. Posting and releasing share this lock, so once `releaseAll` has
    /// raised it, nothing from an earlier round can still get out.
    private struct State { var press: Press?; var round = 0; var effects = 0 }
    private let state = Mutex(State())
    @TaskLocal private static var round = 0

    /// Modifiers the person is holding must not leak into our events, and our events must not mute their
    /// mouse, which macOS does for a quarter of a second by default. Never changed after this.
    private nonisolated(unsafe) static let source: CGEventSource? = {
        let source = CGEventSource(stateID: .privateState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    /// Everything posted inside `work` belongs to the round that is open now.
    func inRound<T: Sendable>(isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> T) async throws -> T {
        try await Self.$round.withValue(state.withLock { $0.round }, operation: work)
    }

    /// For effects that are neither events nor accessibility calls, such as opening an app.
    func checkRound() throws {
        try Task.checkCancellation()
        guard state.withLock({ $0.round }) == Self.round else { throw CancellationError() }
    }

    /// For effects that are not events, such as an accessibility press. `releaseAll` knows about them.
    func effect<T>(_ work: () -> T) throws -> T {
        try Task.checkCancellation()
        let round = Self.round
        try state.withLock { s in
            guard s.round == round else { throw CancellationError() }
            s.effects += 1
        }
        defer { state.withLock { $0.effects -= 1 } }
        return work()
    }

    /// Lets go of the mouse button and closes the round. Never waits for an app that does not answer.
    func releaseAll() {
        state.withLock { s in
            s.round += 1
            Self.letGo(&s)
        }
        // An accessibility action that has been sent cannot be taken back. A healthy app finishes it in a
        // moment, and then nothing at all happens after we return.
        let deadline = ContinuousClock.now + .milliseconds(20)
        while state.withLock({ $0.effects > 0 }), ContinuousClock.now < deadline { usleep(200) }
    }

    // MARK: Mouse

    /// Moves there and waits for the pointer to arrive, so that hover states and tracking areas see it first.
    func move(to p: CGPoint, isolation: isolated (any Actor)? = #isolation, check: Check) async throws {
        try post([Self.mouse(.mouseMoved, p)], to: .session, check: check)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(4))
            if let now = CGEvent(source: nil)?.location, abs(now.x - p.x) < 1, abs(now.y - p.y) < 1 { break }
        }
        try await Task.sleep(for: .milliseconds(16))
    }

    func click(at p: CGPoint, button: CGMouseButton, count: Int, flags: CGEventFlags, isolation: isolated (any Actor)? = #isolation, check: Check) async throws {
        try await move(to: p, check: check)
        for n in 1...max(1, count) {
            if n > 1 { try await Task.sleep(for: .milliseconds(30)) }
            try press(Press(button: button, at: p, home: p, clicks: n, flags: flags), check: check)
            try? await Task.sleep(for: .milliseconds(20)) // some controls ignore an instant click
            release()
        }
    }

    /// `drop` runs right before the button is let go. Unless everything went well the button is released where
    /// it was pressed, so an interrupted drag never drops its load on whatever is under the pointer.
    func drag(from a: CGPoint, to b: CGPoint, isolation: isolated (any Actor)? = #isolation, lift: Check, along: Check, drop: Check) async throws {
        try await move(to: a, check: lift)
        try press(Press(button: .left, at: a, home: a, clicks: 1, flags: []), check: lift)
        defer { release() }
        try await Task.sleep(for: .milliseconds(50))
        let steps = Int(min(60, max(12, hypot(b.x - a.x, b.y - a.y) / 12)))
        for i in 1...steps {
            let t = Double(i) / Double(steps), p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            try post([Self.mouse(.leftMouseDragged, p, clicks: 1)], to: .session, note: { $0.press?.at = p }, check: along)
            try await Task.sleep(for: .milliseconds(8))
        }
        // Drop targets need a moment to notice what is above them.
        try await Task.sleep(for: .milliseconds(100))
        try post([Self.mouse(.leftMouseDragged, b, clicks: 1)], to: .session, note: { $0.press?.home = b }, check: drop)
    }

    /// Positive `dy` shows what is further down, whatever the person's scroll direction is set to.
    func scroll(at p: CGPoint, dx: Double, dy: Double, isolation: isolated (any Actor)? = #isolation, check: Check) async throws {
        try await move(to: p, check: check)
        let steps = max(1, Int((max(abs(dx), abs(dy)) / 100).rounded(.up)))
        for i in 1...steps {
            // Whole pixels that add up to exactly what was asked for.
            func part(_ total: Double) -> Int32 { Int32(clamping: Int(total * Double(i) / Double(steps)) - Int(total * Double(i - 1) / Double(steps))) }
            guard let e = CGEvent(scrollWheelEvent2Source: Self.source, units: .pixel, wheelCount: 2, wheel1: -part(dy), wheel2: -part(dx), wheel3: 0) else {
                throw DriverError.unsupported("scroll")
            }
            try post([e], to: .session, check: check)
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    // MARK: Keyboard

    /// Independent of the keyboard layout. At most 20 UTF-16 units, the most one event can carry.
    func text(_ s: String, to route: Route, check: Check) throws {
        let units = Array(s.utf16)
        try post([true, false].map { down in
            let e = CGEvent(keyboardEventSource: Self.source, virtualKey: 0, keyDown: down)
            e?.flags = []
            e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            return e
        }, to: route) { try check(); try Self.refuseSecureInput() }
    }

    func key(_ stroke: KeyStroke, to route: Route, check: Check) throws {
        // Apps read the modifiers from the key event. The system's own shortcuts, such as the app
        // switcher, also wait for the modifier keys themselves to go down and up.
        let modifiers = route == .session ? stroke.modifierKeys : []
        var events: [CGEvent?] = [], flags: CGEventFlags = []
        func add(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags) {
            let e = CGEvent(keyboardEventSource: Self.source, virtualKey: code, keyDown: down)
            // Arrows and function keys come with flags of their own.
            if let e { e.flags = e.flags.intersection([.maskNumericPad, .maskSecondaryFn]).union(flags) }
            events.append(e)
        }
        for (code, flag) in modifiers { flags.insert(flag); add(code, true, flags) }
        add(stroke.code, true, stroke.flags)
        add(stroke.code, false, stroke.flags)
        for (code, flag) in modifiers.reversed() { flags.remove(flag); add(code, false, flags) }
        try post(events, to: route) { try check(); try Self.refuseSecureInput() }
    }

    /// Some process is reading a password, so no key may go anywhere.
    static func refuseSecureInput() throws {
        if IsSecureEventInputEnabled() { throw DriverError.secureInputActive }
    }

    // MARK: Posting

    private func press(_ press: Press, check: Check) throws {
        let down: CGEventType = press.button == .left ? .leftMouseDown : press.button == .right ? .rightMouseDown : .otherMouseDown
        try post([Self.mouse(down, press.at, press.button, press.flags, clicks: press.clicks)], to: .session, note: { $0.press = press }, check: check)
    }

    private func release() { state.withLock { Self.letGo(&$0) } }

    private static func letGo(_ s: inout State) {
        guard let press = s.press else { return }
        s.press = nil
        let up: CGEventType = press.button == .left ? .leftMouseUp : press.button == .right ? .rightMouseUp : .otherMouseUp
        if press.at != press.home { send(mouse(.leftMouseDragged, press.home, clicks: press.clicks), to: .session) }
        send(mouse(up, press.home, press.button, press.flags, clicks: press.clicks), to: .session)
    }

    private static func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, _ flags: CGEventFlags = [], clicks: Int = 0) -> CGEvent? {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)
        e?.flags = flags
        if clicks > 0 { e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        return e
    }

    /// Posts all of them or none. `note` records what they leave held down.
    private func post(_ events: [CGEvent?], to route: Route, note: (inout State) -> Void = { _ in }, check: Check) throws {
        guard !events.contains(where: { $0 == nil }) else { throw DriverError.unsupported("macOS would not create the event") }
        try Task.checkCancellation()
        try check()
        let round = Self.round
        try state.withLock { s in
            guard s.round == round else { throw CancellationError() }
            for e in events { Self.send(e, to: route) }
            note(&s)
        }
    }

    private static func send(_ e: CGEvent?, to route: Route) {
        guard let e else { return }
        e.setIntegerValueField(.eventSourceUserData, value: tag)
        // It was made before the check, which may have waited for a slow app.
        e.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        switch route {
        case .session: e.post(tap: .cghidEventTap)
        case .process(let pid): e.postToPid(pid)
        }
    }
}
