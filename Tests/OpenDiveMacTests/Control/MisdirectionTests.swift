import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// Changes the screen at a random moment during an action and asks the fixture where the events went.
extension Live { @Suite struct MisdirectionTests {
    struct Trial: Sendable {
        /// `window` is how long the action takes, so the change can come at any point of it.
        var name: String, change: String, window: Double
        /// A press takes a few milliseconds, so it begins a little later to have changes before and during it.
        var start = 0.0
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
        Trial(name: "press, row reused", change: "recycle", window: 25, start: 10, expected: "Item 2", action: { .click(.element(try edit($0))) }),
        Trial(name: "clicks, row reused", change: "recycle", window: 130, expected: "Item 2", action: { .click(.element(try edit($0)), count: 2) }),
        Trial(name: "press, disabled", change: "disable", window: 25, start: 10, action: press),
        Trial(name: "press, replaced", change: "swap", window: 25, start: 10, action: press),
        Trial(name: "press, relabelled", change: "relabel", window: 25, start: 10, action: press),
        Trial(name: "clicks, replaced", change: "swap", window: 130, action: clicks),
        Trial(name: "clicks, relabelled", change: "relabel", window: 130, action: clicks),
        Trial(name: "clicks, window moved", change: "move -160 0", window: 130, action: clicks),
        Trial(name: "clicks, covered", change: "cover", window: 130, action: clicks),
        Trial(name: "clicks at a point, covered", change: "cover", window: 130, action: { .click(.point(try $0.center("Target")), count: 2) }),
        Trial(name: "typing, focus swap", change: "front", window: 130, action: { _ in .type(String(repeating: "abcdefgh", count: 12)) }),
    ]

    @Test func nothingLandsOnTheWrongThing() async throws {
        let desktop = MacDesktop(), other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        var wrong: [String] = [], unseeable: [String] = [], refused: [String: Int] = [:], partly = 0, delivery: [Double] = []
        let count = runs(44, full: 220)
        for i in 0..<count {
            let trial = Self.trials[i % Self.trials.count]
            try await other.run("uncover")
            try await stage.run("reset")
            try await stage.run("pad")
            try await stage.settle(in: desktop)
            let s = try await desktop.observe(.elements), here = stage.mark, there = other.mark
            let p = try s.center("Target"), delay = Double.random(in: 0.1...trial.window)
            let (changes, change) = switch trial.change {
            case "cover": (other, "cover \(p.x - 70) \(p.y - 15) 140 30")
            case "front": (other, "front")
            default: (stage, trial.change)
            }
            let before = changes.mark, cover = other.app.processID
            // A window reaches the screen up to 22 ms after its app asked for it. Before that nobody can know.
            let covered = trial.change != "cover" ? nil : Task.detached { () -> UInt64 in
                while !Task.isCancelled, !WindowServer.windows().contains(where: { $0.processID == cover && $0.layer > 0 && $0.frame.contains(p) }), AXTree.live(at: p)?.processID != cover { usleep(300) }
                return uptime()
            }
            changes.send(change, after: delay)
            if trial.start > 0 { try await Task.sleep(for: .milliseconds(trial.start)) }
            var error: DriverError?
            do { try await desktop.perform(trial.action(s), in: s) } catch let e as DriverError { error = e }
            // The action may be over first, and a late change would spoil the next trial.
            try await changes.wait(for: change, since: before) { $0.kind == "did" }
            try await Task.sleep(for: .milliseconds(40))
            covered?.cancel()
            let visible = await covered?.value
            // Nothing arrived, or part of it did: the model must be told which.
            let acted = (stage.records("event", since: here) + other.records("event", since: there)).contains { ["down", "keyDown"].contains($0.words[1]) }
            switch error {
            case nil: break
            case .targetChanged? where !acted: refused[trial.name, default: 0] += 1
            case .partlyDone? where acted: refused[trial.name, default: 0] += 1; partly += 1
            default: Issue.record("\(trial.name): \(error!), although \(acted ? "something" : "nothing") arrived")
            }
            delivery += stage.records("event", since: here).filter { $0.words[1] == "down" }.map { (Double($0.at) - Double($0.words[0])!) / 1e6 }
            let misses = stage.records("pressed", since: here).filter { $0.text(0) != trial.expected }
                + other.records("event", since: there).filter { ["down", "keyDown", "scroll"].contains($0.words[1]) }
            guard let miss = misses.first else { continue }
            // How long the change had been there when the action was sent.
            let changed = (stage.records("did", since: here) + other.records("did", since: there)).first?.at ?? 0, seen = max(visible ?? 0, changed)
            let clicks = stage.records("event", since: here).filter { $0.words[1] == "down" }.compactMap { UInt64($0.words[0]) }
            let sent = miss.kind == "event" ? UInt64(miss.words[0])! : clicks.last { $0 < miss.at } ?? miss.at
            let age = (Double(sent) - Double(seen)) / 1e6
            let what = "\(trial.name): \(miss.words), sent \(age) ms after the change"
            if age > 5 { wrong.append(what) } else { unseeable.append(what) }
        }
        // macOS has no way to check and act in one step. What changes between our last look and the moment the
        // app handles the action cannot be seen, so it is counted on its own, with the size of that gap.
        try await stage.run("reset")
        try await stage.settle(in: desktop)
        let center = try await desktop.observe(.elements).center("Item 2")
        let label = try #require(AXTree.live(at: center)).handle.ref
        let looks = (0..<100).map { _ in let t = uptime(); _ = AXTree.live(label); return milliseconds(since: t) }
        print("METRIC misdirected=\(wrong.count) of \(count) \(wrong) refused=\(refused.sorted { $0.key < $1.key })")
        print("METRIC unseeable=\(unseeable.count) of \(count) \(unseeable) gap_ms look_p50=\(percentile(looks, 0.5)) look_p99=\(percentile(looks, 0.99)) delivery_p50=\(percentile(delivery, 0.5)) delivery_p99=\(percentile(delivery, 0.99))")
        #expect(wrong == [])
        #expect(partly > 0)
        // Otherwise the changes came too late to prove anything.
        #expect(isFullRun ? refused.count == Self.trials.count : refused.count >= Self.trials.count / 2)
    }

    /// The change is there before the action begins, so there is no luck in it.
    @Test(arguments: ["recycle", "disable", "relabel", "swap", "cover"]) func aChangeSinceTheLookIsRefused(_ change: String) async throws {
        let desktop = MacDesktop(), other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        for count in 1...2 { // a press and a real click
            try await other.run("uncover")
            try await stage.run("reset")
            try await stage.settle(in: desktop)
            let s = try await desktop.observe(.elements), id = try change == "recycle" ? Self.edit(s) : s.id("Target"), p = try s.center("Target")
            if change == "cover" { try await other.run("cover \(p.x - 70) \(p.y - 15) 140 30") } else { try await stage.run(change) }
            try await Task.sleep(for: .milliseconds(50))
            let mark = stage.mark
            do {
                try await desktop.perform(.click(.element(id), count: count), in: s)
                Issue.record("clicked \(count) times although: \(change)")
            } catch DriverError.targetChanged(let why) {
                // Once 143 refusals in a row said only that "something" was in the way, and nobody could tell what.
                if change == "cover" { #expect(why.contains("OpenDiveFixture, window at \(Int(p.x - 70)),\(Int(p.y - 15)) 140x30"), "\(why)") }
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(stage.records("pressed", since: mark).isEmpty && stage.records("event", since: mark).filter { $0.words[1] == "down" }.isEmpty)
            #expect(other.records("event").filter { $0.words[1] == "down" }.isEmpty)
        }
    }

    /// Both are text fields; only one of them had the focus when the decision was made.
    @Test func keysDoNotFollowTheFocus() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Plain")
        let s = try await desktop.observe(.elements)
        try await stage.run("focus Slow")
        for action in [Action.type("x"), .key(.delete)] {
            do {
                try await desktop.perform(action, in: s)
                Issue.record("\(action) went to another field")
            } catch DriverError.targetChanged {}
        }
        #expect(try await stage.value("Slow").shown == "")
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

    /// WebKit tells accessibility about a change some milliseconds after the page has made it. Until then nobody
    /// outside the page can know, so what counts is when the change could first be seen. How long that takes, and
    /// so how old a change can be that the driver misses, is printed.
    @Test func aSwappedPageElementIsNotPressed() async throws {
        let desktop = MacDesktop()
        var wrong: [Double] = [], unseeable: [Double] = [], late: [Double] = [], refused = 0, page: Stage?
        for i in 0..<runs(20, full: 100) {
            if i % 10 == 0 {
                page = try await Stage("web", in: desktop)
                try await page?.wait(for: "ready") { $0.kind == "web" }
            }
            guard let stage = page else { break }
            try await stage.run("reset")
            let s = try await desktop.sees("Target"), mark = stage.mark, center = try s.center("Target")
            let button = try #require(AXTree.live(at: center)).handle
            let seen = Task.detached { () -> UInt64 in
                while !Task.isCancelled, let now = AXTree.live(button.ref), now.label == "Target" { usleep(500) }
                return uptime()
            }
            stage.send("swap", after: .random(in: 0.1...(i % 2 == 0 ? 10 : 80)))
            do { try await desktop.perform(i % 2 == 0 ? Self.press(s) : .click(.point(center)), in: s) } catch is DriverError { refused += 1 }
            let swap = try await stage.wait(for: "the swap", since: mark) { $0.kind == "web" && $0.text(0) == "swapped" }
            try await Task.sleep(for: .milliseconds(60))
            seen.cancel()
            let visible = await seen.value
            late.append((Double(visible) - Double(swap.at)) / 1e6)
            guard let press = stage.records("web", since: mark).first(where: { $0.text(0) == "pressed Decoy" }) else { continue }
            // An event says when it was sent. A press does not, and passes through two processes before the page sees it.
            let sent = stage.records("event", since: mark).last { $0.words[1] == "down" && $0.at < press.at }.flatMap { UInt64($0.words[0]) }
            let missed = (Double(sent ?? press.at) - Double(visible)) / 1e6, age = (Double(press.at) - Double(swap.at)) / 1e6
            if missed > (sent == nil ? 15 : 5) { wrong.append(missed) } else { unseeable.append(age) }
        }
        print("METRIC web_misdirected=\(wrong) unseeable_ms=\(unseeable) refused=\(refused) seen_after_ms p50=\(percentile(late, 0.5)) p99=\(percentile(late, 0.99)) max=\(late.max() ?? 0)")
        #expect(wrong == [])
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
