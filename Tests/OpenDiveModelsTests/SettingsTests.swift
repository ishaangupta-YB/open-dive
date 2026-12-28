import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(ImageIO)
import ImageIO
#endif
import OpenDiveCore
import Testing
@testable import OpenDiveModels

@Suite struct CalibrationTests {
    private let truth = Calibration.targets.map(\.center)

    @Test func eachWayOfCountingIsRecognised() {
        let w = Calibration.size.width, h = Calibration.size.height
        #expect(Calibration.judge(truth) == .imagePixels)
        #expect(Calibration.judge(truth.map { Point(x: $0.x + 20, y: $0.y - 20) }) == .imagePixels)
        for grid in [1000.0, 100, 1] { #expect(Calibration.judge(truth.map { Point(x: $0.x / w * grid, y: $0.y / h * grid) }) == .normalized(max: grid)) }
    }

    @Test func anythingUnclearIsRefused() {
        #expect(Calibration.judge([]) == nil)
        #expect(Calibration.judge(Array(truth.dropLast())) == nil)
        #expect(Calibration.judge(truth.reversed()) == nil)
        #expect(Calibration.judge(truth.map { Point(x: $0.x / 2, y: $0.y / 2) }) == nil, "pixels of a picture shrunk by the provider")
        #expect(Calibration.judge([truth[0], truth[1], Point(x: 400, y: 400)]) == nil, "one miss")
    }

    /// The whole way: ask, judge, remember, and use it for the real turn.
    @Test func aModelIsMeasuredOnceBeforeItsFirstTurn() async throws {
        let dialect = Dialect(format: .chat)
        let clicks = truth.map { p in Dialect.Part.tool("click_at", "{\"x\":\(p.x / 1.28),\"y\":\(p.y / 0.8)}") }
        let server = try MiniServer([.stream(dialect.reply(clicks)), .stream(dialect.reply([.tool("click_at", #"{"x":500,"y":500}"#)]))])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        func client(_ calibration: Calibration) -> CalibratingClient {
            let base = dialect.client(port: server.port)
            var settings = base.format.settings
            settings.points = nil
            return CalibratingClient(profile: base.profile, settings: settings, make: { ProviderClient(profile: base.profile, format: $0.provider.format.make($0), key: base.key) }, calibration: calibration)
        }
        let history: [HistoryItem] = [.user("go"), .observation(notes(1, screenshot: Calibration.picture))]
        #expect(try await collect(client(Calibration(file: file)).next(history)).actions == [.click(.point(Point(x: 640, y: 400)))])
        #expect(server.requests.count == 2)
        #expect(try await collect(client(Calibration(file: file)).next(history)).actions == [.click(.point(Point(x: 640, y: 400)))])
        #expect(server.requests.count == 3, "measured again although it was saved")
    }

    private func calibrating(_ port: UInt16) -> CalibratingClient {
        let base = Dialect(format: .chat).client(port: port)
        var settings = base.format.settings
        settings.points = nil
        return CalibratingClient(profile: base.profile, settings: settings, make: { ProviderClient(profile: base.profile, format: $0.provider.format.make($0), key: base.key) }, calibration: Calibration(file: nil))
    }

    @Test func measuringIsPaidForToo() async throws {
        let dialect = Dialect(format: .chat)
        let clicks = truth.map { p in Dialect.Part.tool("click_at", "{\"x\":\(p.x),\"y\":\(p.y)}") }
        let server = try MiniServer([.stream(dialect.reply(clicks)), .stream(dialect.reply([.tool("wait", #"{"seconds":1}"#)]))])
        let events = try await collect(calibrating(server.port).next([.user("go"), .observation(notes(1))]))
        #expect(server.requests.count == 2)
        #expect(events.usage.input == 200 && events.usage.output == 40, "two requests, \(events.usage)")
    }

    @Test func cancellingWhileMeasuringClosesTheConnectionAndDecidesNothing() async throws {
        let server = try MiniServer([.init(steps: [.hang])])
        let client = calibrating(server.port), history: [HistoryItem] = [.user("go"), .observation(notes(1))]
        let task = Task { try await collect(client.next(history)) }
        try await eventually("the request arrived") { server.requests.count == 1 }
        task.cancel()
        _ = await task.result
        try await eventually("the connection was closed") { server.hangUps == 1 }
        #expect(server.requests.count == 1)
        // It says nothing about the model, so the next turn has to ask again.
        let second = Task { try await collect(client.next(history)) }
        try await eventually("it is measured again") { server.requests.count == 2 }
        #expect(String(decoding: server.requests[1].body, as: UTF8.self).contains("test picture"))
        second.cancel()
        _ = await second.result
    }

    @Test func aModelThatMissesGetsNoPoints() async throws {
        let dialect = Dialect(format: .chat)
        let server = try MiniServer([.stream(dialect.reply([.tool("click_at", #"{"x":7,"y":7}"#)]))])
        let base = dialect.client(port: server.port)
        let client = CalibratingClient(profile: base.profile, settings: base.format.settings, make: { ProviderClient(profile: base.profile, format: $0.provider.format.make($0), key: base.key) },
                                       calibration: Calibration(file: nil))
        let events = try await collect(client.next([.user("go"), .observation(notes(1, screenshot: Calibration.picture))]))
        #expect(events.actions.isEmpty && events.rejections == ["points cannot be used with this model, only element ids"])
        #expect(!String(decoding: try #require(server.requests.last).body, as: UTF8.self).contains("\"click_at\""))
    }

    #if canImport(ImageIO)
    @Test func thePictureIsAValidPNG() throws {
        let source = try #require(CGImageSourceCreateWithData(Calibration.picture.data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1280 && image.height == 800)
    }
    #endif
}

@Suite struct MoneyTests {
    private let night = Date(timeIntervalSince1970: 1_798_070_400) // Thursday 24 December 2026, 00:00 UTC
    private func cost(_ model: String, _ usage: TokenUsage, hour: Double = 0) throws -> Double {
        let billing = Billing(price: ModelCatalogue.info(for: model)?.price)
        return try #require(billing.dollars(usage, at: night + hour * 3600))
    }
    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    @Test func eachPartHasItsPrice() throws {
        #expect(close(try cost("anthropic/claude-haiku-5.5", TokenUsage(input: 50_000, cachedInput: 30_000, cacheWrite: 15_000, output: 1000)), 0.0005 + 0.0003 + 0.001875 + 0.0005))
        #expect(close(try cost("claude-haiku-5-5", TokenUsage(input: 100_001)), 0.0500005), "the whole request costs more above the limit")
        #expect(close(try cost("deepseek/deepseek-v4.1-flash-1214", TokenUsage(input: 1_000_000)), 0.15))
        #expect(close(try cost("deepseek-flash", TokenUsage(input: 1_000_000), hour: 2), 0.30), "peak hours")
        #expect(close(try cost("deepseek-flash", TokenUsage(input: 1_000_000), hour: 50), 0.15), "no peak on Saturday")
    }

    @Test func anUnknownPriceIsNotZeroAndALocalModelIsFree() {
        #expect(Billing().dollars(TokenUsage(input: 10)) == nil)
        #expect(Billing(isFree: true).dollars(TokenUsage(input: 10)) == 0)
    }

    @Test func updatesAddUpToTheProvidersOwnFigure() {
        var meter = UsageMeter(billing: Billing(price: Price(1, cached: 0.1, 10)))
        let events = meter.estimate([Exchange(screen: notes(1))]) + meter.update(to: TokenUsage(input: 500, cachedInput: 400, output: 9), reported: 0.123)
        #expect(events.count == 2 && events.usage.input == 500 && events.usage.cachedInput == 400 && close(events.usage.dollars!, 0.123))
        #expect(meter.update(to: TokenUsage(input: 500, cachedInput: 400, output: 9), reported: 0.123).isEmpty)
    }
}

@Suite struct KeyTests {
    /// Stands in for the Keychain.
    private final class Drawer: KeyVault, @unchecked Sendable {
        var keys: [String: String] = [:]
        func read(_ account: String) -> String? { keys[account] }
        func write(_ value: String, for account: String) { keys[account] = value }
        func delete(_ account: String) { keys[account] = nil }
    }

    @Test func theEnvironmentComesBeforeTheVault() throws {
        let drawer = Drawer(), vercel = Provider.named("vercel")!
        let store = KeyStore(environment: ["VERCEL_API_KEY": "from-env"], vault: drawer)
        try KeyStore(vault: drawer).save(" saved\n", for: vercel)
        #expect(try store.key(for: vercel) == "from-env")
        #expect(try KeyStore(environment: ["VERCEL_API_KEY": ""], vault: drawer).key(for: vercel) == "saved")
        #expect(try store.origin(for: vercel) == .environment("VERCEL_API_KEY"))
        #expect(try KeyStore(environment: ["VERCEL_API_KEY": " "], vault: drawer).origin(for: vercel) == .vault)
        try store.delete(for: vercel)
        #expect(try KeyStore(vault: drawer).key(for: vercel) == nil)
    }

    @Test func printingAStoreShowsNoKeys() throws {
        let drawer = Drawer()
        drawer.write("canary-vault", for: "OPENAI_API_KEY")
        let store = KeyStore(environment: ["OPENAI_API_KEY": "canary-env"], vault: drawer)
        var dumped = ""
        dump(store, to: &dumped)
        #expect(!(dumped + "\(store)" + String(reflecting: store) + "\([store])").contains("canary"))
    }

    @Test func aKeyIsOnlyAttachedForItsOwnHostOverAPrivateConnection() throws {
        let key = APIKey(value: "k", provider: .named("openai")!)
        for bad in ["https://api.openai.com.evil.example/v1", "http://api.openai.com/v1", "https://openrouter.ai/v1", "https://api.openai.com@evil.example/"] {
            var request = URLRequest(url: URL(string: bad)!)
            #expect(throws: ModelError.self, "\(bad)") { try key.attach(to: &request) }
            #expect(request.allHTTPHeaderFields?["authorization"] == nil)
        }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        try key.attach(to: &request)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
    }

    @Test func everyProviderIsEncryptedOrLocal() {
        for provider in Provider.all { #expect(URL(string: provider.url)!.isPrivateTransport && provider.isLocal == provider.url.hasPrefix("http://127.0.0.1"), "\(provider.id)") }
    }

    /// S-38. Subscriptions' login tokens are not ours to use, so nothing here may know where they are.
    @Test func noLoginTokenOfAnotherAppIsMentionedInTheSources() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let banned = ["/.claude", ".claude/", ".credentials.json", "Claude Code-credentials", "sk-ant-oat", "CLAUDE_CODE_OAUTH", "ANTHROPIC_AUTH_TOKEN", "claude.ai/oauth", "9d1c250a-e61b-44d9-88ed-5944d1962f5e",
                      "/.codex", ".codex/", "auth.json", "CODEX_HOME", "auth.openai.com", "chatgpt.com/backend-api", "app_EMoamEEZ73f0CkXaXp7hrann"]
        var files = 0
        for case let file as URL in FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)! where file.pathExtension == "swift" {
            files += 1
            let text = try String(contentsOf: file, encoding: .utf8)
            // The one place for signing in to ChatGPT in the way OpenAI offers it to others (ADR-0004). Nothing of Codex or Claude is in it either.
            for word in banned where !(word == "auth.openai.com" && file.lastPathComponent == "ChatGPTAccount.swift") { #expect(!text.contains(word), "\(file.lastPathComponent) mentions \(word)") }
        }
        #expect(files > 20)
    }

    #if canImport(Security)
    @Test func theKeychainKeepsAndForgets() throws {
        let keychain = Keychain(service: "dev.opendive.tests.\(UUID())"), account = "TEST_KEY"
        defer { try? keychain.delete(account) }
        #expect(try keychain.read(account) == nil)
        try keychain.write("canary-1", for: account)
        try keychain.write("canary-2", for: account)
        #expect(try keychain.read(account) == "canary-2")
        try keychain.delete(account)
        #expect(try keychain.read(account) == nil)
    }
    #endif
}

@Suite struct FactoryTests {
    @Test func aSpecPicksProviderFormatAndTrust() throws {
        let environment = ["OPENROUTER_API_KEY": "k", "SANDBASE_API_KEY": "k"]
        func trust(_ spec: String) throws -> ModelProfile.Trust { try ModelFactory.client(spec, environment: environment).profile.trust }
        #expect(try trust("openrouter:anthropic/claude-haiku-5.5") == .standard)
        #expect(try trust("sandbase-openai:openai/gpt-6-luna") == .standard)
        #expect(try trust("openrouter:deepseek/deepseek-v4.1-flash-1214") == .strict)
        #expect(try trust("openrouter:someone/unknown") == .strict)
        #expect(try trust("ollama:claude-haiku-5.5") == .strict, "a local file can carry any name")
        #expect(try ModelFactory.client("openrouter:someone/unknown", environment: environment) is CalibratingClient)
        #expect(throws: ModelError.missingKey(provider: "Groq", variable: "GROQ_API_KEY")) { try ModelFactory.client("groq:x", environment: environment) }
        for bad in ["", "openai", "nobody:x"] { #expect(throws: ModelError.self) { try ModelFactory.client(bad, environment: environment) } }
    }

    @Test func everySpeedHasAModelAndNamesAreFound() {
        #expect(Set(ModelCatalogue.all.map(\.speed)) == Set(ModelInfo.Speed.allCases))
        #expect(ModelCatalogue.info(for: "anthropic/claude-haiku-5.5")?.id == "claude-haiku-5-5")
        #expect(ModelCatalogue.info(for: "deepseek/deepseek-v4.1-flash-1214:free")?.id == "deepseek-flash")
        #expect(ModelCatalogue.info(for: "claude-haiku-5.5-turbo") == nil)
        let request = TokenUsage(input: 25_000, output: 300)
        #expect(abs(ModelCatalogue.dollars(request, spec: "openrouter:anthropic/claude-opus-5.6")! - 0.106) < 1e-9)
        #expect(ModelCatalogue.dollars(request, spec: "ollama:claude-opus-5.6") == 0)
        #expect(ModelCatalogue.dollars(request, spec: "openrouter:somebody/new") == nil && ModelCatalogue.dollars(request, spec: "claude-opus-5.6") == nil)
    }
}

/// Bodies as the providers document or send them.
@Suite struct ErrorTests {
    @Test(arguments: [
        (401, #"{"error":{"message":"No auth credentials found","code":401}}"#, ModelError.badKey(provider: "P")),
        (400, #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}"#, .badKey(provider: "P")),
        (402, #"{"error":{"message":"Insufficient Balance"}}"#, .noCredit(provider: "P")),
        (429, #"{"error":{"message":"You exceeded your current quota","type":"insufficient_quota","code":"insufficient_quota"}}"#, .noCredit(provider: "P")),
        (400, #"{"type":"error","error":{"type":"invalid_request_error","message":"Your credit balance is too low"}}"#, .noCredit(provider: "P")),
        (403, #"{"error":{"message":"Key limit exceeded (total limit)","code":403}}"#, .noCredit(provider: "P")),
        // As Vercel sent it on 2026-12-27.
        (402, #"{"error":{"message":"Team budget exceeded. Current spend: $3.00, limit: $3.00. To keep sending requests, a team owner or AI Gateway Budget Manager needs to raise the team budget in AI Gateway Budgets & Spend (https://vercel.com/d?to=x).","type":"quota_for_entity_exceeded"}}"#, .budgetSpent(provider: "P")),
        (429, #"{"error":{"type":"rate_limit_error","message":"slow down"}}"#, .rateLimited(provider: "P", retryAfter: nil)),
        (400, #"{"error":{"message":"foo/bar is not a valid model ID","code":400}}"#, .modelNotFound(provider: "P", model: "m")),
        (404, "", .modelNotFound(provider: "P", model: "m")),
        (403, #"{"error":{"code":"unsupported_country_region_territory","message":"Country, region, or territory not supported"}}"#, .regionBlocked(provider: "P")),
        (400, #"[{"error":{"message":"User location is not supported for the API use."}}]"#, .regionBlocked(provider: "P")),
        (400, #"{"error":{"message":"prompt is too long: 1000001 tokens > 1000000 maximum"}}"#, .tooLong(provider: "P")),
        // Ollama and llama.cpp, 0.3.1 on 28 December: the task ended instead of going on with a shorter history.
        (400, #"{"error":{"code":400,"message":"request (16582 tokens) exceeds the available context size (16384 tokens), try increasing it","type":"exceed_context_size_error"}}"#, .tooLong(provider: "P")),
        (529, #"{"error":{"type":"overloaded_error","message":"Overloaded"}}"#, .overloaded(provider: "P", status: 529)),
        (502, "<html>Bad gateway</html>", .overloaded(provider: "P", status: 502)),
        (400, #"{"error":{"code":"safety","message":"Request blocked"}}"#, .declined(provider: "P", reason: "Request blocked")),
        (400, #"{"error":"plain words"}"#, .badRequest(provider: "P", reason: "plain words")),
    ]) func theReasonIsNamedCorrectly(_ status: Int, _ body: String, _ expected: ModelError) {
        #expect(ModelError.from(status: status, body: Data(body.utf8), retryAfter: nil, provider: "P", model: "m") == expected)
    }

    @Test func aSpentBudgetSaysWhereToRaiseIt() {
        #expect("\(ModelError.budgetSpent(provider: "Vercel"))".contains("vercel.com, under Budgets & Spend"))
        // The bar shows three lines, and where to raise it stood in the fourth.
        #expect("\(ModelError.budgetSpent(provider: "Vercel AI Gateway"))".count <= 125)
        #expect(!"\(ModelError.budgetSpent(provider: "P"))".contains("vercel") && !ModelError.budgetSpent(provider: "P").mayWorkElsewhere && !ModelError.budgetSpent(provider: "P").isRetryable)
    }

    @Test func noConnectionIsNotBlamedOnTheProvider() {
        #expect(ModelError.from(URLError(.notConnectedToInternet), provider: "P", isLocal: false) as? ModelError == .offline)
        #expect("\(ModelError.from(URLError(.cannotConnectToHost), provider: "Ollama", isLocal: true))" == "Ollama is not running on this Mac")
        #expect(ModelError.from(URLError(.cancelled), provider: "P", isLocal: false) is CancellationError)
    }

    /// ADR-0012: what is opened while the person speaks says nothing about them, and not even which model is meant.
    @Test func openingTheConnectionSaysNothing() async throws {
        let server = try MiniServer([.init(steps: [])])
        var provider = try #require(Provider.named("openrouter"))
        provider.url = "http://127.0.0.1:\(server.port)/api/v1/chat/completions"
        await ModelFactory.greet("openrouter:a/secret-model", over: HTTPStream(), to: provider)
        let request = try #require(server.requests.first)
        #expect(server.requests.count == 1 && request.line == "HEAD / HTTP/1.1" && request.body.isEmpty)
        #expect(request.headers["authorization"] == nil && request.headers["x-api-key"] == nil && !"\(request)".contains("secret-model"))
        // Nobody listens there: it only gives up.
        provider.url = "http://127.0.0.1:1/x"
        await ModelFactory.greet("openrouter:a/secret-model", over: HTTPStream(), to: provider)
    }
}
