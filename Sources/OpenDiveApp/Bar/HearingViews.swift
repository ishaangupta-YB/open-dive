import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// Bars that move with the voice, so that nobody has to wonder whether anything arrives.
struct VoiceMeter: View {
    /// From 0 to 1.
    let level: Double
    var height = 18.0, color = Color.white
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
    let hearing: SessionState.Hearing
    var body: some View {
        let isEmpty = hearing.text.isEmpty
        HStack(spacing: 12) {
            VoiceMeter(level: hearing.level).frame(width: 40, height: 30).background(Color.pink.gradient, in: .capsule)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: isEmpty ? "Listening" : ScreenText.clean(hearing.text)).font(.system(size: 14, weight: .semibold)).lineLimit(4).truncationMode(.head)
                Text(verbatim: isEmpty ? "Say what you need" : "It begins when you stop speaking").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Listening", isEmpty ? "Say what you need" : hearing.text].joined(separator: ". "))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The same in one line, while a task runs.
struct HearingRow: View {
    let hearing: SessionState.Hearing, close: () -> Void
    var body: some View {
        HStack(spacing: 9) {
            VoiceMeter(level: hearing.level, height: 13, color: .pink).frame(width: 18)
            Text(verbatim: hearing.text.isEmpty ? "Listening. Say “stop”, or what to do differently" : ScreenText.clean(hearing.text))
                .font(.system(size: 12.5, weight: hearing.text.isEmpty ? .regular : .medium)).foregroundStyle(hearing.text.isEmpty ? .secondary : .primary).lineLimit(2).truncationMode(.head)
            Spacer(minLength: 0)
            RoundButton(symbol: "mic.slash.fill", name: "Stop listening (⌘D)", size: 22, act: close)
        }
        .padding(.leading, 12).padding(.trailing, 7).padding(.vertical, 7)
        .background(.pink.opacity(0.1), in: .rect(cornerRadius: 11, style: .continuous))
        .padding(.horizontal, 14).padding(.bottom, 11)
    }
}

/// Between the wish and the open microphone. The first time macOS asks, and may have to load a model.
struct GettingReadyRow: View {
    let close: () -> Void
    var body: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("Getting ready to listen").font(.system(size: 12.5)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            RoundButton(symbol: "xmark", name: "Do not listen (⌘D)", size: 22, act: close)
        }
        .padding(.leading, 12).padding(.trailing, 7).padding(.vertical, 7)
        .background(Look.card, in: .rect(cornerRadius: 11, style: .continuous))
        .padding(.horizontal, 14).padding(.bottom, 11)
    }
}

extension VoiceProblem {
    /// Nil where there is nothing to open.
    var remedy: String? {
        switch self {
        case .microphoneOff, .speechOff, .noMicrophone, .silent, .noModel: "Open Settings"
        case .notAgreed, .failed: nil
        }
    }
}
