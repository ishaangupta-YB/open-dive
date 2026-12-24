/// Tells a person's input from the agent's own and turns it into pause and stop signals.
/// Pure logic; the macOS event tap feeds it.
public struct TakeoverDetector: Sendable {
    public enum Input: Sendable {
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
    /// How long the person must have been idle before the agent may go on by itself.
    public var quiet: Duration = .seconds(2)

    private var motion: [(at: Duration, distance: Double)] = []
    private var modifiers: UInt64 = 0
    private var lastEscape: Duration?
    private var lastInput: Duration?
    /// Set by a deliberate stop signal: only the person can end this pause.
    private var needsPerson = false

    public init() {}

    /// `time` is monotonic. `isOwn` marks events the agent posted itself.
    public mutating func handle(_ input: Input, at time: Duration, isOwn: Bool) -> Signal? {
        if case .modifiers(let now) = input {
            // Key remappers repeat an unchanged state, sometimes after one of our own events.
            defer { modifiers = now }
            if now == modifiers { return nil }
        }
        guard !isOwn else { return nil }
        switch input {
        case .escape:
            defer { lastEscape = time }
            needsPerson = true
            lastInput = time
            if let last = lastEscape, time - last <= doubleEscape { return .stop }
            return .pause
        case .pointerMoved(let dx, let dy):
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
