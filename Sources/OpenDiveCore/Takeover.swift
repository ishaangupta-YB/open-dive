/// Tells a person's input from the agent's own and turns it into pause and stop signals.
/// Pure logic; the macOS event tap feeds it.
public struct TakeoverDetector: Sendable {
    public enum Input: Sendable, Equatable {
        case pointerMoved(dx: Double, dy: Double), button, scroll, key, escape
        /// The complete modifier state after the change.
        case modifiers(UInt64)
    }
    public enum Signal: Sendable, Hashable { case pause, stop }

    /// A hand on the mouse gives a stream of small movements. A bumped desk gives one or two, or hardly any distance.
    public var pointerThreshold = 12.0
    public var pointerEvents = 3
    /// Flicks, tablets and remote desktops may report a whole movement as one jump.
    public var pointerJump = 60.0
    public var window: Duration = .milliseconds(250)
    /// A slow, steady hand covers this much within a second. A drifting pointer does not.
    public var slowThreshold = 30.0
    public var doubleEscape: Duration = .seconds(1)
    /// After a press on one of our own buttons the hand leaves it again. That movement is no reason to pause.
    public var leaving: Duration = .seconds(1)
    /// How long the person must have been idle before the agent may go on by itself.
    public var quiet: Duration = .seconds(2)

    private var motion: [(at: Duration, distance: Double)] = []
    private var modifiers: UInt64 = 0
    private var lastEscape: Duration?
    private var lastInput: Duration?
    private var lastPressOnOurs: Duration?
    /// Set by a deliberate stop signal: only the person can end this pause.
    private var needsPerson = false

    public init() {}

    /// `time` is monotonic. `isOwn` marks events the agent posted itself. `isForUs` marks a click or scroll on a window
    /// of ours, or the Return that sends a text from it: the person steers the agent then instead of taking over.
    /// Whatever else they type there still pauses, because their keys and the agent's must not mix.
    public mutating func handle(_ input: Input, at time: Duration, isOwn: Bool, isForUs: Bool = false) -> Signal? {
        if case .modifiers(let now) = input {
            // Key remappers repeat an unchanged state, sometimes after one of our own events. Letting go ends what the
            // press began: the ⌘ of a ⌘Return comes up after the text was sent, and must not pause what it started.
            defer { modifiers = now }
            if now & ~modifiers == 0 { return nil }
        }
        guard !isOwn else { return nil }
        if isForUs, input != .escape {
            (lastInput, lastPressOnOurs) = (time, time)
            motion = []
            return nil
        }
        switch input {
        case .escape:
            defer { lastEscape = time }
            needsPerson = true
            lastInput = time
            if let last = lastEscape, time - last <= doubleEscape { return .stop }
            return .pause
        case .pointerMoved(let dx, let dy):
            if let press = lastPressOnOurs, time - press <= leaving { return nil }
            let distance = (dx * dx + dy * dy).squareRoot()
            motion.removeAll { time - $0.at > .seconds(1) }
            motion.append((time, distance))
            func moved(_ threshold: Double, within span: Duration) -> Bool {
                let recent = motion.filter { time - $0.at <= span }
                return recent.count >= pointerEvents && recent.reduce(0) { $0 + $1.distance } >= threshold
            }
            guard distance >= pointerJump || moved(pointerThreshold, within: window) || moved(slowThreshold, within: .seconds(1)) else { return nil }
        case .button, .scroll, .key, .modifiers: break
        }
        lastInput = time
        return .pause
    }

    /// The screen was locked, a password field took the keyboard, or we can no longer see the person's input.
    public mutating func interrupted() -> Signal {
        needsPerson = true
        return .pause
    }

    /// The person started or resumed a task.
    public mutating func begin() { needsPerson = false }

    /// Whether the agent may carry on without being asked: the person has gone quiet, did not ask for the
    /// pause, is still in the same app, and the last thing done was not one that needed their approval.
    public func mayResume(at time: Duration, after tier: RiskTier, sameApp: Bool) -> Bool {
        !needsPerson && sameApp && tier < .confirm && lastInput.map { time - $0 >= quiet } ?? false
    }
}
