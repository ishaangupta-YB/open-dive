/// What the overlay shows of a session.
public struct OverlayContent: Sendable, Hashable {
    public var marks: [Mark] = []
    public var reply: OverlayLayout.Reply?
    public var cursor: SessionState.Cursor?
    /// The agent waits for the person, so its cursor steps back.
    public var isWaiting = false

    public init() {}

    public init(_ state: SessionState) {
        if case .working = state.phase {} else { isWaiting = true }
        if state.hasTask { cursor = state.cursor }
        // While we ask for a yes, nothing a model wrote or drew may be anywhere near the question.
        guard state.question == nil, state.phase != .review else { return }
        marks = state.marks
        if state.hasTask || state.ending != nil, !state.reply.isEmpty { reply = .init(text: state.reply, color: state.color) }
    }

    public var isEmpty: Bool { marks.isEmpty && reply == nil && cursor == nil }
}

/// When the reply bubble has been on the screen long enough. The bar keeps all of the text.
public struct ReplyTimer: Sendable {
    private var text = "", until: ContinuousClock.Instant?, isDismissed = false
    public init() {}

    /// The reply to show now. New words bring the bubble back, except after the person has cleared it: then the rest
    /// of that reply stays away too.
    public mutating func show(_ reply: OverlayLayout.Reply?, at now: ContinuousClock.Instant = .now) -> OverlayLayout.Reply? {
        guard let reply else { return nil }
        if reply.text != text {
            if !reply.text.hasPrefix(text) { isDismissed = false }
            text = reply.text
            until = now + MarkTracker.readingTime(OverlayLayout.newest(text))
        }
        return isDismissed || until.map { $0 <= now } ?? true ? nil : reply
    }

    /// When to ask again. Nil when nothing will change by itself.
    public func next(after now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant? { isDismissed ? nil : until.flatMap { $0 > now ? $0 : nil } }
    public mutating func dismiss() { isDismissed = true }
    /// A new task has begun, or the session was emptied.
    public mutating func reset() { self = ReplyTimer() }
}
