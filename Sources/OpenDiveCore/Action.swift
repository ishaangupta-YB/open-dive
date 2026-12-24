import Foundation

/// Names one element in one snapshot. A new snapshot gets a new generation, so an
/// element can never be used after the screen it came from has been replaced.
public struct ElementID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let generation: Int
    public let index: Int
    public init(generation: Int, index: Int) { self.generation = generation; self.index = index }
    public var description: String { "e\(index)" }
}

public enum Target: Hashable, Sendable, Codable {
    /// Preferred: resolved through accessibility, works in background apps, survives window moves.
    case element(ElementID)
    /// Fallback for canvases and apps with poor accessibility.
    case point(Point<ScreenSpace>)
}

public enum MouseButton: String, Sendable, Codable { case left, right, middle }

public struct Modifiers: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Modifiers(rawValue: 1)
    public static let shift = Modifiers(rawValue: 2)
    public static let option = Modifiers(rawValue: 4)
    public static let control = Modifiers(rawValue: 8)
}

/// Named by meaning, not by key code: ⌘A is ⌘Q's key on a French keyboard.
public enum Key: Hashable, Sendable, Codable {
    case character(Character)
    case enter, tab, space, delete, forwardDelete, escape
    case up, down, left, right, home, end, pageUp, pageDown
    case function(Int)

    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let key = Key(name: name) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown key \(name)"))
        }
        self = key
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(name)
    }

    private static let named: [(String, Key)] = [
        ("enter", .enter), ("tab", .tab), ("space", .space), ("delete", .delete), ("forward_delete", .forwardDelete),
        ("escape", .escape), ("up", .up), ("down", .down), ("left", .left), ("right", .right),
        ("home", .home), ("end", .end), ("page_up", .pageUp), ("page_down", .pageDown),
    ]

    public var name: String {
        switch self {
        case .character(let c): String(c)
        case .function(let n): "f\(n)"
        default: Self.named.first { $0.1 == self }!.0
        }
    }

    public init?(name: String) {
        if name.count == 1 { self = .character(Character(name.lowercased())); return }
        let lower = name.lowercased()
        if let hit = Self.named.first(where: { $0.0 == lower }) { self = hit.1; return }
        if lower.hasPrefix("f"), let n = Int(lower.dropFirst()), (1...20).contains(n) { self = .function(n); return }
        return nil
    }
}

/// The one vocabulary every model adapter translates into and every desktop driver executes.
public enum Action: Hashable, Sendable, Codable {
    case click(Target, button: MouseButton = .left, count: Int = 1, modifiers: Modifiers = [])
    /// Rests the pointer there, for menus and tooltips that open on their own.
    case hover(Target)
    case drag(from: Target, to: Target)
    case scroll(Target, dx: Double, dy: Double)
    /// Types into `into`, or into whatever has focus when nil.
    case type(String, into: Target? = nil)
    case setValue(ElementID, String)
    case key(Key, modifiers: Modifiers = [])
    case openApp(String)
    case openURL(URL)
    case wait(milliseconds: Int)

    public var target: Target? {
        switch self {
        case .click(let t, _, _, _), .hover(let t), .drag(let t, _), .scroll(let t, _, _): t
        case .type(_, let t): t
        case .setValue(let id, _): .element(id)
        case .key, .openApp, .openURL, .wait: nil
        }
    }
}
