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
        name = info?.name ?? id
        speed = info?.speed
    }
}

extension Provider {
    /// The first is what a new key starts with. Spelling checked on 2026-12-25 against the public model lists of OpenRouter,
    /// Vercel and Sandbase, and for the others against research/notes/04-cloud-models.md.
    public var choices: [ModelChoice] {
        let ids: [String] = switch id {
        case "openai": ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol"]
        case "anthropic": ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"]
        case "gemini": ["gemini-3.5-flash-lite", "gemini-helium", "gemini-4-carbon"]
        case "deepseek": ["deepseek-flash"]
        case "groq": ["qwen/qwen3.8-27b"]
        case "openrouter", "vercel", "sandbase":
            ["anthropic/claude-haiku-5.5", "openai/gpt-6-luna", "deepseek/deepseek-v4.1-flash-1214", "google/gemini-3.5-flash-lite", "anthropic/claude-sonnet-5.6",
             "openai/gpt-6.1-terra", "google/gemini-helium", "anthropic/claude-opus-5.6", "openai/gpt-6.2-sol", "google/gemini-4-carbon"]
        case "sandbase-anthropic": ["anthropic/claude-haiku-5.5", "anthropic/claude-sonnet-5.6", "anthropic/claude-opus-5.6"]
        case "sandbase-openai": ["openai/gpt-6-luna", "openai/gpt-6.1-terra", "openai/gpt-6.2-sol"]
        case "sandbase-gemini": ["google/gemini-3.5-flash-lite", "google/gemini-helium", "google/gemini-4-carbon"]
        default: []
        }
        return ids.map(ModelChoice.init)
    }

    /// What to help a stuck model with, when nothing was chosen.
    public var strongestChoice: ModelChoice? { choices.count > 1 ? choices.first { $0.speed == .strongest } : nil }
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
