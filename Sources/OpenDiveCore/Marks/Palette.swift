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
    /// The agent itself, whatever colour marks have: its pointer, its sign in the bar, the app's icon.
    public static let agent = Agent()
    public struct Agent: Sendable, Hashable {
        public let fill = RGB(0x1463F3), ink = light
        /// Where light falls on it.
        public let glow = RGB(0x38B6FF)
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
