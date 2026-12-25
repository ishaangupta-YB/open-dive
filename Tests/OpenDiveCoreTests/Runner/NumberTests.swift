import Foundation
import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

/// Found on a real Mac: a number from the screen before was another file's by then, and that file was moved.
@Suite struct NumberTests {
    private func rows(_ names: [String], from y: Double = 0) -> [FakeDesktop.Item] {
        names.enumerated().flatMap { i, name in [
            FakeDesktop.Item("StaticText", name, frame: Rect(x: 0, y: y + Double(i) * 30, width: 80, height: 30)),
            FakeDesktop.Item("Button", "Edit", frame: Rect(x: 100, y: y + Double(i) * 30, width: 40, height: 30)),
        ] }
    }

    private func numbered(_ screens: [[FakeDesktop.Item]]) async throws -> [Snapshot] {
        let desk = FakeDesktop()
        var last: Snapshot?, next = 0, all: [Snapshot] = []
        for items in screens {
            await desk.configure { $0.items = items }
            var s = try await desk.observe(.elements)
            s.takeNumbers(from: last, next: &next)
            last = s
            all.append(s)
        }
        return all
    }
    private func number(of label: String, _ s: Snapshot) -> Int? { s.elements.first { $0.label == label }.map(s.number) }
    private func edit(beside name: String, _ s: Snapshot) -> Int? { s.elements.first { e in e.label == "Edit" && s.neighbours(of: e).contains { $0.label == name } }.map(s.number) }

    @Test func aNumberStaysWithItsElementOrGoes() async throws {
        let s = try await numbered([rows(["a", "b", "c", "d"]), rows(["b", "c", "d", "e"]), rows(["d", "a"])])
        for name in ["b", "c", "d"] {
            #expect(number(of: name, s[1]) == number(of: name, s[0]))
            #expect(edit(beside: name, s[1]) == edit(beside: name, s[0]), "the button in the row of \(name)")
        }
        #expect(edit(beside: "d", s[2]) == edit(beside: "d", s[0]))
        let used = Set(s[0].numbers.values).union(s[1].numbers.values)
        let back = [try #require(number(of: "a", s[2])), try #require(edit(beside: "a", s[2]))]
        #expect(used.isDisjoint(with: back), "gone for one screen, so nobody knows whether it is the same")
        for screen in s { #expect(Set(screen.numbers.values).count == screen.elements.count) }
        #expect(s[1].outline().contains("e\(number(of: "d", s[1])!) StaticText \"d\""))
        #expect(s[1].element(numbered: number(of: "a", s[0])!) == nil, "an old number names nothing")
    }

    /// Nothing tells these apart but the place, and once they have all moved, not even that.
    @Test func lookAlikesAreNotGuessed() async throws {
        let one: (Double) -> [FakeDesktop.Item] = { y in (0..<3).map { .init("Button", "Open", frame: Rect(x: 0, y: y + Double($0) * 40, width: 40, height: 20)) } }
        let s = try await numbered([one(0), one(0), one(7)])
        #expect(s[1].numbers == s[0].numbers)
        #expect(Set(s[2].numbers.values).isDisjoint(with: s[0].numbers.values))
    }

    /// The box that names the chosen cell of a sheet is called what it holds.
    @Test func aBoxNamedAfterItsContentIsStillThatBox() async {
        let spot = Rect<ScreenSpace>(x: 0, y: 0, width: 80, height: 20)
        let desk = FakeDesktop(items: [.init("ComboBox", "C7", value: "C7", frame: spot)])
        await desk.before(observation: 3) { $0.items = [.init("ComboBox", "A1:B5", value: "A1:B5", frame: spot)] }
        let model = ScriptedModel([{ h in
            guard case .element(let id) = h.find("C7") else { return [] }
            return [.action(.setValue(id, "A1:B5")), .finished(summary: "ok")]
        }])
        #expect(await TaskRunnerTests.runner(desk, model).run("choose A1 to B5") == .completed("ok"))
    }

    @Test func aScrollThatSkipsRowsIsSaid() async throws {
        func screen(_ first: Int) -> [FakeDesktop.Item] {
            [.init("StaticText", "Orders", frame: Rect(x: 0, y: -40, width: 80, height: 20))] + rows((first..<first + 5).map { "order \($0)" })
        }
        for (next, isSkipped) in [(4, false), (5, false), (6, true), (20, true), (1, false)] {
            let after = screen(next)
            let desk = FakeDesktop(items: screen(1))
            await desk.configure { $0.moreBelow = [10] }
            await desk.when(scroll: { $0.items = after })
            let model = ScriptedModel([{ _ in [.action(.scroll(.point(Point(x: 10, y: 10)), dx: 0, dy: 800))] }, { _ in [.finished(summary: "ok")] }])
            _ = await TaskRunnerTests.runner(desk, model).run("find the highest")
            let isSaid = model.calls.last?.contains { if case .note(let s) = $0 { s.contains("too far") } else { false } } ?? false
            #expect(isSaid == isSkipped, "from 1 to \(next)")
        }
    }

    @Test func anotherWindowStartsAnew() async throws {
        let desk = FakeDesktop(items: rows(["a"]))
        var next = 0, first = try await desk.observe(.elements)
        first.takeNumbers(from: nil, next: &next)
        await desk.configure { $0.app.windowTitle = "Other" }
        var second = try await desk.observe(.elements)
        second.takeNumbers(from: first, next: &next)
        #expect(Set(second.numbers.values).isDisjoint(with: first.numbers.values))
    }

    /// The real app ended in its first task: perception had left out texts that nobody can see, and what came after them had an
    /// index beyond the end. The policy looked up parents by the same index, and found others.
    @Test func whatIsLeftOutLeavesNoHoles() async throws {
        func e(_ i: Int, _ role: String, _ label: String, in parent: Int? = nil) -> UIElement { UIElement(id: ElementID(generation: 4, index: i), parent: parent, role: role, label: label) }
        let all = [e(0, "StaticText", "ghost"), e(1, "WebArea", "Page"), e(2, "StaticText", "ghost", in: 1), e(3, "Button", "Pay", in: 2), e(4, "Button", "Help")]
        let (left, kept) = all.leavingOut { $0.label == "ghost" }
        #expect(left.map(\.label) == ["Page", "Pay", "Help"] && kept == [1, 3, 4])
        #expect(left.map(\.id.index) == [0, 1, 2] && left.map(\.parent) == [nil, 0, nil] && left.isNumberedByPlace && !Array(all.dropFirst()).isNumberedByPlace)
        var s = Snapshot(generation: 4, app: AppInfo(bundleID: "a", name: "A"), elements: Array(all.dropFirst(2))), next = 0
        s.takeNumbers(from: nil, next: &next) // a driver that gets this wrong must not end the app
        #expect(Set(s.numbers.values).count == 3)
    }

    @Test func aFullPageIsNumberedInNoTime() async throws {
        let page = rows((0..<200).map { "row \($0)" }), s = try await numbered([page, page])
        var again = s[1], next = 1000
        let time = ContinuousClock().measure { again.takeNumbers(from: s[0], next: &next) }
        #expect(again.numbers == s[0].numbers && time < .milliseconds(200), "\(time)")
    }

    /// A list that is still settling after a drop: the file is missing from one reading.
    @Test func whatIsMissingForAMomentIsLookedForAgain() async {
        let desk = FakeDesktop(items: rows(["a"]))
        await desk.before(observation: 2) { $0.items = [] }
        await desk.before(observation: 3) { [items = rows(["a"])] in $0.items = items }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Edit")))] }, { _ in [.finished(summary: "")] }])
        var limits = RunLimits()
        (limits.settle, limits.rest) = (.milliseconds(10), .milliseconds(150))
        _ = await TaskRunnerTests.runner(desk, model, limits: limits).run("edit a")
        #expect(await desk.performed.count == 1)
    }
}
