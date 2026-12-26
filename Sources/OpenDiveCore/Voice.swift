import Foundation

/// Why nothing is listening, although the person asked for it.
public enum VoiceProblem: Error, Sendable, Hashable, CustomStringConvertible {
    /// They have not agreed to it yet: `Preferences.voiceConsent`.
    case notAgreed
    /// macOS keeps the microphone, or speech recognition, from this app.
    case microphoneOff, speechOff
    case noMicrophone
    /// It is open, but no sound arrives.
    case silent
    /// This Mac cannot turn speech in this language into text by itself. Then it is not done at all, and never elsewhere.
    case noModel(language: String)
    case failed(String)

    /// For the person: what is wrong and what to do.
    public var text: String {
        switch self {
        case .notAgreed: "To use voice, \(Brand.name) has to hear you. This Mac turns what you say into text. The sound stays here and is not kept. Only the text goes to the model, as if you had typed it."
        case .microphoneOff: "macOS does not let \(Brand.name) use the microphone. Turn it on in System Settings, under Privacy & Security, Microphone."
        case .speechOff: "macOS does not let \(Brand.name) turn speech into text. Turn it on in System Settings, under Privacy & Security, Speech Recognition."
        case .noMicrophone: "This Mac has no microphone. Connect one, or choose one in System Settings, under Sound, Input."
        case .silent: "No sound arrives from the microphone. Check which one is chosen in System Settings, under Sound, Input."
        case .noModel(let language): "This Mac cannot turn speech in \(language) into text by itself, and the sound is never sent anywhere else. Turn on Dictation for this language in System Settings, under Keyboard, and try again."
        case .failed(let why): "Listening stopped: \(why). Try again, or type."
        }
    }
    public var description: String { text }
}
