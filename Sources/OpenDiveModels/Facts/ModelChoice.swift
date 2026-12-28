/// A model that settings offers for a provider. Any other can be typed in.
public struct ModelChoice: Sendable, Hashable, Identifiable {
    /// As the provider spells it, and what follows "provider:" in a spec.
    public var id: String
    public var name: String
    /// Nil for a model we know nothing about.
    public var speed: ModelInfo.Speed?

    public init(id: String) {
        let info = ModelCatalogue.info(for: id)
        self.id = id
        name = (info?.name ?? id) + (info != nil && Billing.isFree(id) ? " (free)" : "")
        speed = info?.speed
    }
}

extension Provider {
    /// The first is what a new key starts with. Spelling checked on 2026-12-26 against the public model lists of OpenRouter,
    /// Vercel, Sandbase and Vultr, and for the others against research/notes/04-cloud-models.md.
    public var choices: [ModelChoice] {
        let gateway = ["anthropic/claude-haiku-5.5", "openai/gpt-6-luna", "deepseek/deepseek-v4.1-flash-1214", "google/gemini-3.5-flash-lite", "anthropic/claude-sonnet-5.6",
                       "openai/gpt-6.1-terra", "google/gemini-helium", "anthropic/claude-opus-5.6", "openai/gpt-6.2-sol", "google/gemini-4-carbon"]
        let ids: [String] = switch id {
        // Until OpenAI has said what the account may use.
        case "openai", "chatgpt": ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol", "gpt-6.3-astra"]
        case "anthropic": ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"]
        case "gemini": ["gemini-3.5-flash-lite", "gemini-helium", "gemini-4-carbon"]
        case "deepseek": ["deepseek-flash"]
        case "groq": ["qwen/qwen3.8-27b"]
        case "openrouter": gateway + ["google/gemma-4-31b-it", "google/gemma-4-31b-it:free", "particle-ai/particle-1:free"]
        case "vercel": gateway + ["alibaba/qwen4-35b-a3b"]
        case "sandbase": gateway
        case "vultr": ["deepseek-v4.1-flash-1214:free", "deepseek-v4.1-flash-1214", "qwen4-35b-a3b"]
        case "sandbase-anthropic": ["anthropic/claude-haiku-5.5", "anthropic/claude-sonnet-5.6", "anthropic/claude-opus-5.6"]
        case "sandbase-openai": ["openai/gpt-6-luna", "openai/gpt-6.1-terra", "openai/gpt-6.2-sol"]
        case "sandbase-gemini": ["google/gemini-3.5-flash-lite", "google/gemini-helium", "google/gemini-4-carbon"]
        default: []
        }
        return ids.map { model in
            var choice = ModelChoice(id: model)
            if isInFreeCredit(model) { choice.name += " (in the free credit)" }
            return choice
        }
    }

    /// Vercel gives every account $5 a month, but only for some models. Tried with such an account on 2026-12-26: it refused
    /// all others that we offer. https://vercel.com/docs/ai-gateway/pricing
    func isInFreeCredit(_ model: String) -> Bool { id == "vercel" && ["deepseek/deepseek-v4.1-flash-1214", "alibaba/qwen4-35b-a3b"].contains(model) }

    /// What to help a stuck model with, when nothing was chosen.
    public var strongestChoice: ModelChoice? { choices.count > 1 ? choices.first { $0.speed == .strongest } : nil }

    /// The same beside this model. Nobody who chose a free one wants to pay without having said so.
    public func helper(for model: String) -> ModelChoice? { Billing.isFree(model) || isInFreeCredit(model) ? nil : strongestChoice }
}

/// `provider:model`, taken apart.
public struct ModelSpec: Sendable, Hashable, CustomStringConvertible {
    public var provider: String, model: String
    public init(provider: String, model: String) { (self.provider, self.model) = (provider, model) }
    public init(_ text: String) {
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        (provider, model) = (parts[0], parts.count > 1 ? parts[1] : "")
    }
    public var description: String { "\(provider):\(model)" }
}
