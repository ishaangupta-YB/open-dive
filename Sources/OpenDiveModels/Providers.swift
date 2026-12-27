import Foundation

/// Where a model runs and how to talk to it.
public struct Provider: Sendable, Hashable {
    public enum Format: Sendable, Hashable { case chat, anthropic, openAI, gemini }

    public var id: String
    /// For people.
    public var name: String
    public var format: Format
    var url: String
    /// Environment variables that may hold the key, best first. Empty when none is needed.
    public var keys: [String] = []
    /// Extra request fields that turn off slow thinking in this provider's own dialect.
    var thinking: Thinking = .none
    /// Images accepted per request.
    var maxImages: Int?
    /// Runs on the person's own computer: free, and nothing leaves it.
    /// Said on purpose for each: one without a key may just as well be a service somebody has signed in to.
    public var isLocal = false
    /// Runs on what the person pays for at ChatGPT, and not on a key (ADR-0004). `keys` is empty, and `isLocal` is not true all the same.
    public var isPlan = false

    enum Thinking: Sendable, Hashable {
        case none
        /// `reasoning: {effort}`
        case reasoning
        /// `reasoning_effort`
        case reasoningEffort
        /// `thinking: {type: disabled}`
        case deepSeek
    }

    public static func named(_ id: String) -> Provider? { (all + forTests).first { $0.id == id } }

    /// Built and tested against a pretended OpenAI. Offered once Settings can sign in, and until somebody has used it with an account of theirs it says so.
    static let chatGPT = Provider(id: "chatgpt", name: "ChatGPT plan", format: .openAI, url: "https://api.openai.com/v1/responses", isPlan: true)
    /// Not offered in the app, and found only by its exact name. Sybil is free until 2027-01-01 09:00 Pacific and may store all it gets, so
    /// it sees made-up content and nobody's screen. After that day it costs money.
    static let forTests = [chatGPT, Provider(id: "sybil", name: "Sybil", format: .chat, url: "https://api.hub.sybil.com/v1/chat/completions", keys: ["SYBIL_KEY"], thinking: .reasoningEffort)]

    public static let all: [Provider] = [
        Provider(id: "openai", name: "OpenAI", format: .openAI, url: "https://api.openai.com/v1/responses", keys: ["OPENAI_API_KEY"]),
        Provider(id: "anthropic", name: "Anthropic", format: .anthropic, url: "https://api.anthropic.com/v1/messages", keys: ["ANTHROPIC_API_KEY"]),
        Provider(id: "gemini", name: "Google", format: .gemini, url: "https://generativelanguage.googleapis.com/v1/interactions", keys: ["GEMINI_API_KEY", "GOOGLE_API_KEY"]),
        Provider(id: "deepseek", name: "DeepSeek", format: .chat, url: "https://api.deepseek.com/chat/completions", keys: ["DEEPSEEK_API_KEY"], thinking: .deepSeek),
        Provider(id: "openrouter", name: "OpenRouter", format: .chat, url: "https://openrouter.ai/api/v1/chat/completions", keys: ["OPENROUTER_API_KEY"], thinking: .reasoning),
        Provider(id: "vercel", name: "Vercel AI Gateway", format: .chat, url: "https://ai-gateway.vercel.sh/v1/chat/completions", keys: ["AI_GATEWAY_API_KEY", "VERCEL_API_KEY"], thinking: .reasoning),
        Provider(id: "groq", name: "Groq", format: .chat, url: "https://api.groq.com/openai/v1/chat/completions", keys: ["GROQ_API_KEY"], thinking: .reasoningEffort, maxImages: 3),
        // Not `VULTR_API_KEY`: that one opens the whole account, and this service does not take it.
        Provider(id: "vultr", name: "Vultr", format: .chat, url: "https://api.vultrinference.com/v1/chat/completions", keys: ["VULTR_INFERENCE_API_KEY"], thinking: .reasoning),
        Provider(id: "sandbase", name: "Sandbase", format: .chat, url: "https://api.sandbase.ai/v1/chat/completions", keys: ["SANDBASE_API_KEY"], thinking: .reasoningEffort),
        Provider(id: "sandbase-anthropic", name: "Sandbase", format: .anthropic, url: "https://api.sandbase.ai/v1/messages", keys: ["SANDBASE_API_KEY"]),
        Provider(id: "sandbase-openai", name: "Sandbase", format: .openAI, url: "https://api.sandbase.ai/v1/responses", keys: ["SANDBASE_API_KEY"]),
        Provider(id: "sandbase-gemini", name: "Sandbase", format: .gemini, url: "https://api.sandbase.ai/v1beta/interactions", keys: ["SANDBASE_API_KEY"]),
        Provider(id: "ollama", name: "Ollama", format: .chat, url: "http://127.0.0.1:11434/v1/chat/completions", isLocal: true),
        Provider(id: "lmstudio", name: "LM Studio", format: .chat, url: "http://127.0.0.1:1234/v1/chat/completions", isLocal: true),
        Provider(id: "llamacpp", name: "llama.cpp", format: .chat, url: "http://127.0.0.1:9931/v1/chat/completions", isLocal: true),
    ]
}
