import AppKit
import Foundation
@testable import OpenDiveCore
import OpenDiveModels
import OpenDiveSession
import OpenDiveTestKit
import SwiftUI
import Testing
@testable import OpenDiveApp

/// Pictures of every step and page, for a person to look at: `PICTURES`. They land in `pictures/`.
extension Live { @Suite struct WindowPictures {
    /// One setup window in each state, by name.
    @MainActor private func setup() async throws -> [(String, SetupModel)] {
        var all: [(String, SetupModel)] = []
        func add(_ name: String, _ step: SetupStep, provider: String = "openrouter", key: Bool = true, error: ModelError? = nil, test: Bool = false, mac change: (PretendMac) -> Void = { _ in }, then: (SetupModel) async throws -> Void = { _ in }) async throws {
            let mac = PretendMac(), app = context()
            change(mac)
            let desk = desk(app, error: error)
            desk.choose(provider: provider)
            if step > .consent { desk.agree() }
            if key, step > .consent, !desk.provider.isLocal { desk.save(key: "sk-test") }
            let model = SetupModel(app, access: mac.access, desk: desk)
            if test || step > .model { desk.test(); try await soon("tested") { desk.standing != .checking } }
            model.step = step
            try await then(model)
            all.append((name, model))
        }
        try await add("setup-1-consent", .consent)
        try await add("setup-1-consent-gemini", .consent, provider: "gemini")
        try await add("setup-1-consent-ollama", .consent, provider: "ollama")
        try await add("setup-2-model", .model, key: false)
        try await add("setup-2-model-unverified", .model, provider: "anthropic")
        try await add("setup-2-model-refused", .model, error: .badKey(provider: "OpenRouter"), test: true)
        try await add("setup-2-model-works", .model, test: true)
        try await add("setup-2-model-ollama", .model, provider: "ollama")
        try await add("setup-3-control", .control)
        try await add("setup-3-control-asked", .control, then: { $0.ask(for: .control) })
        try await add("setup-3-control-27.0", .control, mac: { $0.version = .init(27, 0) })
        try await add("setup-3-control-27.3", .control, mac: { $0.version = .init(27, 3) }, then: { $0.ask(for: .control) })
        try await add("setup-4-screen", .screen, mac: { $0.control = .full })
        try await add("setup-4-screen-asked", .screen, mac: { $0.control = .full }, then: { $0.ask(for: .screen) })
        try await add("setup-5-picture", .picture, mac: { ($0.control, $0.screen) = (.full, true) })
        try await add("setup-5-picture-waiting", .picture, mac: { ($0.control, $0.screen) = (.full, true); $0.answer.withLock { $0 = nil } }, then: { $0.takePicture() })
        func trial(_ name: String, _ state: @escaping (inout SessionState) -> Void) async throws {
            let mac = PretendMac(), engine = ScriptedSession { command, now in if case .submit(let text) = command { now.instruction = text; now.phase = .working; now.label = "Opening Calculator" } }, app = context(engine)
            (mac.control, mac.screen) = (.full, true)
            let desk = desk(app)
            desk.agree(); desk.save(key: "sk-test"); desk.test()
            try await soon("tested") { desk.isReady }
            let model = SetupModel(app, access: mac.access, desk: desk)
            model.takePicture()
            try await soon("photographed") { model.step == .task }
            all.append((name, model))
            guard name != "setup-6-task" else { return }
            model.start(firstTask)
            try await soon("started") { app.session.state.hasTask }
            engine.change(state)
            try await soon("changed") { app.session.state != SessionState() }
            try await Task.sleep(for: .milliseconds(50))
            model.follow(app.session.state)
        }
        try await trial("setup-6-task") { _ in }
        try await trial("setup-6-task-running") { _ in }
        try await trial("setup-6-task-done") { $0.phase = .idle; $0.instruction = nil; $0.ending = .completed("18% of 249 is 44.82. The Calculator still shows it.") }
        try await trial("setup-6-task-failed") { $0.phase = .failed("OpenRouter does not have enough credit for this model. Add credit on the pages of OpenRouter, or choose another model in Settings"); $0.instruction = nil }
        return all
    }

    @MainActor private func settings() async throws -> [(String, SettingsModel)] {
        var all: [(String, SettingsModel)] = []
        func add(_ name: String, _ place: AppPlace, provider: String = "openrouter", agreed: Bool = true, test: Bool = true, history: (any ActionHistory)? = nil, _ change: (inout Preferences) -> Void = { _ in }) async throws {
            let app = context(history: history), desk = desk(app)
            desk.choose(provider: provider)
            if agreed { desk.agree(); desk.save(key: "sk-test") }
            if test { desk.test(); try await soon("tested") { desk.standing != .checking } }
            change(&app.preferences.value)
            let model = SettingsModel(app, desk: desk)
            switch place { case .settings(let page): model.page = page; case .main(let page): model.mainPage = page; default: break }
            all.append((name, model))
        }
        try await add("main-home", .main())
        try await add("main-home-voice", .main()) { $0.voiceConsent = .now }
        try await add("main-history-empty", .main(.history))
        try await add("main-history", .main(.history), history: PretendHistory.example)
        try await add("settings-general", .settings(.general))
        try await add("settings-general-long", .settings(.general)) {
            $0.instructions = "Write British English, and never use exclamation marks. When a form asks for a phone number, leave it empty. Use Firefox for the web and Numbers for tables.\nAsk before you close a window that has unsaved changes, whatever it is about, and tell me at the end what you left out."
            $0.display = "Studio Display with a rather long name (2)"
            $0.resume = .automatic
        }
        try await add("settings-model", .settings(.model))
        try await add("settings-model-deepseek", .settings(.model), provider: "deepseek", agreed: false, test: false)
        try await add("settings-voice", .settings(.voice))
        try await add("settings-voice-on", .settings(.voice)) { ($0.voiceConsent, $0.replies) = (.now, .updates) }
        try await add("settings-voice-service", .settings(.voice)) { ($0.voiceConsent, $0.replies, $0.keepsListening, $0.cloudVoice) = (.now, .updates, true, .init(provider: "vercel", talks: "a/b", speaks: "c/d")) }
        try await add("settings-privacy", .settings(.privacy))
        try await add("settings-privacy-filled", .settings(.privacy)) {
            $0.excludedApps = ["com.apple.mail", "com.apple.Notes", "com.example.gone-with-a-very-long-identifier.that-does-not-fit.on-one-line"]
            $0.excludedSites = ["bank.example", "a-very-long-subdomain-name.of-some-health-insurance-company.example"]
        }
        try await add("settings-control", .settings(.control))
        try await add("settings-control-unasked", .settings(.control)) { ($0.neverAsks, $0.voiceConsent) = (true, .now) }
        try await add("settings-control-none", .settings(.control)) { ($0.maxTaskDollars, $0.maxSessionDollars) = (nil, 20) }
        try await add("settings-advanced", .settings(.advanced))
        try await add("settings-advanced-recording", .settings(.advanced)) { $0.recordsForDebugging = true }
        return all
    }

    @Test @MainActor func everyStepAndPageInLightAndDark() async throws {
        for (name, model) in try await setup() {
            for isDark in [false, true] { try await photograph(SetupView(model: model) {}, size: SetupView.size, title: "Set Up \(Brand.name)", isDark: isDark, to: name) }
        }
        // Taller than the screen, to see what lies below the edge.
        for (name, model) in try await settings() where ["settings-privacy-filled", "settings-general", "settings-model", "settings-control-unasked", "settings-voice-service"].contains(name) {
            try await photograph(SettingsView(model: model), size: NSSize(width: 780, height: 1240), title: "\(Brand.name) Settings", isDark: false, to: name + "-whole")
        }
        for (name, model) in try await settings() {
            for isDark in [false, true] {
                if name.hasPrefix("main") { try await photograph(MainView(model: model), size: NSSize(width: 740, height: 540), title: "\(Brand.name) Settings", isDark: isDark, to: name) }
                else { try await photograph(SettingsView(model: model), size: NSSize(width: 780, height: 580), title: "\(Brand.name) Settings", isDark: isDark, to: name) }
            }
        }
    }
} }

let firstTask = "Open Calculator and work out 18% of 249"

final class PretendHistory: ActionHistory {
    let list: [ActionRecord]
    init(_ list: [ActionRecord]) { self.list = list }
    func records() async -> [ActionRecord] { list }
    func clear() async throws {}
    func grants() async -> [Grant] {
        let risk = RiskAssessment(.confirm, "sends a message", kind: .send, details: [.init(name: "recipient", value: "ann@example.com", origin: .screen)], consequence: "")
        let request = ApprovalRequest(action: .key(.enter, modifiers: []), risk: risk, app: AppInfo(bundleID: "com.apple.mail", name: "Mail"), targetLabel: "Send", warning: nil)
        let store = GrantStore()
        guard let scope = Grant.Scope(request, trust: .standard) else { return [] }
        await store.add(scope, appName: "Mail")
        return await store.grants
    }
    func revoke(_ id: Grant.ID) async {}

    static var example: PretendHistory {
        let start = Date(timeIntervalSince1970: 1_798_200_000)
        func record(_ i: Double, _ app: String, _ step: String, _ outcome: String, _ instruction: String) -> ActionRecord { ActionRecord(date: start.addingTimeInterval(i * 4), app: app, step: step, outcome: outcome, instruction: instruction) }
        let lunch = "Reply to Ann that Tuesday works", long = "Compare the totals of all invoices from the last three quarters with the bank statement in Numbers and tell me which ones are missing, sorted by supplier and then by date"
        return PretendHistory([
            record(9, "", "Finished", "Done", lunch), record(8, "Mail", "Pressed “Send”", "Done", lunch), record(7, "Mail", "Typed 42 characters into “Message”", "Done", lunch), record(6, "Mail", "Opened “Re: Lunch”", "Done", lunch),
            record(4, "", "Ended", "Stopped by you", long), record(3, "Numbers", "Pressed “Quarterly statement of all accounts including the ones closed during the year”", "Refused: the target has changed since the agent looked at it", long), record(2, "Finder", "Opened Numbers", "No effect seen", long),
        ])
    }
}
