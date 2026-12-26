@preconcurrency import AVFoundation
import OpenDiveCore
import OpenDiveVoice
import Synchronization

/// The microphone chosen in System Settings. The sound system can take seconds, or hang, when devices come and go. So it
/// has a queue of its own, and nobody waits for it: whoever stops reading hears nothing from then on.
public final class Microphone: AudioSource {
    /// Set when the voice processing of this Mac gave nothing. Then it is not tried again.
    private let isPlain: Atomic<Bool>
    /// `cancelsEcho`: false leaves in what the Mac plays, for tests.
    public init(cancelsEcho: Bool = true) { isPlain = Atomic(!cancelsEcho) }

    /// Who has just pressed a key speaks into it, and is best heard as they are. A microphone that stays open also hears the
    /// loudspeaker, so there macOS takes out what the Mac itself plays.
    public func listen(_ mode: SessionState.Hearing.Mode) -> AsyncThrowingStream<Sound, any Error> {
        AsyncThrowingStream { out in
            let ear = Ear(out, cancelsEcho: mode == .open && !isPlain.load(ordering: .relaxed)) { [weak self] in self?.isPlain.store(true, ordering: .relaxed) }
            out.onTermination = { _ in ear.close() }
            ear.open()
        }
    }
}

/// One opening of it. The engine is touched on the queue only.
private final class Ear: @unchecked Sendable {
    private let out: AsyncThrowingStream<Sound, any Error>.Continuation
    private let queue = DispatchQueue(label: "microphone", qos: .userInteractive)
    private let isOpen = Atomic(true)
    private var engine: AVAudioEngine?, observer: (any NSObjectProtocol)?, cancelsEcho: Bool
    private let refused: @Sendable () -> Void
    /// Whether voice processing let anything through. A room is never perfectly silent, so nothing but zeros is a failure.
    private let isAlive = Atomic(false)

    init(_ out: AsyncThrowingStream<Sound, any Error>.Continuation, cancelsEcho: Bool, refused: @escaping @Sendable () -> Void) { (self.out, self.cancelsEcho, self.refused) = (out, cancelsEcho, refused) }

    func open() { queue.async { self.start() } }

    /// Nothing passes from here on. The engine follows as soon as it can.
    func close() {
        isOpen.store(false, ordering: .releasing)
        queue.async { self.stop() }
    }

    private func start() {
        guard isOpen.load(ordering: .acquiring) else { return }
        guard AVCaptureDevice.default(for: .audio) != nil else { return out.finish(throwing: VoiceProblem.noMicrophone) }
        let engine = AVAudioEngine(), input = engine.inputNode
        if cancelsEcho {
            do {
                try input.setVoiceProcessingEnabled(true)
                // The other apps stay as loud as they were.
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
            } catch { return goPlain() }
        }
        let format = input.outputFormat(forBus: 0), isCleaned = cancelsEcho
        guard format.sampleRate > 0, format.channelCount > 0 else { return cancelsEcho ? goPlain() : out.finish(throwing: VoiceProblem.noMicrophone) }
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 1_024, format: nil) { @Sendable [weak self] buffer, _ in
            guard let self, isOpen.load(ordering: .acquiring), var sound = Sound(buffer, firstChannelOnly: isCleaned) else { return }
            if isCleaned, !isAlive.load(ordering: .relaxed), sound.samples.contains(where: { $0 != 0 }) { isAlive.store(true, ordering: .relaxed) }
            // Nothing but zeros may mean that nothing gets through at all. Nobody shall think that it listens, and speak.
            guard !isCleaned || isAlive.load(ordering: .relaxed) else { return }
            (sound.end, sound.isClean) = (Listener.uptime(), isCleaned)
            out.yield(sound)
        }
        // A headset was plugged in, or another microphone chosen. The engine has stopped by then.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { [weak self] in self?.stop(); self?.start() }
        }
        do {
            engine.prepare()
            try engine.start()
            if cancelsEcho, !isAlive.load(ordering: .relaxed) { queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, self.engine === engine, !isAlive.load(ordering: .relaxed) { goPlain() } } }
        } catch {
            stop()
            if cancelsEcho { return goPlain() }
            out.finish(throwing: VoiceProblem.failed("the microphone cannot be opened (\(error.localizedDescription))"))
        }
    }

    /// Without voice processing, for good.
    private func goPlain() {
        cancelsEcho = false
        refused()
        stop()
        start()
    }

    private func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        (engine, observer) = (nil, nil)
    }
}

extension Sound {
    /// All channels mixed into one. Voice processing puts the voice into the first, and others may hold the raw sound.
    public init?(_ buffer: AVAudioPCMBuffer, firstChannelOnly: Bool = false) {
        let frames = Int(buffer.frameLength), all = Int(buffer.format.channelCount), channels = firstChannelOnly ? min(1, all) : all
        guard let data = buffer.floatChannelData, frames > 0, channels > 0 else { return nil }
        let isMixed = buffer.format.isInterleaved, step = isMixed ? all : 1
        var samples = [Float](repeating: 0, count: frames)
        for channel in 0..<channels {
            let from = isMixed ? data[0] + channel : data[channel]
            for i in 0..<frames { samples[i] += from[i * step] / Float(channels) }
        }
        self.init(samples: samples, rate: buffer.format.sampleRate)
    }
}

/// Turns sound into the format an engine wants, one piece after the other without a seam. Belongs to one task.
final class SoundConverter {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to format: AVAudioFormat) { self.format = format }

    func convert(_ sound: Sound) -> AVAudioPCMBuffer? {
        guard !sound.samples.isEmpty, let from = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sound.rate, channels: 1, interleaved: false),
              let input = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(sound.samples.count)), let to = input.floatChannelData else { return nil }
        input.frameLength = AVAudioFrameCount(sound.samples.count)
        sound.samples.withUnsafeBufferPointer { to[0].update(from: $0.baseAddress!, count: $0.count) }
        if from == format { return input }
        if converter?.inputFormat != from { converter = AVAudioConverter(from: from, to: format) }
        let room = AVAudioFrameCount(Double(sound.samples.count) * format.sampleRate / sound.rate) + 64
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
        nonisolated(unsafe) var isGiven = false
        nonisolated(unsafe) let given = input
        let status = converter.convert(to: output, error: nil) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : given
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }
}
