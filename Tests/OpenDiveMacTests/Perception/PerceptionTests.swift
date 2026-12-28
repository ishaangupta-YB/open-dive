import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Synchronization
import Testing

extension Live { @Suite struct PerceptionTests {
    let desktop = MacDesktop(), perception = Perception(excluded: [])

    func scene(_ name: String, _ arguments: [String] = [], _ body: (FixtureApp) async throws -> Void) async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start(name, arguments, in: desktop)
        try await body(fixture)
    }

    func labels(_ s: Snapshot) -> Set<String> { Set(s.elements.map(\.label)) }

    /// False on a Mac whose capture stream does not say that nothing has changed as of now, such as a virtual one with
    /// macOS 26.6: one change in ten never reached the stream there. The driver then takes single pictures, which is
    /// slower, and the screen itself can lag behind what the app says. Our limits are for the others; these are looser.
    func streamVouches() async -> Bool {
        let served = await perception.capture.served
        print("METRIC pictures_from stream=\(served.stream) single=\(served.single)")
        return served.single * 20 <= served.stream
    }

    // MARK: Speed

    @Test func readingIsFast() async throws {
        try await scene("grid") { _ in
            var count = 0, nodes = [try #require(AXTree.element(AXUIElementCreateApplication(Perception.front()?.processID ?? 0), "AXFocusedWindow"))], next = 0
            while next < nodes.count { nodes += AXTree.copy(nodes[next], "AXChildren") as? [AXUIElement] ?? []; next += 1 }
            // `.full` waits for a screen refresh to prove that text and picture show the same moment.
            for (name, detail, limit) in [("elements", ObservationDetail.elements, 40.0), ("full", .full(), 80)] {
                var times: [Double] = []
                for _ in 0..<25 {
                    let start = uptime()
                    let s = try await perception.observe(detail)
                    times.append(milliseconds(since: start))
                    count = s.elements.count
                    if detail != .elements { #expect(s.screenshot != nil, "\(s.notes)") }
                }
                print("METRIC perception_\(name)_ms p50=\(percentile(times, 0.5)) max=\(times.max()!) nodes=\(nodes.count) elements=\(count)")
                let vouches = detail == .elements ? true : await streamVouches()
                #expect(percentile(times, 0.5) <= (vouches ? limit : 200))
            }
            #expect(count >= 350)
            var times: [Double] = []
            for _ in 0..<20 {
                let start = uptime()
                #expect(try await perception.fingerprint() != nil)
                times.append(milliseconds(since: start))
            }
            print("METRIC perception_fingerprint_ms p50=\(percentile(times, 0.5)) max=\(times.max()!)")
        }
    }

    @Test func controlsAreDescribedCompletely() async throws {
        let app = try await MacDesktopTests.openEditor()
        defer { app.forceTerminate() }
        let s = try await perception.observe(.elements)
        #expect(s.app.windowID != 0 && s.app.processID == app.processIdentifier)
        #expect(s.elements.first?.role == "Window")
        #expect(labels(s).isSuperset(of: ["File", "Edit", "Help"]), "menu bar\n\(s.outline())")
        #expect(!labels(s).contains("Quit TextEdit"), "a closed menu was listed")
        let area = try #require(s.elements.first { $0.role == "TextArea" })
        #expect(area.isFocused && area.hints.contains("First Text View"))
        // The live view of the same element says the same.
        let live = try #require(try await AXTree.live(perception.handle(area.id).ref))
        #expect(live.role == area.role && live.label == area.label && live.frame == area.frame && live.processID == app.processIdentifier)
        let middle = try #require(area.frame).center, front = Perception.front()
        #expect(AXTree.live(at: middle)?.handle == live.handle)
        #expect(front?.processID == app.processIdentifier && front?.windowID == s.app.windowID)
        // An open menu is listed, wherever it hangs.
        let menu = try await perception.handle(try #require(s.elements.first { $0.label == "Edit" }).id)
        AXUIElementPerformAction(menu.ref, "AXPress" as CFString)
        let open = try await eventually("the menu") { let s = try await perception.observe(.elements); return labels(s).contains("Select All") ? s : nil }
        #expect(open.elements.first { $0.label == "Select All" }?.frame?.size.isEmpty == false)
        AXUIElementPerformAction(menu.ref, "AXCancel" as CFString)
    }

    @Test func tablesShowWhatIsVisibleAndChosenAndSheetsTheirDefaultButton() async throws {
        try await scene("table") { fixture in
            let start = uptime(), s = try await perception.observe(.elements)
            print("METRIC table_2000_rows_ms=\(milliseconds(since: start)) elements=\(s.elements.count)")
            #expect(labels(s).isSuperset(of: ["Item 0", "Item 3"]) && !labels(s).contains("Item 1000") && s.elements.count < 100)
            let chosen = s.elements.filter(\.isSelected)
            let third = try #require(s.elements.first { $0.label == "Item 3" }?.frame)
            #expect(chosen.first?.role == "Row" && chosen.allSatisfy { $0.frame?.contains(third.center) == true }, "\(chosen)")
            #expect(!s.elements.contains { $0.isDefault })
            let bar = try #require(AXTree.element(AXUIElementCreateApplication(fixture.processID), "AXMenuBar"))
            var menu = [bar], ask: AXUIElement?
            while let e = menu.popLast(), ask == nil {
                if AXTree.copy(e, "AXTitle") as? String == "Ask" { ask = e }
                menu += AXTree.copy(e, "AXChildren") as? [AXUIElement] ?? []
            }
            AXUIElementPerformAction(try #require(ask), "AXPress" as CFString)
            let sheet = try await eventually("the sheet", within: .seconds(4)) { () async throws -> Snapshot? in
                let s = try await perception.observe(.elements)
                return labels(s).contains("Proceed") ? s : nil
            }
            #expect(sheet.elements.filter(\.isDefault).map(\.label) == ["Proceed"], "\(sheet.outline())")
        }
    }

    /// The policy judges "OK" by the question around it, so the dialog has to be there even without a title.
    @Test func dialogsWithoutATitleAreListed() async throws {
        try await scene("question") { _ in
            let s = try await perception.observe(.elements), dialog = try #require(s.elements.first)
            #expect(dialog.role == "Window" && dialog.subrole == "Dialog" && dialog.label.isEmpty, "\(s.outline())")
            #expect(s.elements.first { $0.label == "OK" }?.parent == 0)
        }
    }

    // MARK: Secrets

    /// Looks repeatedly: neither the text nor the colour of the field may come out.
    func expectNoLeak(_ where: String, looks: Int, fields: Int) async throws {
        #expect(try await leakIsOnScreen(), "\(`where`): the field was never on screen, so this proves nothing")
        var shots = 0, count = 0
        let limit = ContinuousClock.now + .seconds(30) // macOS can take long to start a capture
        while count < looks || shots == 0 && ContinuousClock.now < limit {
            count += 1
            let s = try await perception.observe(.full())
            let found = Pixels(s.screenshot)?.leak()
            #expect(found == nil, "\(`where`): the field shows at \(found!) \(s.notes)")
            // The words are the test's own, so it may say where they stand.
            let place = s.elements.filter { "\($0)".contains(canary) }.map { "\($0.role) \($0.subrole) “\($0.label)” = \($0.value ?? "nil"), secure \($0.isSecure), focused \($0.isFocused), \($0.frame.map { "\($0)" } ?? "nowhere")" }
            #expect(!"\(s)".contains(canary) && !s.outline().contains(canary), "\(`where`): the password was read at \(place), title \(s.app.windowTitle), url \(s.app.url ?? "-"), notes \(s.notes)")
            #expect(s.elements.filter(\.isSecure).count == fields, "\(`where`)\n\(s.outline())")
            if s.screenshot != nil { shots += 1 } else { print("METRIC withheld_\(`where`) \(s.notes)") }
        }
        print("METRIC canary_\(`where`) looks=\(count) screenshots=\(shots)")
        #expect(shots > 0, "\(`where`): always withheld")
    }

    /// Presses "Show", and first makes sure that the password really is there for whoever does not remember.
    func expectHiddenWhenRevealed(_ name: String) async throws {
        let s = try await perception.observe(.elements)
        let show = try await perception.handle(try #require(s.elements.first { $0.label == "Show" }, "\(s.outline())").id)
        AXUIElementPerformAction(show.ref, "AXPress" as CFString)
        let window = AXHandle(ref: try #require(AXTree.element(AXUIElementCreateApplication(s.app.processID), "AXFocusedWindow")))
        _ = try await eventually("\(name) shows the password") { () async throws -> Bool? in
            let tree = try AXTree.read([window.ref], for: .elements(generation: 0), windows: [], displays: WindowServer.displays().map(\.frame))
            return tree.elements.contains { $0.value?.contains(canary) == true } ? true : nil
        }
        try await expectNoLeak(name + "_revealed", looks: 3, fields: s.elements.filter(\.isSecure).count)
    }

    @Test func nativePasswordsStayHidden() async throws {
        try await scene("secure") { _ in
            typeOnKeyboard(canary)
            #expect(try await perception.observe(.elements).isSecureInputActive)
            try await expectNoLeak("native", looks: 5, fields: 1)
        }
        // It swings back and forth. A sliver showed now and then when both readings found it at the same place.
        try await scene("secure", [canary, "moving"]) { _ in try await expectNoLeak("native_moving", looks: runs(12, full: 150), fields: 1) }
        // A few points between two looks must not pass for a blinking cursor.
        try await scene("secure", [canary, "moving", "0.3"]) { _ in try await expectNoLeak("native_creeping", looks: 10, fields: 1) }
        try await scene("secure", [canary, "reveal"]) { _ in try await expectHiddenWhenRevealed("native") }
        // Behind another window.
        try await scene("secure", [canary]) { _ in
            let front = FixtureApp()
            defer { front.stop() }
            try await front.start("patch", ["20", "60", "100", "50", "plain"], in: desktop)
            try await expectNoLeak("native_behind", looks: 3, fields: 0)
        }
    }

    /// One after the other, but each by itself: when Safari cannot draw, Chrome is looked at all the same.
    @Test(arguments: ["safari", "chrome"] + (isFullRun ? ["electron"] : [])) func passwordsInBrowsersStayHidden(browser: String) async throws {
        let page = try loginPage()
        for (name, start) in [("safari", TestApp.safari), ("chrome", TestApp.chrome), ("electron", TestApp.electron)] where name == browser {
            let begun = uptime(), app = try start(page)
            defer { app.stop(); if name == "safari" { quit("com.apple.Safari") } }
            var waited = false
            let s = try await eventually("the page in \(name)", within: .seconds(40)) {
                let s = try await perception.observe(.elements)
                waited = waited || s.notes.contains { $0.contains("not available yet") }
                return s.elements.contains { $0.isSecure } && s.app.windowTitle.contains("Login page") ? s : nil
            }
            print("METRIC web_\(name)_ready_ms=\(milliseconds(since: begun)) elements=\(s.elements.count) noted=\(waited) url=\(s.app.url ?? "-")")
            #expect(labels(s).isSuperset(of: ["Continue", "Link here", "plain text"]), "\(s.outline())")
            #expect(labels(s).isDisjoint(with: ["outside text", "gone text", "far below"]), "\(s.outline())")
            // Safari sometimes keeps the focus in its address field, where the word is no secret and may be read.
            let field = try await perception.handle(try #require(s.elements.first(where: \.isSecure)).id).ref
            _ = try await eventually("the password field of \(name) has the keys") { () async throws -> Bool? in
                AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
                return try await perception.observe(.elements).elements.contains { $0.isFocused && $0.isSecure } ? true : nil
            }
            typeOnKeyboard(canary)
            // On a virtual Mac with Chrome open, macOS takes up to nine seconds to start a capture.
            _ = try await eventually("a picture of \(name)", within: .seconds(30)) { try await perception.observe(.full()).screenshot }
            try await expectNoLeak(name, looks: 5, fields: s.elements.filter(\.isSecure).count)
            let full = try await perception.pictured()
            #expect(full.screenshot != nil, "without a picture nobody can tell what is invisible: \(full.notes)")
            #expect(labels(full).isDisjoint(with: ["clear text", "pale text"]), "\(full.outline())")
            #expect(labels(full).contains("plain text"))
            try await expectHiddenWhenRevealed(name)
        }
    }

    @Test func invisibleTextIsNotListed() async throws {
        try await scene("hidden") { _ in
            // Without a picture only geometry can tell, so this is what proves the rule about windows in front.
            // The window in front can take a refresh or two to be listed.
            let quick = try await eventually("invisible text is left out", within: .seconds(1)) {
                let quick = try await perception.observe(.elements)
                return labels(quick).isDisjoint(with: ["sizeless text", "outside text", "covered text", "scrolled out"]) ? quick : nil
            }
            #expect(labels(quick).isSuperset(of: ["plain text", "scrolled in"]))
            let s = try await perception.pictured()
            #expect(labels(s).isSuperset(of: ["plain text", "scrolled in"]))
            #expect(labels(s).isDisjoint(with: ["clear text", "pale text", "sizeless text", "outside text", "buried text", "covered text", "scrolled out"]), "\(s.outline())")
            #expect(s.notes.contains { $0.contains("not listed") })
            #expect(s.elements.isNumberedByPlace, "leaving out must leave no holes: the policy finds parents by place")
        }
    }

    // MARK: Moments

    @Test func theCaptureStopsWhenNobodyLooks() async throws {
        try await scene("hidden") { _ in
            // Another app may be recording as well, and then the sign says nothing about us.
            let isWitness = !Self.indicator
            _ = try await perception.observe(.full())
            #expect(await perception.capture.isRunning)
            print("METRIC capture_indicator_before=\(!isWitness)")
            print("METRIC capture_indicator_running=\(Self.indicator)")
            let start = uptime()
            _ = try await eventually("the capture stops by itself", within: .seconds(15)) { await perception.capture.isRunning ? nil : true }
            print("METRIC capture_idle_stop_ms=\(milliseconds(since: start))")
            #expect(milliseconds(since: start) < Double(ScreenCapture.idle) + 1_500)
            _ = try await perception.observe(.full())
            #expect(await perception.capture.isRunning)
            DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.apple.screenIsLocked"), object: nil, deliverImmediately: true)
            _ = try await eventually("the capture stops when the screen is locked", within: .seconds(2)) { await perception.capture.isRunning ? nil : true }
            _ = try await perception.observe(.full())
            perception.release()
            _ = try await eventually("the capture stops when released", within: .milliseconds(200)) { await perception.capture.isRunning ? nil : true }
            // The system's own recording sign is a second witness.
            if isWitness { _ = try await eventually("the recording sign goes away") { Self.indicator ? nil : true } }
            // Work that was cancelled by the same stop may still be on its way here.
            _ = try await perception.observe(.elements)
            let late = Task { [perception] in
                withUnsafeCurrentTask { $0?.cancel() }
                _ = try? await perception.fingerprint()
                return await perception.capture.isRunning
            }
            #expect(await late.value == false, "a cancelled look started the capture again")
        }
    }

    /// Live, this shows in one look of thirty or so, which is too rare to rely on.
    @Test func aFieldThatSwungOutAndBackIsCovered() {
        func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Rect<ScreenSpace> { Rect(x: x, y: y, width: w, height: h) }
        let field = r(100, 50, 200, 30), swung = r(100, 50, 211, 30), far = r(600, 400, 50, 50)
        func isCovered(_ area: Rect<ScreenSpace>, _ covers: [Rect<ScreenSpace>]) -> Bool { covers.contains { $0.contains(area) } }
        #expect(isCovered(r(300, 50, 11, 30), Perception.cover([field], redrawn: [far, swung])), "at the same place in both readings, and beside it in between")
        #expect(!isCovered(far, Perception.cover([field], redrawn: [far, swung])), "what is not near stays visible")
        #expect(Perception.cover([field], redrawn: [far]) == [field])
        #expect(Perception.cover([], redrawn: [swung]).isEmpty)
    }

    /// While macOS asks whether the screen may be seen, starting does not return. Every new start added a box.
    @Test func aSlowStartIsNeverRepeated() async throws {
        let display = try #require(WindowServer.displays().first), starts = Mutex(0)
        let slow = ScreenCapture { setup in
            starts.withLock { $0 += 1 }
            try? await Task.sleep(for: .seconds(4))
            return try await ScreenStream.start(setup)
        }
        func look(_ limits: ImageLimits) async throws -> Frame { try await slow.frame(of: display.id, area: display.frame, limits: limits, hiding: [], windows: [], after: .now) }
        let begun = uptime()
        for i in 0..<12 {
            // Another size as well, which needs another stream.
            await #expect(throws: CaptureError.waiting) { _ = try await look(i % 3 == 2 ? ImageLimits(maxLongEdge: 900, maxPixels: 1e6) : .standard) }
        }
        #expect(milliseconds(since: begun) < 3_500, "only the first look waits long")
        #expect(starts.withLock { $0 } == 1)
        // Once it is there, it is used.
        _ = try await eventually("the late capture is used") { try await look(.standard) }
        #expect(starts.withLock { $0 } == 1)
        // Stopped while starting: nothing may be left running.
        await slow.stop()
        let late = Task { try? await look(.standard) }
        try await Task.sleep(for: .milliseconds(300))
        await slow.stop()
        _ = await late.value
        try await Task.sleep(for: .seconds(5))
        #expect(await !slow.isRunning && starts.withLock { $0 } == 2)
    }

    @Test func aDifferenceIsFoundWhereItIs() throws {
        func picture(_ dots: [(Int, Int)]) throws -> CVPixelBuffer {
            var made: CVPixelBuffer?
            CVPixelBufferCreate(nil, 50, 40, kCVPixelFormatType_32BGRA, nil, &made)
            let picture = try #require(made)
            CVPixelBufferLockBaseAddress(picture, [])
            defer { CVPixelBufferUnlockBaseAddress(picture, []) }
            let base = try #require(CVPixelBufferGetBaseAddress(picture)), row = CVPixelBufferGetBytesPerRow(picture)
            memset(base, 0, row * 40)
            for (x, y) in dots { base.storeBytes(of: 7, toByteOffset: y * row + x * 4, as: UInt32.self) }
            return picture
        }
        let plain = try picture([])
        #expect(ScreenStream.difference(plain, try picture([])) == [])
        #expect(ScreenStream.difference(plain, try picture([(0, 0)])) == [CGRect(x: 0, y: 0, width: 1, height: 1)])
        #expect(ScreenStream.difference(plain, try picture([(49, 39)])) == [CGRect(x: 49, y: 39, width: 1, height: 1)])
        #expect(ScreenStream.difference(plain, try picture([(20, 5), (10, 8), (30, 9), (12, 30)])) == [CGRect(x: 10, y: 5, width: 21, height: 26)])
        #expect(ScreenStream.difference(try picture([(9, 9)]), try picture([(9, 9), (3, 9)])) == [CGRect(x: 3, y: 9, width: 1, height: 1)])
    }

    @Test func changesThatWereForgottenCountAsTheWholeScreen() {
        let screen = Rect<ScreenSpace>(x: 0, y: 0, width: 1000, height: 800), spot = Rect<ScreenSpace>(x: 1, y: 1, width: 2, height: 2)
        var log: [Frame.Change] = []
        for i in 1...200 { log = Frame.log(log, adding: [(Moment(nanoseconds: UInt64(i)), spot)], on: screen) }
        let long = log.filter { $0.at > Moment(nanoseconds: 100) }.map(\.area), short = log.filter { $0.at > Moment(nanoseconds: 190) }.map(\.area)
        #expect(log.count == 65 && long.contains(screen) && short == Array(repeating: spot, count: 10))
    }

    static var indicator: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowName as String] as? String == "StatusIndicator" }
    }

    @Test func textAndPictureShowTheSameMoment() async throws {
        try await scene("flip") { _ in
            var wrong = 0, warned = 0, seen = Set<String>()
            let looks = isFullRun ? 200 : 40
            for _ in 0..<looks {
                let s = try await perception.pictured()
                guard let label = s.elements.first(where: { ["dark", "light"].contains($0.label) }), let shot = s.screenshot, let image = Pixels(shot), let frame = label.frame else {
                    Issue.record("nothing to compare\n\(s.outline())")
                    return
                }
                let p = shot.viewport.toImage(Point<ScreenSpace>(x: frame.center.x, y: frame.maxY + 60)), isDark = image.color(Int(p.x), Int(p.y)).r < 128
                // Saying that they may differ is honest, but only if it is rare.
                let isWarned = s.notes.contains { $0.contains("keeps changing") }
                if isWarned { warned += 1 } else if isDark != (label.label == "dark") { wrong += 1 }
                seen.insert(label.label)
                try await Task.sleep(for: .milliseconds(23))
            }
            print("METRIC same_moment looks=\(looks) mismatches=\(wrong) warned=\(warned)")
            let vouches = await streamVouches()
            // There, 0 to 5 of 200 were seen: fresh pictures of a screen that had not caught up with the app.
            #expect(wrong <= (vouches ? 0 : max(2, looks / 20)) && seen.count == 2 && warned * 20 <= looks)
        }
    }
} }
