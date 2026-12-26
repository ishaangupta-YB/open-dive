import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// The logo on a soft button: raised at rest, pressed in while it listens. The ring around it says the rest.
struct SoftSign: View {
    let face: Face
    /// How loud the person is, from 0 to 1. Nil when nobody listens.
    var level: Double?
    /// Something is going on, and nobody has to do anything.
    var isBusy = false
    var size = 36.0
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark, hears = level != nil, loud = (level ?? 0).squareRoot(), depth = size * 0.07
        let light = Color.white.opacity(isDark ? 0.10 : 0.95), shade = Color.black.opacity(isDark ? 0.65 : 0.20)
        ZStack {
            // What the voice does. It lies behind, so that it seems to come out from under the button.
            Circle().fill(.theme(.listening)).opacity(hears ? 0.16 + 0.24 * loud : 0).scaleEffect(hears ? 1 + 0.20 * loud : 0.8)
            Circle()
                .fill(Color.theme(isDark ? .secondary : .popover) // something black casts no shadow anybody sees
                    .shadow(.inner(color: hears ? shade : light, radius: depth, x: depth * 0.6, y: depth * 0.6))
                    .shadow(.inner(color: hears ? light : shade.opacity(0.5), radius: depth, x: -depth * 0.6, y: -depth * 0.6)))
                .padding(size * 0.07)
                .shadow(color: hears ? .clear : shade.opacity(0.8), radius: depth, x: depth * 0.6, y: depth * 0.7)
                .shadow(color: hears ? .clear : light, radius: depth, x: -depth * 0.6, y: -depth * 0.6)
            if isBusy { Arc(isStill: isStill, width: size * 0.065).padding(size * 0.03).transition(.opacity) }
            if hears { Circle().strokeBorder(Color.theme(.listening), lineWidth: size * (0.045 + 0.05 * loud)).padding(size * 0.05).transition(.opacity) }
            middle
        }
        .frame(width: size, height: size)
        .animation(isStill ? nil : .spring(duration: 0.16, bounce: 0.1), value: level)
        .animation(isStill ? nil : Look.soft, value: isBusy)
        .animation(isStill ? nil : Look.soft, value: hears)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var middle: some View {
        if face.symbol.hasPrefix("cursorarrow") || face.outline == .capsule {
            let arrow = size * 0.40
            PointerShape().fill(.theme(level == nil ? .agent : .listening)).frame(width: arrow, height: arrow).offset(x: arrow * 0.04, y: arrow * 0.04)
                .transition(.inTurn(.scale(scale: 0.5)))
        } else {
            Image(systemName: face.symbol).font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(face.role == .done ? .theme(.link) : face.role.map(Color.theme) ?? .theme(.mutedForeground)) // the colour of done is a ground, too dark for a sign
                .id(face.symbol).transition(.inTurn(.scale(scale: 0.5)))
        }
    }
}

/// What the small sign says: one word, and nothing of what was heard.
struct SignWord: Equatable {
    var face: Face, word: String, isBusy = false, level: Double?

    @MainActor init(_ state: SessionState) {
        face = Face(state)
        word = face.name
        if state.phase == .review { return }
        if let hearing = state.hearing {
            (face, word, level) = (Face(symbol: "cursorarrow", outline: .capsule, role: .listening, name: "Listening"), hearing.isReady ? "Listening" : "Speak now", hearing.level)
        } else if state.understanding != nil { (word, isBusy) = ("Thinking", true) } else if state.input == .voice, !state.hasTask { (word, isBusy) = ("One moment", true) } else if state.phase == .working {
            (word, isBusy) = (state.steps == 0 ? "Thinking" : "Working", true)
        } else if state.phase == .idle, state.voiceProblem == .nothingHeard { (face, word) = (Face(symbol: "ear", outline: .none, role: nil, name: "Heard nothing"), "Heard nothing") } else if state.phase == .idle, let ending = state.ending {
            face = Face(ending)
            word = face.name
        }
    }
}

/// The bar while somebody speaks, and while a task runs that nobody needs to read about. A click opens all of it.
struct SignView: View {
    let model: BarModel
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isLate = false
    private var state: SessionState { model.state }

    var body: some View {
        // The microphone opens within a fifth of a second. Until then the sign is there, and no word that changes at once.
        let isOpening = state.phase == .idle && state.ending == nil && state.voiceProblem == nil && state.hearing == nil && state.understanding == nil && !isLate, sign = SignWord(state)
        HStack(spacing: 9) {
            SoftSign(face: sign.face, level: sign.level, isBusy: sign.isBusy || isOpening)
            if !isOpening { ZStack(alignment: .leading) { Text(verbatim: sign.word).font(.strong).lineLimit(1).fixedSize().id(sign.word).transition(.inTurn()) } }
            if state.isRecording { Image(systemName: "record.circle").font(.system(size: 12)).foregroundStyle(.theme(.failed)).help("Recording for debugging").accessibilityLabel("Recording for debugging") }
            if state.hasTask, model.app.preferences.value.neverAsks { Image(systemName: "hand.raised.slash.fill").font(.system(size: 11)).foregroundStyle(.theme(.mutedForeground)).help("Not asking before risky steps").accessibilityLabel("Not asking before risky steps") }
            if state.hearing?.goesTo ?? state.sendingTo != nil { Image(systemName: "eye.fill").font(.system(size: 10)).foregroundStyle(.theme(.mutedForeground)).help(sends).accessibilityLabel(sends) }
            if !isOpening { button }
        }
        .padding(.leading, 6).padding(.trailing, isOpening ? 6 : state.hasTask || state.input == .voice ? 7 : 16).padding(.vertical, 6)
        .animation(isStill ? nil : Look.soft, value: sign.word)
        .animation(isStill ? nil : Look.soft, value: isOpening)
        .task { try? await Task.sleep(for: .milliseconds(600)); isLate = !Task.isCancelled }
        .accessibilityElement(children: .contain).accessibilityLabel(sign.word)
        .accessibilityAction(named: "Open the bar") { model.open() }
    }

    private var sends: String { state.hearing?.goesTo.map { "Your voice goes to \($0)" } ?? state.sendingTo.map { "Your screen goes to \(ScreenText.clean($0, limit: 40))" } ?? "" }

    /// One is enough here: the way out, or on.
    @ViewBuilder private var button: some View {
        if case .paused = state.phase, state.hearing == nil { RoundButton(symbol: "play.fill", name: "Resume", ink: .theme(.agent), size: 26) { model.app.session.send(.resume) }.transition(.inTurn()) }
        if state.hasTask { RoundButton(symbol: "stop.fill", name: "Stop", ink: .theme(.failed), size: 26) { model.app.session.send(.stop) }.transition(.inTurn()) } else if state.input == .voice {
            RoundButton(symbol: "xmark", name: "Do not listen", size: 26) { model.app.session.send(.use(.typing)) }.transition(.inTurn())
        }
    }
}
