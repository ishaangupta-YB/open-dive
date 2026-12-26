@preconcurrency import AVFoundation
import OpenDiveCore
import OpenDiveVoice
import Synchronization

/// The microphone chosen in System Settings. The sound system can take seconds, or hang, when devices come and go. So it
/// has a queue of its own, and nobody waits for it: whoever stops reading hears nothing from then on.
public final class Microphone: AudioSource {
    public init() {}

    public func listen() -> AsyncThrowingStream<Sound, any Error> {
        AsyncThrowingStream { out in
            let ear = Ear(out)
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
    private var engine: AVAudioEngine?, observer: (any NSObjectProtocol)?

    init(_ out: AsyncThrowingStream<Sound, any Error>.Continuation) { self.out = out }

    func open() { queue.async { self.start() } }

    /// Nothing passes from here on. The engine follows as soon as it can.
    func close() {
        isOpen.store(false, ordering: .releasing)
        queue.async { self.stop() }
    }

    private func start() {
        guard isOpen.load(ordering: .acquiring) else { return }
        guard AVCaptureDevice.default(for: .audio) != nil else { return out.finish(throwing: VoiceProblem.noMicrophone) }
        let engine = AVAudioEngine(), input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return out.finish(throwing: VoiceProblem.noMicrophone) }
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 1_024, format: nil) { @Sendable [weak self] buffer, _ in
            guard let self, isOpen.load(ordering: .acquiring), var sound = Sound(buffer) else { return }
            sound.end = Listener.uptime()
            out.yield(sound)
        }
        // A headset was plugged in, or another microphone chosen. The engine has stopped by then.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { [weak self] in self?.stop(); self?.start() }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            out.finish(throwing: VoiceProblem.failed("the microphone cannot be opened (\(error.localizedDescription))"))
        }
    }

    private func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        (engine, observer) = (nil, nil)
    }
}

extension Sound {
    /// All channels mixed into one.
    public init?(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard let data = buffer.floatChannelData, frames > 0, channels > 0 else { return nil }
        let isMixed = buffer.format.isInterleaved, step = isMixed ? channels : 1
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
