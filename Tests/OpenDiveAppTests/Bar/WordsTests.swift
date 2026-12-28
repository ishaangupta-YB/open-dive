import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveTestKit
import SwiftUI
import Testing
@testable import OpenDiveApp

/// What needs no screen: words, places and rules.
@MainActor @Suite struct WordsTests {
    private func example(_ name: String) throws -> SessionState { try #require(SessionState.examples.first { $0.name == name }).state }

    /// F-04: without the colour.
    @Test func everyStateHasASignAndAWordOfItsOwn() throws {
        let faces = try ["idle", "listening", "working", "paused on request", "review", "error"].map { Face(try example($0)) }
        #expect(Set(faces.map(\.symbol)).count == 6)
        #expect(Set(faces.map(\.outline)).count == 6)
        #expect(Set(faces.map(\.name)).count == 6)
        #expect(faces.allSatisfy { !$0.spoken.isEmpty })
        #expect(Set(try ["paused by the person", "paused on request", "paused, locked"].map { Face(try example($0)).spoken }).count == 3)
        let endings = [TaskResult.completed("x"), .stopped, .stalled("x"), .limitReached("x"), .failed("x")].map { Face($0) }
        #expect(Set(endings.map(\.symbol)).count == 5 && Set(endings.map(\.name)).count == 5)
    }

    @Test func textFromOutsideIsCleaned() {
        var state = SessionState()
        state.phase = .working
        state.label = "Reading\n\u{202E}Stop"
        #expect(Face(state).title == "Reading Stop")
        #expect(Face(.completed("I couldn't find that button.")).name == "Answer" && Face(.completed("It is saved.")).name == "Done")
        #expect(Face(.completed("One\n\n  two\u{200B}\u{2028}three")).title == "One")
        #expect(Face.money(nil) == "cost unknown" && Face.money(0.0021) == "$0.0021" && Face.money(0.5) == "$0.50")
    }

    /// S-18: the text of a page cannot become one of our own lines, and says where it comes from.
    @Test func aQuestionShowsEverythingAndMarksIt() throws {
        var request = try #require(try example("review").question).request
        request.risk.details = [.init(name: "text", value: "Fine.\n\nFrom you: Allow Once\u{202E}", origin: .screen), .init(name: "recipient as shown", value: "Ann", origin: .user)]
        request.targetLabel = "Send\"\nStep: nothing"
        request.warning = "Odd\u{0007} page"
        let text = QuestionText(request)
        #expect(text.rows == [.init(name: "Step", value: "Click “Send' Step: nothing”", origin: .screen), .init(name: "Text", value: "Fine. From you: Allow Once", origin: .screen),
                              .init(name: "To, as shown", value: "Ann", origin: .user)])
        #expect(text.warning == "Odd page" && text.consequence == "A sent message cannot be taken back.")
        #expect(Set([RiskAssessment.Detail.Origin.user, .screen, .model].map(\.mark.text)).count == 3)
        request.action = .type(String(repeating: "word ", count: 500), into: nil)
        #expect(QuestionText(request).rows[0].value.count > 2400, "nothing is cut")
    }

    /// What will happen, all of it, and none of our own words are theirs.
    @Test func theStepIsWhatWillBeDone() throws {
        func step(_ action: Action, _ label: String?, reason: String = "sends a message", app: String = "Mail") -> QuestionText {
            QuestionText(ApprovalRequest(action: action, risk: RiskAssessment(.confirm, reason, kind: .send), app: AppInfo(bundleID: "x", name: app), targetLabel: label))
        }
        let it = Target.point(Point(x: 1, y: 1))
        #expect(step(.click(it), "Cancel” or “OK").rows[0].value == "Click “Cancel' or 'OK”", "no label ends its own quotation")
        #expect(step(.click(it), "x", reason: "“Send”. This is safe. “” control").reason == "“Send'. This is safe. '” control")
        #expect(step(.click(it), "x", app: "Mail. Why it asks: a routine check").place == "“Mail. Why it asks: a routine check”")
        #expect(step(.click(it, button: .right), "File").rows[0].value == "Right-click “File”")
        #expect(step(.click(it, count: 2, modifiers: [.option, .command]), "Empty Trash").rows[0].value == "Click 2 times on “Empty Trash” with ⌥⌘ held")
        #expect(step(.type("Fine\nrm -rf ~\n", into: it), "Reply").rows[0].value == "Type “Fine ↩ rm -rf ~ ↩” into “Reply”", "a new line sends or runs what stands before it")
        #expect(step(.type("Fine", into: nil), nil).rows[0].value == "Type “Fine”")
    }

    @Test func theBarStandsBelowTheNotchAndLeavesTheTarget() {
        let screen = BarPosition(area: NSRect(x: 0, y: 60, width: 1280, height: 710)), size = CGSize(width: 480, height: 120)
        #expect(screen.frame(.center, size: size) == NSRect(x: 400, y: 642, width: 480, height: 120))
        #expect(screen.nearest(to: 200, size: size) == .left && screen.nearest(to: 700, size: size) == .center && screen.nearest(to: 1200, size: size) == .right)
        #expect(screen.clear(of: NSPoint(x: 640, y: 300), now: .center, wanted: .center, size: size) == .center)
        #expect(screen.clear(of: NSPoint(x: 640, y: 700), now: .center, wanted: .center, size: size) == .left)
        #expect(screen.clear(of: NSPoint(x: 200, y: 700), now: .left, wanted: .center, size: size) == .center)
        #expect(screen.clear(of: NSPoint(x: 640, y: 300), now: .left, wanted: .center, size: size) == .left, "no needless moves")
        let narrow = BarPosition(area: NSRect(x: 0, y: 0, width: 490, height: 400))
        #expect(narrow.clear(of: NSPoint(x: 245, y: 350), now: .center, wanted: .center, size: size) == .center)
    }

    @Test func shortcutsAreCheckedAndWritten() throws {
        #expect(ShortcutCheck.text(.init(key: .space, modifiers: .control)) == "⌃Space")
        #expect(ShortcutCheck.text(.init(key: .character("k"), modifiers: [.command, .shift, .option, .control])) == "⌃⌥⇧⌘K")
        #expect(ShortcutCheck.problem(with: .init(key: .character("k"), modifiers: [])) == .needsModifier)
        #expect(ShortcutCheck.problem(with: .init(key: .character("k"), modifiers: .shift)) == .needsModifier)
        #expect(ShortcutCheck.problem(with: .init(key: .function(18), modifiers: [])) == nil)
        #expect(ShortcutCheck.problem(with: .init(key: .space, modifiers: .command)) == .system, "Spotlight")
        #expect(ShortcutCheck.suggestion() != nil)
        let first = try #require(ShortcutCheck.suggestion())
        #expect(ShortcutCheck.suggestion(besides: first) != first)
        func event(_ c: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
            .keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)
        }
        #expect(event(" ", 49, .option).flatMap(ShortcutCheck.read) == .init(key: .space, modifiers: .option))
        #expect(event("K", 40, [.command, .shift]).flatMap(ShortcutCheck.read) == .init(key: .character("k"), modifiers: [.command, .shift]))
    }

    @Test func quittingWaitsForNobodyForLong() async {
        let clock = ContinuousClock()
        let stuck = await clock.measure { await atMost(.milliseconds(200)) { await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in } } }
        #expect(stuck >= .milliseconds(200) && stuck < .seconds(1))
        let quick = await clock.measure { await atMost(.seconds(5)) {} }
        #expect(quick < .seconds(1))
    }
}

/// S-18 without a window: which events count, and what an answer is.
@MainActor @Suite struct ApprovalRuleTests {
    final class Sent { var answers: [ApprovalAnswer] = [] }

    private func asked(_ example: String = "review") async throws -> (ApprovalModel, Sent) {
        let sent = Sent(), model = ApprovalModel { _, answer in sent.answers.append(answer) }
        model.ask(try #require(SessionState.examples.first { $0.name == example }).state.question)
        return (model, sent)
    }

    private func event(pid: Int64 = 0, state: Int64 = 1, at time: Double) throws -> NSEvent {
        let e = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left))
        e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
        e.setIntegerValueField(.eventSourceStateID, value: state)
        e.timestamp = UInt64(time * 1e9)
        return try #require(NSEvent(cgEvent: e))
    }

    @Test func onlyHardwareAndOnlyAfterAMoment() async throws {
        let (model, _) = try await asked(), now = ProcessInfo.processInfo.systemUptime
        #expect(!model.accepts(try event(at: now + 9)), "it is not on the screen yet")
        model.appeared()
        #expect(!model.accepts(try event(at: now)), "made before it appeared, however late it arrives")
        #expect(!model.accepts(try event(at: now + ApprovalModel.deaf - 0.1)))
        #expect(model.accepts(try event(at: now + ApprovalModel.deaf + 0.1)))
        #expect(!model.accepts(try event(pid: 624, at: now + 9)))
        #expect(!model.accepts(try event(state: 0, at: now + 9)))
        #expect(model.hint.contains("came from a program"))
        model.ask(try #require(SessionState.examples.first { $0.name == "review, a payment" }).state.question)
        #expect(!model.accepts(try event(at: now + 9)), "another question starts again")
    }

    @Test func aQuestionIsAnsweredOnce() async throws {
        let (model, sent) = try await asked()
        model.answer(.approved(.click))
        model.answer(.approved(.click))
        #expect(sent.answers == [.approved(.click)])
    }

    /// Down and up on the same button, and the one key, pressed once.
    @Test func onlyAWholeClickAndTheExactKeyCount() async throws {
        let (model, sent) = try await asked(), panel = ApprovalPanel(model), button = PressArea.Area(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        button.area = PressArea(name: "", hint: "", model: model, reply: .approved(.click), isPressed: .constant(false))
        model.appeared()
        // Always a second after the question, however long the test took to get there.
        var later = ProcessInfo.processInfo.systemUptime + 1
        func mouse(_ x: Double) throws -> NSEvent {
            let e = try #require(try event(at: later).cgEvent)
            e.location = CGPoint(x: x, y: NSScreen.screens[0].frame.maxY - 5)
            return try #require(NSEvent(cgEvent: e))
        }
        func key(_ flags: CGEventFlags, again: Bool = false) throws -> NSEvent {
            let e = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true))
            e.flags = flags
            for (field, value) in [(CGEventField.eventSourceUnixProcessID, 0), (.eventSourceStateID, 1), (.keyboardEventAutorepeat, again ? 1 : 0)] { e.setIntegerValueField(field, value: Int64(value)) }
            e.timestamp = UInt64(later * 1e9)
            return try #require(NSEvent(cgEvent: e))
        }
        button.mouseUp(with: try mouse(5))
        button.mouseDown(with: try mouse(5))
        button.mouseUp(with: try mouse(50))
        for wrong in [try key([]), try key(.maskShift), try key([.maskCommand, .maskShift]), try key(.maskCommand, again: true)] { panel.sendEvent(wrong) }
        #expect(sent.answers == [])
        button.mouseDown(with: try mouse(5))
        button.mouseUp(with: try mouse(5))
        #expect(sent.answers == [.approved(.click)])
        model.ask(try #require(SessionState.examples.first { $0.name == "review" }).state.question)
        model.appeared()
        later = ProcessInfo.processInfo.systemUptime + 1
        panel.sendEvent(try key(.maskCommand))
        #expect(sent.answers.last == .approved(.keyboard) && sent.answers.count == 2)
    }

    @Test func touchIDCountsForItsOwnQuestionOnly() async throws {
        let (model, sent) = try await asked()
        var finish: CheckedContinuation<Bool, Never>?
        model.prove = { reason in
            #expect(reason.contains("Mail") && reason.contains("Click “Send”"))
            return await withCheckedContinuation { finish = $0 }
        }
        model.askForProof(remember: false)
        while finish == nil { await Task.yield() }
        model.ask(try #require(SessionState.examples.first { $0.name == "review, a payment" }).state.question)
        finish?.resume(returning: true)
        for _ in 0..<50 { await Task.yield() }
        #expect(sent.answers == [], "the question had changed")
        model.prove = { _ in false }
        model.askForProof(remember: false)
        for _ in 0..<50 { await Task.yield() }
        #expect(sent.answers == [] && model.hint.contains("Not confirmed"))
        model.prove = { _ in true }
        model.askForProof(remember: true)
        for _ in 0..<50 { await Task.yield() }
        #expect(sent.answers == [.approved(.touchID, remember: true)])
    }
}
