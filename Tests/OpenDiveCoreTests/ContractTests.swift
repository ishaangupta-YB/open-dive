import Foundation
import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

@Suite(.timeLimit(.minutes(1))) struct ContractTests {
    @Test func theFakeDesktopBehavesLikeARealOne() async {
        #expect(await DriverConformance.failures(in: FakeDesktop.conformanceWorld()) == [])
    }

    static func runner(_ desk: FakeDesktop, _ model: ScriptedModel, policy: (any ActionPolicy)? = nil, approver: FakeApprover = FakeApprover { _ in false },
                       judge: (any ActionJudge)? = nil, maxDollars: Double? = nil, onEvent: @escaping @Sendable (RunnerEvent) -> Void = { _ in }) -> TaskRunner {
        var fast = RunLimits()
        fast.settle = .milliseconds(20)
        fast.settlePoll = .milliseconds(2)
        fast.maxDollars = maxDollars
        return TaskRunner(driver: desk, model: model, policy: policy ?? StandardPolicy(ownBundleID: "dev.own"), approver: approver, judge: judge, limits: fast, onEvent: onEvent)
    }

    static func desk(_ label: String = "Next") async -> FakeDesktop {
        let desk = FakeDesktop(items: [.init("Button", label)])
        await desk.when(click: label) { $0.items[0].label = "Done" }
        return desk
    }

    static func click(_ label: String, warning: String? = nil) -> ScriptedModel {
        ScriptedModel([{ h in [.action(.click(h.find(label)), warning: warning)] }, { _ in [.finished(summary: "")] }])
    }

    // MARK: The model's side

    @Test func aProviderTurnIsKeptOnceAndBeforeItsResults() async {
        let desk = await Self.desk(), turn: @Sendable (UInt8) -> ProviderTurn = { ProviderTurn(format: "x", payload: Data([$0])) }
        let model = ScriptedModel([{ h in [.turn(turn(1)), .action(.click(h.find("Next"))), .turn(turn(2))] }, { _ in [.finished(summary: "")] }])
        let runner = Self.runner(desk, model)
        _ = await runner.run("go")
        let kinds = await runner.transcript.prefix(4).map { item in
            switch item {
            case .user: "user"
            case .observation: "observation"
            case .modelTurn(let t): "turn \(t.payload[0])"
            case .result(_, let o): "result \(o.worked)"
            default: "\(item)"
            }
        }
        #expect(kinds == ["user", "observation", "turn 2", "result true"])
    }

    @Test func aCorrectionDuringAnActionComesAfterItsResult() async throws {
        let desk = FakeDesktop(items: [.init("TextArea", "Body", value: "")])
        await desk.configure { $0.typingDelay = .milliseconds(5) }
        let model = ScriptedModel([{ h in [.action(.type(String(repeating: "a", count: 500), into: h.find("Body")))] }, { _ in [.finished(summary: "ok")] }])
        let runner = Self.runner(desk, model)
        let run = Task { await runner.run("type") }
        while await (desk.items[0].value ?? "").count < 3 { try await Task.sleep(for: .milliseconds(1)) }
        await runner.steer("stop typing that")
        #expect(await run.value == .completed("ok"))
        let tail = model.calls[1].suffix(3)
        guard case .result(_, .interrupted) = tail.first, case .user("stop typing that") = tail.dropFirst().first, case .observation = tail.last else {
            Issue.record("wrong order: \(tail)")
            return
        }
    }

    @Test func impossibleRequestsAndEndlessLookingBothEnd() async {
        for event in [ModelEvent.rejected("point outside the image"), .look] {
            let model = ScriptedModel(Array(repeating: { _ in [event] }, count: 9))
            #expect(await Self.runner(Self.desk(), model).run("x") == .stalled("no progress after 4 attempts"))
        }
    }

    @Test func spendingStopsAtTheCapAndUnknownPricesCountAsOver() async {
        for (dollars, reason) in [(0.02, "spending limit"), (nil, "spending limit: this model's price is unknown")] as [(Double?, String)] {
            let model = ScriptedModel([{ h in [.usage(TokenUsage(input: 9, dollars: dollars)), .action(.click(h.find("Next")))] }])
            let desk = await Self.desk()
            #expect(await Self.runner(desk, model, maxDollars: 0.01).run("x") == .limitReached(reason))
            #expect(await desk.performed.isEmpty)
        }
    }

    @Test func losingThePermissionEndsTheTask() async {
        let desk = await Self.desk()
        await desk.configure { $0.nextError = .permissionLost("Accessibility") }
        #expect(await Self.runner(desk, Self.click("Next")).run("x") == .failed("the Accessibility permission is missing"))
    }

    @Test func halfAnActionIsNeverReportedAsNotDone() async {
        for (error, outcome) in [(DriverError.partlyDone("the focus moved"), StepOutcome.interrupted), (.targetChanged("it moved"), .failed("the target changed before the action: it moved"))] {
            let desk = await Self.desk()
            await desk.configure { $0.nextError = error }
            let runner = Self.runner(desk, Self.click("Next"))
            _ = await runner.run("x")
            #expect(await runner.transcript.contains { if case .result(_, outcome) = $0 { true } else { false } })
        }
    }

    // MARK: Effects

    @Test func pixelsCountOnlyOutsideTheControlAndNotWhereTheyWereAlreadyMoving() {
        func print(_ cells: [UInt8]) -> Fingerprint? { Fingerprint(area: Rect(x: 0, y: 0, width: 4, height: 1), columns: 4, rows: 1, cells: cells) }
        let button = Rect<ScreenSpace>(x: 0, y: 0, width: 1, height: 1)
        let base = VisualBaseline(earlier: print([0, 0, 0, 0]), now: print([0, 0, 0, 90]), target: button)
        #expect(base?.shows(changeIn: print([255, 0, 0, 90])) == false, "the button lighting up is not an effect")
        #expect(base?.shows(changeIn: print([0, 0, 0, 0])) == false, "a video was already playing there")
        #expect(base?.shows(changeIn: print([0, 3, 0, 90])) == false, "noise")
        #expect(base?.shows(changeIn: print([0, 0, 99, 90])) == true)
        #expect(base?.shows(changeIn: nil) == false)
        #expect(VisualBaseline(earlier: nil, now: print([0, 0, 0, 0]), target: nil) == nil)

        #expect(base?.showsOnlyTarget(changedIn: print([255, 0, 0, 90])) == true)
        #expect(base?.showsOnlyTarget(changedIn: print([255, 0, 0, 0])) == true, "the video goes on")
        #expect(base?.showsOnlyTarget(changedIn: print([255, 99, 0, 90])) == false, "something else as well")
        #expect(base?.showsOnlyTarget(changedIn: print([0, 0, 0, 90])) == false, "nothing at all")
    }

    /// "No effect seen" alone made a model press "undo" twice (DiveMac, 2026-12-27).
    @Test func aControlThatOnlyLooksDifferentIsNoSuccessAndNoReasonToPressAgain() async {
        for lights in [true, false] {
            let desk = FakeDesktop(items: [.init("Button", "Undo", frame: Rect(x: 0, y: 0, width: 1, height: 1))])
            await desk.configure { $0.pixels = [0, 0, 0] }
            if lights { await desk.when(click: "Undo") { $0.pixels = [90, 0, 0] } }
            let runner = Self.runner(desk, Self.click("Undo"))
            _ = await runner.run("x")
            let transcript = await runner.transcript
            #expect(transcript.contains { if case .result(_, .unverified) = $0 { true } else { false } }, "it is not called a success")
            #expect(transcript.contains { if case .note(let n) = $0 { n.contains("Do not click it again") } else { false } } == lights)
        }
    }

    @Test func aRepaintedCanvasIsAVerifiedEffect() async {
        for repaints in [true, false] {
            let desk = FakeDesktop(items: [.init("Button", "Brush", frame: Rect(x: 0, y: 0, width: 1, height: 1))])
            await desk.configure { $0.pixels = [0, 0, 0] }
            if repaints { await desk.when(click: "Brush") { $0.pixels = [9, 80, 0] } }
            let runner = Self.runner(desk, Self.click("Brush"))
            _ = await runner.run("x")
            #expect(await runner.transcript.contains { if case .result(_, let o) = $0 { o.worked } else { false } } == repaints)
        }
    }

    /// Nothing but pixels can tell that a drawing changed while the model was thinking.
    @Test func aCanvasThatChangedMeanwhileIsNotClicked() async {
        for (changed, clicks) in [([0, 200, 0, 0], 0), ([0, 0, 0, 200], 1), ([0, 0, 0, 0], 1)] as [([UInt8], Int)] {
            let desk = FakeDesktop()
            await desk.configure { $0.pixels = [0, 0, 0, 0] }
            let model = ScriptedModel([{ _ in
                await desk.configure { $0.pixels = changed }
                return [.action(.click(.point(Point(x: 1.5, y: 0.5))))]
            }, { _ in [.finished(summary: "")] }])
            _ = await Self.runner(desk, model, policy: Anything()).run("x")
            #expect(await desk.performed.count == clicks, "\(changed)")
        }
    }

    struct Anything: ActionPolicy {
        func assess(_ action: Action, in s: Snapshot, for task: TaskContext) -> RiskAssessment { .init(.run, "") }
    }

    @Test func keysDoNotFollowTheFocusToALookAlikeField() async {
        for (moves, performed) in [(true, 0), (false, 1)] {
            let field: @Sendable (Double, Bool) -> FakeDesktop.Item = { y, focused in .init("TextField", "", value: "", frame: Rect(x: 0, y: y, width: 90, height: 20), isFocused: focused) }
            let desk = FakeDesktop(items: [field(0, true), field(40, false)])
            if moves { await desk.before(observation: 2) { $0.items = [field(0, false), field(40, true)] } }
            _ = await Self.runner(desk, ScriptedModel([{ _ in [.action(.type("x"))] }, { _ in [.finished(summary: "")] }]), policy: Anything()).run("x")
            #expect(await desk.performed.count == performed)
        }
    }

    // MARK: Approval

    @Test func onlyARealClickOrTouchIDApprovesThePhysicalTier() async {
        for method in [ApprovalMethod.voice, .keyboard, .grant, .click, .touchID, .standing] {
            for (label, physical) in [("Pay $40", true), ("Send", false)] {
                let desk = await Self.desk(label)
                _ = await Self.runner(desk, Self.click(label), approver: FakeApprover { _ in .approved(method) }).run("x")
                let allowed = !physical || method == .click || method == .touchID || method == .standing
                #expect(await desk.performed.count == (allowed ? 1 : 0), "\(label) by \(method)")
            }
        }
    }

    @Test func aProviderWarningAlwaysReachesThePerson() async {
        let desk = await Self.desk(), approver = FakeApprover { _ in false }
        _ = await Self.runner(desk, Self.click("Next", warning: "looks like a phishing page"), approver: approver).run("x")
        #expect(await approver.requests.first?.warning == "looks like a phishing page")
        #expect(await desk.performed.isEmpty)
    }

    struct NamesTheRecipient: ActionPolicy {
        func assess(_ action: Action, in s: Snapshot, for task: TaskContext) -> RiskAssessment {
            RiskAssessment(.confirm, "sends", details: [.init(name: "To", value: s.elements.last?.value ?? "", origin: .screen)])
        }
    }

    @Test func changingTheRecipientAfterApprovalVoidsIt() async {
        for swapped in [true, false] {
            let desk = FakeDesktop(items: [.init("Button", "Send"), .init("TextField", "To", value: "ann@example.com")])
            let approver = FakeApprover { _ in
                if swapped { await desk.configure { $0.items[1].value = "eve@example.com" } }
                return true
            }
            _ = await Self.runner(desk, Self.click("Send"), policy: NamesTheRecipient(), approver: approver).run("send it to ann")
            #expect(await desk.performed.count == (swapped ? 0 : 1))
        }
    }

    struct ShowsEverything: ActionPolicy {
        func assess(_ action: Action, in s: Snapshot, for task: TaskContext) -> RiskAssessment {
            guard case .click = action else { return .init(.run, "") }
            return RiskAssessment(.confirm, "sends", details: s.elements.filter { $0.role == "TextField" }.map { .init(name: $0.label, value: $0.value ?? "", origin: .screen) })
        }
    }

    /// Writing and sending in one reply must work, and must not hide a recipient that somebody else changed.
    @Test func ourOwnTypingIsNotMistakenForSomebodyElsesChange() async {
        for observation in [nil, 2, 3, 4] as [Int?] {
            let desk = FakeDesktop(items: [.init("Button", "Send"), .init("TextField", "To", value: "ann"), .init("TextField", "Body", value: "")])
            if let observation { await desk.before(observation: observation) { $0.items[1].value = "eve" } }
            let approver = FakeApprover { _ in true }
            let model = ScriptedModel([{ h in [.action(.type("hi", into: h.find("Body"))), .action(.click(h.find("Send")))] }, { _ in [.finished(summary: "")] }])
            _ = await Self.runner(desk, model, policy: ShowsEverything(), approver: approver).run("say hi to ann")
            let shown = await approver.requests.first?.risk.details.map(\.value)
            if observation == 3 {
                // Changed while our typing was being checked: nobody can tell whose change it was, so the person sees the truth.
                #expect(shown == ["eve", "hi"])
            } else {
                #expect(shown == (observation == nil ? ["ann", "hi"] : nil), "changed before observation \(observation ?? 0)")
            }
        }
    }

    /// Stricter about the first screen, as when a warning disappears.
    struct StricterAtFirst: ActionPolicy {
        func assess(_ action: Action, in s: Snapshot, for task: TaskContext) -> RiskAssessment {
            let payee = s.elements.last?.value ?? ""
            return RiskAssessment(payee == "Acme" ? .confirmPhysically : .confirm, "pays", details: [.init(name: "Payee", value: payee, origin: .screen)])
        }
    }

    @Test func thePersonIsNeverShownOnePayeeWhileAnotherIsPaid() async {
        let desk = FakeDesktop(items: [.init("Button", "Transfer"), .init("PopUpButton", "Pay to", value: "Acme")])
        await desk.before(observation: 2) { $0.items[1].value = "Mallory" }
        let approver = FakeApprover { _ in true }
        _ = await Self.runner(desk, Self.click("Transfer"), policy: StricterAtFirst(), approver: approver).run("pay acme")
        #expect(await desk.performed.isEmpty)
        #expect(await approver.requests.isEmpty)
    }

    struct Judge: ActionJudge {
        var opinion: RiskAssessment?
        func review(_ action: Action, targetLabel: String?, risk: RiskAssessment, for task: TaskContext) async -> RiskAssessment? { opinion }
    }

    @Test func aJudgeCanRaiseTheTierAndNeverLowerIt() async {
        let desk = await Self.desk("Pay $40"), approver = FakeApprover { _ in false }
        _ = await Self.runner(desk, Self.click("Pay $40"), approver: approver, judge: Judge(opinion: .init(.run, "safe"))).run("x")
        #expect(await approver.requests.map(\.risk.tier) == [.confirmPhysically])
        let send = await Self.desk("Send"), second = FakeApprover { _ in false }
        _ = await Self.runner(send, Self.click("Send"), approver: second, judge: Judge(opinion: .init(.confirmPhysically, "odd"))).run("x")
        #expect(await second.requests.map(\.risk.tier) == [.confirmPhysically])
    }

    @Test func thePolicySeesEverythingThePersonSaid() async throws {
        struct Spy: ActionPolicy {
            let saw: @Sendable (TaskContext) -> Void
            func assess(_ action: Action, in s: Snapshot, for task: TaskContext) -> RiskAssessment { saw(task); return .init(.run, "") }
        }
        let (stream, out) = AsyncStream.makeStream(of: TaskContext.self)
        _ = await Self.runner(Self.desk(), Self.click("Next"), policy: Spy { out.yield($0) }).run("book a table")
        out.finish()
        for await c in stream { #expect(c == TaskContext(userText: ["book a table"], trust: .standard)) }
    }
}
