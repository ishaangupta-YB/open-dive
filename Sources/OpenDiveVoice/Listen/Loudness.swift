import Foundation

/// How loud a sound is, and whether that is more than the room.
struct Loudness: Sendable {
    /// The room when nobody speaks. Follows a quieter room at once and a louder one slowly, so that speech does not become the room.
    private var room = 0.003

    /// The level from 0 to 1 for a meter, in steps small enough to look smooth.
    mutating func hear(_ sound: Sound) -> (level: Double, isLoud: Bool) {
        guard !sound.samples.isEmpty, sound.rate > 0 else { return (0, false) }
        let power = Double(sound.samples.reduce(0) { $0 + $1 * $1 }) / Double(sound.samples.count)
        guard power.isFinite else { return (0, false) }
        let size = power.squareRoot(), seconds = Double(sound.samples.count) / sound.rate
        room = size < room ? size : room + (size - room) * min(1, seconds / 12)
        room = max(room, 0.0005)
        // From -50 dB, a quiet room, to -12 dB, a loud voice nearby.
        let level = min(1, max(0, (20 * log10(max(size, 1e-6)) + 50) / 38))
        return ((level * 25).rounded() / 25, size > max(0.004, room * 2.5))
    }
}
