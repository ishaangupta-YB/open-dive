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
    /// The key was held, and there was no word in it.
    case nothingHeard
    /// Another app was playing, so the words may have been its own (S-23).
    case shared
    /// The key was held for so long that it is more likely stuck.
    case tooLong
    /// The end of the sentence never came from the speech model. Half an instruction may mean the opposite, so it is none.
    case cutOff(String)
    /// The speech model did not come in time.
    case notReady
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
        case .nothingHeard: "No words were heard. Hold the key while you speak, and let go when you are done."
        case .shared: "Another app is playing sound, so what was heard did not count. Hold the key while you speak, or stop the sound."
        case .tooLong: "The key was down for more than two minutes, so nothing was done with what was heard. Say it again in shorter parts."
        case .cutOff(let part): (part.isEmpty ? "Speech recognition did not answer in time" : "Only a part was understood: “\(ScreenText.clean(part, limit: 80))”") + ". Nothing was done. Please say it again."
        case .notReady: "Speech recognition is still getting ready, so nothing was done. Try again in a moment."
        case .noModel(let language): "This Mac cannot turn speech in \(language) into text by itself, and the sound is not sent anywhere else unless you choose that in Settings. Turn on Dictation for this language in System Settings, under Keyboard, and try again."
        case .failed(let why): "Listening stopped: \(why). Try again, or type."
        }
    }
    public var description: String { text }
}
