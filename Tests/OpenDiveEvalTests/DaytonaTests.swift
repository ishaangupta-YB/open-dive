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
            let failures = await DriverConformance.failures(in: ConformanceWorld(driver: desk) { try await page.reset(start, seenBy: desk) })
            #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")

            // The suite skips what a driver does not have, so check that this one has it.
            try await page.reset(start, seenBy: desk)
            let seen = try await desk.observe(.full()), print = try #require(await desk.fingerprint())
            #expect(seen.screenshot != nil)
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
