import OpenDiveCore
import SwiftUI

/// How a state looks and reads: a silhouette, a symbol and words that no other state has, so that nobody needs the
/// colour. One place for the bar, the menu bar and VoiceOver.
struct Face: Equatable {
    enum Outline: Hashable { case none, capsule, ring, square, octagon, triangle, circle }

    var symbol: String
    var outline: Outline
    /// Its colour in the theme. Nil for one that says little.
    var role: Theme.Role?
    /// The name of the state, such as "Paused".
    var name: String
    /// What is going on, in a few words. May come from a model or from the screen, so it is cleaned.
    var title = ""
    /// What to do about it, when something can be done.
    var hint = ""

    /// Read out when the state changes.
    var spoken: String { [name, title, hint].filter { !$0.isEmpty }.joined(separator: ". ") }

    /// `activity`: the line of the session that stands long enough to be read. Nil takes what is true this instant.
    init(_ state: SessionState, activity: String? = nil) {
        let activity = activity ?? state.label
        self.init(symbol: "cursorarrow.rays", outline: .none, role: .agent, name: "Ready")
        switch state.phase {
        case .idle: break
        case .listening: self.init(symbol: "waveform", outline: .capsule, role: .listening, name: "Listening", title: "Say what you need")
        case .working: self.init(symbol: "cursorarrow", outline: .ring, role: .agent, name: "Working", title: Self.clean(activity.isEmpty ? "Thinking" : activity))
        case .paused(let why):
            self.init(symbol: "pause.fill", outline: .square, role: .paused, name: "Paused")
            (title, hint) = switch why {
            case .takeover: ("You are using the Mac", "It goes on when you press Resume")
            case .asked: ("You pressed pause", "It goes on when you press Resume")
            case .interrupted: ("Your input could not be seen", "This happens with a locked screen or a password field")
            }
        case .review: self.init(symbol: "hand.raised.fill", outline: .octagon, role: .review, name: "Needs your OK", title: "Waiting for your answer", hint: "Nothing happens until you decide")
        case .failed(let what): self.init(symbol: "exclamationmark", outline: .triangle, role: .failed, name: "Something is wrong", title: Self.clean(what))
        }
    }

    init(symbol: String, outline: Outline, role: Theme.Role?, name: String, title: String = "", hint: String = "") {
        (self.symbol, self.outline, self.role, self.name, self.title, self.hint) = (symbol, outline, role, name, title, hint)
    }

    /// How the last task ended.
    init(_ ending: TaskResult) {
        switch ending {
        case .completed(let what) where AnswerText.beginsWithNo(what): self.init(symbol: "text.alignleft", outline: .circle, role: nil, name: "Answer", title: Self.clean(Markdown(AnswerText.clean(what)).opening))
        case .completed(let what): self.init(symbol: "checkmark", outline: .circle, role: .done, name: "Done", title: Self.clean(Markdown(AnswerText.clean(what)).opening))
        case .stopped: self.init(symbol: "stop.fill", outline: .circle, role: nil, name: "Stopped", title: "Nothing more was done")
        case .stalled(let why): self.init(symbol: "questionmark", outline: .circle, role: .paused, name: "Could not go on", title: Self.sentence(why), hint: "Say it differently, or do the next step yourself and try again")
        case .limitReached(let which): self.init(symbol: "gauge.with.needle", outline: .circle, role: .paused, name: "Stopped at a limit", title: Self.sentence(which), hint: "You can change the limits in Settings")
        case .failed(let why): self.init(symbol: "exclamationmark", outline: .triangle, role: .failed, name: "It failed", title: Self.sentence(why))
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

extension Face {
    var ground: Color { role.map(Color.theme) ?? .theme(.muted) }
    /// On that ground.
    var ink: Color {
        switch role {
        case .done: .theme(.doneInk)
        case .listening: .theme(.listeningInk)
        case .paused: .theme(.pausedInk)
        case .review: .theme(.reviewInk)
        case .failed: .theme(.failedInk)
        default: .theme(.mutedForeground)
        }
    }
}

/// A flat shape with a symbol, except for the agent's own arrow, which stands free or in the turning ring.
struct Badge: View {
    let face: Face
    var size = 30.0
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        ZStack {
            outline
            if face.symbol.hasPrefix("cursorarrow") {
                let arrow = size * (face.outline == .ring ? 0.42 : 0.68)
                PointerShape().fill(.theme(.agent)).frame(width: arrow, height: arrow).offset(x: arrow * 0.04, y: arrow * 0.04)
            } else {
                Image(systemName: face.symbol)
                    .font(.system(size: size * (face.outline == .triangle ? 0.36 : 0.42), weight: .semibold)).foregroundStyle(face.ink)
                    .offset(y: face.outline == .triangle ? size * 0.09 : 0)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var outline: some View {
        switch face.outline {
        case .none: EmptyView()
        case .capsule: Capsule().fill(face.ground).frame(height: size * 0.72)
        case .circle: Circle().fill(face.ground)
        case .square: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(face.ground)
        case .octagon: Corners(count: 8, turned: .pi / 8).fill(face.ground)
        case .triangle: Image(systemName: "triangle.fill").resizable().scaledToFit().foregroundStyle(face.ground)
        case .ring:
            Circle().stroke(.theme(.muted), lineWidth: size * 0.085).padding(size * 0.0425)
            Arc(isStill: isStill, width: size * 0.085)
        }
    }
}

/// The turning part of the ring. A layer, so that the window server turns it: SwiftUI would draw every step of it here,
/// for as long as a task runs.
struct Arc: NSViewRepresentable {
    let isStill: Bool, width: Double
    func makeNSView(context: Context) -> Turning { Turning(width) }
    func updateNSView(_ view: Turning, context: Context) { view.isStill = isStill }

    final class Turning: NSView {
        var isStill = false { didSet { if isStill != oldValue { turn() } } }
        private let arc = CAShapeLayer()

        init(_ width: Double) {
            super.init(frame: .zero)
            wantsLayer = true
            (arc.fillColor, arc.lineWidth, arc.lineCap) = (nil, width, .round)
            layer?.addSublayer(arc)
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            arc.frame = bounds
            arc.path = CGPath(ellipseIn: bounds.insetBy(dx: arc.lineWidth / 2, dy: arc.lineWidth / 2), transform: nil)
            arc.strokeEnd = 0.3
            viewDidChangeEffectiveAppearance()
        }
        override func viewDidChangeEffectiveAppearance() {
            arc.strokeColor = NSColor(Theme.color(.ring, effectiveAppearance.mode)).cgColor
            arc.contentsScale = window?.backingScaleFactor ?? 2
        }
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
