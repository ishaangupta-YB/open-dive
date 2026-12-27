import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

extension Live { @Suite struct MacDesktopTests {
    static func openEditor() async throws -> NSRunningApplication {
        let file = FileManager.default.temporaryDirectory.appending(path: "opendive-\(UUID().uuidString).txt")
        try "".write(to: file, atomically: true, encoding: .utf8)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        try await waitUntilGone("TextEdit") // from the test before
        let app = try await NSWorkspace.shared.open([file], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: config)
        let desktop = MacDesktop()
        for _ in 0..<100 {
            if let s = try? await desktop.observe(.elements), s.app.bundleID == "com.apple.TextEdit", s.elements.contains(where: { $0.role == "TextArea" }) { return app }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("TextEdit never became ready")
        return app
    }

    static func runner(_ desktop: MacDesktop, _ turns: [ScriptedModel.Turn]) -> TaskRunner {
        TaskRunner(driver: desktop, model: ScriptedModel(turns), policy: StandardPolicy(ownBundleID: Brand.bundleID), approver: FakeApprover { _ in false })
    }

    @Test func theDriverConforms() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        let desktop = MacDesktop()
        let world = ConformanceWorld(driver: desktop) { try await fixture.start("conformance", in: desktop) }
        let failures = await DriverConformance.failures(in: world)
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }

    @Test func permissionsAreFull() {
        #expect(Permissions.accessibility == .full)
        #expect(Permissions.screenRecording)
    }

    @Test func wholeLoopEditsARealDocument() async throws {
        let app = try await Self.openEditor()
        defer { app.forceTerminate() }
        // Thrown and not unwrapped: a crash ends the process, and with it every test after this one.
        struct NoTextArea: Error { var screen: String }
        let body: @Sendable ([HistoryItem]) throws -> Target = { h in
            guard let e = h.lastSnapshot.elements.first(where: { $0.role == "TextArea" }) else { throw NoTextArea(screen: h.lastSnapshot.outline()) }
            return .element(e.id)
        }
        let desktop = MacDesktop()
        let result = await Self.runner(desktop, [
            { h in try [.action(.type("Héllo ✈️ 你好\nline two", into: body(h)))] },
            { h in [.action(.key(.character("a"), modifiers: .command)), .action(.key(.delete))] },
            { h in
                guard case .element(let id) = try body(h) else { return [] }
                return [.action(.setValue(id, "final")), .finished(summary: "edited")]
            },
        ]).run("edit the document")
        #expect(result == .completed("edited"), "\(result)")
        let end = try await desktop.observe(.elements)
        #expect(end.elements.first { $0.role == "TextArea" }?.value == "final")
    }

    @Test func screenshotMatchesTheElementCoordinates() async throws {
        let app = try await Self.openEditor()
        defer { app.forceTerminate() }
        let snapshot = try await Perception(excluded: []).pictured()
        let shot = try #require(snapshot.screenshot)
        let area = try #require(snapshot.elements.first { $0.role == "TextArea" }?.frame)
        let image = try #require(NSBitmapImageRep(data: shot.data))
        #expect(Double(image.pixelsWide) == shot.viewport.image.width && Double(image.pixelsHigh) == shot.viewport.image.height)
        // An empty document is one flat colour, so the element's centre must match a point well inside it.
        let a = shot.viewport.toImage(area.center), b = shot.viewport.toImage(Point(x: area.center.x + 40, y: area.center.y + 20))
        let ca = try #require(image.colorAt(x: Int(a.x), y: Int(a.y))), cb = try #require(image.colorAt(x: Int(b.x), y: Int(b.y)))
        #expect(abs(ca.brightnessComponent - cb.brightnessComponent) < 0.05)
        #expect(shot.viewport.screen.contains(area.center))
    }

    @Test func stopInterruptsRealTyping() async throws {
        let app = try await Self.openEditor()
        defer { app.forceTerminate() }
        let desktop = MacDesktop()
        let (typing, started) = AsyncStream.makeStream(of: Void.self)
        let model = ScriptedModel([{ h in
            [.action(.type(String(repeating: "abcdefghij", count: 2000), into: .element(h.lastSnapshot.elements.first { $0.role == "TextArea" }!.id)))]
        }])
        let runner = TaskRunner(driver: desktop, model: model, policy: StandardPolicy(ownBundleID: Brand.bundleID), approver: FakeApprover { _ in false }) {
            if case .acting = $0 { started.yield() }
        }
        let run = Task { await runner.run("type a lot") }
        for await _ in typing { break }
        try await Task.sleep(for: .milliseconds(400))
        let start = ContinuousClock.now
        await runner.stop()
        let took = (ContinuousClock.now - start) / .milliseconds(1)
        #expect(await run.value == .stopped)
        func length() async throws -> Int { try await desktop.observe(.elements).elements.first { $0.role == "TextArea" }?.value?.count ?? 0 }
        let atStop = try await length()
        try await Task.sleep(for: .milliseconds(1500))
        let final = try await length()
        print("METRIC stop_ms=\(took) chars_at_stop=\(atStop) chars_final=\(final)")
        #expect(took < 50)
        #expect(atStop > 0)
        #expect(final - atStop <= 32, "characters kept arriving after stop")
    }

    @Test func takeoverIgnoresUsAndCatchesOthers() async throws {
        let (signals, out) = AsyncStream.makeStream(of: TakeoverDetector.Signal.self)
        let monitor = TakeoverMonitor { out.yield($0) }
        try #require(monitor.start())
        defer { monitor.stop() }
        try await Task.sleep(for: .milliseconds(200))
        let app = try await Self.openEditor()
        defer { app.forceTerminate() }
        let desktop = MacDesktop(), s = try await desktop.observe(.elements)
        try await desktop.perform(.type("mine", into: .element(s.elements.first { $0.role == "TextArea" }!.id)), in: s)
        try await Task.sleep(for: .milliseconds(200))
        // An untagged event is indistinguishable from hardware at this level.
        CGEvent(keyboardEventSource: nil, virtualKey: 0x7E, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: 0x7E, keyDown: false)?.post(tap: .cghidEventTap)
        try await Task.sleep(for: .milliseconds(200))
        out.finish()
        var seen: [TakeoverDetector.Signal] = []
        for await signal in signals { seen.append(signal) }
        #expect(seen == [.pause])
    }

    @Test func observationSpeed() async throws {
        let app = try await Self.openEditor()
        defer { app.forceTerminate() }
        let desktop = MacDesktop()
        for detail in [ObservationDetail.elements, .full()] {
            var times: [Double] = []
            for _ in 0..<20 {
                let t = ContinuousClock.now
                _ = try await desktop.observe(detail)
                times.append((ContinuousClock.now - t) / .milliseconds(1))
            }
            times.sort()
            print("METRIC observe_\(detail == .elements ? "elements" : "full")_ms p50=\(times[10]) max=\(times[19])")
            #expect(times[10] < 1_000) // generous: catches a hang, not a slow runner
        }
    }
}
}
