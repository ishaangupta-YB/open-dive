import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// Bars that move with the voice, so that nobody has to wonder whether anything arrives.
struct VoiceMeter: View {
    /// From 0 to 1.
    let level: Double
    var height = 18.0, color = Color.theme(.listeningInk)
    @Environment(\.accessibilityReduceMotion) private var isStill
    private static let shares = [0.45, 0.8, 1, 0.7, 0.4]

    var body: some View {
        HStack(spacing: height * 0.13) {
            ForEach(Self.shares.indices, id: \.self) { i in
                // Even in silence there is something to see. What people say is mostly in the lower half of the range.
                let share = isStill ? Self.shares[i] : 0.22 + 0.78 * Self.shares[i] * level.squareRoot()
                Capsule().fill(color).frame(width: height * 0.13, height: height * min(1, share))
            }
        }
        .frame(height: height)
        .animation(isStill ? nil : .easeOut(duration: 0.09), value: level)
        .accessibilityHidden(true)
    }
}

/// What the open microphone hears, in place of the state. The words come first, since they are what the person checks.
struct HearingStatus: View {
    /// Nil once the microphone is closed.
    let hearing: SessionState.Hearing?
    var understood: String?
    var body: some View {
        let words = ScreenText.clean(hearing?.text ?? understood ?? ""), hint = hearing.map(Self.hint) ?? "One moment"
        HStack(spacing: 12) {
            Group { if let hearing { VoiceMeter(level: hearing.level) } else { ProgressView().controlSize(.small) } }
                .frame(width: 40, height: 30).background(Color.theme(.listening).opacity(hearing == nil ? 0.35 : 1), in: .capsule)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: words.isEmpty ? hearing == nil ? "Understanding" : "Listening" : words).font(.strong).lineLimit(4).truncationMode(.head)
                Text(verbatim: hint).font(.second).foregroundStyle(.theme(.mutedForeground))
                if let to = hearing?.goesTo { Label("Your voice goes to \(ScreenText.clean(to, limit: 40))", systemImage: "eye.fill").font(.small).foregroundStyle(.theme(.mutedForeground)).padding(.top, 2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([hearing == nil ? "Understanding" : "Listening", words.isEmpty ? hint : words, hearing?.goesTo.map { "Your voice goes to \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(.updatesFrequently)
    }

    static func hint(_ hearing: SessionState.Hearing) -> String {
        switch (hearing.mode, hearing.text.isEmpty) {
        case _ where !hearing.isReady: "Speak now. The words appear in a moment"
        case (.held, _) where hearing.isShared: "Another app is playing too. Check the words before you let go"
        case _ where hearing.isShared: "Another app is playing, so only “stop” and “wait” count. Hold the key to say more"
        case (.held, true): "Say what you need, then let go"
        case (.held, false): "It begins when you let go"
        case (_, true): "Say what you need"
        case (_, false): "It begins when you stop speaking"
        }
    }
}

/// Only what takes a while is worth a row. Anything shorter would be a flicker.
struct Late<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isLate = false
    var body: some View {
        VStack(spacing: 0) { if isLate { content } }.task { try? await Task.sleep(for: .milliseconds(400)); isLate = !Task.isCancelled }
    }
}

/// The same in one line, while a task runs.
struct HearingRow: View {
    let hearing: SessionState.Hearing?, understood: String?, close: () -> Void
    var body: some View {
        let words = ScreenText.clean(hearing?.text ?? understood ?? "")
        HStack(spacing: 9) {
            Group { if let hearing { VoiceMeter(level: hearing.level, height: 13, color: .theme(.listening)) } else { ProgressView().controlSize(.mini) } }.frame(width: 18)
            Text(verbatim: !words.isEmpty ? words : hearing == nil ? "Understanding" : "Listening. Say “stop”, or what to do differently")
                .font(words.isEmpty ? .second : .step).foregroundStyle(.theme(words.isEmpty ? .mutedForeground : .foreground)).lineLimit(2).truncationMode(.head)
            Spacer(minLength: 0)
            if let to = hearing?.goesTo { Image(systemName: "eye.fill").font(.system(size: 11)).foregroundStyle(.theme(.mutedForeground)).help("Your voice goes to \(to)").accessibilityLabel("Your voice goes to \(to)") }
            RoundButton(symbol: "mic.slash.fill", name: "Stop listening (⌘D)", size: 22, act: close)
        }
        .padding(.leading, 12).padding(.trailing, 7).padding(.vertical, 7)
        .onCard()
        .padding(.horizontal, 14).padding(.bottom, 11)
    }
}

/// Between the wish and the open microphone. The first time macOS asks, and may have to load a model.
struct GettingReadyRow: View {
    let close: () -> Void
    var body: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("Getting ready to listen").font(.second).foregroundStyle(.theme(.mutedForeground))
            Spacer(minLength: 0)
            RoundButton(symbol: "xmark", name: "Do not listen (⌘D)", size: 22, act: close)
        }
        .padding(.leading, 12).padding(.trailing, 7).padding(.vertical, 7)
        .onCard()
        .padding(.horizontal, 14).padding(.bottom, 11)
    }
}

extension VoiceProblem {
    /// Nil where there is nothing to open.
    var remedy: String? {
        switch self {
        case .microphoneOff, .speechOff, .noMicrophone, .silent, .noModel: "Open Settings"
        case .notAgreed, .failed, .nothingHeard, .tooLong, .notReady, .cutOff, .shared: nil
        }
    }
}
