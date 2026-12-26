import CoreAudio
import Foundation

/// Whether the Mac plays sound of other apps into the room (S-23). What it plays, the microphone hears.
enum Loudspeaker {
    private static let queue = DispatchQueue(label: "loudspeaker", qos: .userInitiated)

    /// The sound system can hang while devices come and go. Then nobody gets an answer, and what is heard does not count.
    static let othersPlay: @Sendable () async -> Bool = { await withCheckedContinuation { done in queue.async { done.resume(returning: look()) } } }

    /// False with headphones on a wire, which nobody else hears. Of a Bluetooth device macOS does not say what it is.
    static func look() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let processes: [AudioObjectID] = list(system, kAudioHardwarePropertyProcessObjectList) else { return false }
        let isPlaying = processes.contains { p in
            value(p, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 && value(p, kAudioProcessPropertyPID, pid_t(0)) != getpid()
        }
        guard isPlaying, let output = value(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) else { return isPlaying }
        let headphones = UInt32(0x6864_706E) // 'hdpn', the socket for a wire
        return value(output, kAudioDevicePropertyDataSource, UInt32(0), scope: kAudioObjectPropertyScopeOutput) != headphones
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
