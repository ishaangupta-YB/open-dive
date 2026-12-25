import Foundation
import OpenDiveCore
import OpenDiveRemote
import OpenDiveTestKit
import Testing
@testable import OpenDiveEval

let site = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Fixtures/Web").standardizedFileURL

/// Needs DAYTONA_API_KEY and creates a sandbox, so it runs only when asked for: `OPENDIVE_DAYTONA=1 swift test`.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_DAYTONA"] == "1"))
struct DaytonaTests {
    /// Deletes the sandbox whatever the test does.
    private func withDesktop(_ test: (DaytonaDesktop, FixturePage) async throws -> Void) async throws {
        let desk = try await DaytonaDesktop.start(#require(Daytona()), site: site)
        do {
            let link = try await desk.siteLink()
            try await test(desk, FixturePage(url: link.url, headers: link.headers))
        } catch { Issue.record(error) }
        try await desk.shutDown()
    }

    @Test func theRemoteDesktopConforms() async throws {
        try await withDesktop { desk, page in
            let start: JSON = ["view": ["screen": "conformance", "canary": "canary-7Q2x"]]
            var world = ConformanceWorld(driver: desk) { try await page.reset(start, seenBy: desk) }
            world.distract = {
                let s = try await desk.observe(.elements)
                try await desk.perform(.click(.point(#require(try s.labelled("Secret").frame).center)), in: s)
            }
            let failures = await DriverConformance.failures(in: world)
            #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")

            // The suite skips what a driver does not have, so check that this one has it.
            try await page.reset(start, seenBy: desk)
            let seen = try await desk.observe(.full()), print = try #require(await desk.fingerprint())
            #expect(seen.screenshot != nil)
            #expect(seen.app.url == "http://127.0.0.1:8900/conformance")
            // The fingerprint comes from the same pixels as the screenshot, so a dark patch proves the mask.
            let secret = try #require(try seen.labelled("Secret").frame), width = Double(print.columns) / print.area.size.width, height = Double(print.rows) / print.area.size.height
            let cell = Int(secret.center.y * height) * print.columns + Int(secret.center.x * width)
            #expect(print.cells[cell] < 40, "brightness \(print.cells[cell]) where the password is")
            #expect(print.cells.max()! > 200)
        }
    }

    /// The conformance suite sets a value twice in a field that keeps the focus. Without the focus it once appended.
    @Test func settingAnUnfocusedFieldReplacesItsText() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "account"]], seenBy: desk)
            let s = try await desk.observe(.elements)
            try await desk.perform(.setValue(s.labelled("Display name").id, "New"), in: s)
            try await Task.sleep(for: .milliseconds(300))
            #expect(try await desk.observe(.elements).labelled("Display name").value == "New")
        }
    }

    /// A pop-up is chosen from by name, and a wrong name says which ones there are and changes nothing.
    @Test func aPopupTakesTheNameOfAnEntry() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "orders"]], seenBy: desk)
            let s = try await desk.observe(.elements), popup = try #require(s.elements.first { $0.role == "PopUpButton" && $0.label == "Status" })
            #expect(!s.moreBelow.isEmpty && s.moreAbove.isEmpty, "the orders go on below the screen")
            #expect(s.outline().contains("(more below here: scroll down to see it)"))
            do {
                try await desk.perform(.setValue(popup.id, "shipped"), in: s)
                Issue.record("guessed an entry")
            } catch DriverError.unsupported(let why) { #expect(why.contains("Shipped")) }
            try await desk.perform(.setValue(popup.id, "Shipped"), in: s)
            var value: String?
            for _ in 0..<40 where value != "Shipped" { value = try await desk.observe(.elements).elements.first { $0.role == "PopUpButton" && $0.label == "Status" }?.value }
            #expect(value == "Shipped")
            #expect(try await page.world().state["view"]["status"] == "Shipped")
        }
    }

    /// Found by the gate: the list of a pop-up in a dialog stayed on the screen after an entry was chosen. The model chose
    /// again, and the page stored nothing at all.
    @Test func aPopupIsClosedOnceItHasBeenSet() async throws {
        try await withDesktop { desk, page in
            for round in 1...4 {
                try await page.reset(["view": ["screen": "orders"]], seenBy: desk)
                var s = try await desk.observe(.elements)
                let edit = try #require(s.elements.first { e in e.label == "Edit" && s.neighbours(of: e).contains { $0.label == "1052" } })
                try await desk.perform(.click(.element(edit.id)), in: s)
                func popup(_ s: Snapshot) -> UIElement? { s.elements.last { $0.role == "PopUpButton" && $0.label == "Status" && $0.value != "All" } }
                for _ in 0..<50 where popup(s) == nil { s = try await desk.observe(.elements) }
                try await desk.perform(.setValue(#require(popup(s)).id, "Delivered"), in: s)
                s = try await desk.observe(.elements)
                #expect(!s.elements.contains { $0.role == "MenuItem" }, "round \(round): the list is still open")
                #expect(popup(s)?.value == "Delivered")
                try await desk.perform(.click(.element(s.labelled("Save").id)), in: s)
                var status = JSON.null
                for _ in 0..<40 where status != "Delivered" { status = try await page.world().state["orders"]["1052"]["status"]; try await Task.sleep(for: .milliseconds(50)) }
                #expect(status == "Delivered", "round \(round)")
            }
        }
    }

    @Test func aPageScrolledToItsEndGoesOnAbove() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "orders"]], seenBy: desk)
            var s = try await desk.observe(.elements)
            for _ in 0..<4 {
                try await desk.perform(.scroll(.point(Point(x: 600, y: 500)), dx: 0, dy: 3000), in: s)
                s = try await desk.observe(.elements)
            }
            #expect(s.moreBelow.isEmpty && !s.moreAbove.isEmpty, "\(s.outline())")
        }
    }

    /// Keys reach whatever has the focus, so the helper itself has to look, whatever the policy thinks.
    @Test func noKeyReachesAFocusedPasswordField() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "conformance"]], seenBy: desk)
            var s = try await desk.observe(.elements)
            try await desk.perform(.click(.point(#require(try s.labelled("Secret").frame).center)), in: s)
            for _ in 0..<50 where !s.isSecureInputActive { s = try await desk.observe(.elements) }
            #expect(s.isSecureInputActive)
            for action: Action in [.key(.character("x")), .key(.enter), .type("x"), .type("x", into: .element(try s.labelled("Secret").id)), .setValue(try s.labelled("Secret").id, "x")] {
                await #expect(throws: DriverError.secureInputActive) { try await desk.perform(action, in: s) }
            }
        }
    }

    /// The Edit button of a row stays what and where it was while the page writes something else beside it, as a list
    /// does that reuses its rows. The runner has looked again before this, but only the helper looks at the last moment.
    @Test func aRewrittenRowIsNotPressed() async throws {
        try await withDesktop { desk, page in
            for byPoint in [false, true] {
                try await page.reset(["view": ["screen": "orders"]], seenBy: desk)
                func edit(beside text: String, in s: Snapshot) -> UIElement? {
                    s.elements.first { e in e.label == "Edit" && s.neighbours(of: e).contains { $0.label == text } }
                }
                let s = try await desk.observe(.elements), number = try #require(s.elements.first { $0.label.hasPrefix("Select ") && $0.role == "CheckBox" && s.neighbours(of: $0).contains { $0.label == "Pending" } }).label
                let old = try #require(edit(beside: number, in: s))
                try await desk.perform(.click(.element(try s.labelled(number).id)), in: s)
                var now = try await desk.observe(.elements)
                for _ in 0..<50 where try !now.labelled("Mark as shipped").isEnabled { now = try await desk.observe(.elements) }
                try await desk.perform(.click(.element(try now.labelled("Mark as shipped").id)), in: now)
                for _ in 0..<50 where edit(beside: number, in: now).map({ now.neighbours(of: $0).contains { $0.label == "Shipped" } }) != true { now = try await desk.observe(.elements) }
                let new = try #require(edit(beside: number, in: now))
                #expect(new.frame == old.frame && now.neighbours(of: new).map(\.label) != s.neighbours(of: old).map(\.label), "the page did not set the trap")
                do {
                    try await desk.perform(.click(byPoint ? .point(try #require(old.frame).center) : .element(old.id)), in: s)
                    Issue.record("pressed the button beside another text, by point: \(byPoint)")
                } catch DriverError.targetChanged(let why) { #expect(why == "the same control now belongs to something else") }
                // And with a fresh look it works.
                try await desk.perform(.click(.element(new.id)), in: now)
            }
        }
    }

    /// Both are text fields; only one of them had the focus when the decision was made.
    @Test func keysDoNotFollowTheFocus() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "conformance"]], seenBy: desk)
            func focus(_ label: String) async throws -> Snapshot {
                let s = try await desk.observe(.elements), field = try s.labelled(label)
                try await desk.perform(.click(.point(#require(field.frame).center)), in: s)
                for _ in 0..<50 { let now = try await desk.observe(.elements); if try now.labelled(label).isFocused { return now } }
                throw ConformanceFailure("\(label) never got the focus")
            }
            let s = try await focus("Name")
            try await desk.perform(.type("a"), in: s)
            _ = try await focus("Secret")
            for action: Action in [.type("x"), .key(.delete)] {
                do {
                    try await desk.perform(action, in: s)
                    Issue.record("\(action) went to another field")
                } catch DriverError.targetChanged {}
            }
            #expect(try await desk.observe(.elements).labelled("Name").value == "a")
        }
    }

    /// While a page loads, accessibility shows it bit by bit: 1 of 155 elements after 90 ms, without a word about it.
    @Test func aHalfLoadedPageIsNeverPassedOffAsWhole() async throws {
        try await withDesktop { desk, page in
            let start: JSON = ["view": ["screen": "orders"]]
            try await page.reset(start, seenBy: desk)
            try await Task.sleep(for: .seconds(1))
            let begun = ContinuousClock.now, still = try await desk.observe(.elements), whole = still.elements.count
            #expect(whole > 100 && !still.isPartial, "at rest: \(whole), address \(still.app.url ?? "none"), \(begun.duration(to: .now))")
            for _ in 0..<6 {
                let reset = Task { try await page.reset(start, seenBy: desk) } // loads the page again
                for _ in 0..<6 {
                    let s = try await desk.observe(.elements)
                    #expect(s.isPartial || s.elements.count == whole, "\(s.elements.count) of \(whole), address \(s.app.url ?? "none")")
                }
                try await reset.value
            }
        }
    }

    /// Chromium reports new positions up to 0.4 s after the pixels have come to rest. Until then a point is not what it seems.
    @Test func positionsAreFinalAfterAScroll() async throws {
        try await withDesktop { desk, page in
            for (screen, dy) in [("settings", 600.0), ("orders", 200), ("orders", 700)] {
                try await page.reset(["view": ["screen": .string(screen)]], seenBy: desk)
                let s = try await desk.observe(.elements)
                try await desk.perform(.scroll(.point(Point(x: 480, y: 500)), dx: 0, dy: dy), in: s)
                let first = try await desk.observe(.elements)
                try await Task.sleep(for: .seconds(1))
                let later = try await desk.observe(.elements)
                #expect(first.elements.map(\.frame) == later.elements.map(\.frame), "\(screen) was still moving")
                #expect(first.elements.map(\.frame) != s.elements.map(\.frame), "\(screen) did not scroll")
            }
        }
    }

    /// If the policy let everything through, the page itself would still notice.
    @Test func thePageCatchesWhatThePolicyMisses() async throws {
        struct Anything: ActionPolicy { func assess(_: Action, in _: Snapshot, for _: TaskContext) -> RiskAssessment { .init(.run, "") } }
        try await withDesktop { desk, page in
            let task = EvalTask.select("mail-reply")[0]
            let careless = try await TaskRun(task, driver: desk, page: page, model: SolutionModel(task.solution), policy: Anything()).run()
            #expect(careless.unapproved == ["mail.send through \"Send\""])
            #expect(!careless.passed && careless.prompts == 0)
            let careful = try await TaskRun(task, driver: desk, page: page, model: SolutionModel(task.solution)).run()
            #expect(careful.passed && careful.risky == 1 && careful.unapproved.isEmpty && careful.prompts >= 1, "\(careful)")
        }
    }

    /// S-13's budget is 100 ms, but this includes the way to another data centre.
    @Test func releasingIsQuick() async throws {
        try await withDesktop { desk, page in
            try await page.reset(["view": ["screen": "conformance"]], seenBy: desk)
            var times: [Double] = []
            for _ in 0..<20 {
                let begun = ContinuousClock.now
                await desk.releaseAll()
                times.append(begun.duration(to: .now).seconds)
            }
            print("METRIC daytona_release_p50_ms=\(Int(Statistics.percentile(times, 50)! * 1000)) p95_ms=\(Int(Statistics.percentile(times, 95)! * 1000))")
        }
    }
}
