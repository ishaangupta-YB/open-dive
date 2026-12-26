import AppKit
import OpenDiveCore
import SwiftUI

/// What all windows share: our colour, our sign, and how buttons, cards and keys look.
enum Look {
    /// For signs and links. Lighter on dark ground, where the full colour would sink in.
    static let accent = Color(nsColor: NSColor(name: nil) { NSColor($0.isDark ? Paint.agent.glow : Paint.agent.fill) })
    /// Behind white words.
    static let fill = Color(nsColor: NSColor(Paint.agent.fill))
    static let brand = LinearGradient(colors: [Color(nsColor: NSColor(Paint.agent.glow)), fill], startPoint: .topLeading, endPoint: UnitPoint(x: 0.85, y: 0.85))
    /// The main button: hardly brighter above than below, like a key under a lamp.
    static let button = LinearGradient(colors: [Color(nsColor: NSColor(Paint.agent.fill).blended(withFraction: 0.18, of: .white) ?? .systemBlue), fill], startPoint: .top, endPoint: .bottom)
    static let card = Color.primary.opacity(0.05), line = Color.primary.opacity(0.09)
    /// Fast enough to be over before anybody waits for it.
    static let change = Animation.snappy(duration: 0.22)
}

extension NSAppearance { var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua } }

/// The agent's pointer as a shape.
struct PointerShape: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        let size = min(r.width, r.height)
        return Path(Pointer.path(size)).offsetBy(dx: r.midX - size / 2, dy: r.midY - size / 2)
    }
}

/// The app's sign, as on its icon.
struct AppMark: View {
    var size = 64.0
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).fill(Look.brand)
            // The ripple of a click, around the tip.
            .overlay { Circle().stroke(.white.opacity(0.18), lineWidth: size * 0.03).frame(width: size * 0.66).offset(x: -size * 0.11, y: -size * 0.11) }
            .overlay { Circle().stroke(.white.opacity(0.4), lineWidth: size * 0.03).frame(width: size * 0.38).offset(x: -size * 0.11, y: -size * 0.11) }
            .overlay { PointerShape().fill(.white).shadow(color: .black.opacity(0.22), radius: size * 0.05, y: size * 0.03).frame(width: size * 0.46, height: size * 0.46).offset(x: size * 0.06, y: size * 0.06) }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A key as it looks on the keyboard, with what it does.
struct KeyHint: View {
    let key: String, does: String
    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: key).font(.system(size: 10.5, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 1.5)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 4.5)).overlay { RoundedRectangle(cornerRadius: 4.5).strokeBorder(Look.line, lineWidth: 0.5) }
            Text(verbatim: does).font(.system(size: 11))
        }
        .foregroundStyle(.secondary).fixedSize().allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

struct RoundButton: View {
    let symbol: String, name: String
    var tint = Color.primary, size = 28.0
    /// The one thing to do here.
    var isMain = false
    let act: () -> Void
    var body: some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: size * 0.43, weight: .semibold)).foregroundStyle(isMain ? .white : tint).frame(width: size, height: size).contentShape(.circle) }
            .buttonStyle(RoundStyle(isMain: isMain)).help(name).accessibilityLabel(name)
    }
}

struct RoundStyle: ButtonStyle {
    var isMain = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isMain: isMain) }

    private struct Face: View {
        let configuration: Configuration, isMain: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var isStill
        @State private var isOver = false
        var body: some View {
            configuration.label
                .background { if isMain { Circle().fill(Look.button) } else { Circle().fill(.primary.opacity(configuration.isPressed ? 0.2 : isOver && isEnabled ? 0.13 : 0.065)) } }
                .brightness(isMain && (isOver || configuration.isPressed) ? 0.06 : 0)
                .scaleEffect(configuration.isPressed && !isStill ? 0.92 : 1)
                .opacity(isEnabled ? 1 : 0.38)
                .animation(.easeOut(duration: 0.12), value: isOver)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .onHover { isOver = $0 }
        }
    }
}

/// A button with words. The main one carries our colour.
struct PillStyle: ButtonStyle {
    var isMain = false, height = 30.0
    func makeBody(configuration: Configuration) -> some View {
        PillFace(isMain: isMain, height: height, isPressed: configuration.isPressed) { configuration.label }
    }
}

struct PillFace<Label: View>: View {
    let isMain: Bool, height: Double, isPressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isOver = false
    var body: some View {
        label.font(.system(size: 13, weight: .medium)).lineLimit(1).foregroundStyle(isMain ? .white : .primary)
            .padding(.horizontal, height * 0.48).frame(minHeight: height)
            .background { if isMain { Capsule().fill(Look.button) } else { Capsule().fill(.primary.opacity(isPressed ? 0.2 : isOver && isEnabled ? 0.13 : 0.08)) } }
            .brightness(isMain && isPressed ? -0.08 : isMain && isOver ? 0.05 : 0)
            .scaleEffect(isPressed && !isStill ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.capsule)
            .animation(.easeOut(duration: 0.12), value: isOver)
            .animation(.easeOut(duration: 0.1), value: isPressed)
            .onHover { isOver = $0 }
    }
}
