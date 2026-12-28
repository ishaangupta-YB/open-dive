import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

/// Correcting, pausing, stopping, asking and queueing, one at a time. `RandomTests` does them in any order.
@Suite(.timeLimit(.minutes(1))) struct SteeringTests {
    static let page = LiveSessionTests.page
    static let send: ScriptedModel.Turn = { h in [.action(.click(h.find("Send")))] }
    static let still: ScriptedModel.Turn = { _ in try await hang() }

    // MARK: Corrections (F-09)

    @Test func aCorrectionGoesOnWithWhatWasLearned() async throws {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ h in [.action(.type("milk", into: h.find("Body")))] }, Self.still, finish("Added it.")])
        await bench.session.send(.submit("write milk"))
        await bench.until { $0.steps == 1 }
        while model.calls.count < 2 { try await Task.sleep(for: .milliseconds(1)) }
        await bench.session.send(.submit("and eggs"))
        #expect(await bench.until { !$0.hasTask }.ending == .completed("Added it."))
        #expect(model.calls.last?.userWords == ["write milk", "and eggs"])
        #expect(model.calls.last?.contains { if case .result(.type, .verified) = $0 { true } else { false } } == true)
        #expect(bench.shelf.states.withLock { $0.contains { $0.instruction == "and eggs" } })
    }

    @Test func aCorrectionEndsAPause() async {
        let bench = Bench([Self.still, finish("ok")])
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.pause)
        #expect(bench.last.phase == .paused(.asked) && bench.last.sendingTo == nil)
        await bench.session.send(.submit("y"))
        #expect(await bench.until { !$0.hasTask }.ending == .completed("ok"))
    }

    /// Typed before the task has even begun.
    @Test func whatIsSaidDuringTheStartIsNotLost() async {
        let bench = Bench()
        let model = bench.model([finish("ok")])
        async let a: Void = bench.session.send(.submit("one")), b: Void = bench.session.send(.submit("two")), c: Void = bench.session.send(.submit("three"))
        _ = await (a, b, c)
        await bench.until { !$0.hasTask && $0.ending != nil }
        #expect(Set(model.calls.last?.userWords ?? []) == ["one", "two", "three"])
    }

    // MARK: Show me (F-23)

    @Test func showingRefusesEveryEffect() async {
        let body = ElementID(generation: 0, index: 0)
        let effects: [Action] = [.click(.element(body)), .hover(.element(body)), .drag(from: .element(body), to: .element(body)), .scroll(.element(body), dx: 0, dy: 1), .type("a", into: .element(body)), .type("a"),
                                 .setValue(body, "a"), .key(.tab), .key(.character("a"), modifiers: .command), .openApp("Mail"), .openURL(URL(string: "https://example.com")!)]
        let policy = SessionPolicy(ownBundleID: "dev.own", showsOnly: true), screen = Snapshot(generation: 0, app: AppInfo(bundleID: "a", name: "A"), elements: [.init(id: body, role: "TextField", label: "Body")])
        for action in effects { #expect(policy.assess(action, in: screen, for: TaskContext()).tier == .never, "\(action)") }
        for action in effects {
            let bench = Bench(items: Self.page)
            let model = bench.model([{ h in
                let now = h.lastSnapshot.elements[0].id
                let live: Action = switch action {
                case .click: .click(.element(now)); case .hover: .hover(.element(now)); case .drag: .drag(from: .element(now), to: .element(now)); case .scroll: .scroll(.element(now), dx: 0, dy: 1)
                case .type(let s, .some): .type(s, into: .element(now)); case .setValue(_, let s): .setValue(now, s); default: action
                }
                return [.show(.mark(.arrow, at: h.find("Send"), text: "here")), .action(live), .finished(summary: "x")]
            }, finish("Nothing was changed.")])
            await bench.session.send(.showMe("where do I send?"))
            let end = await bench.until { !$0.hasTask }
            #expect(end.ending == .completed("Nothing was changed.") && end.marks.map(\.text) == ["here"])
            #expect(await bench.desk.performed.isEmpty)
            #expect(model.calls[0].notes.contains(SessionPolicy.showNote))
        }
    }

    @Test func showingCanBecomeDoingAndBack() async {
        let bench = Bench(items: Self.page), model = bench.model([Self.still, { h in [.action(.type("a", into: h.find("Body")))] }, Self.still, { h in [.action(.type("b", into: h.find("Body")))] }, finish("It was not written.")])
        await bench.session.send(.showMe("how do I write?"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.submit("just do it"))
        await bench.until { $0.steps == 1 && $0.sendingTo != nil }
        await bench.session.send(.showMe("wait, show me"))
        await bench.until { !$0.hasTask }
        #expect(await bench.desk.items[0].value == "a")
        #expect(model.calls.last?.notes.suffix(3) == [SessionPolicy.showNote, SessionPolicy.doNote, SessionPolicy.showNote])
    }

    @Test func aCorrectionDoesNotEndAPauseNobodyCouldWatch() async {
        let bench = Bench([Self.still, finish("ok")])
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        bench.watcher.state.withLock { ($0.works, $0.sees) = (false, false) }
        bench.watcher.signal(.pause)
        await bench.until { $0.phase == .paused(.interrupted) }
        await bench.session.send(.submit("y"))
        #expect(bench.last.phase == .paused(.interrupted))
        bench.watcher.state.withLock { ($0.works, $0.sees) = (true, true) }
        await bench.session.send(.resume)
        #expect(await bench.until { !$0.hasTask }.ending == .completed("ok"))
    }

    /// The model has to hear that nobody saw its drawing.
    @Test func aDrawingWithNothingToPointAtIsReported() async {
        let bench = Bench(items: [.init("Button", "Nowhere")]) // has no place
        let model = bench.model([{ h in [.show(.mark(.arrow, at: h.find("Nowhere"), text: "here"))] }, finish("ok"), finish("ok")])
        await bench.session.send(.showMe("where?"))
        await bench.until { !$0.hasTask }
        #expect(bench.last.marks.isEmpty)
        #expect(model.calls.last?.notes.contains { $0.hasPrefix("Your drawing is not shown") } == true)
    }

    // MARK: Stop (F-12)

    @Test(arguments: ["model", "driver", "person"]) func stopWorksWhateverHangs(what: String) async throws {
        let bench = Bench([what == "model" ? Self.still : Self.send], items: Self.page)
        if what == "driver" { await bench.desk.configure { $0.hangs = true; $0.items[1].label = "Next page" } }
        if what == "driver" { _ = bench.model([{ h in [.action(.click(h.find("Next page")))] }]) }
        await bench.session.send(.submit("send it"))
        switch what {
        case "model": await bench.until { $0.sendingTo != nil }
        case "driver": await bench.until { $0.steps == 1 }
        default: await bench.until { $0.phase == .review }
        }
        let start = ContinuousClock.now
        await bench.session.send(.stop)
        #expect(ContinuousClock.now - start < .milliseconds(200))
        #expect(bench.last.phase == .idle && bench.last.ending == .stopped && bench.last.question == nil && bench.last.sendingTo == nil)
        let count = await bench.desk.performed.count
        try await Task.sleep(for: .milliseconds(50))
        #expect(await bench.desk.performed.count == count)
        // The session goes on.
        await bench.desk.configure { $0.hangs = false }
        _ = bench.model([finish("ok")])
        #expect(await bench.run("again").ending == .completed("ok"))
    }

    @Test func wordsThatSteer() async {
        let bench = Bench([Self.still, Self.still])
        await bench.session.send(.submit("write a long letter"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.submit("Pause."))
        #expect(bench.last.phase == .paused(.asked))
        await bench.session.send(.submit("go on"))
        #expect(bench.last.phase == .working && bench.last.instruction == "write a long letter")
        await bench.session.send(.submit("please stop!"))
        #expect(bench.last.ending == .stopped)
    }

    /// Letting go of the mouse can take a moment. Until then nobody is told that it is paused or over, and nothing new begins.
    @Test func pausedAndStoppedAreSaidWhenTheyAreTrue() async throws {
        let timeline = Timeline(), desk = SluggishDesk(timeline)
        let bench = Bench([Self.still, Self.still, finish("ok")], driver: desk, onChange: { timeline.add(.state($0)) })
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.pause)
        await bench.session.send(.resume)
        await bench.until { $0.sendingTo != nil }
        async let stopped: Void = bench.session.send(.stop)
        await bench.until { $0.label == "Stopping" }
        await bench.session.send(.submit("y"))
        await stopped
        await bench.until { !$0.hasTask }
        let order = timeline.moments.withLock { $0 }.compactMap { moment -> String? in
            if case .state(let s) = moment, case .paused = s.phase { "paused" } else if case .note(let text) = moment { text } else { nil }
        }
        // The last one is the end of the second task.
        #expect(order == ["looks", "let go", "paused", "looks", "let go", "looks", "let go"], "\(order)")
    }

    // MARK: Questions

    @Test func onlyTheOpenQuestionCanBeAnswered() async throws {
        let bench = Bench([Self.send, finish("Sent.")], items: Self.page)
        await bench.desk.when(click: "Send") { $0.items[1].label = "Sent" }
        await bench.session.send(.submit("send it"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        await bench.session.send(.answer(UUID(), .approved(.click)))
        try await Task.sleep(for: .milliseconds(20))
        #expect(bench.last.question == question)
        #expect(await bench.desk.performed.isEmpty)
        await bench.session.send(.answer(question.id, .approved(.click)))
        await bench.session.send(.answer(question.id, .denied))
        #expect(await bench.until { !$0.hasTask }.ending == .completed("Sent."))
        #expect(await bench.desk.performed.count == 1)
    }

    @Test func aCorrectionTakesTheQuestionBack() async throws {
        let bench = Bench([Self.send, finish("Left it.")], items: Self.page)
        await bench.session.send(.submit("send it"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        await bench.session.send(.submit("no, leave it"))
        #expect(bench.last.question == nil && bench.last.phase == .working)
        await bench.session.send(.answer(question.id, .approved(.click)))
        await bench.until { !$0.hasTask }
        #expect(await bench.desk.performed.isEmpty)
    }

    @Test func threeTimesNoEndsWithAQuestion() async {
        let bench = Bench(Array(repeating: Self.send, count: 9), items: Self.page)
        await bench.session.send(.submit("send it"))
        for _ in 0..<3 {
            let question = await bench.until { $0.phase == .review }.question!
            await bench.session.send(.answer(question.id, .denied))
            await bench.until { $0.question?.id != question.id }
        }
        let end = await bench.until { !$0.hasTask }
        #expect(end.ending == .stalled("you said no three times") && end.reply.answer.hasSuffix("What would you like me to do instead?"))
        #expect(await bench.desk.performed.isEmpty)
    }

    @Test func nobodyAnsweringIsANo() async {
        var timing = Bench.quick
        timing.question = .milliseconds(30)
        let bench = Bench([Self.send, finish("It was not sent.")], items: Self.page, timing: timing)
        #expect(await bench.run("send it").ending == .completed("It was not sent."))
        #expect(await bench.desk.performed.isEmpty)
    }

    /// Given once for a recipient, it holds for the next task of the session. The settings can take it back.
    @Test func alwaysAllowLastsForTheSession() async throws {
        let mail: [FakeDesktop.Item] = [.init("TextField", "To", value: "ann@example.com"), .init("Button", "Send")]
        let bench = Bench(items: mail)
        await bench.desk.configure { $0.app = AppInfo(bundleID: "com.apple.mail", name: "Mail", windowTitle: "New Message") }
        await bench.desk.when(click: "Send") { $0.items[0].label = $0.items[0].label == "To" ? "To:" : "To" }
        _ = bench.model([Self.send, finish("Sent."), Self.send, finish("Sent."), Self.send, finish("Not sent.")])
        await bench.session.send(.submit("mail ann@example.com"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        #expect(question.mayRemember)
        await bench.session.send(.answer(question.id, .approved(.click, remember: true)))
        await bench.until { !$0.hasTask }
        #expect(await bench.run("mail ann@example.com again").ending == .completed("Sent."))
        let grants = await bench.session.grants()
        #expect(grants.count == 1)
        await bench.session.revoke(try #require(grants.first).id)
        await bench.session.send(.submit("mail ann@example.com once more"))
        #expect(await bench.until { $0.phase == .review }.question != nil)
        await bench.session.send(.stop)
    }

    /// Found with ten spoken orders in a row: Maps took ten seconds, and "Open TextEdit" went to it as a correction.
    @Test func anotherAppIsANewTaskAndNoCorrection() async {
        let bench = Bench()
        await bench.desk.configure { $0.hangs = true }
        await bench.session.send(.submit("Open Mail."))
        await bench.until { $0.instruction == "Open Mail." && $0.steps == 1 }
        await bench.desk.configure { $0.hangs = false }
        await bench.session.send(.submit("Open Notes"))
        #expect(await bench.until { !$0.hasTask && $0.ending != nil && $0.ending != .stopped }.ending == .completed("Notes is open."))
        #expect(await bench.desk.performed == [.openApp("Notes")])
    }

    @Test func inTheMiddleOfWorkItIsACorrection() async throws {
        let bench = Bench(items: Self.page), model = bench.model([Self.still, finish("ok")])
        await bench.session.send(.submit("write to Ann about the slides"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.submit("Open Mail"))
        #expect(await bench.until { !$0.hasTask }.ending == .completed("ok"))
        #expect(model.calls.last?.userWords == ["write to Ann about the slides", "Open Mail"])
    }

    // MARK: The person's hand

    @Test func theHandPausesButNotDuringAQuestion() async throws {
        let bench = Bench([Self.send, Self.still], items: Self.page)
        await bench.desk.when(click: "Send") { $0.items[1].label = "Sent" }
        await bench.session.send(.submit("send it"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        bench.watcher.signal(.pause)
        try await Task.sleep(for: .milliseconds(30))
        #expect(bench.last.phase == .review)
        await bench.session.send(.answer(question.id, .approved(.click)))
        await bench.until { $0.steps == 1 && $0.sendingTo != nil }
        bench.watcher.signal(.pause)
        await bench.until { $0.phase == .paused(.takeover) }
        await bench.session.send(.resume)
        #expect(bench.last.phase == .working)
        bench.watcher.signal(.stop)
        #expect(await bench.until { !$0.hasTask }.ending == .stopped)
    }

    @Test func theSecondEscapeStopsDuringAQuestionToo() async {
        let bench = Bench([Self.send], items: Self.page)
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .review }
        bench.watcher.signal(.stop)
        #expect(await bench.until { !$0.hasTask }.ending == .stopped)
    }

    /// Board #37: after a click on the answer the hand is still moving.
    @Test func theHandThatAnsweredIsIgnoredForAMoment() async throws {
        var timing = Bench.quick
        timing.handLeaves = .milliseconds(300)
        let bench = Bench([Self.send, Self.still], items: Self.page, timing: timing)
        await bench.desk.when(click: "Send") { $0.items[1].label = "Sent" }
        await bench.session.send(.submit("send it"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        await bench.session.send(.answer(question.id, .approved(.click)))
        bench.watcher.signal(.pause)
        await bench.until { $0.steps == 1 && $0.sendingTo != nil }
        #expect(bench.last.phase == .working)
        try await Task.sleep(for: .milliseconds(350))
        bench.watcher.signal(.pause)
        await bench.until { $0.phase == .paused(.takeover) }
        await bench.session.send(.stop)
    }

    /// Nobody could stop it, so it does not run: at the start, in the middle, after an answer and after a pause.
    @Test func noTaskRunsUnwatched() async throws {
        for (works, sees) in [(false, true), (true, false)] {
            let bench = Bench([finish("no")])
            bench.watcher.state.withLock { ($0.works, $0.sees) = (works, sees) }
            guard case .failed(let why) = await bench.run("x").phase else { Issue.record("it ran"); continue }
            #expect(why.contains("could not stop"))
            #expect(await bench.desk.observations == 0)
        }
        let bench = Bench([Self.send, Self.send, finish("ok")], items: Self.page)
        await bench.session.send(.submit("send it"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        bench.watcher.state.withLock { ($0.works, $0.sees) = (false, false) }
        await bench.session.send(.answer(question.id, .approved(.click)))
        #expect(bench.last.phase == .paused(.interrupted))
        await bench.session.send(.resume)
        #expect(bench.last.phase == .paused(.interrupted))
        #expect(await bench.desk.performed.isEmpty)
        bench.watcher.state.withLock { ($0.works, $0.sees) = (true, true) }
        await bench.session.send(.resume)
        #expect(await bench.until { $0.phase == .review }.question != nil)
        await bench.session.send(.stop)

        let blind = Bench([{ h in [.action(.type("a", into: h.find("Body")))] }, finish("ok")], items: Self.page)
        await blind.desk.before(observation: 2) { [watcher = blind.watcher] _ in watcher.state.withLock { $0.sees = false } }
        await blind.session.send(.submit("write"))
        await blind.until { $0.phase == .paused(.interrupted) }
        await blind.session.send(.stop)
    }

    // MARK: Going on after a takeover (F-11)

    @Test func itGoesOnByItselfOnlyWhenChosenAndHarmless() async throws {
        for (resume, quiet, sameApp, goesOn) in [(Preferences.Resume.automatic, true, true, true), (.ask, true, true, false), (.automatic, false, true, false), (.automatic, true, false, false)] {
            let bench = Bench([Self.still, finish("ok")]) { $0.resume = resume }
            await bench.session.send(.submit("x"))
            await bench.until { $0.sendingTo != nil }
            bench.watcher.signal(.pause)
            await bench.until { $0.phase == .paused(.takeover) }
            if !sameApp { await bench.desk.configure { $0.app = AppInfo(bundleID: "other", name: "Other") } }
            bench.watcher.state.withLock { $0.mayResume = quiet }
            if goesOn { #expect(await bench.until { !$0.hasTask }.ending == .completed("ok")) } else {
                try await Task.sleep(for: .milliseconds(60))
                #expect(bench.last.phase == .paused(.takeover))
                await bench.session.send(.stop)
            }
        }
    }

    @Test func afterAPauseTheyAskedForItWaits() async throws {
        let bench = Bench([Self.still]) { $0.resume = .automatic }
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        bench.watcher.state.withLock { $0.mayResume = true }
        await bench.session.send(.pause)
        try await Task.sleep(for: .milliseconds(60))
        #expect(bench.last.phase == .paused(.asked))
        await bench.session.send(.stop)
    }

    // MARK: Queue (F-47)

    @Test func theQueueKeepsItsOrder() async {
        let bench = Bench([Self.still, finish("1"), finish("2"), finish("3")])
        await bench.session.send(.submit("first"))
        await bench.until { $0.sendingTo != nil }
        for text in ["second", "gone", "third"] { await bench.session.send(.enqueue(text)) }
        await bench.session.send(.dequeue(bench.last.queue[1].id))
        await bench.session.send(.submit("go")) // ends the hanging turn
        await bench.until { !$0.hasTask && $0.queue.isEmpty && $0.ending == .completed("3") }
        let order = bench.shelf.states.withLock { $0.compactMap(\.instruction) }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        #expect(order == ["first", "go", "second", "third"])
    }

    @Test func afterAStopTheQueueWaitsForThePerson() async throws {
        let bench = Bench([Self.still, finish("ok")])
        await bench.session.send(.submit("first"))
        await bench.session.send(.enqueue("second"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.stop)
        try await Task.sleep(for: .milliseconds(30))
        #expect(bench.last.phase == .idle && bench.last.queue.map(\.text) == ["second"])
        await bench.session.send(.resume)
        #expect(await bench.until { !$0.hasTask && $0.ending != nil }.ending == .completed("ok"))
    }

    // MARK: Marks

    @Test func marksFollowWithoutATaskAndNobodyLooksWithoutThem() async throws {
        let bench = Bench([{ h in [.show(.mark(.arrow, at: h.find("Send"), text: "here")), .finished(summary: "There.")] }], items: Self.page)
        await bench.session.send(.showMe("where?"))
        await bench.until { !$0.hasTask && $0.marks.count == 1 }
        await bench.desk.configure { $0.items[1].frame = Rect(x: 300, y: 10, width: 80, height: 20) }
        await bench.until { $0.marks.first?.frame?.minX == 300 }
        await bench.session.send(.erase(nil))
        #expect(bench.last.marks.isEmpty)
        try await Task.sleep(for: .milliseconds(30))
        let looks = await bench.desk.observations
        try await Task.sleep(for: .milliseconds(50))
        #expect(await bench.desk.observations == looks)
    }

    @Test func withoutConsentNobodyLooksAfterTheMarks() async throws {
        let bench = Bench([{ h in [.show(.mark(.arrow, at: h.find("Send"), text: "here")), .finished(summary: "There.")] }], items: Self.page)
        await bench.session.send(.showMe("where?"))
        await bench.until { !$0.hasTask && $0.marks.count == 1 }
        bench.shelf.choices.withLock { $0.consent = nil }
        await bench.until { $0.marks.isEmpty }
        try await Task.sleep(for: .milliseconds(20))
        let looks = await bench.desk.observations
        try await Task.sleep(for: .milliseconds(50))
        #expect(await bench.desk.observations == looks)
    }

    /// A mark may stay for minutes after its task. While it keeps still there is no need to look four times a second.
    @Test func aMarkThatKeepsStillIsLookedAtLessOften() async throws {
        var timing = Bench.quick
        (timing.markCheck, timing.markCheckAtRest, timing.markChecks) = (.milliseconds(5), .milliseconds(200), 5)
        let bench = Bench(items: [.init("Button", "Export", frame: Rect(x: 10, y: 10, width: 80, height: 20))], timing: timing)
        _ = bench.model([{ h in [.show(.mark(.circle, at: h.find("Export"), text: ""))] }, finish("There.")])
        _ = await bench.run("show me the body")
        try await Task.sleep(for: .milliseconds(300))
        let before = await bench.desk.observations
        try await Task.sleep(for: .milliseconds(500))
        let looks = await bench.desk.observations - before
        #expect((1...4).contains(looks), "\(looks) looks in half a second at rest")
    }

    @Test func theModelHearsWhenNothingCouldBeDrawn() async {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ _ in [.show(.mark(.bubble, at: nil, text: ""))] }, { _ in try await Task.sleep(for: .milliseconds(20)); return [.look] }, finish("ok")])
        _ = await bench.run("show me")
        #expect(model.calls.contains { $0.contains { if case .note(let s) = $0 { s.contains("not shown") } else { false } } })
    }

    /// What they hide while a task runs is in the history already, and every request carries all of that.
    @Test func whatIsHiddenDuringATaskIsNotSentAgain() async {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ [shelf = bench.shelf] h in
            let app = h.lastSnapshot.app.bundleID
            shelf.choices.withLock { $0.excludedApps = [app] }
            return [.look]
        }, finish("ok")])
        _ = await bench.run("look")
        #expect(model.calls.count == 2)
        #expect("\(model.calls[0])".contains("Body"))
        for case .observation(let screen) in model.calls[1] { #expect(screen.screenshot == nil && screen.elements.allSatisfy { $0.label.isEmpty && $0.value == nil } && !screen.elements.isEmpty) }
    }

    @Test func consentTakenBackEndsTheTask() async {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ [shelf = bench.shelf] h in shelf.choices.withLock { $0.consent = nil }; return [.action(.type("a", into: h.find("Body")))] }, finish("no")])
        let end = await bench.run("write")
        #expect(end.ending == .failed("you no longer allow OpenRouter to see your screen") && model.calls.count == 1)
    }

    /// A request can be open for a minute, and is sent again when the connection breaks.
    @Test func consentTakenBackEndsARequestThatIsOpen() async {
        let bench = Bench(items: Self.page), isOver = Mutex(false)
        _ = bench.model([{ [shelf = bench.shelf] _ in
            shelf.choices.withLock { $0.consent = .init(provider: "anthropic") }
            defer { isOver.withLock { $0 = true } }
            return try await hang()
        }])
        await bench.session.send(.submit("write"))
        let end = await bench.until(within: .seconds(3)) { $0.ending != nil }
        #expect(end.ending == .failed("you no longer allow OpenRouter to see your screen") && end.sendingTo == nil)
        for _ in 0..<2000 where !isOver.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(isOver.withLock { $0 }, "the request is still open")
        await bench.session.send(.stop)
    }

    /// It was paused, so nothing noticed. Going on would begin with a picture.
    @Test func consentTakenBackDuringAPauseMeansNoMoreLooks() async {
        let bench = Bench(items: Self.page)
        _ = bench.model([{ _ in try await hang() }, finish("no")])
        await bench.session.send(.submit("write"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.pause)
        let looks = await bench.desk.observations
        bench.shelf.choices.withLock { $0.consent = nil }
        await bench.session.send(.resume)
        let end = await bench.until { !$0.hasTask }
        #expect(end.ending == .failed("you no longer allow OpenRouter to see your screen"))
        #expect(await bench.desk.observations == looks)
    }
}

/// Needs 30 ms to let go, and says when it has.
actor SluggishDesk: DesktopDriver {
    let timeline: Timeline
    var isLettingGo = false, generation = 0
    init(_ timeline: Timeline) { self.timeline = timeline }
    func observe(_ detail: ObservationDetail) -> Snapshot {
        timeline.add(.note(isLettingGo ? "looks too early" : "looks"))
        generation += 1
        return Snapshot(generation: generation, app: AppInfo(bundleID: "a", name: "A"), elements: [])
    }
    func perform(_ action: Action, in snapshot: Snapshot) {}
    func releaseAll() async {
        isLettingGo = true
        try? await Task.sleep(for: .milliseconds(30))
        isLettingGo = false
        timeline.add(.note("let go"))
    }
}
