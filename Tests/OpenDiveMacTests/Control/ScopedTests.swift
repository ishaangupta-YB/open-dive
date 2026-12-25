import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

/// Scoped access cannot be granted on a hosted machine, so the driver is told it has it. A tap on the
/// session then proves that it keeps to what works there.
extension Live { @Suite struct ScopedTests {
    @Test func scopedModeNeverPostsToTheSession() async throws {
        let scoped = MacDesktop(access: { .scoped }), tap = try EventRecorder()
        defer { tap.stop() }
        do {
            let stage = try await Stage("controls", in: scoped)
            #expect(try await scoped.attempt { .click(.element(try $0.id("Target"))) } == nil)
            #expect(try await scoped.attempt { .click(.point(try $0.center("Bystander"))) } == nil)
            let page = try await scoped.observe(.elements)
            try await scoped.perform(.scroll(.element(page.id("Page")), dx: 0, dy: 600), in: page)
            try await stage.run("done")
            #expect(stage.records("pressed").map { $0.words } == [["Target"], ["Bystander"]])
            // Pages scroll with an animation.
            var y = 0
            for _ in 0..<40 {
                let now = Int(stage.records("scrolled").last?.words[1] ?? "") ?? 0
                if now > 0, now == y { break }
                y = now
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect((300...700).contains(y), "\(y)") // four pages of 160 points, which overlap
            let refused: [@Sendable (Snapshot) throws -> Action] = [
                { .click(.element(try $0.id("Pad"))) }, { .click(.element(try $0.id("Target")), count: 2) }, { .hover(.element(try $0.id("Pad"))) },
                { .drag(from: .element(try $0.id("Parcel")), to: .element(try $0.id("Shelf"))) },
            ]
            for (i, action) in refused.enumerated() {
                guard case .unsupported? = try await scoped.attempt(action) else { Issue.record("\(i) was not refused"); continue }
            }
            try await stage.run("pad")
            #expect(try await scoped.attempt { _ in .type("keys") } == nil)
            try await stage.run("done")
            #expect(stage.records("padKey").map { $0.text(0) }.joined() == "keys")
        }
        do {
            let stage = try await Stage("fields", in: scoped)
            try await stage.run("clear Plain")
            let form = try await scoped.observe(.elements)
            try await scoped.perform(.click(.element(form.id("Masked"))), in: form)
            #expect(try await scoped.attempt { .type("123", into: .element(try $0.id("Masked"))) } == nil)
            #expect(try await scoped.attempt { _ in .key(.character("a"), modifiers: .command) } == nil)
            #expect(try await scoped.attempt { _ in .key(.delete) } == nil)
            // At once, and in another field: it must not overtake the keys.
            #expect(try await scoped.attempt { .setValue(try $0.id("Plain"), "set") } == nil)
            let masked = try await stage.settled("Masked", at: "")
            #expect(masked == "", "\(masked)")
            #expect(try await stage.settled("Plain", at: "set") == "set")
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(tap.own.isEmpty, "\(tap.own.count) events were posted to the session")

        // The same tap does see full mode.
        let full = MacDesktop()
        let stage = try await Stage("controls", in: full)
        #expect(try await full.attempt { .click(.element(try $0.id("Pad"))) } == nil)
        try await stage.run("done")
        #expect(tap.own.count >= 3)
    }

    @Test func scopedModeWorksBehindThePersonsBack() async throws {
        let scoped = MacDesktop(access: { .scoped }), stage = try await Stage("controls", in: scoped)
        let s = try await scoped.observe(.elements)
        let other = try await Stage("other", in: MacDesktop()) // the person moves on; not `scoped`, whose snapshots would expire
        Hardware.move(to: CGPoint(x: 7, y: 300))
        try await Task.sleep(for: .milliseconds(50))
        try await scoped.perform(.click(.element(s.id("Target"))), in: s)
        try await stage.wait(for: "the press") { $0.kind == "pressed" }
        #expect(Perception.front()?.processID == other.app.processID)
        #expect(Hardware.pointer == CGPoint(x: 7, y: 300))
        // With full access the same plan is out of date.
        let full = MacDesktop()
        await #expect(throws: DriverError.self) { try await full.perform(.type("x"), in: s) }
    }

    @Test func scopedModeInstallsNoTap() async throws {
        func ourTaps() -> Int {
            var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: 256), count: UInt32 = 0
            CGGetEventTapList(256, &taps, &count)
            return taps.prefix(Int(count)).filter { $0.tappingProcess == getpid() }.count
        }
        let before = ourTaps()
        for access in ControlAccess.allCases where access != .full {
            let monitor = TakeoverMonitor(look: { var s = Surroundings.now(); s.access = access; return s }, onSignal: { _ in })
            #expect(monitor.start() == (access != .none))
            try await Task.sleep(for: .milliseconds(50))
            #expect(ourTaps() == before)
            monitor.stop()
        }
        let monitor = TakeoverMonitor { _ in }
        #expect(monitor.start())
        #expect(ourTaps() == before + 1)
        monitor.stop()
        for _ in 0..<50 where ourTaps() != before { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ourTaps() == before)
    }

    @Test func withoutAccessNothingIsAttempted() async throws {
        let desktop = MacDesktop(access: { .none })
        await #expect(throws: DriverError.permissionLost("Accessibility")) {
            try await desktop.perform(.key(.escape), in: Snapshot(generation: 1, app: AppInfo(bundleID: "x", name: "X"), elements: []))
        }
    }
}
}

@Suite struct AccessErrorTests {
    @Test func theAppThatIsNotAllowedIsNamed() throws {
        let app = AppInfo(bundleID: "com.example.notes", name: "Notes")
        #expect(throws: DriverError.appNotAllowed("Notes")) { try TargetCheck.refuse(.apiDisabled, app) }
        #expect(throws: DriverError.self) { try TargetCheck.refuse(.invalidUIElement, app) }
        try TargetCheck.refuse(.cannotComplete, app) // may have worked
        try TargetCheck.refuse(.success, app)
    }
}
