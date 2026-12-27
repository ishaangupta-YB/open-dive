import AppKit
import OpenDiveCore
import SwiftUI

extension NSAppearance {
    private var kind: NSAppearance.Name? { bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) }
    var isDark: Bool { kind == .darkAqua || kind == .accessibilityHighContrastDarkAqua }
    var isStrong: Bool { kind == .accessibilityHighContrastAqua || kind == .accessibilityHighContrastDarkAqua }
    var mode: Theme.Mode { isDark ? .dark : .light }
}

extension NSColor {
    /// Changes with the window it is drawn in. A `cgColor` does not: layers ask again when the appearance changes.
    static func theme(_ token: Theme.Token) -> NSColor { NSColor(name: nil) { NSColor(Theme.color(token, $0.mode)) } }
    static func theme(_ role: Theme.Role) -> NSColor { NSColor(name: nil) { NSColor(Theme.color(role, $0.mode)) } }
    /// Of settings, setup and the main window. Follows "Increase contrast" as well.
    static func pane(_ part: Pane) -> NSColor { NSColor(name: nil) { NSColor(part.color($0.mode, isStrong: $0.isStrong)) } }
}

extension ShapeStyle where Self == Color {
    static func theme(_ token: Theme.Token) -> Color { Color(nsColor: .theme(token)) }
    static func theme(_ role: Theme.Role) -> Color { Color(nsColor: .theme(role)) }
    static func pane(_ part: Pane) -> Color { Color(nsColor: .pane(part)) }
}

/// The one scale of sizes, in the system's own font. Nothing is smaller than 11.
extension Font {
    static let title = Font.system(size: 22, weight: .semibold), heading = Font.system(size: 17, weight: .semibold)
    /// What a task came to.
    static let result = Font.system(size: 14)
    static let words = Font.system(size: 13), strong = Font.system(size: 13, weight: .semibold)
    /// The line under another one, and the steps that were done.
    static let second = Font.system(size: 12), step = Font.system(size: 12, weight: .medium)
    static let small = Font.system(size: 11).monospacedDigit()
}

/// Fast enough to be over before anybody waits for it.
enum Look {
    static let change = Animation.snappy(duration: 0.22)
    /// For what grows, shrinks or turns into something else.
    static let soft = Animation.spring(duration: 0.38, bounce: 0.18)
}

extension AnyTransition {
    /// One word in the place of another: the old one is gone before the new one can be read, or they lie over each other.
    @MainActor static func inTurn(_ other: AnyTransition = .identity) -> AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: other).animation(.easeOut(duration: 0.2).delay(0.09)), removal: .opacity.animation(.easeOut(duration: 0.08)))
    }
}

// MARK: Signs

/// The diver without its tile: the sign of the app inside its own windows.
struct GlyphShape: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        let size = min(r.width, r.height)
        return Path(LogoShape.path(Logo.glyph, size)).offsetBy(dx: r.midX - size / 2, dy: r.midY - size / 2)
    }
}

/// The pieces of the logo, from the numbers in `Logo`.
enum LogoShape {
    struct Diver: Shape { nonisolated func path(in r: CGRect) -> Path { Path(LogoShape.path(Logo.pointer, r.width)).offsetBy(dx: r.minX, dy: r.minY) } }
    /// Everything below the wave, or above it. `by` moves the edge down, in parts of the side.
    struct Water: Shape {
        var isBelow = true, by = 0.0
        nonisolated func path(in r: CGRect) -> Path { Path(LogoShape.water(r.width, isBelow: isBelow, by: by)).offsetBy(dx: r.minX, dy: r.minY) }
    }

    /// Any of the arrows in `Logo`, in a square of `side`.
    nonisolated static func path(_ corners: [Logo.Corner], _ side: Double) -> CGPath {
        let c = corners.map { (at: CGPoint(x: $0.x * side, y: $0.y * side), radius: $0.radius * side) }, path = CGMutablePath()
        path.move(to: CGPoint(x: (c[3].at.x + c[0].at.x) / 2, y: (c[3].at.y + c[0].at.y) / 2))
        for i in 0..<4 { path.addArc(tangent1End: c[i].at, tangent2End: c[(i + 1) % 4].at, radius: c[i].radius) }
        path.closeSubpath()
        return path
    }

    nonisolated static func water(_ side: Double, isBelow: Bool, by: Double = 0) -> CGPath {
        let w = Logo.wave.map { CGPoint(x: $0.x * side, y: ($0.y + by) * side) }, edge = isBelow ? side : 0, path = CGMutablePath()
        path.move(to: w[0])
        path.addCurve(to: w[3], control1: w[1], control2: w[2])
        path.addCurve(to: w[6], control1: w[4], control2: w[5])
        path.addLine(to: CGPoint(x: side, y: edge))
        path.addLine(to: CGPoint(x: 0, y: edge))
        path.closeSubpath()
        return path
    }
}

/// The app's sign: a pointer that dives. The same in light and dark, as on its icon.
struct AppMark: View {
    var size = 64.0
    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * Logo.tileRadius, style: .continuous)
        ZStack {
            Color(nsColor: NSColor(Logo.sky))
            LogoShape.Water().fill(Color(nsColor: NSColor(Logo.sea)))
            // A little under the water, or the edge between the two would show as a line.
            LogoShape.Diver().fill(Color(nsColor: NSColor(Logo.above))).mask { LogoShape.Water(isBelow: false, by: 0.012) }
            LogoShape.Diver().fill(Color(nsColor: NSColor(Logo.below))).mask { LogoShape.Water() }
        }
        .frame(width: size, height: size).clipShape(tile).accessibilityHidden(true)
    }
}

// MARK: Buttons

/// A button that is only a sign. It gets a ground when the mouse is over it.
struct RoundButton: View {
    let symbol: String, name: String
    var ink = Color.theme(.mutedForeground), size = 28.0
    /// The one thing to do here.
    var isMain = false
    let act: () -> Void
    var body: some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: max(11, size * 0.45), weight: .medium)).frame(width: size, height: size).contentShape(.rect) }
            .buttonStyle(SignStyle(ink: ink, isMain: isMain)).help(name).accessibilityLabel(name)
    }
}

struct SignStyle: ButtonStyle {
    var ink = Color.theme(.mutedForeground), isMain = false
    func makeBody(configuration: Configuration) -> some View { Sign(configuration: configuration, ink: ink, isMain: isMain) }

    private struct Sign: View {
        let configuration: Configuration, ink: Color, isMain: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var isStill
        @State private var isOver = false
        var body: some View {
            let isLit = isOver && isEnabled || configuration.isPressed
            configuration.label
                .foregroundStyle(isMain ? Color.theme(.primaryForeground) : ink)
                .background(Color.theme(isMain ? .primary : .accent).opacity(isMain ? (isLit ? 0.9 : 1) : isLit ? 1 : 0), in: .rect(cornerRadius: Theme.Radius.medium))
                .scaleEffect(configuration.isPressed && !isStill ? 0.94 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.12), value: isLit)
                .onHover { isOver = $0 }
        }
    }
}

/// A button with words.
struct WordStyle: ButtonStyle {
    var isMain = false, height = 28.0
    func makeBody(configuration: Configuration) -> some View { WordFace(isMain: isMain, height: height, isPressed: configuration.isPressed) { configuration.label } }
}

struct WordFace<Label: View>: View {
    let isMain: Bool, height: Double, isPressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isOver = false
    var body: some View {
        let isLit = isOver && isEnabled || isPressed
        label.font(.system(size: 13, weight: .medium)).lineLimit(1).foregroundStyle(.theme(isMain ? .primaryForeground : .secondaryForeground))
            .padding(.horizontal, height < 26 ? 9 : 13).frame(minHeight: height)
            .background(Color.theme(isMain ? .primary : .secondary).opacity(isLit ? (isMain ? 0.9 : 0.8) : 1), in: .rect(cornerRadius: Theme.Radius.medium))
            .contentShape(.rect)
            .scaleEffect(isPressed && !isStill ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.12), value: isLit)
            .onHover { isOver = $0 }
    }
}

// MARK: Grounds

extension View {
    /// What belongs together, on ground of its own.
    func onCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
        return foregroundStyle(.theme(.cardForeground)).background(.theme(.card), in: shape).overlay { shape.strokeBorder(.theme(.border), lineWidth: 1).allowsHitTesting(false) }
    }

    /// A place to write in.
    func onField(isFocused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
        return textFieldStyle(.plain).foregroundStyle(.theme(.foreground)).background(.theme(.background), in: shape)
            .overlay { shape.strokeBorder(.theme(.input), lineWidth: 1).allowsHitTesting(false) }
            .overlay { shape.inset(by: -1).stroke(Color.theme(.ring).opacity(isFocused ? 0.45 : 0), lineWidth: 2).allowsHitTesting(false) }
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}

/// A line between two things.
struct Line: View { var body: some View { Rectangle().fill(.theme(.border)).frame(height: 1).allowsHitTesting(false).accessibilityHidden(true) } }

/// A key as it looks on the keyboard, with what it does.
struct KeyHint: View {
    let key: String, does: String
    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: key).padding(.horizontal, 5).padding(.vertical, 1)
                .background(.theme(.muted), in: .rect(cornerRadius: Theme.Radius.small)).overlay { RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(.theme(.border), lineWidth: 1) }
            Text(verbatim: does)
        }
        .font(.small).foregroundStyle(.theme(.mutedForeground)).fixedSize().allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// Follows the choice in Settings, in every window of ours at once.
@MainActor enum Appearance {
    static func follow(_ store: PreferenceStore) {
        OpenDiveApp.follow {
            let wanted: NSAppearance? = switch store.value.appearance { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
            if NSApp?.appearance != wanted { NSApp?.appearance = wanted }
        }
    }
}
