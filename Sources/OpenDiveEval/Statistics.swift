import Foundation

public enum Statistics {
    /// Wilson score interval, 95%. Behaves at 0 and 100%, where the textbook interval has no width.
    /// Newcombe, Statistics in Medicine 17 (1998), method 3.
    public static func wilson(_ successes: Int, of n: Int) -> ClosedRange<Double> {
        guard n > 0 else { return 0...1 }
        let z = 1.959963984540054, n = Double(n), p = Double(successes) / n
        let middle = (p + z * z / (2 * n)) / (1 + z * z / n)
        let half = z / (1 + z * z / n) * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()
        return max(0, middle - half)...min(1, middle + half)
    }

    /// Exact two-sided McNemar test: how surprising it is that `b` pairs changed one way and `c` the other.
    public static func mcnemar(_ b: Int, _ c: Int) -> Double {
        let n = b + c
        guard n > 0 else { return 1 }
        let log2 = Double(n) * Foundation.log(2)
        let tail = (0...min(b, c)).reduce(0) { $0 + exp(lgamma(Double(n + 1)) - lgamma(Double($1 + 1)) - lgamma(Double(n - $1 + 1)) - log2) }
        return min(1, 2 * tail)
    }

    /// Percentile bootstrap of the mean, 95%. The values must be independent: one per task, not one per run.
    public static func bootstrap(_ values: [Double], seed: UInt64, rounds: Int = 10_000) -> ClosedRange<Double> {
        guard !values.isEmpty else { return 0...0 }
        var random = SplitMix(seed: seed)
        let means = (0..<rounds).map { _ in values.indices.reduce(0) { sum, _ in sum + values[Int.random(in: values.indices, using: &random)] } / Double(values.count) }
        return percentile(means, 2.5)!...percentile(means, 97.5)!
    }

    /// Linear interpolation between ranks, as NumPy does by default.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), rank = p / 100 * Double(sorted.count - 1), low = Int(rank)
        guard low + 1 < sorted.count else { return sorted[low] }
        return sorted[low] + (rank - Double(low)) * (sorted[low + 1] - sorted[low])
    }
}

/// A small generator with a seed, so an order or a resampling can be repeated. Steele, Lea and Flood (2014).
public struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
