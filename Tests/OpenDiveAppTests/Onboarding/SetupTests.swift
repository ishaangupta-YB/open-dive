import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveApp

@MainActor @Suite struct SetupTests {
    /// A setup that is done up to `step`, on a Mac that is as far.
    private func reached(_ step: SetupStep, _ mac: PretendMac, defaults: UserDefaults? = nil, engine: ScriptedSession = ScriptedSession()) async throws -> SetupModel {
        let app = context(engine, defaults: defaults), model = SetupModel(app, access: mac.access, desk: desk(app))
        if step > .consent { model.agree() }
        if step > .model { model.desk.save(key: "sk-secret"); model.desk.test(); try await soon("the key works") { model.desk.isReady }; model.advance() }
        if step > .control { mac.control = .full; model.refresh() }
        if step > .screen { mac.screen = true; model.refresh() }
        if step > .picture { model.takePicture(); try await soon("the picture") { model.step == .task } }
        #expect(model.step == step)
        return model
    }

    @Test func theStepsFollowEachOtherAndEveryQuestionOfMacOSComesAlone() async throws {
        let mac = PretendMac(), model = try await reached(.control, mac)
        #expect(mac.asked.isEmpty && mac.pictures.withLock { $0 } == 0)
        model.ask(for: .control)
        #expect(mac.asked == ["control"] && model.asked == [.control] && !model.isReachable(.screen))
        model.ask(for: .control)
        #expect(mac.asked == ["control", "control again"])
        // The switch is moved, and setup goes on without a click.
        mac.control = .full
        model.refresh()
        #expect(model.step == .screen && model.asked.isEmpty && mac.asked.count == 2)
        model.ask(for: .screen)
        mac.screen = true
        model.refresh()
        #expect(model.step == .picture && mac.pictures.withLock { $0 } == 0, "the third question comes only on purpose")
        model.takePicture()
        try await soon("the picture") { model.step == .task }
        #expect(mac.pictures.withLock { $0 } == 1)
    }

    /// Someone with a key in the environment has only the consent to give before the permissions.
    @Test func aKeyFromTheEnvironmentIsTestedByItself() async throws {
        let app = context(environment: ["VERCEL_API_KEY": "sk-secret"]), model = SetupModel(app, access: PretendMac().access, desk: desk(app))
        model.desk.startWhereAKeyIs()
        #expect(model.desk.provider.id == "vercel" && model.desk.origin == .environment("VERCEL_API_KEY") && model.step == .consent)
        model.agree()
        try await soon("tested") { model.desk.isReady }
        model.advance()
        #expect(model.step == .control)
    }

    @Test func nothingIsAskedTakenOrSentBeforeTheYes() async throws {
        let mac = PretendMac(), engine = ScriptedSession(), app = context(engine), calls = Mutex(0)
        (mac.control, mac.screen) = (.full, true)
        let model = SetupModel(app, access: mac.access, desk: desk(app) { calls.withLock { $0 += 1 } })
        model.desk.save(key: "sk-secret")
        model.desk.test()
        model.takePicture()
        model.start("Do something")
        for step in SetupStep.allCases { #expect(model.isReachable(step) == (step == .consent)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(calls.withLock { $0 } == 0 && mac.pictures.withLock { $0 } == 0 && engine.commands.isEmpty && model.trial == .none)
        // The same calls after the yes, or this proves nothing.
        model.agree()
        try await soon("tested") { model.desk.isReady }
        model.takePicture()
        try await soon("taken") { model.step == .task }
        model.start("Do something")
        try await soon("sent") { engine.commands == [.submit("Do something")] }
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func aNewYesIsNeededForAnotherProvider() async throws {
        let mac = PretendMac(), model = try await reached(.task, mac)
        model.desk.choose(provider: "anthropic")
        model.advance()
        #expect(!model.desk.hasConsent && model.step == .consent && model.needsPerson)
        #expect(ModelSpec(try #require(model.app.preferences.value.strongerModel)).provider == "anthropic", "a stuck task would go to somebody they never agreed to")
        model.desk.choose(provider: "openrouter")
        #expect(model.desk.hasConsent, "they had agreed to this one, and nobody else has seen anything since")
    }

    @Test func aRelaunchGoesOnWhereItStopped() async throws {
        for step in SetupStep.allCases where step != .consent {
            let name = "relaunch-\(UUID().uuidString)", mac = PretendMac()
            _ = try await reached(step, mac, defaults: UserDefaults(suiteName: name)!)
            let again = context(environment: ["OPENROUTER_API_KEY": "sk-secret"], defaults: UserDefaults(suiteName: name)!)
            #expect(SetupModel(again, access: mac.access).step == step)
        }
    }

    @Test func returningToTheModelStepAfterSetupCanFinish() async throws {
        let mac = PretendMac(), model = try await reached(.task, mac)
        model.finish()
        model.step = .model
        var closed = false
        model.continueSetup { closed = true }
        #expect(closed)

        mac.screen = false
        model.refresh()
        model.step = .model
        model.continueSetup { Issue.record("Screen access still needs attention") }
        #expect(model.step == .screen)
    }

    @Test func aLostPermissionBringsItsStepBack() async throws {
        let mac = PretendMac(), model = try await reached(.task, mac)
        model.finish()
        #expect(model.isFinished && !model.needsPerson)
        mac.control = .none
        model.refresh()
        #expect(model.needsPerson && model.step == .control)
        mac.control = .scoped
        model.refresh()
        #expect(!model.needsPerson, "chosen apps are enough")
        mac.screen = false
        model.refresh()
        #expect(model.step == .screen)
        mac.screen = true
        model.refresh()
        #expect(!model.needsPerson && model.isFinished)
    }

    @Test func aRefusedPictureCanBeTakenAgain() async throws {
        let mac = PretendMac(), model = try await reached(.picture, mac)
        mac.answer.withLock { $0 = false }
        model.takePicture()
        try await soon("refused") { if case .refused = model.picture { true } else { false } }
        #expect(model.step == .picture)
        mac.answer.withLock { $0 = true }
        model.takePicture()
        try await soon("taken") { model.step == .task }
    }

    // MARK: The first task

    @Test func theFirstTaskFinishesSetupAndAnOldEndingDoesNot() async throws {
        var old = SessionState()
        old.ending = .completed("Something from before.")
        let engine = ScriptedSession(old), model = try await reached(.task, PretendMac(), engine: engine), session = model.app.session
        try await soon("the old ending") { session.state.ending != nil }
        model.start("  Open Calculator ")
        model.follow(session.state)
        #expect(model.trial == .running("Open Calculator") && !model.isFinished)
        try await soon("sent") { engine.commands == [.dismiss, .submit("Open Calculator")] }
        var now = SessionState()
        now.phase = .working
        model.follow(now)
        #expect(model.trial == .running("Open Calculator"))
        now = SessionState()
        now.ending = .completed("44.82")
        model.follow(now)
        #expect(model.trial == .ended(.completed("44.82")) && model.isFinished)
    }

    @Test func aFirstTaskThatFailsSaysWhyAndCanBeTriedAgain() async throws {
        let model = try await reached(.task, PretendMac())
        for (state, trial) in [({ $0.phase = .failed("No credit.") }, SetupModel.Trial.failed("No credit.")), ({ $0.ending = .stalled("no progress") }, .ended(.stalled("no progress"))), ({ $0.ending = .stopped }, .ended(.stopped))] as [((inout SessionState) -> Void, SetupModel.Trial)] {
            model.start("Try")
            var now = SessionState()
            state(&now)
            model.follow(now)
            #expect(model.trial == trial && !model.isFinished && model.step == .task)
        }
    }
}
