import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// Models that cost nothing: what they are called, what they count as, and what their limits mean for a person.
@Suite struct FreeTests {
    private let gemma = "google/gemma-4-31b-it:free"
    // Received on 2026-12-26, except the first, which is from https://openrouter.ai/blog/tutorials/llm-api-rate-limits.
    private static let perMinute = #"{"error":{"message":"Rate limit exceeded: free-models-per-min. ","code":429,"metadata":{"limit_source":"openrouter_free_tier_per_minute"}}}"#
    private static let perDay = #"{"error":{"message":"Rate limit exceeded: free-models-per-day. Add 5 credits to unlock 1000 free model requests per day: https://openrouter.ai/settings/credits","code":429,"metadata":{"limit_source":"openrouter_free_tier_daily"}}}"#
    private static let crowded = #"{"error":{"message":"Provider returned error","code":429,"metadata":{"raw":"google/gemma-4-31b-it:free is temporarily rate-limited upstream. Please retry shortly.","provider_name":"Google AI Studio","limit_source":"upstream_provider_shared_pool"}}}"#
    private static let training = #"{"error":{"message":"No endpoints found matching your data policy (Free model training). Configure: https://openrouter.ai/settings/privacy","code":404}}"#
    private static let restricted = #"{"error":{"message":"Free tier users do not have access to this model. Buy AI Gateway Credit at https://vercel.com/d?to=x to use it, or switch to a model available on the free tier.","type":"no_providers_available"}}"#
    private static let ownKey = #"{"error":{"message":"Bring Your Own Key (BYOK) is available only with paid credits.","type":"byok_requires_paid_credits"}}"#

    @Test func limitsSayWhatHappenedAndWhatToDo() {
        func error(_ status: Int, _ body: String, _ wait: Double? = nil, model: String? = nil) -> ModelError {
            .from(status: status, body: Data(body.utf8), retryAfter: wait, provider: "P", model: model ?? gemma)
        }
        #expect(error(429, Self.perMinute, 12.2) == .freeLimit(provider: "P", retryAfter: 12.2, isForToday: false))
        #expect(error(429, Self.crowded) == .freeLimit(provider: "P", retryAfter: nil, isForToday: false))
        #expect(error(429, Self.perDay) == .freeLimit(provider: "P", retryAfter: nil, isForToday: true))
        #expect(error(429, Self.crowded, 48_000) == .freeLimit(provider: "P", retryAfter: 48_000, isForToday: true), "nobody waits that long, whatever the words are")
        #expect(error(429, Self.crowded, model: "google/gemma-4-31b-it") == .rateLimited(provider: "P", retryAfter: nil))
        #expect(error(404, Self.training) == .privacySettings(provider: "P", model: gemma))
        #expect(error(403, Self.restricted, model: "m") == .needsCredit(provider: "P", model: "m") && error(403, Self.ownKey, model: "m") == .needsCredit(provider: "P", model: "m"))

        #expect("\(error(429, Self.perMinute, 12.2))".contains("Try again in 13 seconds, or choose a paid model"))
        let day = "\(error(429, Self.perDay, 48_000))"
        #expect(day.contains("today's free requests") && day.contains("in about 13 hours") && day.contains("choose a paid model"))
        #expect("\(error(429, Self.perDay))".contains("back tomorrow"))
        #expect("\(ModelError.rateLimited(provider: "P", retryAfter: 1))".hasSuffix("in 1 second") && "\(ModelError.rateLimited(provider: "P", retryAfter: 1000))".hasSuffix("in about 17 minutes"))
    }

    @Test func onlyALimitThatSoonEndsIsWaitedFor() {
        #expect(ModelError.freeLimit(provider: "P", retryAfter: nil, isForToday: false).isRetryable && !ModelError.freeLimit(provider: "P", retryAfter: nil, isForToday: true).isRetryable)
        #expect(!ModelError.needsCredit(provider: "P", model: "m").isRetryable && !ModelError.privacySettings(provider: "P", model: "m").isRetryable)
    }

    @Test func theEndOfALimitIsReadInBothWays() {
        let now = Date(timeIntervalSince1970: 1_792_448_600)
        func wait(_ headers: [String: String]) -> Double? { HTTPStream.wait(now: now) { headers[$0] } }
        #expect(wait(["x-ratelimit-reset": "1792448640000"]) == 40 && wait(["x-ratelimit-reset": "1792448500000"]) == 0)
        #expect(wait(["retry-after": "9", "x-ratelimit-reset": "1792448640000"]) == 9)
        #expect(wait(["x-ratelimit-reset": "9s"]) == nil && wait(["x-ratelimit-reset": "58"]) == nil && wait([:]) == nil, "others mean something else by it")
    }

    /// A minute is long, and a person who presses Stop in it must not notice.
    @Test func aStopDoesNotWaitForALimitToEnd() async throws {
        let server = try MiniServer([.error(429, headers: ["retry-after": "0.6"])])
        let client = Dialect(format: .chat).client(port: server.port)
        let task = Task { try await collect(client.next([.user("Go."), .observation(notes(1))])) }
        try await eventually("the request arrived") { server.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        task.cancel()
        _ = await task.result
        #expect(ContinuousClock.now - start < .milliseconds(200))
        try await Task.sleep(for: .seconds(1))
        #expect(server.requests.count == 1, "it asked again after the stop")
    }

    @Test func aFreeModelIsNotBilledAsItsPaidTwin() {
        let usage = TokenUsage(input: 10_000, output: 100)
        #expect(ModelCatalogue.dollars(usage, spec: "openrouter:\(gemma)") == 0 && ModelCatalogue.dollars(usage, spec: "openrouter:google/gemma-4-31b-it")! > 0)
        #expect(ModelCatalogue.dollars(usage, spec: "openrouter:somebody/new:free") == 0)
    }

    @Test func whatIsFreeSaysSoAndWhatItCostsInstead() {
        let router = Provider.named("openrouter")!, vercel = Provider.named("vercel")!, vultr = Provider.named("vultr")!
        func name(_ p: Provider, _ id: String) -> String? { p.choices.first { $0.id == id }?.name }
        #expect(name(router, gemma) == "Gemma 4 31B (free)" && name(router, "google/gemma-4-31b-it") == "Gemma 4 31B" && ModelChoice(id: "a/b:free").name == "a/b:free")
        #expect(name(vercel, "deepseek/deepseek-v4.1-flash-1214") == "DeepSeek V4.1 Flash (in the free credit)" && name(vercel, "anthropic/claude-haiku-5.5") == "Claude Haiku 5.5")
        #expect(name(router, "deepseek/deepseek-v4.1-flash-1214") == "DeepSeek V4.1 Flash")
        let warning = router.warning(model: gemma)
        #expect(warning?.contains("50 a day") == true && warning?.contains("55 days") == true)
        for id in ["particle-ai/particle-1:free", "nvidia/nemotron-3.5-super-vl:free"] { #expect(router.warning(model: id)?.contains("train on it") == true) }
        #expect(vultr.warning(model: "deepseek-v4.1-flash-1214:free")?.contains("30 requests a minute") == true && vultr.warning(model: "deepseek-v4.1-flash-1214") == nil)
        for provider in Provider.all { for choice in provider.choices where choice.id.hasSuffix(":free") { #expect(provider.warning(model: choice.id) != nil && choice.name.hasSuffix("(free)")) } }
    }
}

@Suite struct FreeHelperTests {
    @Test func aFreeModelIsNeverHelpedByOneThatCosts() throws {
        let vercel = try #require(Provider.named("vercel")), router = try #require(Provider.named("openrouter")), vultr = try #require(Provider.named("vultr"))
        #expect(vercel.helper(for: "deepseek/deepseek-v4.1-flash-1214") == nil && router.helper(for: "google/gemma-4-31b-it:free") == nil && vultr.helper(for: vultr.choices[0].id) == nil)
        #expect(router.helper(for: "anthropic/claude-haiku-5.5") == router.strongestChoice && router.strongestChoice != nil)
        // The same model costs with a provider that gives no credit.
        #expect(router.helper(for: "deepseek/deepseek-v4.1-flash-1214") != nil)
    }
}
