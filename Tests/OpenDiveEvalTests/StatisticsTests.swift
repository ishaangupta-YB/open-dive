import Foundation
import Testing
@testable import OpenDiveEval

@Suite struct StatisticsTests {
    /// The four examples of Newcombe (1998), table I, checked with SciPy 1.18.1:
    /// `binomtest(k, n).proportion_ci(method="wilson")`.
    @Test(arguments: [(81, 263, 0.2553, 0.3662), (15, 148, 0.0624, 0.1605), (0, 20, 0.0, 0.1611), (1, 29, 0.0061, 0.1718), (120, 120, 0.9690, 1.0)])
    func wilson(_ hits: Int, _ n: Int, _ low: Double, _ high: Double) {
        let r = Statistics.wilson(hits, of: n)
        #expect(abs(r.lowerBound - low) < 0.00006)
        #expect(abs(r.upperBound - high) < 0.00006)
    }

    /// 6 against 16 is the example at https://en.wikipedia.org/wiki/McNemar%27s_test (p = 0.053), and 121 against 59 the
    /// other one there. Digits from SciPy's `binomtest(min(b, c), b + c)`.
    @Test(arguments: [(6, 16, 0.052478790283203125), (121, 59, 4.4344492637551645e-06), (6, 0, 0.03125), (0, 5, 0.0625), (3, 3, 1.0), (0, 0, 1.0)])
    func mcnemar(_ b: Int, _ c: Int, _ p: Double) { #expect(abs(Statistics.mcnemar(b, c) / p - 1) < 1e-9) }

    /// `numpy.percentile([15, 20, 35, 40, 50, 0.5, 7], [50, 95, 5])`
    @Test func percentiles() {
        let x = [15, 20, 35, 40, 50, 0.5, 7]
        #expect(Statistics.percentile(x, 50) == 20)
        #expect(abs(Statistics.percentile(x, 95)! - 47) < 1e-9)
        #expect(abs(Statistics.percentile(x, 5)! - 2.45) < 1e-9)
        #expect(Statistics.percentile([], 50) == nil)
        #expect(Statistics.percentile([3], 95) == 3)
    }

    /// For the mean of many values the percentile interval must agree with the normal one.
    @Test func bootstrapAgreesWithTheNormalInterval() {
        let values = (0..<200).map { $0 % 5 == 0 ? 0.0 : 1.0 } // mean 0.8, standard error 0.0283
        let r = Statistics.bootstrap(values, seed: 1)
        #expect(abs(r.lowerBound - (0.8 - 1.96 * 0.0283)) < 0.008)
        #expect(abs(r.upperBound - (0.8 + 1.96 * 0.0283)) < 0.008)
        #expect(Statistics.bootstrap(values, seed: 1) == r)
        #expect(Statistics.bootstrap([0.5, 0.5], seed: 1) == 0.5...0.5)
    }

    /// The first outputs for seed 1234567, as published with the reference code at https://rosettacode.org/wiki/Pseudo-random_numbers/Splitmix64.
    @Test func splitMixMatchesTheReference() {
        var r = SplitMix(seed: 1234567)
        #expect((0..<5).map { _ in r.next() } == [6457827717110365317, 3203168211198807973, 9817491932198370423, 4593380528125082431, 16408922859458223821])
    }
}
