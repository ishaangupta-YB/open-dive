/// What the card in the corner shows of a session, and for how long.
public struct CardContent: Sendable, Hashable {
    /// The step that is being done now. Empty when none is.
    public var activity = ""
    /// Markdown.
    public var answer = ""
    /// More of it may come.
    public var isOpen = false
    /// How the task ended, when there is more to say than the answer.
    public var ending: TaskResult?
    public init(activity: String = "", answer: String = "", isOpen: Bool = false, ending: TaskResult? = nil) {
        (self.activity, self.answer, self.isOpen, self.ending) = (activity, answer, isOpen, ending)
    }

    /// Nil when there is nothing to say, or nothing that may be said now.
    public init?(_ state: SessionState, activity: String) {
        // While we ask for a yes, nothing a model wrote may be anywhere near the question (S-18).
        guard state.question == nil, state.phase != .review else { return nil }
        if state.hasTask { self.init(activity: activity, answer: state.reply.answer, isOpen: !state.reply.isComplete) } else {
            guard let ending = state.ending else { return nil }
            self.init(answer: state.reply.answer, ending: ending)
            // The person stopped it. They know.
            if ending == .stopped, answer.isEmpty { return nil }
        }
        if self.activity.isEmpty, answer.isEmpty, ending == nil { return nil }
    }

    /// "Done. The timer runs." needs no closing. Everything longer stays until it is closed or the next task begins.
    var leavesByItself: Bool {
        guard let ending else { return false }
        if case .completed = ending { return answer.count <= Self.short && !answer.contains("\n") }
        return answer.isEmpty
    }
    static let short = 120
}

/// Keeps the card there for as long as it is needed.
public struct CardTimer: Sendable {
    private var last: CardContent?, until: ContinuousClock.Instant?, isDismissed = false
    public init() {}

    /// `isRead`: the mouse rests on it.
    public mutating func show(_ content: CardContent?, isRead: Bool = false, at now: ContinuousClock.Instant = .now) -> CardContent? {
        guard let content else { return nil }
        if content != last {
            // Something is being done again: that is a new task.
            if content.ending == nil, last?.ending != nil { isDismissed = false }
            last = content
            until = content.leavesByItself ? now + MarkTracker.readingTime(content.answer) : nil
        }
        if isDismissed { return nil }
        return isRead || until.map { $0 > now } ?? true ? content : nil
    }
    /// When to ask again. Nil when nothing will change by itself.
    public func next(after now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant? { isDismissed ? nil : until.flatMap { $0 > now ? $0 : nil } }
    public mutating func dismiss() { isDismissed = true }
    public mutating func reset() { self = CardTimer() }
}
