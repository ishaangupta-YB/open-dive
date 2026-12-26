import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Synchronization
import OpenDiveCore

/// The only file allowed to post input events. Every event carries our tag so the takeover monitor can
/// tell it from a person's. Keys and clicks go down and up in one breath, so nothing can change between the
/// two. What a drag or a ⌘-click leaves held is remembered, so it can always be released.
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

    /// `pasteboard` is how often the drag pasteboard had changed before, which tells whether something is being
    /// carried. Nil once the load is over its goal and only has to be let go.
    private struct Drag { var at: CGPoint, home: CGPoint, onControl: Bool, pasteboard: Int? }
    /// `round` goes up on every release. Posting and releasing share this lock, so once `releaseAll` has
    /// raised it, nothing from an earlier round can still get out.
    private struct State { var drag: Drag?; var holdsModifiers = false; var round = 0; var effects = 0 }
    private let state = Mutex(State())
    /// How the pointer travels and text appears. Checks and safety margins are the same at every pace.
    let pace = Mutex(Preferences.Pace.fast)
    /// One action: the round it began in, and whether anything has reached the screen for it.
    private final class Round: Sendable {
        let number: Int
        let hasActed = Atomic(false)
        init(_ number: Int) { self.number = number }
    }
    @TaskLocal private static var round: Round?

    /// Modifiers the person is holding must not leak into our events, and our events must not mute their
    /// mouse, which macOS does for a quarter of a second by default. Never changed after this.
    private nonisolated(unsafe) static let source: CGEventSource? = {
        let source = CGEventSource(stateID: .privateState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    /// Everything posted inside `work` belongs to the round that is open now. A target that changes after the
    /// first event is reported as an action half done, never as one that was not done.
    func inRound<T: Sendable>(isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> T) async throws -> T {
        let round = Round(state.withLock { $0.round })
        do { return try await Self.$round.withValue(round, operation: work) } catch let error as DriverError {
            guard round.hasActed.load(ordering: .relaxed) else { throw error }
            switch error {
            case .targetChanged(let why): throw DriverError.partlyDone(why)
            case .secureInputActive: throw DriverError.partlyDone("\(error)")
            default: throw error
            }
        }
    }

    /// For effects that are neither events nor accessibility calls, such as opening an app.
    func checkRound() throws {
        try Task.checkCancellation()
        guard state.withLock({ $0.round }) == Self.round?.number else { throw CancellationError() }
    }

    /// For effects that are not events, such as an accessibility press. `releaseAll` knows about them.
    /// `isPreparation` changes nothing the person would notice, such as moving the focus.
    func effect<T>(isPreparation: Bool = false, _ work: () -> T) throws -> T {
        try Task.checkCancellation()
        let round = Self.round
        try state.withLock { s in
            guard s.round == round?.number else { throw CancellationError() }
            s.effects += 1
        }
        if !isPreparation { round?.hasActed.store(true, ordering: .relaxed) }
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

    /// Where the agent's pointer on the overlay went last. The first way begins at the person's.
    private let lastPlace = Mutex<CGPoint?>(nil)

    /// Waits for as long as the pointer on the overlay takes to get there, and takes the system's along when it will be needed.
    /// Seeing where the agent goes is what a slower pace is for. At the fast one it is simply there.
    func arrive(at p: CGPoint, byHand: Bool, isolation: isolated (any Actor)? = #isolation) async throws {
        let pace = pace.withLock { $0 }, mouse = CGEvent(source: nil)?.location ?? p
        let from = lastPlace.withLock { last in defer { last = p }; return last ?? mouse }
        guard pace != .fast else { return }
        let goal = Point<ScreenSpace>(x: p.x, y: p.y), seconds = Glide.duration(hypot(p.x - from.x, p.y - from.y), pace)
        guard byHand, hypot(p.x - mouse.x, p.y - mouse.y) > 8 else { return try await Task.sleep(for: .seconds(seconds)) }
        let glide = Glide(from: Point(x: mouse.x, y: mouse.y), to: goal, pace: pace), clock = ContinuousClock(), start = clock.now
        let whole = Duration.seconds(max(seconds, glide.duration))
        // By the clock and not by counting, or a busy Mac would make it crawl. The last step belongs to the action, which checks first.
        while case let past = clock.now - start, past < whole {
            let place = glide.place(at: past / whole)
            try post([Self.mouse(.mouseMoved, CGPoint(x: place.x, y: place.y))], to: .session, check: {})
            try await Task.sleep(for: .milliseconds(8))
        }
    }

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
        let (down, up): (CGEventType, CGEventType) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseUp)
        default: (.otherMouseDown, .otherMouseUp)
        }
        try await move(to: p, check: check)
        defer { state.withLock { Self.letGo(&$0) } }
        for n in 1...max(1, count) {
            try post([Self.mouse(down, p, button, flags, clicks: n), Self.mouse(up, p, button, flags, clicks: n)], to: .session,
                     note: { $0.holdsModifiers = !flags.isEmpty }, check: check)
            // Between clicks, and for apps that ask the system which modifiers are held instead of reading the event.
            if n < count || !flags.isEmpty { try await Task.sleep(for: .milliseconds(30)) }
        }
    }

    /// `drop` runs right before the button is let go. An interrupted drag ends as a person would end it: Escape
    /// calls off a drag that carries something, in AppKit and on web pages, and then the button is released where
    /// the drag began. If that is something to click, such as a link, it is released where the pointer is, since
    /// some browsers still see a click after Escape. Escape is only sent when something is being carried: in a
    /// dialog it would close the dialog. Beginning to carry is what writes to the drag pasteboard, a little late, so
    /// a stop goes home first, gives the app a moment to notice both, and asks again before it lets go.
    func drag(from a: CGPoint, to b: CGPoint, onControl: Bool, isolation: isolated (any Actor)? = #isolation, lift: Check, along: Check, drop: Check) async throws {
        try await move(to: a, check: lift)
        let before = NSPasteboard(name: .drag).changeCount
        try post([Self.mouse(.leftMouseDown, a, clicks: 1)], to: .session, note: { $0.drag = Drag(at: a, home: a, onControl: onControl, pasteboard: before) }, check: lift)
        defer { state.withLock { Self.letGo(&$0) } }
        try await Task.sleep(for: .milliseconds(50))
        let steps = Int(min(60, max(12, hypot(b.x - a.x, b.y - a.y) / 12)))
        for i in 1...steps {
            let t = Double(i) / Double(steps), p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            try post([Self.mouse(.leftMouseDragged, p, clicks: 1)], to: .session, note: { $0.drag?.at = p }, check: along)
            try await Task.sleep(for: .milliseconds(8))
        }
        // Drop targets need a moment to notice what is above them.
        try await Task.sleep(for: .milliseconds(100))
        try post([Self.mouse(.leftMouseDragged, b, clicks: 1)], to: .session, note: { $0.drag = Drag(at: b, home: b, onControl: onControl, pasteboard: nil) }, check: drop)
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

    /// Apps and the system read the modifiers from the event, so no modifier key has to go down.
    func key(_ stroke: KeyStroke, to route: Route, check: Check) throws {
        defer { state.withLock { Self.letGo(&$0) } }
        try post([true, false].map { down in
            let e = CGEvent(keyboardEventSource: Self.source, virtualKey: stroke.code, keyDown: down)
            // Arrows and function keys come with flags of their own.
            if let e { e.flags = e.flags.intersection([.maskNumericPad, .maskSecondaryFn]).union(stroke.flags) }
            return e
        }, to: route, note: { $0.holdsModifiers = route == .session && !stroke.flags.isEmpty }) { try check(); try Self.refuseSecureInput() }
    }

    /// Some process is reading a password, so no key may go anywhere.
    static func refuseSecureInput() throws {
        if IsSecureEventInputEnabled() { throw DriverError.secureInputActive }
    }

    // MARK: Posting

    private static func letGo(_ s: inout State) {
        // The session remembers the modifiers of the last event it saw. Without this the person's next click
        // would be a ⌘-click.
        if s.holdsModifiers, let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: false) {
            e.flags = []
            send(e, to: .session)
        }
        s.holdsModifiers = false
        guard let drag = s.drag else { return }
        s.drag = nil
        /// Escape, if something is being carried by now.
        func callOff() -> Bool {
            guard let before = drag.pasteboard, NSPasteboard(name: .drag).changeCount != before else { return false }
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Escape), keyDown: down)
                e?.flags = []
                send(e, to: .session)
            }
            return true
        }
        let isOver = callOff(), end = drag.onControl ? drag.at : drag.home
        if drag.at != end { send(mouse(.leftMouseDragged, end, clicks: 1), to: .session) }
        if !isOver, drag.pasteboard != nil {
            // The lock is held meanwhile, so nothing else gets out, and a second stop waits for this one.
            usleep(16_000)
            _ = callOff()
        }
        send(mouse(.leftMouseUp, end, clicks: 1), to: .session)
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
            guard s.round == round?.number else { throw CancellationError() }
            for e in events { Self.send(e, to: route) }
            note(&s)
        }
        if events.contains(where: { $0?.type != .mouseMoved }) { round?.hasActed.store(true, ordering: .relaxed) }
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

extension Preferences.Pace {
    /// Between two pieces of text of up to 16 characters.
    var typing: Duration { switch self { case .deliberate: .milliseconds(60); case .balanced, .fast: .milliseconds(8) } }
}
