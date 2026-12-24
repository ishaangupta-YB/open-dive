import Foundation
import OpenDiveCore

/// One provider API. Turns history into a request without any state of its own, and reads the reply.
protocol WireFormat: Sendable {
    var settings: ModelSettings { get }
    func body(for exchanges: [Exchange]) -> JSON
    func reader(for exchanges: [Exchange]) -> any ReplyReader
}

struct ModelSettings: Sendable, Hashable {
    var provider: Provider
    /// As this provider spells it.
    var model: String
    var info: ModelInfo?
    /// Nil hides every tool that needs a point.
    var points: CoordinateConvention?
    var desktop: ModelFactory.Desktop = .mac
    var maxTokens = 8192

    /// Marks stored replies. Signed reasoning is only valid for the model and account that wrote it.
    var id: String { "\(provider.id):\(model)" }
    var limits: HistoryLimits { HistoryLimits(images: provider.maxImages, tokens: info?.screenTokens) }
    var billing: Billing { Billing(isFree: provider.isLocal, price: info?.price) }
    var isClaude: Bool { info?.id.hasPrefix("claude") ?? model.lowercased().contains("claude") }
}

/// Reads one reply, piece by piece. A new one is made for every attempt.
protocol ReplyReader {
    mutating func read(_ data: Data) throws -> [ModelEvent]
    /// True once the provider said how the reply ended. A stream that stops earlier was cut off.
    var isComplete: Bool { get }
}

/// The part of reading that is the same for all formats.
struct ReplyState {
    let settings: ModelSettings
    var decoder: ToolDecoder
    var stored = StoredReply()
    var usage: UsageMeter
    /// After a rejected call the rest of the reply no longer counts.
    private(set) var isClosed = false

    init(settings: ModelSettings, exchanges: [Exchange], points: CoordinateConvention?) {
        self.settings = settings
        decoder = ToolDecoder(screen: exchanges.last?.screen, convention: points)
        usage = UsageMeter(billing: settings.billing)
    }

    var turn: ModelEvent { .turn(stored.turn(format: settings.id)) }

    /// Reports a call that has just been added to `stored`.
    mutating func report(_ decisions: [Decision], warning: String? = nil) -> [ModelEvent] {
        guard !isClosed else { return [] }
        var events = [turn]
        for decision in decisions {
            switch decision {
            case .action(let action): events.append(.action(action, warning: warning))
            case .look: events.append(.look)
            case .finish(let summary): events.append(.finished(summary: summary))
            case .reject(let why):
                isClosed = true
                return events + [.rejected(why)]
            }
        }
        return events
    }

    /// The reply ended before the model was done with it.
    mutating func cutOff() -> [ModelEvent] {
        guard !isClosed else { return [] }
        isClosed = true
        let why = "the reply was cut off at its length limit"
        stored.problem = why
        return [turn, .rejected(why)]
    }
}
