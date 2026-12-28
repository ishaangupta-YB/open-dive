import Foundation

/// What a provider says it does with what it receives (S-33). Read on the provider's own pages, never from memory.
/// Look at every source again before a release and set `checked`.
public struct ProviderFacts: Sendable, Hashable {
    public struct Fact: Sendable, Hashable {
        public var text: String
        /// False when the page does not say. Then `text` says what is missing.
        public var isKnown: Bool
        public var source: URL
    }

    /// `Provider.id` of every route these hold for.
    public var providers: [String]
    /// Ends the sentence "Your screen goes to ...".
    public var place: String
    public var retention: Fact
    public var training: Fact
    public var region: Fact
    /// Something a person should know before they send their screen there.
    public var warning: String?
    /// The day the sources were read. Nil when nobody has.
    public var checked: String? = "2026-12-25"

    private init(_ providers: [String], place: String, retention: Fact, training: Fact, region: Fact, warning: String? = nil) {
        (self.providers, self.place, self.retention, self.training, self.region, self.warning) = (providers, place, retention, training, region, warning)
    }

    private static func known(_ text: String, _ source: String) -> Fact { Fact(text: text, isKnown: true, source: URL(string: source)!) }
    private static func unknown(_ text: String, _ source: String) -> Fact { Fact(text: "Unknown. " + text, isKnown: false, source: URL(string: source)!) }

    /// For a provider nobody has looked up yet. A person must see that, and not something reassuring.
    static func missing(for provider: Provider) -> ProviderFacts {
        let page = Fact(text: "Unknown. We have not looked this up.", isKnown: false, source: provider.keyPage ?? URL(string: provider.url) ?? URL(filePath: "/"))
        var facts = ProviderFacts([provider.id], place: provider.isLocal ? "\(provider.name) on this Mac" : "\(provider.name)'s servers", retention: page, training: page, region: page,
                                  warning: "We do not know what \(provider.name) does with what it receives. Read its privacy policy before you agree.")
        facts.checked = nil
        return facts
    }

    private static let openRouter = "https://openrouter.ai/docs/guides/privacy/data-collection", openRouterHosts = "https://openrouter.ai/docs/guides/privacy/provider-logging"
    private static let vercel = "https://vercel.com/docs/ai-gateway/security-and-compliance/"
    private static let deepSeek = "https://cdn.deepseek.com/policies/en-US/deepseek-privacy-policy.html"
    private static let google = "https://aistudio.google.com/docs/terms", sandbase = "https://www.sandbase.ai/privacy"
    private static let groq = "https://console.groq.com/docs/your-data"
    private static let vultr = "https://api.vultrinference.com/docs/"
    private static let ollama = "https://ollama.com/privacy", lmStudio = "https://lmstudio.ai/docs/app/offline"
    private static let llama = "https://raw.githubusercontent.com/ggml-org/llama.cpp/master/tools/server/README.md"

    /// Not in `all`, because it is no provider of its own: Ollama passes the models named "…cloud" on.
    fileprivate static let ollamaCloud: ProviderFacts = {
        var facts = ProviderFacts([], place: "Ollama's servers, or a company that runs the model for them",
                                  retention: known("Not kept beyond the time a request takes.", ollama), training: known("Not used for training.", ollama),
                                  region: unknown("The page does not say in which country.", ollama), warning: "This is a cloud model. Ollama sends your screen to its own servers to run it.")
        facts.checked = "2026-12-26"
        return facts
    }()

    public static let all: [ProviderFacts] = [
        ProviderFacts(["openai"], place: "OpenAI's servers",
                      retention: known("Up to 30 days, in logs that watch for abuse. Longer if the law asks for it.", "https://developers.openai.com/api/docs/guides/your-data"),
                      training: known("Not used for training, unless you opt in.", "https://developers.openai.com/api/docs/guides/your-data"),
                      region: unknown("The page names regions a business can choose, not where an ordinary key goes.", "https://developers.openai.com/api/docs/guides/data-residency")),
        ProviderFacts(["chatgpt"], place: "OpenAI's servers, under your ChatGPT account",
                      retention: unknown("OpenAI's pages about signing in with ChatGPT do not say how long requests are kept.", "https://openai.com/policies/sign-in-with-chatgpt-terms/"),
                      training: unknown("They do not say it for this way of using a plan. What you chose in ChatGPT under Data Controls may count.", "https://openai.com/policies/sign-in-with-chatgpt-terms/"),
                      region: unknown("They do not say it.", "https://openai.com/policies/sign-in-with-chatgpt-terms/")),
        ProviderFacts(["anthropic"], place: "Anthropic's servers",
                      retention: known("Deleted within 30 days. Up to 2 years if it was flagged as breaking their rules.", "https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data"),
                      training: known("Not used for training by default. What you send as feedback may be.", "https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training"),
                      region: known("Stored in the United States. The model may run in any country.", "https://platform.claude.com/docs/en/manage-claude/data-residency")),
        ProviderFacts(["gemini"], place: "Google's servers",
                      retention: known("Logged “for a limited period of time”. Google does not say how long.", google),
                      training: known("Not with a paid key. With a free key, Google uses it to improve its products.", google),
                      region: known("Any country where Google or its agents have facilities.", google),
                      warning: "With a free key, people at Google may read what you send, and Google uses it to improve its products. It asks not to send anything personal. Your screen is personal, so use a key from a project with billing. In the EU, the UK and Switzerland the paid rules hold for free keys too."),
        ProviderFacts(["deepseek"], place: "DeepSeek's servers in China",
                      retention: known("As long as you have an account.", deepSeek),
                      training: known("Used to train and improve its models. You have the right to opt out.", deepSeek),
                      region: known("Collected, processed and stored in China.", deepSeek),
                      warning: "DeepSeek may train on what you send, keeps it as long as you have an account, and stores it in China. Opt out in your account first, and close what must stay private."),
        ProviderFacts(["openrouter"], place: "OpenRouter, which passes it on to the company that runs the model",
                      retention: known("OpenRouter keeps nothing by default, unless it suspects abuse of children. With companies it marks “Safety Retention”, it or they may keep what you send, to find abuse. Every company has its own rules.", openRouter),
                      training: known("Not by OpenRouter, unless you opt in. Some companies behind it may train; you can shut them out in your OpenRouter settings.", openRouter),
                      region: known("Any region. Staying in the EU or the US needs a Business plan.", openRouterHosts)),
        ProviderFacts(["vercel"], place: "Vercel, which passes it on to the company that runs the model",
                      retention: known("Vercel deletes it once the request is done. The company that runs the model has its own rules.", vercel + "zdr"),
                      training: known("Not by Vercel. It does not shut out companies that train unless you tell it to.", vercel + "disallow-prompt-training"),
                      region: known("Any region that can run the model, unless you choose one.", vercel + "regional-inference")),
        ProviderFacts(["groq"], place: "Groq's servers",
                      retention: known("Not kept by default. Up to 30 days when Groq looks into errors or abuse; you can turn that off.", groq),
                      training: known("Groq may not train on it unless you allow it.", "https://console.groq.com/docs/legal/services-agreement"),
                      region: known("What is kept is kept in the United States.", groq)),
        ProviderFacts(["vultr"], place: "Vultr's servers",
                      retention: known("Text is not stored. Pictures, and so your screen, may be kept for up to a day, so that the model can fetch them.", vultr + "concepts/data-retention"),
                      training: known("Not used for training.", vultr + "concepts/data-retention"),
                      region: known("Its model list names only places in the United States. It does not promise that this stays so.", vultr + "models")),
        ProviderFacts(["sandbase", "sandbase-anthropic", "sandbase-openai", "sandbase-gemini"], place: "Sandbase, which passes it on to the company that runs the model",
                      retention: unknown("Sandbase names no period and promises none for the companies behind it.", sandbase),
                      training: unknown("Sandbase cannot promise that no company behind it trains on what you send.", sandbase),
                      region: unknown("It may be processed outside your country.", sandbase),
                      warning: "Sandbase does not say how long it keeps what you send, or whether the companies behind it train on it."),
        ProviderFacts(["ollama"], place: "Ollama on this Mac",
                      retention: known("Stays on this Mac.", ollama), training: known("Not used for training.", ollama), region: known("This Mac.", ollama)),
        ProviderFacts(["lmstudio"], place: "LM Studio on this Mac",
                      retention: known("Stays on this Mac.", lmStudio), training: known("Nothing leaves this Mac.", lmStudio), region: known("This Mac.", lmStudio)),
        ProviderFacts(["llamacpp"], place: "llama.cpp on this Mac",
                      retention: known("Stays on this Mac. The server listens on this Mac only.", llama), training: known("Nothing leaves this Mac.", llama), region: known("This Mac.", llama)),
    ]
}

extension Provider {
    /// Every provider should have them; a test sees to it.
    public var facts: ProviderFacts { ProviderFacts.all.first { $0.providers.contains(id) } ?? .missing(for: self) }

    /// Whether the screen stays here with this model. A local server can pass a model on to its maker's cloud.
    public func isOnThisMac(model: String) -> Bool { isLocal && !(id == "ollama" && model.lowercased().hasSuffix("cloud")) }

    /// Who gets the screen, which is what a person agrees to. A yes to a program on this Mac is none to its maker's cloud.
    public struct Receiver: Sendable, Hashable {
        /// What `Preferences.Consent` names: `Provider.id`, or one of its own for the cloud.
        public var id: String
        public var name: String
        public var isOnThisMac: Bool
    }

    public func receiver(model: String) -> Receiver {
        let isHere = isOnThisMac(model: model)
        return isLocal && !isHere ? Receiver(id: id + "-cloud", name: name + " Cloud", isOnThisMac: false) : Receiver(id: id, name: name, isOnThisMac: isHere)
    }

    public func facts(model: String) -> ProviderFacts { isLocal && !isOnThisMac(model: model) ? .ollamaCloud : facts }

    /// https://openrouter.ai/docs/api_reference/limits. One of our own test tasks took six requests on average.
    private static let freeAtOpenRouter = "You get 20 requests a minute and 50 a day, or 1,000 a day once you have bought $10 of credit. A task takes about six. "

    /// The warning for this provider and model together.
    public func warning(model: String) -> String? {
        if isLocal { return facts(model: model).warning }
        guard Billing.isFree(model) else { return facts.warning }
        return switch (id, model) {
        case ("vultr", _): "This model is free, for up to 30 requests a minute. Vultr names the same rules for your data as with paid models."
        // What OpenRouter's pages of the two models say about their data, read on 2026-12-26.
        case ("openrouter", "google/gemma-4-31b-it:free"):
            "This model is free, and often too busy to answer. " + Self.freeAtOpenRouter + "OpenRouter says that Google, which runs it, does not train on what you send, but keeps it for 55 days."
        case ("openrouter", "particle-ai/particle-1:free"):
            "This model is free, and slow. " + Self.freeAtOpenRouter + "OpenRouter says that its maker keeps what you send and may train on it. Close what must stay private first."
        default: "This model is free. The company behind a free model may keep what you send and train on it. It may also be busy, or stop for the day."
        }
    }

    /// Whether we have seen this route work ourselves (plan/handoffs/P1-C.md). Until the person's own test has passed, the
    /// others must not look as if they did.
    public var isVerifiedByUs: Bool { ["chatgpt", "openrouter", "vercel", "sandbase", "sandbase-anthropic", "sandbase-openai", "sandbase-gemini"].contains(id) }

    /// `name` alone does not tell the four routes of one company apart.
    public var fullName: String {
        switch id {
        case "sandbase-anthropic": "\(name) (Anthropic format)"
        case "sandbase-openai": "\(name) (OpenAI format)"
        case "sandbase-gemini": "\(name) (Google format)"
        default: name
        }
    }

    /// Where a person gets a key. Nil when none is needed.
    public var keyPage: URL? {
        let page: String? = switch id {
        case "openai": "https://platform.openai.com/api-keys"
        case "anthropic": "https://platform.claude.com/settings/keys"
        case "gemini": "https://aistudio.google.com/apikey"
        case "deepseek": "https://platform.deepseek.com/api_keys"
        case "openrouter": "https://openrouter.ai/settings/keys"
        case "vercel": "https://vercel.com/d?to=%2F%5Bteam%5D%2F%7E%2Fai%2Fapi-keys"
        case "groq": "https://console.groq.com/keys"
        case "vultr": "https://console.vultr.com/inference/"
        case let id where id.hasPrefix("sandbase"): "https://www.sandbase.ai"
        default: nil
        }
        return page.flatMap(URL.init)
    }
}
