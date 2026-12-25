import OpenDiveCore
import SwiftUI

/// How a state looks and reads: a silhouette, a symbol and words that no other state has, so that nobody needs the
/// colour. One place for the bar, the menu bar and VoiceOver.
struct Face: Equatable {
    enum Outline: Hashable { case none, capsule, ring, square, octagon, triangle, circle }

    var symbol: String
    var outline: Outline
    var tint: Color
    /// The name of the state, such as "Paused".
    var name: String
    /// What is going on, in a few words. May come from a model or from the screen, so it is cleaned.
    var title = ""
    /// What to do about it, when something can be done.
    var hint = ""

    /// Read out when the state changes.
    var spoken: String { [name, title, hint].filter { !$0.isEmpty }.joined(separator: ". ") }

    init(_ state: SessionState) {
        self.init(symbol: "cursorarrow.rays", outline: .none, tint: .accentColor, name: "Ready")
        switch state.phase {
        case .idle: break
        case .listening: self.init(symbol: "waveform", outline: .capsule, tint: .pink, name: "Listening", title: "Say what you need")
        case .working: self.init(symbol: "cursorarrow", outline: .ring, tint: .accentColor, name: "Working", title: Self.clean(state.label.isEmpty ? "Thinking" : state.label))
        case .paused(let why):
            self.init(symbol: "pause.fill", outline: .square, tint: .orange, name: "Paused")
            (title, hint) = switch why {
            case .takeover: ("You are using the Mac", "It goes on when you press Resume")
            case .asked: ("You pressed pause", "It goes on when you press Resume")
            case .interrupted: ("Your input could not be seen", "This happens with a locked screen or a password field")
            }
        case .review: self.init(symbol: "hand.raised.fill", outline: .octagon, tint: .purple, name: "Needs your OK", title: "Waiting for your answer", hint: "Nothing happens until you decide")
        case .failed(let what): self.init(symbol: "exclamationmark", outline: .triangle, tint: .red, name: "Something is wrong", title: Self.clean(what))
        }
    }

    init(symbol: String, outline: Outline, tint: Color, name: String, title: String = "", hint: String = "") {
        (self.symbol, self.outline, self.tint, self.name, self.title, self.hint) = (symbol, outline, tint, name, title, hint)
    }

    /// How the last task ended.
    init(_ ending: TaskResult) {
        switch ending {
        case .completed(let what): self.init(symbol: "checkmark", outline: .circle, tint: .green, name: "Done", title: Self.lines(what))
        case .stopped: self.init(symbol: "stop.fill", outline: .circle, tint: .secondary, name: "Stopped", title: "Nothing more was done")
        case .stalled(let why): self.init(symbol: "questionmark", outline: .circle, tint: .orange, name: "Could not go on", title: Self.sentence(why), hint: "Say it differently, or do the next step yourself and try again")
        case .limitReached(let which): self.init(symbol: "gauge.with.needle", outline: .none, tint: .orange, name: "Stopped at a limit", title: Self.sentence(which), hint: "You can change the limits in Settings")
        case .failed(let why): self.init(symbol: "exclamationmark", outline: .triangle, tint: .red, name: "It failed", title: Self.sentence(why))
        }
    }

    static func clean(_ s: String) -> String { ScreenText.clean(s) }

    /// Keeps the paragraphs of a longer answer.
    static func lines(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).map { ScreenText.clean(String($0)) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Reasons are written to go on a sentence: "spending limit".
    private static func sentence(_ s: String) -> String { let s = lines(s); return s.prefix(1).uppercased() + s.dropFirst() }

    static func money(_ dollars: Double?) -> String {
        guard let dollars else { return "cost unknown" }
        return String(format: dollars > 0 && dollars < 0.01 ? "$%.4f" : "$%.2f", dollars)
    }
}

struct Badge: View {
    let face: Face
    var size = 32.0
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        ZStack {
            outline
            Image(systemName: face.symbol)
                .font(.system(size: size * (face.outline == .none ? 0.62 : face.outline == .triangle ? 0.36 : 0.44), weight: .semibold))
                .offset(y: face.outline == .triangle ? size * 0.09 : 0)
        }
        .foregroundStyle(face.tint)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var outline: some View {
        let fill = face.tint.opacity(0.18)
        switch face.outline {
        case .none: EmptyView()
        case .capsule: Capsule().fill(fill).frame(height: size * 0.72)
        case .circle: Circle().fill(fill)
        case .square: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(fill)
        case .octagon: Corners(count: 8, turned: .pi / 8).fill(fill)
        case .triangle: Image(systemName: "triangle.fill").resizable().scaledToFit().foregroundStyle(fill)
        case .ring:
            Circle().stroke(fill, lineWidth: 3).padding(1.5)
            Arc(isStill: isStill)
        }
    }
}

/// The turning part of the ring. A layer, so that the window server turns it: SwiftUI would draw every step of it here,
/// for as long as a task runs.
private struct Arc: NSViewRepresentable {
    let isStill: Bool
    func makeNSView(context: Context) -> Turning { Turning() }
    func updateNSView(_ view: Turning, context: Context) { view.isStill = isStill }

    final class Turning: NSView {
        var isStill = false { didSet { if isStill != oldValue { turn() } } }
        private let arc = CAShapeLayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            (arc.fillColor, arc.lineWidth, arc.lineCap) = (nil, 3, .round)
            layer?.addSublayer(arc)
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            arc.frame = bounds
            arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
            arc.strokeEnd = 0.3
            viewDidChangeEffectiveAppearance()
        }
        override func viewDidChangeEffectiveAppearance() { effectiveAppearance.performAsCurrentDrawingAppearance { arc.strokeColor = NSColor.controlAccentColor.cgColor } }
        // Animations are lost when a view leaves its window.
        override func viewDidMoveToWindow() { turn() }

        private func turn() {
            arc.removeAllAnimations()
            guard !isStill, window != nil else { return }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            (turn.fromValue, turn.toValue, turn.duration, turn.repeatCount, turn.isRemovedOnCompletion) = (0, -2 * Double.pi, 1.1, .infinity, false)
            arc.add(turn, forKey: "turn")
        }
    }
}

private struct Corners: Shape {
    let count: Int, turned: Double
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines((0..<count).map { i in
                let a = turned + Double(i) * 2 * .pi / Double(count)
                return CGPoint(x: r.midX + cos(a) * r.width / 2, y: r.midY + sin(a) * r.height / 2)
            })
            p.closeSubpath()
        }
    }
}
