import Foundation

/// Something drawn over the screen for the person to look at. It is no effect on the desktop: it goes to our own
/// overlay, which no click can hit and no picture of ours contains. Its words come from a model, so the overlay
/// must never make one look like a question of ours.
public struct Mark: Sendable, Hashable, Identifiable {
    public enum Shape: String, Sendable, Hashable, Codable, CaseIterable {
        case arrow, circle, box, underline
        /// A number beside something, for instructions in order.
        case step
        /// Words near something.
        case bubble
        /// A short standing label, such as a score.
        case badge
        /// A line through `points`.
        case line
    }

    public enum Color: String, Sendable, Hashable, Codable, CaseIterable { case blue, green, red, yellow, white, black }

    public typealias ID = Int
    public var id: ID
    public var shape: Shape
    public var text: String
    /// For `step`.
    public var number: Int?
    /// What it points at, where that is now. Nil for something about the screen as a whole.
    public var frame: Rect<ScreenSpace>?
    /// For `line`.
    public var points: [Point<ScreenSpace>]
    /// Nil when nobody asked for one: then it looks like the rest of the app.
    public var color: Color?

    public init(id: ID, shape: Shape, text: String = "", number: Int? = nil, frame: Rect<ScreenSpace>? = nil, points: [Point<ScreenSpace>] = [], color: Color? = nil) {
        self.id = id
        self.shape = shape
        self.text = text
        self.number = number
        self.frame = frame
        self.points = points
        self.color = color
    }
}

/// What a model asked to have drawn. Targets belong to the screen it was looking at.
public enum Drawing: Sendable, Hashable, Codable {
    case mark(Mark.Shape, at: Target?, text: String, number: Int? = nil)
    case line([Point<ScreenSpace>])
    /// The colour of everything drawn from now on, and of what is there.
    case color(Mark.Color)
    case erase
}
