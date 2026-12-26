import CoreAudio
import Foundation

/// Whether the Mac plays sound of other apps into the room (S-23). What it plays, the microphone hears.
enum Loudspeaker {
    private static let queue = DispatchQueue(label: "loudspeaker", qos: .userInitiated)

    /// The sound system can hang while devices come and go. Then nobody gets an answer, and what is heard does not count.
    static let othersPlay: @Sendable () async -> Bool = { await withCheckedContinuation { done in queue.async { done.resume(returning: look()) } } }

    /// To whatever device it goes: macOS does not say whether headphones or a loudspeaker hang on a socket, and an app may use
    /// another one than the chosen. When macOS does not answer, it may well be so.
    static func look() -> Bool {
        guard let processes: [AudioObjectID] = list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) else { return true }
        return processes.contains { value($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 && value($0, kAudioProcessPropertyPID, pid_t(0)) != getpid() }
    }

    private static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ empty: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain), value = empty, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func list(_ object: AudioObjectID, _ property: AudioObjectPropertySelector) -> [AudioObjectID]? {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &all) == noErr else { return nil }
        return Array(all.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}
