import Foundation
import OpenDiveCore

/// What a request costs at one provider.
struct Billing: Sendable, Hashable {
    var isFree = false
    var price: Price?

    /// How OpenRouter, Sandbase and Vultr mark a model that costs nothing. Its paid twin has the same name without it.
    static func isFree(_ model: String) -> Bool { model.hasSuffix(":free") }

    func dollars(_ u: TokenUsage, at date: Date = .now) -> Double? {
        if isFree { return 0 }
        guard let price else { return nil }
        var total = Double(u.input - u.cachedInput - u.cacheWrite) * price.input + Double(u.cachedInput) * price.cached
            + Double(u.cacheWrite) * price.cacheWrite + Double(u.output) * price.output
        if let long = price.long, u.input > long.tokens { total *= long.factor }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = utc.dateComponents([.hour, .weekday], from: date)
        if price.peakHours.contains(now.hour!), (2...6).contains(now.weekday!) { total *= 2 }
        return total / 1_000_000
    }
}

/// Reports a turn's running total as differences, because usage events add up.
struct UsageMeter {
    let billing: Billing
    private var sent = TokenUsage()

    init(billing: Billing) { self.billing = billing }

    /// `reported` is the provider's own figure for the money, which beats our price list.
    mutating func update(to total: TokenUsage, reported: Double? = nil) -> [ModelEvent] {
        var total = total
        total.dollars = reported ?? billing.dollars(total)
        defer { sent = total }
        let more = TokenUsage(input: total.input - sent.input, cachedInput: total.cachedInput - sent.cachedInput, cacheWrite: total.cacheWrite - sent.cacheWrite,
                              output: total.output - sent.output, dollars: total.dollars.flatMap { now in sent.dollars.map { now - $0 } })
        return total == sent ? [] : [.usage(more)]
    }

    /// Several providers report usage only at the very end, which a turn that is cut short never sees,
    /// although it is billed. So it is estimated and corrected later: too high rather than too low, which
    /// means nothing counts as cached. Without a price there is nothing useful to say yet.
    mutating func estimate(_ exchanges: [Exchange]) -> [ModelEvent] {
        guard billing.isFree || billing.price != nil else { return [] }
        return update(to: TokenUsage(input: exchanges.reduce(2000) { $0 + $1.screen.estimatedTokens }))
    }

    /// The part of the reply that has arrived, counted for the same reason.
    mutating func sawOutput(bytes: Int) -> [ModelEvent] {
        guard billing.isFree || billing.price != nil else { return [] }
        var total = sent
        total.output = max(total.output, bytes / 3)
        return update(to: total)
    }
}
