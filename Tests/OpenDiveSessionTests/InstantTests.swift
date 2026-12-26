import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

@Suite(.timeLimit(.minutes(1))) struct InstantTests {
    @Test(arguments: [
        ("open Notes", .app("Notes")), ("Open notes.", .app("Notes")), ("please open the Notes app", .app("Notes")), ("could you launch Visual Studio Code please?", .app("Visual Studio Code")),
        ("switch to Safari", .app("Safari")), ("go to finder", .app("Finder")), ("open 1Password", .app("1Password")), ("open Notes.app", .app("Notes.app")),
        ("open youtube.com", .site(URL(string: "https://youtube.com")!)), ("go to https://example.com/a?b=c", .site(URL(string: "https://example.com/a?b=c")!)), ("open bbc.co.uk/news", .site(URL(string: "https://bbc.co.uk/news")!)),
        ("scroll down", .scroll(0.8)), ("Scroll up a bit", .scroll(-0.3)), ("scroll to the top", .scrollToEnd(down: false)), ("now scroll to the bottom!", .scrollToEnd(down: true)),
        ("close the window", .closeWindow), ("close this tab", .closeTab), ("undo that", .undo), ("Undo", .undo),
        ("Type hello world.", .write("hello world")), ("type delete the file", .write("delete the file")), ("dictate: see you at noon, and bring the slides.", .write("see you at noon, and bring the slides.")), ("Type yes. No. Maybe.", .write("Yes. No. Maybe.".replacing("Yes", with: "yes"))),
    ] as [(String, InstantCommand)])
    func isOneCommand(text: String, command: InstantCommand) { #expect(InstantCommand(text) == command) }

    @Test(arguments: [
        "open notes and write a shopping list", "open the second email", "open a new tab", "open report.pdf", "open report.md", "open the file budget", "open the door in the game and go in", "scroll down until you see the price", "close all windows",
        "close Safari without saving", "undo the last three changes", "undo my subscription", "open", "", "delete everything", "write \"open notes\"", "open notes\nthen delete them", "open http://user@example.com", "open localhost:8080", "go to the last page", "switch to the other window",
        "start a timer", "open my email", "don't open notes", "open file:///etc/passwd", "open javascript:alert(1)",
        "type hello and press enter", "type bread and butter", "type my name in the search field", "type", "dictate", "typewriter sounds please", "write hello to Ann", "type it again", "type hello\nand more",
    ])
    func isForTheModel(text: String) { #expect(InstantCommand(text) == nil) }

    /// F-35: it is written where the caret is, and not obeyed. Without a field, or in one for passwords, it is for the model.
    @Test func whatIsDictatedIsWritten() async {
        let note = FakeDesktop.Item("TextArea", "Note", value: "", isFocused: true)
        let bench = Bench([finish("the model was asked")], items: [note])
        let end = await bench.run("Type open Safari.")
        #expect(end.ending == .completed("Written.") && end.spent == TokenUsage())
        #expect(await bench.desk.performed == [.type("open Safari")])
        for item in [FakeDesktop.Item("Button", "OK", isFocused: true), .init("SecureTextField", "Password", value: "", isSecure: true, isFocused: true), .init("TextArea", "Note", value: "")] {
            let other = Bench([finish("asked")], items: [item])
            #expect(await other.run("type hello").ending == .completed("asked"))
            #expect(await other.desk.performed.isEmpty)
        }
    }

    /// The model is never asked, and the step goes through the same gate as any other.
    @Test func anAppOpensWithoutTheModel() async {
        let bench = Bench([finish("the model was asked")])
        let end = await bench.run("open mail")
        #expect(end.ending == .completed("Mail is open.") && end.steps == 1 && end.spent == TokenUsage())
        #expect(await bench.desk.performed == [.openApp("Mail")])
        #expect(!bench.shelf.states.withLock { $0.contains { $0.sendingTo != nil } })
    }

    @Test func anUnknownAppIsForTheModel() async {
        let bench = Bench()
        let model = bench.model([finish("There is no such app.")])
        #expect(await bench.run("open frobnicator").ending == .completed("There is no such app."))
        #expect(model.calls.count == 1 && model.calls[0].contains { if case .result(.openApp("Frobnicator"), .failed) = $0 { true } else { false } })
    }

    @Test func whatTheRulesForbidStaysForbidden() async {
        let bench = Bench([finish("It was refused.")])
        _ = await bench.run("open 1Password")
        #expect(await bench.desk.performed.isEmpty)
        let shell = Bench([finish("It was refused.")])
        await shell.desk.configure { $0.app = AppInfo(bundleID: "com.apple.Terminal", name: "Terminal") }
        _ = await shell.run("undo")
        #expect(await shell.desk.performed.isEmpty)
    }

    @Test func scrollingTakesTheOneLargeArea() async {
        let list = FakeDesktop.Item("ScrollArea", "", value: "0", frame: Rect(x: 200, y: 0, width: 800, height: 500))
        for (items, isCertain) in [([list], true), ([.init("List", "Folders", frame: Rect(x: 0, y: 0, width: 200, height: 500)), list], true),
                                   ([list, .init("ScrollArea", "", frame: Rect(x: 1000, y: 0, width: 800, height: 400))], false), ([.init("Button", "OK")], false)] as [([FakeDesktop.Item], Bool)] {
            let moving = MovingDesk(items: items)
            let bench = Bench(driver: moving)
            let model = bench.model([finish("asked")])
            let end = await bench.run("scroll down")
            #expect(end.ending == .completed(isCertain ? "Scrolled down." : "asked"), "\(end) \(items)")
            let performed = await moving.performed
            if isCertain {
                guard case .scroll(.element, 0, 400)? = performed.first else { Issue.record("\(performed)"); continue }
            } else {
                #expect(performed.isEmpty)
                // It begins as if nothing had been tried, with a screen that has a picture.
                #expect(model.calls[0].count { if case .observation = $0 { true } else { false } } == 1)
            }
        }
    }

    @Test func aWindowThatAsksInsteadOfClosingIsForTheModel() async {
        for asks in [false, true] {
            let desk = MovingDesk(items: [.init("TextArea", "Body", value: "")]) { desk in
                if asks { desk.items.append(.init("Sheet", "Save changes?")) } else { desk.app.windowTitle = "Another" }
            }
            let bench = Bench([finish("It asks whether to save.")], driver: desk)
            #expect(await bench.run("close the window").ending == .completed(asks ? "It asks whether to save." : "Closed the window."))
            #expect(await desk.performed == [.key(.character("w"), modifiers: .command)])
        }
        // Something changed, but the window is still there.
        let stays = Bench([finish("It is still open.")], driver: MovingDesk(items: [.init("TextArea", "Body", value: "")]))
        #expect(await stays.run("close the window").ending == .completed("It is still open."))
        // In a browser that would close one tab of many.
        let browser = MovingDesk(items: [.init("WebArea", "Page")])
        await browser.set { $0.app.url = "https://example.com" }
        let bench = Bench([finish("asked")], driver: browser)
        #expect(await bench.run("close the window").ending == .completed("asked"))
        #expect(await browser.performed.isEmpty)
    }

    /// Acceptance: p50 of at most 50 ms from the command to the driver, without a model.
    @Test func instantMeansInstant() async throws {
        let list: [FakeDesktop.Item] = (0..<400).map { .init("Link", "Row \($0)", frame: Rect(x: 0, y: Double($0) * 20, width: 300, height: 18)) } + [.init("ScrollArea", "", frame: Rect(x: 0, y: 0, width: 800, height: 600))]
        var worst: [String: Double] = [:]
        for text in ["open mail", "scroll down", "undo", "close the window", "open example.com"] {
            var times: [Double] = []
            for _ in 0..<21 {
                let desk = MovingDesk(items: list), bench = Bench(driver: desk)
                let start = ContinuousClock.now
                await bench.session.send(.submit(text))
                await bench.until { !$0.hasTask && $0.phase != .idle || $0.ending != nil }
                times.append(((try #require(await desk.firstAt)) - start) / .milliseconds(1))
            }
            worst[text] = times.sorted()[times.count / 2]
        }
        print("instant p50 ms:", worst.mapValues { ($0 * 10).rounded() / 10 })
        #expect(worst.values.allSatisfy { $0 <= 50 })
    }
}

/// Every action changes the screen, and the time of the first is kept.
actor MovingDesk: DesktopDriver {
    var app = AppInfo(bundleID: "com.example.notes", name: "Notes", windowTitle: "Untitled"), items: [FakeDesktop.Item]
    private(set) var performed: [Action] = [], firstAt: ContinuousClock.Instant?
    private var generation = 0
    private let effect: @Sendable (isolated MovingDesk) -> Void

    init(items: [FakeDesktop.Item], effect: @escaping @Sendable (isolated MovingDesk) -> Void = { $0.items[0].value = "\($0.performed.count)" }) { self.items = items; self.effect = effect }
    func set(_ change: @Sendable (isolated MovingDesk) -> Void) { change(self) }

    func observe(_ detail: ObservationDetail) -> Snapshot {
        generation += 1
        return Snapshot(generation: generation, app: app, elements: items.enumerated().map { .init(id: .init(generation: generation, index: $0), role: $1.role, label: $1.label, value: $1.value, frame: $1.frame) })
    }
    func perform(_ action: Action, in snapshot: Snapshot) throws {
        try Task.checkCancellation()
        firstAt = firstAt ?? .now
        performed.append(action)
        if case .openApp(let name) = action { app = AppInfo(bundleID: "x.\(name)", name: name) } else { effect(self) }
    }
    func releaseAll() {}
}
