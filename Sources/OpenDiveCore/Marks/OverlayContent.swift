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
    }

    public var isEmpty: Bool { marks.isEmpty && reply == nil && cursor == nil }
}
