import Foundation

/// Sound as a service takes it: 16 bit, one channel.
enum Wave {
    /// Joined, and brought to another rate. What the new rate cannot carry is averaged away, or it would come back as noise.
    static func samples(_ sounds: [Sound], rate: Double) -> [Float] {
        var all: [Float] = [], rest = sounds[...]
        while let first = rest.first {
            // Pieces of one rate belong together, so that there is no seam between them.
            let same = rest.prefix { $0.rate == first.rate }
            all += convert(same.flatMap(\.samples), from: first.rate, to: rate)
            rest = rest.dropFirst(same.count)
        }
        return all
    }

    private static func convert(_ samples: [Float], from old: Double, to new: Double) -> [Float] {
        guard old > 0, old != new, !samples.isEmpty else { return samples }
        let step = old / new, width = max(1, step)
        return (0..<Int(Double(samples.count) / step)).map { i in
            let center = (Double(i) + 0.5) * step - 0.5, from = max(0, Int((center - width).rounded(.up))), to = min(samples.count - 1, Int((center + width).rounded(.down)))
            // A triangle around the place, which is linear interpolation where the rate goes up.
            var sum = 0.0, weight = 0.0
            for j in stride(from: from, through: to, by: 1) {
                let w = 1 - abs(Double(j) - center) / width
                (sum, weight) = (sum + Double(samples[j]) * w, weight + w)
            }
            return weight > 0 ? Float(sum / weight) : samples[min(max(0, Int(center)), samples.count - 1)]
        }
    }

    static func pcm(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for s in samples { withUnsafeBytes(of: Int16(max(-1, min(1, s.isFinite ? s : 0)) * 32_767).littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    static func file(_ pcm: Data, rate: Int) -> Data {
        var data = Data("RIFF".utf8)
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        add(UInt32(36 + pcm.count))
        data += Data("WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        data += Data("data".utf8)
        add(UInt32(pcm.count))
        return data + pcm
    }
}
