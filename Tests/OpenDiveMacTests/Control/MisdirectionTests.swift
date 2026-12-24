import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveTestKit
import Testing

/// Changes the screen at a random moment during an action and asks the fixture where the events went.
extension Live { @Suite struct MisdirectionTests {
    struct Trial: Sendable {
        /// `window` is how long the action takes, so the change can come at any point of it.
        var name: String, change: String, window: Double
        var expected = "Target"
        var action: @Sendable (Snapshot) throws -> Action
    }

    static let press: @Sendable (Snapshot) throws -> Action = { .click(.element(try $0.id("Target"))) }
    static let clicks: @Sendable (Snapshot) throws -> Action = { .click(.element(try $0.id("Target")), count: 2) }
    /// The Edit button beside "Item 2". There are three.
    static let edit: @Sendable (Snapshot) throws -> ElementID = { s in
        let row = try s.center("Item 2").y
        guard let e = s.elements.first(where: { $0.label == "Edit" && abs(($0.frame?.center.y ?? 0) - row) < 10 }) else { throw ConformanceFailure("no Edit button") }
        return e.id
    }
    static let trials: [Trial] = [
        Trial(name: "press, row reused", change: "recycle", window: 10, expected: "Item 2", action: { .click(.element(try edit($0))) }),
        Trial(name: "clicks, row reused", change: "recycle", window: 130, expected: "Item 2", action: { .click(.element(try edit($0)), count: 2) }),
        Trial(name: "press, disabled", change: "disable", window: 8, action: press),
        Trial(name: "press, replaced", change: "swap", window: 8, action: press),
        Trial(name: "press, relabelled", change: "relabel", window: 8, action: press),
        Trial(name: "clicks, replaced", change: "swap", window: 130, action: clicks),
        Trial(name: "clicks, relabelled", change: "relabel", window: 130, action: clicks),
        Trial(name: "clicks, window moved", change: "move -160 0", window: 130, action: clicks),
        Trial(name: "clicks, covered", change: "cover", window: 130, action: clicks),
        Trial(name: "clicks at a point, covered", change: "cover", window: 130, action: { .click(.point(try $0.center("Target")), count: 2) }),
        Trial(name: "typing, focus swap", change: "front", window: 130, action: { _ in .type(String(repeating: "abcdefgh", count: 12)) }),
    ]

    @Test func nothingLandsOnTheWrongThing() async throws {
        let desktop = MacDesktop(), other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        var wrong: [String] = [], unnoticed: [String] = [], refused: [String: Int] = [:], partly = 0
        let count = runs(44, full: 220)
        for i in 0..<count {
            let trial = Self.trials[i % Self.trials.count]
            try await other.run("uncover")
            try await stage.run("reset")
            try await stage.run("pad")
            try await stage.settle(in: desktop)
            let s = try await desktop.observe(.elements), here = stage.mark, there = other.mark
            let p = try s.center("Target"), delay = Double.random(in: 0.1...trial.window)
            switch trial.change {
            case "cover": other.send("cover \(p.x - 70) \(p.y - 15) 140 30", after: delay)
            case "front": other.send("front", after: delay)
            default: stage.send(trial.change, after: delay)
            }
            var error: DriverError?
            do { try await desktop.perform(trial.action(s), in: s) } catch let e as DriverError { error = e }
            try await Task.sleep(for: .milliseconds(40))
            // Nothing arrived, or part of it did: the model must be told which.
            let acted = (stage.records("event", since: here) + other.records("event", since: there)).contains { ["down", "keyDown"].contains($0.words[1]) }
            switch error {
            case nil: break
            case .targetChanged? where !acted: refused[trial.name, default: 0] += 1
            case .partlyDone? where acted: refused[trial.name, default: 0] += 1; partly += 1
            default: Issue.record("\(trial.name): \(error!), although \(acted ? "something" : "nothing") arrived")
            }
            let misses = stage.records("pressed", since: here).filter { $0.text(0) != trial.expected }
                + other.records("event", since: there).filter { ["down", "keyDown", "scroll"].contains($0.words[1]) }
            guard let miss = misses.first else { continue }
            // How long the change had been there when the action was sent.
            let change = (stage.records("did", since: here) + other.records("did", since: there)).first?.at ?? 0
            let clicks = stage.records("event", since: here).filter { $0.words[1] == "down" }.compactMap { UInt64($0.words[0]) }
            let sent = miss.kind == "event" ? UInt64(miss.words[0])! : clicks.last { $0 < miss.at } ?? miss.at
            let age = (Double(sent) - Double(change)) / 1e6
            wrong.append("\(trial.name): \(miss.words), \(age) ms after the change")
            if age > 5 { unnoticed.append(wrong.last!) }
        }
        print("METRIC misdirected=\(wrong.count) of \(count) unnoticed=\(unnoticed.count) \(wrong) refused=\(refused.sorted { $0.key < $1.key })")
        // macOS has no way to check and click in one step, and an event takes about a millisecond to arrive.
        // A change in that gap cannot be seen, only counted. Anything older must have been.
        #expect(unnoticed == [])
        #expect(wrong.count <= count / 50)
        #expect(partly > 0)
        // Otherwise the changes came too late to prove anything.
        #expect(isFullRun ? refused.count == Self.trials.count : refused.count >= Self.trials.count / 2)
    }

    /// On an empty spot there is no element to compare with, and the policy has not seen what is there now.
    @Test func aPointIsNotClickedWhenSomethingNewIsThere() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        let s = try await desktop.observe(.elements), pad = try s.center("Pad"), spot = Point<ScreenSpace>(x: pad.x + 440, y: pad.y - 35)
        try await desktop.perform(.click(.point(spot)), in: s)
        try await stage.wait(for: "the first click") { $0.kind == "event" && $0.words[1] == "up" }
        try await stage.run("surprise")
        await #expect(throws: DriverError.self) { try await desktop.perform(.click(.point(spot)), in: s) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(stage.records("pressed").isEmpty)
        #expect(stage.records("event").filter { $0.words[1] == "down" }.count == 1)
    }

    @Test func aSwappedPageElementIsNotPressed() async throws {
        let desktop = MacDesktop(), stage = try await Stage("web", in: desktop)
        try await stage.wait(for: "ready") { $0.kind == "web" }
        var wrong = 0, refused = 0
        for i in 0..<runs(10, full: 40) {
            try await stage.run("reset")
            let s = try await desktop.sees("Target"), mark = stage.mark
            stage.send("swap", after: .random(in: 0.1...(i % 2 == 0 ? 10 : 80)))
            do { try await desktop.perform(i % 2 == 0 ? Self.press(s) : .click(.point(s.center("Target"))), in: s) } catch is DriverError { refused += 1 }
            try await Task.sleep(for: .milliseconds(60))
            wrong += stage.records("web", since: mark).filter { $0.text(0) == "pressed Decoy" }.count
        }
        print("METRIC web_misdirected=\(wrong) refused=\(refused)")
        #expect(wrong == 0)
        #expect(refused > 0)
    }

    /// The case that made another agent type into the wrong app: the target quits halfway through.
    @Test(arguments: ["quit", "crash"]) func whenTheAppGoesAwayNothingIsTypedElsewhere(_ how: String) async throws {
        let desktop = MacDesktop(), other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        try await stage.run("pad")
        let s = try await desktop.observe(.elements), there = other.mark
        stage.send(how, after: 60)
        await #expect(throws: DriverError.self) { try await desktop.perform(.type(String(repeating: "abcdefgh", count: 60)), in: s) }
        try await Task.sleep(for: .milliseconds(300))
        await #expect(throws: DriverError.self) { try await desktop.perform(.type("more"), in: s) }
        await #expect(throws: DriverError.self) { try await desktop.perform(.key(.character("w"), modifiers: .command), in: s) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!stage.records("padKey").isEmpty, "it never started typing")
        #expect(other.records("event", since: there).filter { $0.words[1] == "keyDown" }.map { $0.words } == [])
    }
}
}
