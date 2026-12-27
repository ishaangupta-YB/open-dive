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
    /// The person's custom instructions (F-36).
    var instructions = ""
    var maxTokens = 8192
    /// The provider said that a request was too long: at most so much for the screens.
    var mostForScreens: Int?
    /// The round in which that was learned: what the model thought before it belongs to a history that is no longer sent.
    var learnedAt = 0

    /// Marks stored replies. Signed reasoning is only valid for the model and account that wrote it.
    var id: String { "\(provider.id):\(model)" }
    var limits: HistoryLimits { HistoryLimits(images: provider.maxImages, tokens: [info?.screenTokens, mostForScreens].compactMap(\.self).min()) }
    var billing: Billing { ModelCatalogue.billing(provider, model: model, info: info) }
    /// Vultr gives a name that it does not know to its default model, and only the reply says so.
    func isUnknown(answeredBy name: String) -> Bool {
        let standard = "deepseek-v4.1-flash-1214"
        return provider.id == "vultr" && name.hasPrefix(standard) && !model.hasPrefix(standard)
    }

    var isClaude: Bool { info?.id.hasPrefix("claude") ?? model.lowercased().contains("claude") }
}

extension Provider.Format {
    func make(_ settings: ModelSettings) -> any WireFormat {
        switch self {
        case .chat: ChatFormat(settings: settings)
        case .anthropic: AnthropicFormat(settings: settings)
        case .openAI: OpenAIFormat(settings: settings)
        case .gemini: GeminiFormat(settings: settings)
        }
    }
}

/// Reads one reply, piece by piece. A new one is made for every attempt.
protocol ReplyReader {
    mutating func read(_ data: Data) throws -> [ModelEvent]
    /// True once the provider said how the reply ended. A stream that stops earlier was cut off.
    var isComplete: Bool { get }
    /// True when nothing worth waiting for can follow.
    var isOver: Bool { get }
}

extension ReplyReader {
    var isOver: Bool { isComplete }
}

/// The part of reading that is the same for all formats.
struct ReplyState {
    let settings: ModelSettings
    let decoder: ToolDecoder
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
        var decisions = decisions
        // Only a step can carry the provider's warning to the person. Without one the turn ends here.
        if let warning, !decisions.contains(where: { if case .action = $0 { true } else { false } }) {
            stored.problem = "the provider flagged your last call, so it was not done"
            decisions = [.reject("the provider flagged this: \(ScreenText.clean(warning, limit: 300))")]
        }
        var events = usage.sawOutput(bytes: stored.items.reduce(0) { $0 + $1.data.count }) + [turn]
        for decision in decisions {
            switch decision {
            case .action(let action): events.append(.action(action, warning: warning))
            case .look: events.append(.look)
            case .show(let drawing): events.append(.show(drawing))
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

extension Screenshot {
    var dataURL: String { "data:\(mimeType);base64,\(data.base64EncodedString())" }
}
extension SignSheet {
    var dataURL: String { "data:\(mimeType);base64,\(data.base64EncodedString())" }
}

extension ModelSettings {
    /// The provider refused for its own reasons. Its words are shown, but they are not ours.
    func declined(_ why: String?) -> ModelError { .declined(provider: provider.name, reason: ScreenText.clean(why ?? "", limit: 300)) }

    /// An error that arrives inside a reply that had already started.
    func midReply(_ data: Data, status: Int?) -> ModelError {
        ModelError.from(status: status ?? 500, body: data, retryAfter: nil, provider: provider.name, model: model)
    }
}
