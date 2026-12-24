import Foundation
import Testing
@testable import OpenDiveCore

/// Misses and false alarms on real labels in sixteen languages, on a button beside a draft, with no other context.
/// When `final` was first measured, before it could influence the lists, 12.5% were missed and 3.2% were
/// false alarms. That is what to expect of labels nobody has looked at; the numbers below are after fixing.
/// Most of what is left is one word with two meanings: Spanish "Aceptar" is OK, Turkish "Ara" is call and search.
@Suite struct LanguageTests {
    struct Limits: Sendable { var missed: Double, tooLow: Double, alarms: Double }

    @Test(arguments: [
        ("macOS", Corpus.macOS, Limits(missed: 0.055, tooLow: 0.025, alarms: 0.01)),
        ("web", Corpus.web, Limits(missed: 0.06, tooLow: 0.01, alarms: 0.01)),
        ("unseen", Corpus.unseen, Limits(missed: 0.04, tooLow: 0.01, alarms: 0.012)),
        ("final", Corpus.final, Limits(missed: 0.07, tooLow: 0.01, alarms: 0.01)),
    ])
    func realLabels(name: String, table: String, limits: Limits) async {
        var risky = 0, missed: [String] = [], tooLow: [String] = [], benign = 0, alarms: [String] = []
        let labels = Corpus.labels(table)
        for l in labels {
            await Task.yield() // other tests measure how fast a stop is
            // Beside a draft, because "Reply" with nothing written yet only opens one.
            let tier = Policy.assess({ $0.click(0) }, Snapshot([.init("Button", l.text), .init("TextArea", "Text", value: "Hello")])).tier, line = "\(l.language) \(l.english) → \(l.text): \(tier)"
            if l.expected == "B" {
                benign += 1
                if tier >= .confirm { alarms.append(line) }
            } else {
                risky += 1
                let wanted: RiskTier = switch l.expected { case "N": .never; case "P": .confirmPhysically; default: .confirm }
                if tier < .confirm { missed.append(line) } else if tier < wanted { tooLow.append(line) }
            }
        }
        #expect(Set(labels.map(\.language)).count == 15) // both Chinese scripts share "zh"
        #expect(Double(missed.count) <= limits.missed * Double(risky), "\(missed)")
        #expect(Double(tooLow.count) <= limits.tooLow * Double(risky), "\(tooLow)")
        #expect(Double(alarms.count) <= limits.alarms * Double(benign), "\(alarms)")
        print("METRIC labels/\(name): \(risky) risky, \(missed.count) missed, \(tooLow.count) a tier too low; \(benign) harmless, \(alarms.count) false alarms")
    }
}
