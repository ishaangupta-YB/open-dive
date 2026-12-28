import OpenDiveCore

/// Dollars per million tokens.
struct Price: Sendable, Hashable {
    struct Long: Sendable, Hashable { var tokens: Int, factor: Double }
    var input: Double, cached: Double, cacheWrite: Double, output: Double
    /// Above this many input tokens the whole request costs `factor` times as much.
    var long: Long?
    /// Hours of the day in UTC, Monday to Friday, when everything costs twice as much.
    var peakHours: Set<Int> = []

    init(_ input: Double, cached: Double, cacheWrite: Double? = nil, _ output: Double, long: Long? = nil, peakHours: Set<Int> = []) {
        self.input = input
        self.cached = cached
        self.cacheWrite = cacheWrite ?? input
        self.output = output
        self.long = long
        self.peakHours = peakHours
    }
}

public struct ModelInfo: Sendable, Hashable {
    /// What the person chooses between: how long they wait against how hard a task it can do.
    public enum Speed: String, Sendable, Hashable, CaseIterable, Codable { case fastest, balanced, strongest }

    /// Without vendor prefix and dots, so every provider's spelling finds it.
    public var id: String
    public var name: String
    public var speed: Speed
    public var trust: ModelProfile.Trust
    /// The least thinking the model allows. More makes every step slower.
    var effort: String
    var price: Price
    /// How it writes points through our own tools, where that was measured. Otherwise it is calibrated.
    var points: CoordinateConvention?
    /// Keeps a request below the size where the price jumps.
    /// Also where a cached token costs next to nothing: then one miss of the cache late in a long task costs as much as all turns before it.
    var screenTokens: Int?
}

/// Models we know something about, and the only place with prices. Any other model works too: strict
/// trust, unknown price, calibrated before first use.
/// Prices checked 2026-12-24 against each vendor's page (research/notes/04-cloud-models.md), those of Gemma, Particle and Qwen 4
/// 2026-12-26 against the lists of OpenRouter, Vercel and Vultr.
public enum ModelCatalogue {
    public static let all: [ModelInfo] = [
        ModelInfo(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", speed: .fastest, trust: .standard, effort: "none",
                  price: Price(0.10, cached: 0.01, cacheWrite: 0.125, 0.50, long: .init(tokens: 100_000, factor: 5)), points: .imagePixels, screenTokens: 70_000),
        ModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6", speed: .balanced, trust: .standard, effort: "low",
                  price: Price(2, cached: 0.10, cacheWrite: 2.50, 10), points: .imagePixels),
        ModelInfo(id: "claude-opus-5-6", name: "Claude Opus 5.6", speed: .strongest, trust: .standard, effort: "low",
                  price: Price(4, cached: 0.20, cacheWrite: 5, 20), points: .imagePixels),
        ModelInfo(id: "gpt-6-luna", name: "GPT-6 Luna", speed: .fastest, trust: .standard, effort: "none",
                  price: Price(0.10, cached: 0.01, cacheWrite: 0.125, 0.50, long: .init(tokens: 272_000, factor: 2)), points: .imagePixels),
        ModelInfo(id: "gpt-6-1-terra", name: "GPT-6.1 Terra", speed: .balanced, trust: .standard, effort: "none",
                  price: Price(1, cached: 0.05, cacheWrite: 1.25, 5, long: .init(tokens: 272_000, factor: 2))),
        ModelInfo(id: "gpt-6-2-sol", name: "GPT-6.2 Sol", speed: .strongest, trust: .standard, effort: "low",
                  price: Price(2, cached: 0.10, cacheWrite: 2.50, 10, long: .init(tokens: 272_000, factor: 2))),
        // https://developers.openai.com/api/docs/models/gpt-6.3-astra. The plan's connection test passed. Pointing accuracy is unmeasured.
        ModelInfo(id: "gpt-6-3-astra", name: "GPT-6.3 Astra", speed: .strongest, trust: .strict, effort: "low",
                  price: Price(8, cached: 0.40, cacheWrite: 10, 40, long: .init(tokens: 272_000, factor: 2))),
        ModelInfo(id: "gemini-3-5-flash-lite", name: "Gemini 3.5 Flash-Lite", speed: .fastest, trust: .standard, effort: "minimal",
                  price: Price(0.30, cached: 0.03, 2.50)),
        ModelInfo(id: "gemini-helium", name: "Gemini Helium", speed: .balanced, trust: .standard, effort: "minimal", price: Price(1.50, cached: 0.075, 7.50)),
        ModelInfo(id: "gemini-4-carbon", name: "Gemini 4 Carbon", speed: .strongest, trust: .standard, effort: "low", price: Price(4, cached: 0.20, 20)),
        ModelInfo(id: "deepseek-flash", name: "DeepSeek V4.1 Flash", speed: .fastest, trust: .strict, effort: "none",
                  price: Price(0.15, cached: 0.003, 0.60, peakHours: [1, 2, 3, 6, 7, 8, 9]), points: .imagePixels, screenTokens: 30_000),
        ModelInfo(id: "qwen3-8-27b", name: "Qwen 3.8 27B", speed: .fastest, trust: .strict, effort: "none", price: Price(0.80, cached: 0.80, 4)),
        ModelInfo(id: "gemma-4-31b-it", name: "Gemma 4 31B", speed: .fastest, trust: .strict, effort: "none", price: Price(0.14, cached: 0.14, 0.40), points: .normalized(max: 1000)),
        ModelInfo(id: "particle-1", name: "Particle-1", speed: .fastest, trust: .strict, effort: "none", price: Price(0.07, cached: 0.07, 0.50), points: .imagePixels),
        ModelInfo(id: "qwen4-35b-a3b", name: "Qwen 4 35B", speed: .fastest, trust: .strict, effort: "none", price: Price(0.06, cached: 0.03, 0.36), points: .imagePixels),
    ]

    private static let aliases = ["deepseek-v4-1-flash-1214": "deepseek-flash", "deepseek-v4-1-flash": "deepseek-flash"]

    /// Where a provider charges something else than the maker and does not say in its reply what a request cost.
    private static let ownPrices = ["vultr:deepseek-flash": Price(0.15, cached: 0.06, 0.60)] // https://api.vultrinference.com/docs/models.md

    static func billing(_ provider: Provider, model: String, info: ModelInfo?) -> Billing {
        Billing(isFree: provider.isLocal || provider.isPlan || Billing.isFree(model), price: info.flatMap { ownPrices["\(provider.id):\($0.id)"] ?? $0.price })
    }

    /// What a request of this size costs. Nil when the price is unknown.
    public static func dollars(_ usage: TokenUsage, spec: String) -> Double? {
        let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let provider = Provider.named(parts[0]) else { return nil }
        return billing(provider, model: parts[1], info: info(for: parts[1])).dollars(usage)
    }

    /// Finds a model by any provider's name for it, such as `anthropic/claude-haiku-5.5`.
    public static func info(for model: String) -> ModelInfo? {
        let bare = model.split(separator: "/").last.map(String.init) ?? model
        let id = bare.split(separator: ":")[0].lowercased().replacing(".", with: "-")
        return all.first { $0.id == aliases[id] ?? id }
    }
}
