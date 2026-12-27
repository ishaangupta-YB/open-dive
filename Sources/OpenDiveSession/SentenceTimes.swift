import Foundation

/// When things happened with one spoken sentence, in milliseconds since listening was asked for. Only times: no word of it, no
/// app, no task. What makes speaking feel slow can then be measured on any Mac, and a claim that something became faster checked.
public struct SentenceTimes: Sendable, Hashable, Codable {
    public enum Moment: String, Sendable, Hashable, Codable, CaseIterable {
        /// Sound arrives. The first words. An app was opened early. That was taken back.
        case hears, firstWords, earlyStart, repaired
        /// The microphone closed. The final words. The first request to a model. The first step. The task's end.
        case closed, final, asked, firstStep, ended
    }
    public var date: Date
    /// Each only the first time.
    public private(set) var after: [Moment: Int] = [:]
    /// Whether the task was completed. Nil when the sentence led to none.
    public var succeeded: Bool?
    private var began: ContinuousClock.Instant?

    init(date: Date = Date(), began: ContinuousClock.Instant = .now) { (self.date, self.began) = (date, began) }

    mutating func note(_ moment: Moment, at now: ContinuousClock.Instant = .now) {
        guard let began, after[moment] == nil else { return }
        after[moment] = Int((now - began) / .milliseconds(1))
    }

    private enum CodingKeys: String, CodingKey { case date, after, succeeded }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(Date.self, forKey: .date)
        succeeded = try c.decodeIfPresent(Bool.self, forKey: .succeeded)
        // By name, so that a file can be read without this program.
        for (name, ms) in try c.decode([String: Int].self, forKey: .after) { if let moment = Moment(rawValue: name) { after[moment] = ms } }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encodeIfPresent(succeeded, forKey: .succeeded)
        try c.encode(Dictionary(uniqueKeysWithValues: after.map { ($0.key.rawValue, $0.value) }), forKey: .after)
    }
}
