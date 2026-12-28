import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OpenDiveVoice
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveApp

@MainActor @Suite struct DeskTests {
    @Test func thePlanOffersAstraWithoutChoosingAnAPIKey() {
        let app = context(environment: ["OPENAI_API_KEY": "unused"]), plan = desk(app)
        plan.choose(provider: "chatgpt")
        #expect(plan.signInBrowser == .system)
        plan.signInBrowser = .chrome
        plan.choose(model: "gpt-6.3-astra")
        #expect(app.preferences.value.model == "chatgpt:gpt-6.3-astra")
        #expect(!plan.hasKey && plan.origin == nil)
        #expect(plan.choices.contains { $0.name == "GPT-6.3 Astra" })
        #expect(plan.standing == .untested)
        plan.choose(provider: "openai")
        #expect(plan.origin == .environment("OPENAI_API_KEY"))
        plan.choose(provider: "chatgpt")
        #expect(plan.origin == nil && plan.signInBrowser == .chrome)
    }

    @Test func aModelListDoesNotSilentlyReplaceThePersonsChoice() {
        let app = context(), plan = desk(app)
        plan.choose(provider: "chatgpt")
        plan.choose(model: "gpt-6.3-astra")
        plan.showPlanModels([ModelChoice(id: "gpt-6-luna")])
        #expect(plan.choices.map(\.id) == ["gpt-6-luna"])
        #expect(plan.spec.model == "gpt-6.3-astra")
        #expect(app.preferences.value.strongerModel == nil)
        plan.choose(provider: "openai")
        plan.showPlanModels([ModelChoice(id: "plan-only")])
        #expect(!plan.choices.contains { $0.id == "plan-only" })
    }

    /// Board #29: a provider nobody has tried must not look as if it worked.
    @Test func aProviderCountsAsWorkingOnlyAfterThePersonsOwnTest() async throws {
        let app = context(), good = desk(app)
        #expect(good.standing == .untested)
        good.choose(provider: "openai")
        good.agree()
        #expect(good.standing == .unverified)
        good.test()
        #expect(good.standing == .unverified, "without a key there is nothing to test")
        good.save(key: " sk-secret\n")
        #expect(good.origin == .vault && good.standing == .unverified && !good.isReady)
        good.test()
        #expect(good.standing == .checking)
        try await soon("tested") { good.isReady }
        guard case .works(let check) = good.standing else { Issue.record("\(good.standing)"); return }
        #expect(check.spec == "openai:gpt-6-luna")
        // Another model is another question, and another key even more so.
        good.choose(model: "gpt-6.2-sol")
        #expect(good.standing == .keyWorks(check))
        good.save(key: "sk-other")
        #expect(good.standing == .unverified)
        good.deleteKey()
        #expect(!good.hasKey)
    }

    @Test func aRefusedKeyIsSaidAndTheResultIsKeptWithoutTheKey() async throws {
        let app = context(), bad = desk(app, error: .badKey(provider: "OpenRouter"))
        bad.agree()
        bad.save(key: "sk-very-secret")
        bad.test()
        try await soon("tested") { bad.standing != .checking }
        #expect(bad.standing == .failed("OpenRouter did not accept the API key. Check that it is complete and still active.") && !bad.isReady)
        #expect(ModelDesk(preferences: app.preferences, keys: app.keys).standing == bad.standing, "forgotten after a relaunch")
        let stored = app.preferences.defaults.dictionaryRepresentation().values.map { ($0 as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\($0)" }.joined()
        #expect(stored.contains("OpenRouter did not accept") && !stored.contains("sk-very-secret"))
    }

    /// Choosing another provider while one is asked: its late answer must not count for the new one.
    @Test func aLateAnswerBelongsToTheProviderThatWasAsked() async throws {
        let app = context(), one = desk(app)
        one.agree()
        one.save(key: "sk-1")
        one.test()
        one.choose(provider: "vercel")
        try await Task.sleep(for: .milliseconds(60))
        #expect(one.standing == .untested && !one.isReady && !one.hasConsent)
    }

    /// The same with another key: the test of the first one ends, and says nothing about the second.
    @Test func aNewKeyIsTestedForItself() async throws {
        let app = context(), one = desk(app, delay: .milliseconds(300))
        one.agree()
        one.save(key: "sk-1")
        one.test()
        try await Task.sleep(for: .milliseconds(20))
        one.save(key: "sk-2")
        #expect(one.standing == .untested)
        one.test()
        try await Task.sleep(for: .milliseconds(100))
        #expect(one.standing == .checking)
        try await soon("tested") { one.isReady }
    }

    @Test func withdrawingStopsEverythingAtOnce() async throws {
        let app = context(), calls = Mutex(0), one = desk(app) { calls.withLock { $0 += 1 } }
        one.agree()
        one.save(key: "sk-1")
        one.withdraw()
        one.test()
        try await Task.sleep(for: .milliseconds(60))
        #expect(!one.hasConsent && app.preferences.value.consent == nil && calls.withLock { $0 } == 0)
    }

    /// The yes to a program on this Mac was given to "nothing leaves this Mac".
    @Test func aCloudModelOfALocalProgramNeedsAYesOfItsOwn() {
        let one = desk(context())
        one.choose(provider: "ollama")
        one.choose(model: "qwen3-vl:8b")
        one.agree()
        #expect(one.hasConsent)
        one.choose(model: "qwen3-vl:235b-cloud")
        #expect(!one.hasConsent && !one.facts.place.contains("this Mac"))
        one.agree()
        one.choose(model: "qwen3-vl:8b")
        #expect(!one.hasConsent)
    }

    /// The four routes of Sandbase share one key.
    @Test func aNewKeyIsUntestedOnEveryRouteThatUsesIt() async throws {
        let one = desk(context())
        one.choose(provider: "sandbase-openai")
        one.agree()
        one.save(key: "sk-1")
        one.test()
        try await soon("tested") { one.isReady }
        one.choose(provider: "sandbase")
        one.save(key: "sk-2")
        one.choose(provider: "sandbase-openai")
        #expect(one.standing == .untested)
    }

    @Test func aSiteIsUnderstoodAsAPersonWritesIt() {
        let model = SettingsModel(context())
        for typed in ["https://www.Bank.example/login?x=1", "clinic.example", "*.shop.example"] { #expect(model.hide(site: typed)) }
        for typed in ["", "bank", "not a site", "https://"] { #expect(!model.hide(site: typed), "\(typed)") }
        #expect(model.preferences.excludedSites == ["www.bank.example", "clinic.example", "shop.example"])
    }

    @Test func anAppIsHiddenByItsIdentifier() {
        let model = SettingsModel(context())
        model.hide(app: URL(filePath: "/System/Applications/Calculator.app"))
        #expect(model.preferences.excludedApps == ["com.apple.calculator"] && InstalledApp("com.apple.calculator").name.contains("Calculator"))
        #expect(InstalledApp("com.example.gone").name == "com.example.gone")
    }
}

/// macOS only gives out shortcuts where somebody is logged in.
extension Live { @MainActor @Suite struct ShortcutTests {
    @Test func aShortcutIsRecordedAndABadOneIsNot() throws {
        let store = context().preferences, recorder = ShortcutRecorder(), old = store.value.shortcut
        func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        }
        #expect(try !recorder.hear(press("k", 40, [.control, .option]), store), "nobody asked for it")
        recorder.start(store)
        #expect(try recorder.hear(press("k", 40, []), store) && recorder.problem == .needsModifier && recorder.isRecording && store.value.shortcut == old)
        #expect(try recorder.hear(press("\u{1b}", 53, []), store) && !recorder.isRecording && store.value.shortcut == old)
        recorder.start(store)
        #expect(try recorder.hear(press("k", 40, [.control, .option, .shift]), store) && !recorder.isRecording && recorder.problem == nil)
        #expect(store.value.shortcut == .init(key: .character("k"), modifiers: [.control, .option, .shift]))
    }
} }

/// What of speech leaves this Mac is always exactly what they chose, and nothing at first.
@MainActor @Suite struct VoiceChoiceTests {
    @Test func everyChoiceIsKeptAndTakenBackByItself() throws {
        let store = PreferenceStore(UserDefaults(suiteName: "voice-\(UUID().uuidString)")!), keys = KeyStore(vault: MemoryVault())
        let model = SettingsModel(AppContext(session: Session(ScriptedSession()), preferences: store, keys: keys))
        func choice() throws -> CloudChoice? { CloudChoice(store.value, key: try keys.key(for: model.gateway)) }
        #expect(model.ears == .mac && !model.speaksElsewhere && store.value.cloudVoice == nil)
        model.change(ears: .service)
        #expect(model.ears == .service && store.value.cloudVoice?.hears == Gateway.hears && store.value.cloudVoice?.talks == nil)
        #expect(try choice() == nil && !model.hasVoiceKey, "without a key it all stays here")
        try model.saveVoiceKey(" key\n")
        #expect(model.hasVoiceKey)
        #expect(try choice()?.hearsElsewhere == true && choice()?.key == "key")
        model.change(speaksElsewhere: true)
        model.change(ears: .conversation)
        #expect(model.ears == .conversation && model.speaksElsewhere && store.value.cloudVoice?.hears == nil && store.value.cloudVoice?.talks == Gateway.talks)
        // To take back one leaves the other.
        model.change(ears: .mac)
        #expect(model.ears == .mac && model.speaksElsewhere)
        #expect(try choice()?.hearsElsewhere == false, "only the text of answers")
        model.change(speaksElsewhere: false)
        #expect(store.value.cloudVoice == nil)
    }

    @Test func theTwoKeysAreNeverTheSame() throws {
        let store = PreferenceStore(UserDefaults(suiteName: "voice-\(UUID().uuidString)")!), recorder = ShortcutRecorder()
        store.value.voiceConsent = .now
        store.value.talkKey = .shortcut
        recorder.start(store, \.talkShortcut)
        recorder.take(store.value.shortcut, store)
        #expect(recorder.problem == .bar && store.value.talkShortcut == Preferences().talkShortcut)
        recorder.start(store)
        recorder.take(store.value.talkShortcut, store)
        #expect(recorder.problem == .talk && store.value.shortcut == Preferences().shortcut)
        recorder.stop()
    }
}

/// "Never ask me", which only the owner of the Mac may turn on.
@MainActor @Suite struct NeverAskTests {
    @Test func onlyTheOwnerTurnsItOnAndAnybodyTurnsItOff() async throws {
        let suite = "never-\(UUID().uuidString)", store = PreferenceStore(UserDefaults(suiteName: suite)!)
        let app = AppContext(session: Session(ScriptedSession()), preferences: store, keys: KeyStore(vault: MemoryVault())), model = SettingsModel(app)
        var asked: [String] = [], isOwner = false
        model.prove = { asked.append($0); return isOwner }
        #expect(!model.preferences.neverAsks, "it has to be off until somebody wants it")
        await model.neverAskAgain()
        #expect(!model.preferences.neverAsks && asked.count == 1 && asked[0].contains("without asking you"), "refused or cancelled")
        isOwner = true
        await model.neverAskAgain()
        #expect(model.preferences.neverAsks && asked.count == 2)
        // After a restart.
        #expect(PreferenceStore(UserDefaults(suiteName: suite)!).value.neverAsks)
        model.askAgain()
        #expect(!model.preferences.neverAsks && asked.count == 2 && !PreferenceStore(UserDefaults(suiteName: suite)!).value.neverAsks)
    }
}
