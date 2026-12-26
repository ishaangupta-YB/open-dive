@preconcurrency import AVFoundation
import OpenDiveCore
import OpenDiveVoice
import Speech
import Synchronization

extension VoiceParts {
    /// Microphone, transcriber and speaker of this Mac. Nothing is asked for or opened before the first `prepare`.
    public static func mac() -> VoiceParts {
        let transcriber = AppleTranscriber()
        return VoiceParts(prepare: {
            guard AVCaptureDevice.default(for: .audio) != nil else { throw VoiceProblem.noMicrophone }
            // macOS asks once. Later it answers for the person.
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceProblem.microphoneOff }
            try await transcriber.choose()
        }, load: { try await transcriber.prepare() }, warmUp: {
            // Only what needs neither a question nor the microphone.
            guard VoiceAccess.microphone == true, (try? await transcriber.choose(mayAsk: false)) != nil else { return }
            try? await transcriber.prepare()
        }, othersPlay: Loudspeaker.othersPlay, source: Microphone(), transcriber: transcriber, speaker: SystemSpeaker())
    }
}

public enum VoiceAccess {
    /// Nil until macOS has asked.
    public static var microphone: Bool? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) { case .notDetermined: nil; case .authorized: true; default: false }
    }

    /// The page of System Settings where a problem is solved, for `Permissions.open`. Nil when there is none.
    public static func settings(for problem: VoiceProblem) -> URL? {
        let page: String? = switch problem {
        case .microphoneOff: "com.apple.preference.security?Privacy_Microphone"
        case .speechOff: "com.apple.preference.security?Privacy_SpeechRecognition"
        case .noMicrophone, .silent: "com.apple.preference.sound?input"
        case .noModel: "com.apple.Keyboard-Settings.extension"
        case .notAgreed, .failed, .nothingHeard, .tooLong, .notReady, .cutOff, .shared: nil
        }
        return page.flatMap { URL(string: "x-apple.systempreferences:" + $0) }
    }
}

/// The voice of macOS.
public final class SystemSpeaker: Speaker {
    private let mouth = Mouth()
    public init() {}

    public func speak(_ text: String) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                mouth.say(AVSpeechUtterance(string: text), done)
                if Task.isCancelled { mouth.hush() }
            }
        } onCancel: { mouth.hush() }
    }
}

/// The synthesizer is touched on the queue only, because it may take a while to begin and to stop.
private final class Mouth: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "speaker", qos: .userInitiated)
    private lazy var synthesizer = { let s = AVSpeechSynthesizer(); s.delegate = self; return s }()
    private let now = Mutex<(utterance: ObjectIdentifier, done: CheckedContinuation<Void, Never>)?>(nil)

    func say(_ utterance: AVSpeechUtterance, _ done: CheckedContinuation<Void, Never>) {
        hush()
        let id = ObjectIdentifier(utterance)
        now.withLock { $0 = (id, done) }
        nonisolated(unsafe) let utterance = utterance
        queue.async { if self.now.withLock({ $0?.utterance == id }) { self.synthesizer.speak(utterance) } }
    }

    func hush() {
        guard let old = now.withLock({ now in defer { now = nil }; return now }) else { return }
        old.done.resume()
        queue.async { self.synthesizer.stopSpeaking(at: .immediate) }
    }

    private func ended(_ id: ObjectIdentifier) {
        now.withLock { now in
            guard now?.utterance == id else { return nil as CheckedContinuation<Void, Never>? }
            defer { now = nil }
            return now?.done
        }?.resume()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { ended(ObjectIdentifier(utterance)) }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { ended(ObjectIdentifier(utterance)) }
}
