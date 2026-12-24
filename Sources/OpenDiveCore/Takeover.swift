/// Tells a person's input from the agent's own and turns it into pause and stop signals.
/// Pure logic; the macOS event tap feeds it.
public struct TakeoverDetector: Sendable {
    public enum Input: Sendable { case pointerMoved(dx: Double, dy: Double), button, scroll, key, escape }
    public enum Signal: Sendable, Hashable { case pause, stop }

    /// Movement below this within `window` is a bumped desk, not a decision to take over.
    public var pointerThreshold = 12.0
    public var window: Duration = .milliseconds(250)
    public var doubleEscape: Duration = .seconds(1)

    private var travelled = 0.0
    private var travelStart: Duration?
    private var lastEscape: Duration?

    public init() {}

    /// `time` is monotonic. `isOwn` marks events the agent posted itself.
    public mutating func handle(_ input: Input, at time: Duration, isOwn: Bool) -> Signal? {
        guard !isOwn else { return nil }
        switch input {
        case .escape:
            defer { lastEscape = time }
            if let last = lastEscape, time - last <= doubleEscape { return .stop }
            return .pause
        case .pointerMoved(let dx, let dy):
            if travelStart.map({ time - $0 > window }) ?? true { travelStart = time; travelled = 0 }
            travelled += (dx * dx + dy * dy).squareRoot()
            return travelled >= pointerThreshold ? .pause : nil
        case .button, .scroll, .key: return .pause
        }
    }
}
