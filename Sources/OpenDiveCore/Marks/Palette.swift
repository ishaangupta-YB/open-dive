import Foundation

/// The overlay's colours. Everything drawn has a casing of the opposite brightness, so that it shows on any background.
public struct Paint: Sendable, Hashable {
    public struct RGB: Sendable, Hashable {
        public var r: Double, g: Double, b: Double
        public init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }
        init(_ hex: Int) { r = Double(hex >> 16) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }

        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        /// As in WCAG: from 1 to 21. Text needs 4.5.
        func contrast(with other: RGB) -> Double {
            let a = luminance, b = other.luminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }
    /// Lines, and the ground behind words.
    public var fill: RGB
    /// Words on it, and the casing around lines.
    public var ink: RGB

    public static let light = RGB(0xFFFFFF), dark = RGB(0x15181D)
    /// The agent's pointer, whatever colour marks have, in light and dark alike.
    public static let agent = Paint(fill: Theme.color(.agent, .light), ink: light)
    /// Words and marks that nobody chose a colour for. Whole sentences stand on the ground of our own bar.
    public static func ours(_ mode: Theme.Mode, isSentence: Bool) -> Paint {
        isSentence ? Paint(fill: Theme.color(.popover, mode), ink: Theme.color(.popoverForeground, mode)) : Paint(fill: Theme.color(.primary, mode), ink: Theme.color(.primaryForeground, mode))
    }
}

extension Mark.Color {
    public var paint: Paint {
        switch self {
        case .blue: Paint(fill: .init(0x1557C0), ink: Paint.light)
        case .green: Paint(fill: .init(0x1A7A3A), ink: Paint.light)
        case .red: Paint(fill: .init(0xC4221F), ink: Paint.light)
        case .yellow: Paint(fill: .init(0xFFD60A), ink: Paint.dark)
        case .white: Paint(fill: Paint.light, ink: Paint.dark)
        case .black: Paint(fill: Paint.dark, ink: Paint.light)
        }
    }
}
