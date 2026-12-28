import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

@Suite struct FactsTests {
    @Test func everyProviderHasFactsWithASourceAndADate() throws {
        #expect(Provider.all.allSatisfy { p in ProviderFacts.all.filter { $0.providers.contains(p.id) }.count == 1 })
        #expect(Set(ProviderFacts.all.flatMap(\.providers)) == Set(Provider.all.map(\.id)))
        let day = Date.ISO8601FormatStyle().year().month().day()
        for facts in ProviderFacts.all {
            #expect(try day.parse(#require(facts.checked)) > day.parse("2026-12-01"))
            for fact in [facts.retention, facts.training, facts.region] {
                #expect(fact.source.scheme == "https" && !fact.text.isEmpty && fact.text.hasSuffix("."))
                #expect(fact.isKnown != fact.text.hasPrefix("Unknown"), "\(fact.text)")
            }
        }
    }

    /// The test above demands facts. Should one slip through, the page says so instead of crashing or calming anybody.
    @Test func aProviderWithoutFactsIsCalledUnknown() {
        let new = Provider(id: "brand-new", name: "Brand New", format: .chat, url: "https://api.new.example/v1", keys: ["NEW_KEY"]), facts = new.facts
        #expect([facts.retention, facts.training, facts.region].allSatisfy { !$0.isKnown && $0.text.hasPrefix("Unknown") } && facts.checked == nil)
        #expect(new.warning(model: "x")?.contains("We do not know what Brand New does") == true && !new.isVerifiedByUs)
    }

    /// The page about the companies behind OpenRouter says itself that it does not speak of OpenRouter's own rules.
    @Test func whatOpenRouterKeepsIsQuotedFromItsOwnRules() {
        let facts = Provider.named("openrouter")!.facts
        #expect(facts.retention.source.lastPathComponent == "data-collection" && facts.training.source.lastPathComponent == "data-collection")
        #expect(facts.retention.text.contains("Safety Retention"))
    }

    @Test func whoTrainsOnTheScreenIsMarked() {
        #expect(Provider.named("gemini")!.warning(model: "gemini-helium")?.contains("With a free key, people at Google may read") == true)
        #expect(Provider.named("deepseek")!.warning(model: "deepseek-flash")?.contains("may train on what you send") == true)
        #expect(Provider.named("openrouter")!.warning(model: "deepseek/deepseek-v4.1-flash:free") != nil)
        #expect(Provider.named("openrouter")!.warning(model: "anthropic/claude-haiku-5.5") == nil)
    }

    @Test func aLocalServerIsNotAlwaysLocal() {
        let ollama = Provider.named("ollama")!
        #expect(ollama.isOnThisMac(model: "qwen3-vl:8b") && ollama.warning(model: "qwen3-vl:8b") == nil)
        #expect(!ollama.isOnThisMac(model: "qwen3-coder:480b-cloud") && ollama.warning(model: "qwen3-coder:480b-cloud") != nil)
        #expect(!Provider.named("openai")!.isOnThisMac(model: "gpt-6-luna"))
    }

    /// Who the person says yes to. The same program can keep the screen here or send it away.
    @Test func aCloudModelHasItsOwnReceiverAndFacts() {
        let ollama = Provider.named("ollama")!, here = ollama.receiver(model: "qwen3-vl:8b"), cloud = ollama.receiver(model: "qwen3-vl:235b-cloud")
        #expect(here.id == "ollama" && here.isOnThisMac && cloud.id != here.id && !cloud.isOnThisMac && Provider.named(cloud.id) == nil)
        #expect(ollama.facts(model: "qwen3-vl:8b") == ollama.facts)
        let facts = ollama.facts(model: "qwen3-vl:235b-cloud")
        #expect(![facts.place, facts.retention.text, facts.region.text].contains { $0.contains("this Mac") } && facts.checked != nil)
        for provider in Provider.all where !provider.isLocal { #expect(provider.receiver(model: "x:cloud").id == provider.id && provider.facts(model: "x:cloud") == provider.facts) }
    }

    /// Board #29: these were never called directly.
    @Test func whatNobodyHasTriedIsNotCalledVerified() {
        #expect(Provider.chatGPT.isVerifiedByUs, "The plan answered the connection test. The API key route is separate.")
        for id in ["openai", "anthropic", "gemini", "deepseek", "groq", "vultr", "ollama", "lmstudio", "llamacpp"] { #expect(!Provider.named(id)!.isVerifiedByUs, "\(id)") }
        #expect(Set(Provider.all.map(\.fullName)).count == Provider.all.count, "two providers look the same")
    }

    @Test func offeredModelsAreKnownAndHaveAPrice() {
        for provider in Provider.all {
            #expect(provider.choices.isEmpty == provider.isLocal && (provider.keyPage == nil) == (provider.isLocal || provider.isPlan))
            for choice in provider.choices { #expect(choice.speed != nil && choice.name != choice.id, "\(provider.id) \(choice.id)") }
            #expect(provider.choices.isEmpty || provider.choices[0].speed == .fastest)
        }
        let standard = Preferences(), spec = ModelSpec(standard.model)
        #expect(Provider.named(spec.provider)?.choices.first?.id == spec.model)
        #expect(standard.strongerModel == Provider.named(spec.provider)?.strongestChoice.map { "\(ModelSpec(provider: spec.provider, model: $0.id))" })
    }

    @Test func aSpecKeepsColonsInTheModel() {
        #expect(ModelSpec("ollama:qwen3-vl:8b") == ModelSpec(provider: "ollama", model: "qwen3-vl:8b") && "\(ModelSpec("ollama:qwen3-vl:8b"))" == "ollama:qwen3-vl:8b")
        #expect(ModelSpec("ollama").model == "")
    }

    // MARK: Pane names

    @Test(arguments: [(15, 0, "Accessibility"), (15, 7, "Accessibility"), (26, 6, "Accessibility"), (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
                      (27, 3, "System & App Protection Override"), (27, 4, "System & App Protection Override"), (28, 0, "System & App Protection Override"), (14, 0, "Accessibility")])
    func theControlPaneIsNamedAsOnThatMac(major: Int, minor: Int, name: String) {
        let version = MacPrivacy.Version(major, minor), pane = MacPrivacy.pane(MacPrivacy.control, on: version)
        #expect(pane.name == name && pane.isPerApp == (version >= .init(27, 3)))
        #expect(MacPrivacy.pane(MacPrivacy.screen, on: version).name == "Screen & System Audio Recording")
    }

    /// Someone who may choose single apps has to hear of it, and what the wide choice means (S-17).
    @Test func perAppAccessIsExplained() {
        let pane = MacPrivacy.pane(MacPrivacy.control, on: .init(27, 3))
        #expect(pane.steps.contains { $0.contains("Choose Apps") } && !pane.steps.contains { $0.contains("Bypass") })
        #expect(pane.note?.contains("full control of your Mac") == true)
    }

    @Test func rowsAreInOrderHaveSourcesAndOnlyWhatWasSeenSaysSo() {
        for panes in [MacPrivacy.control, MacPrivacy.screen] {
            #expect(panes.map(\.from) == panes.map(\.from).sorted(by: >) && panes.allSatisfy { !$0.sources.isEmpty && !$0.steps.isEmpty })
            #expect(panes.filter(\.isSeenByUs).map(\.from) == [.init(26, 0)])
        }
    }
}

@Suite struct KeyCheckTests {
    private func check(_ dialect: Dialect, _ replies: [MiniServer.Reply]) async throws -> (KeyCheck, MiniServer) {
        let server = try MiniServer(replies)
        return (try await KeyCheck.run("test:model") { dialect.client(port: server.port) }, server)
    }

    @Test(arguments: Dialect.all) func oneRequestWithoutAnythingFromTheScreen(_ dialect: Dialect) async throws {
        let (result, server) = try await check(dialect, [.stream(dialect.reply([.text("Done.")]))])
        #expect(result.passed && result.seconds != nil, "\(result)")
        #expect(server.requests.count == 1)
        let body = String(decoding: server.requests[0].body, as: UTF8.self)
        #expect(body.contains("only tests the connection"))
    }

    @Test func aRefusedKeyIsSaidPlainlyAndNeverShown() async throws {
        let (result, _) = try await check(Dialect(format: .chat), [.error(401, #"{"error":{"message":"Incorrect API key provided: secret-key","code":"invalid_api_key"}}"#)])
        #expect(!result.passed && result.seconds == nil)
        #expect(result.problem?.contains("did not accept the API key") == true && result.problem?.contains("secret") == false, "\(result)")
        #expect(result.problem?.first?.isUppercase == true && result.problem?.hasSuffix(".") == true)
    }

    @Test func aServerThatIsNotThereAndAnEmptyReplyAreNotSuccess() async throws {
        let missing = try await KeyCheck.run("ollama:x") { throw ModelError.unreachable(provider: "Ollama", isLocal: true) }
        #expect(missing.problem == "Ollama is not running on this Mac.")
        let silent = try await KeyCheck.run("ollama:x") { Silent() }
        #expect(!silent.passed)
    }

    /// A real key and the same key broken, with real servers. About a tenth of a cent.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_MODELS"] != nil), arguments: ["openrouter:anthropic/claude-haiku-5.5", "vercel:deepseek/deepseek-v4.1-flash-1214", "sandbase-openai:openai/gpt-6-luna"])
    func aRealKeyWorksAndABrokenOneDoesNot(_ spec: String) async throws {
        let environment = ProcessInfo.processInfo.environment, good = try await KeyCheck.run(spec) { try ModelFactory.client(spec, environment: environment) }
        let broken = environment.mapValues { String($0.dropLast(4)) + "0000" }, bad = try await KeyCheck.run(spec) { try ModelFactory.client(spec, environment: broken) }
        print("METRIC keycheck \(spec) \(good.seconds ?? -1) s, broken: \(bad.problem ?? "none")")
        #expect(good.passed, "\(good)")
        #expect(!bad.passed)
    }

    private struct Silent: ModelClient {
        let profile = ModelProfile(id: "x", trust: .strict)
        func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> { AsyncThrowingStream { $0.finish() } }
    }
}
