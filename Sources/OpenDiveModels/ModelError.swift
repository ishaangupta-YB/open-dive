import Foundation
import OpenDiveCore

/// Why a model could not be used, in words for the person. Never contains a key.
public enum ModelError: ModelFailure, Hashable, Sendable {
    case missingKey(provider: String, variable: String)
    case badKey(provider: String)
    case noCredit(provider: String)
    /// There may be credit left: somebody set a limit on what may be spent, and it is reached.
    case budgetSpent(provider: String)
    case rateLimited(provider: String, retryAfter: Double?)
    /// Models that cost nothing have limits of their own. `isForToday` when waiting a minute does not help.
    case freeLimit(provider: String, retryAfter: Double?, isForToday: Bool)
    /// The provider's free credit does not cover this model.
    case needsCredit(provider: String, model: String)
    /// The person's own privacy settings at the provider shut out everybody who runs this model.
    case privacySettings(provider: String, model: String)
    case modelNotFound(provider: String, model: String)
    case regionBlocked(provider: String)
    /// The provider will not do this task, for example for safety reasons.
    case declined(provider: String, reason: String)
    case badRequest(provider: String, reason: String)
    case tooLong(provider: String)
    case overloaded(provider: String, status: Int, retryAfter: Double? = nil)
    case offline
    case unreachable(provider: String, isLocal: Bool)
    case timedOut(provider: String)
    case dropped(provider: String)
    /// Followed, it would have sent the key or the screen to somebody else.
    case redirected(provider: String)
    case insecureAddress(String)
    case unknownProvider(String)
    /// Of the person's ChatGPT plan. No other model steps in for it: that one would cost money.
    case plan(PlanProblem)

    var isRetryable: Bool {
        switch self {
        case .rateLimited, .freeLimit(_, _, isForToday: false), .overloaded, .dropped, .timedOut, .unreachable(_, isLocal: false): true
        default: false
        }
    }

    /// Down, busy or unwilling. Not when the person has to do something, or when nothing gets out at all.
    public var mayWorkElsewhere: Bool {
        switch self {
        case .rateLimited, .freeLimit, .overloaded, .dropped, .timedOut, .unreachable, .modelNotFound, .declined, .badRequest, .tooLong: true
        default: false
        }
    }

    /// Seconds the provider asked us to wait.
    var wait: Double? {
        switch self {
        case .rateLimited(_, let s), .freeLimit(_, let s, _), .overloaded(_, _, let s): s
        default: nil
        }
    }

    private static func inTime(_ seconds: Double?) -> String {
        guard let seconds else { return "shortly" }
        let s = Int(seconds.rounded(.up)), minutes = (s + 59) / 60, hours = (s + 1800) / 3600
        return s <= 120 ? "in \(s) second\(s == 1 ? "" : "s")" : minutes < 90 ? "in about \(minutes) minutes" : "in about \(hours) hours"
    }
}

extension ModelError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .missingKey(let p, let v): "no API key for \(p). Add one in settings, or set \(v)"
        case .badKey(let p): "\(p) did not accept the API key. Check that it is complete and still active"
        case .noCredit(let p): "the \(p) account has no credit left, or this key reached its limit"
        case .budgetSpent(let p):
            "your budget at \(p) is used up. Raise it \(p.hasPrefix("Vercel") ? "on vercel.com, under Budgets & Spend" : "there"), or choose another provider"
        case .rateLimited(let p, let s): "\(p) is limiting requests. Try again \(Self.inTime(s))"
        case .freeLimit(let p, let s, false): "this free model at \(p) is busy, or you reached its limit of requests per minute. Try again \(Self.inTime(s)), or choose a paid model"
        case .freeLimit(let p, let s, true): "you have used up today's free requests at \(p). They are back \(s == nil ? "tomorrow" : Self.inTime(s)). To go on now, choose a paid model, or add credit at \(p), which can raise the limit"
        case .needsCredit(let p, let m): "the free credit at \(p) does not cover \(m). Choose a model that it covers, such as DeepSeek V4.1 Flash, or buy credit there"
        case .privacySettings(let p, let m): "your privacy settings at \(p) shut out every company that runs \(m), often because they may train on what they receive. Choose another model, or change those settings if you accept that"
        case .modelNotFound(let p, let m): "\(p) has no model named \(m) that this key can use"
        case .regionBlocked(let p): "\(p) does not offer this model in your region"
        case .declined(let p, let why): "\(p) declined this request" + (why.isEmpty ? "" : ": \(why)")
        case .badRequest(let p, let why): "\(p) could not process the request: \(why)"
        case .tooLong(let p): "the task has grown too long for this \(p) model. Start a new one"
        case .overloaded(let p, let status, _): "\(p) is having problems (error \(status)). Try again shortly, or choose another model"
        case .offline: "this Mac is not connected to the internet"
        case .unreachable(let p, true): "\(p) is not running on this Mac"
        case .unreachable(let p, false): "\(p) cannot be reached. Your internet connection works only partly, or \(p) is down"
        case .timedOut(let p): "\(p) took too long to answer"
        case .dropped(let p): "the connection to \(p) was lost before it answered"
        case .redirected(let p): "\(p) redirected the request to another address, so it was stopped to protect your key and screen"
        case .insecureAddress(let host): "\(host) is not a secure address, so nothing was sent"
        case .plan(let problem): "\(problem)"
        case .unknownProvider(let name): "unknown model provider \"\(name)\""
        }
    }
}

extension ModelError {
    /// From an HTTP error reply. Providers disagree on status codes, so the text counts too.
    static func from(status: Int, body: Data, retryAfter: Double?, provider p: String, model: String) -> ModelError {
        let json = JSON(parsing: body)
        let error = json?["error"] ?? json?[0]?["error"]
        let reason = error?["message"]?.string ?? error?.string ?? json?["message"]?.string ?? ""
        let code = [error?["type"], error?["code"], error?["status"], error?["metadata"]?["limit_source"], error?["metadata"]?["error_type"]].compactMap { $0?.string }.joined(separator: " ")
        let text = (code + " " + reason).lowercased()
        func says(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        // https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery
        if says("subscription_sharing_usage_limit_exceeded") { return .plan(.limitReached(after: retryAfter)) }
        if says("subscription_sharing_user_not_eligible") { return .plan(.notEligible) }
        if says("subscription_sharing_invalid_user") { return .plan(.signInAgain) }
        if says("chatpass_v2_") { return .plan(.noPermission) }
        if says("subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable") { return .overloaded(provider: p, status: status, retryAfter: retryAfter) }

        if says("not supported in your", "unsupported_country", "location is not supported", "not available in your region", "not available in your country") {
            return .regionBlocked(provider: p)
        }
        let blocked: Set = ["safety", "recitation", "language", "prohibited_content", "spii", "blocklist", "jailbreak"] // Google's
        if says("content_policy", "content_filter", "moderation") || blocked.contains(code) { return .declined(provider: p, reason: ScreenText.clean(reason, limit: 300)) }
        if says("free tier users do not have access", "byok_requires_paid_credits") { return .needsCredit(provider: p, model: model) } // Vercel's
        if says("matching your data policy") { return .privacySettings(provider: p, model: model) } // OpenRouter's
        if says("budget exceeded", "quota_for_entity_exceeded") { return .budgetSpent(provider: p) } // Vercel's
        if status == 402 || says("insufficient_quota", "insufficient balance", "credit balance", "billing_error", "insufficient credits", "key limit exceeded", "requires more credits", "quota_exceeded") {
            return .noCredit(provider: p)
        }
        if status == 401 || says("invalid_api_key", "api key not valid", "api_key_invalid", "authentication_error", "incorrect api key") { return .badKey(provider: p) }
        if says("context_length", "prompt is too long", "maximum context", "context limit", "context window", "input token count exceeds", "available context size") || status == 413 { return .tooLong(provider: p) }
        if status == 404 || says("model_not_found", "not a valid model", "model not found", "no endpoints found", "does not exist") { return .modelNotFound(provider: p, model: model) }
        if status == 429 || says("rate_limit") {
            guard Billing.isFree(model) else { return .rateLimited(provider: p, retryAfter: retryAfter) }
            return .freeLimit(provider: p, retryAfter: retryAfter, isForToday: says("per-day", "free_tier_daily") || retryAfter ?? 0 > 600)
        }
        if status >= 500 || status == 408 || says("overloaded") { return .overloaded(provider: p, status: status, retryAfter: retryAfter) }
        return .badRequest(provider: p, reason: reason.isEmpty ? "error \(status)" : ScreenText.clean(reason, limit: 300))
    }

    static func from(_ error: any Error, provider: String, isLocal: Bool) -> any Error {
        guard let error = error as? URLError else { return error }
        return switch error.code {
        case .cancelled: CancellationError()
        case .timedOut: ModelError.timedOut(provider: provider)
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: ModelError.offline
        case .networkConnectionLost, .cannotParseResponse, .badServerResponse: ModelError.dropped(provider: provider)
        default: ModelError.unreachable(provider: provider, isLocal: isLocal)
        }
    }
}
