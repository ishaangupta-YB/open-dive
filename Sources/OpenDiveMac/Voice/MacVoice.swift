import AppKit
@preconcurrency import AVFoundation
import OpenDiveCore
import OpenDiveVoice
import Speech
import Synchronization

/// Microphone, transcriber and speaker of this Mac, and a service besides if they agreed to one.
public struct MacVoice: Sendable {
    public let parts: VoiceParts
    private let ears: CloudEars, transcriber: AppleTranscriber
    /// Why the last sentence was not understood by the service they chose. Nil when it was, or none is chosen.
    public var problem: String? { ears.problem }

    /// They have just agreed to be heard. Now macOS asks for the microphone, and the model is loaded, and not in the middle of their
    /// first sentence.
    public func getReady() {
        Task { [parts] in
            guard (try? await parts.prepare()) != nil else { return }
            await parts.warmUp()
        }
    }

    /// What turns speech into text on this Mac, for people. Nil until it was looked for.
    public func engine() async -> String? {
        try? await transcriber.choose(mayAsk: false)
        func language(_ l: Locale) -> String { Locale.current.localizedString(forIdentifier: l.identifier) ?? l.identifier }
        return switch transcriber.engine {
        case .conversation(let l)?: "Apple's model for speech, \(language(l))"
        case .dictation(let l)?: "Apple's dictation, \(language(l))"
        case .recognizer(let l)?: "Apple's older recognition, \(language(l))"
        case nil: nil
        }
    }

    /// Says a sentence, so that they hear what they choose.
    public func sample(_ voice: String?) { Task { await SystemSpeaker { voice }.speak("This is how I sound. Your meeting with Ann is at three.") } }

    /// Nothing is asked for or opened before the first `prepare`. `cloud` is asked for every sentence, and `name` is who gets the sound.
    public init(name: String = "", voice: @escaping @Sendable () async -> String? = { nil }, cloud: @escaping @Sendable () async -> CloudChoice? = { nil }) {
        let transcriber = AppleTranscriber(names: { LikelyNames.list(await RunningApps.names()) }), speaker = SystemSpeaker(voice: voice), ears = CloudEars(transcriber, choice: cloud)
        (self.ears, self.transcriber) = (ears, transcriber)
        // A Mac without a model for their language can still pass the sound on, if that is what they chose.
        @Sendable func orElsewhere(_ work: @Sendable () async throws -> Void) async throws {
            do { try await work() } catch { guard !(error is CancellationError), await cloud()?.hearsElsewhere ?? false else { throw error } }
        }
        var parts = VoiceParts(prepare: {
            guard AVCaptureDevice.default(for: .audio) != nil else { throw VoiceProblem.noMicrophone }
            // macOS asks once. Later it answers for the person.
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceProblem.microphoneOff }
            try await orElsewhere { try await transcriber.choose() }
        }, load: { try await orElsewhere { try await transcriber.prepare() } }, warmUp: {
            speaker.warmUp()
            // Only what needs neither a question nor the microphone.
            guard VoiceAccess.microphone == true, (try? await transcriber.choose(mayAsk: false)) != nil else { return }
            try? await transcriber.prepare()
        }, source: Microphone(), transcriber: ears, speaker: CloudMouth(speaker, choice: cloud))
        parts.receiver = { await cloud()?.hearsElsewhere ?? false ? name : nil }
        self.parts = parts
    }
}

@MainActor enum RunningApps {
    /// The one in front first.
    static func names() -> [String] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        return apps.sorted { $0.isActive && !$1.isActive }.compactMap(\.localizedName)
    }
}

extension SystemVoice {
    public static var installed: [SystemVoice] {
        AVSpeechSynthesisVoice.speechVoices().map {
            SystemVoice(id: $0.identifier, name: $0.name, language: $0.language, quality: Quality(rawValue: $0.quality.rawValue) ?? .compact, isNovelty: $0.voiceTraits.contains(.isNoveltyVoice))
        }
    }
    public static var language: String { AVSpeechSynthesisVoice.currentLanguageCode() }
}

public enum VoiceAccess {
    /// Nil until macOS has asked.
    public static var microphone: Bool? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) { case .notDetermined: nil; case .authorized: true; default: false }
    }

    /// Only older versions of macOS ask for it, and only they need it.
    public static var needsSpeech: Bool { if #available(macOS 26, *) { false } else { true } }
    public static var speech: Bool? {
        switch SFSpeechRecognizer.authorizationStatus() { case .notDetermined: nil; case .authorized: true; default: false }
    }
    static func askForMicrophone() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    static func askForSpeech() async -> Bool { await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { @Sendable in done.resume(returning: $0 == .authorized) } } }

    /// The page of System Settings where a problem is solved, for `Permissions.open`. Nil when there is none.
    public static func settings(for problem: VoiceProblem) -> URL? {
        let page: String? = switch problem {
        case .microphoneOff: "com.apple.preference.security?Privacy_Microphone"
        case .speechOff: "com.apple.preference.security?Privacy_SpeechRecognition"
        case .noMicrophone, .silent: "com.apple.preference.sound?input"
        case .noModel: "com.apple.Keyboard-Settings.extension"
        case .notAgreed, .failed, .nothingHeard, .tooLong, .notReady, .cutOff: nil
        }
        return page.flatMap { URL(string: "x-apple.systempreferences:" + $0) }
    }
}

/// The voice of macOS.
public final class SystemSpeaker: Speaker {
    private let mouth = Mouth(), voice: @Sendable () async -> String?
    /// `voice`: the one they chose. Nil, or gone by now: the best there is.
    public init(voice: @escaping @Sendable () async -> String? = { nil }) { self.voice = voice }

    /// macOS loads a voice when it first speaks, which takes two seconds. Into nowhere, so that nobody hears it.
    public func warmUp() { mouth.warmUp() }

    public func play(_ sound: Data) async -> Bool {
        guard let player = Player(sound) else { return false }
        await withTaskCancellationHandler { await player.play() } onCancel: { player.stop() }
        return true
    }

    public func speak(_ text: String) async {
        // Only its own words are silenced, or one that is cancelled late would cut off the next.
        let id = UUID(), voice = SystemVoice.choice(SystemVoice.installed, for: SystemVoice.language, wanted: await voice())?.id
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                mouth.say(text, voice, id, done)
                if Task.isCancelled { mouth.hush(id) }
            }
        } onCancel: { mouth.hush(id) }
    }
}

/// One sound from a file in memory. The player is touched on the queue only.
private final class Player: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "player", qos: .userInitiated)
    private let player: AVAudioPlayer
    private let done = Mutex<(isOver: Bool, waits: CheckedContinuation<Void, Never>?)>((false, nil))

    init?(_ sound: Data) {
        guard let player = try? AVAudioPlayer(data: sound), player.duration > 0 else { return nil }
        self.player = player
        super.init()
        player.delegate = self
    }

    func play() async {
        await withCheckedContinuation { waits in
            let isOver = done.withLock { d in if !d.isOver { d.waits = waits }; return d.isOver }
            guard !isOver else { return waits.resume() }
            queue.async { if !self.done.withLock({ $0.isOver }), !self.player.play() { self.end() } }
        }
    }
    func stop() {
        end()
        queue.async { self.player.stop() }
    }
    private func end() { done.withLock { d in defer { d = (true, nil) }; return d.waits }?.resume() }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully: Bool) { end() }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) { end() }
}

/// The synthesizer is touched on the queue only, because it may take a while to begin and to stop.
private final class Mouth: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "speaker", qos: .userInitiated)
    private lazy var synthesizer = { let s = AVSpeechSynthesizer(); s.delegate = self; return s }()
    private let now = Mutex<(id: UUID, utterance: ObjectIdentifier, done: CheckedContinuation<Void, Never>)?>(nil)

    func warmUp() { queue.async { self.synthesizer.write(AVSpeechUtterance(string: "Ready")) { _ in } } }

    func say(_ text: String, _ voice: String?, _ mine: UUID, _ done: CheckedContinuation<Void, Never>) {
        hush()
        nonisolated(unsafe) let utterance = AVSpeechUtterance(string: text)
        if let voice = voice.flatMap(AVSpeechSynthesisVoice.init(identifier:)) { utterance.voice = voice }
        let id = ObjectIdentifier(utterance)
        now.withLock { $0 = (mine, id, done) }
        queue.async { if self.now.withLock({ $0?.utterance == id }) { self.synthesizer.speak(utterance) } }
    }

    /// Nil: whatever it is.
    func hush(_ id: UUID? = nil) {
        guard let old = now.withLock({ now in
            guard id == nil || now?.id == id else { return nil as (id: UUID, utterance: ObjectIdentifier, done: CheckedContinuation<Void, Never>)? }
            defer { now = nil }
            return now
        }) else { return }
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
