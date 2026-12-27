import AppKit
import ApplicationServices
import Network
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import ScreenCaptureKit
import Synchronization
import Testing

@Suite struct ViewingRulesTests {
    private func rules(_ sites: String...) -> ViewingRules {
        var preferences = Preferences(), rules = ViewingRules()
        preferences.excludedSites = Set(sites)
        rules.take(preferences)
        return rules
    }

    @Test func aSiteCountsWithItsSubdomainsAndInEveryDisguise() {
        for typed in ["bank.example", "https://bank.example/login", "*.Bank.Example", " bank.example. "] {
            let rules = rules(typed)
            for page in ["https://bank.example", "https://bank.example/a?b", "http://www.bank.example:8080/", "HTTPS://BANK.EXAMPLE", "view-source:https://bank.example/", "blob:https://bank.example/1-2", "https://bank.example./x"] {
                #expect(rules.hides(page: page), "\(typed) \(page)")
            }
            for page in ["https://notbank.example", "https://bank.example.evil.test", "https://shop.test/?back=https://bank.example", "about:blank", "", "file:///bank.example"] { #expect(!rules.hides(page: page), "\(typed) \(page)") }
        }
        #expect(rules("münchen.de").hides(page: "https://www.xn--mnchen-3ya.de/"))
        #expect(!rules("", "  ").hides(page: "https://bank.example"))
    }

    @Test(arguments: [("com.apple.Safari", "Start Page, Private Browsing"), ("com.apple.Safari", "Seite, „Privates Surfen“"), ("com.apple.Safari", "ページ、プライベートブラウズ"), ("com.apple.SafariTechnologyPreview", "Page, Private Browsing"),
                      ("com.google.Chrome", "Plain page - Google Chrome (Incognito)"), ("com.google.Chrome.beta", "Seite - Google Chrome (anonym)"), ("com.google.Chrome", "ページ - Google Chrome（シークレット モード）"), ("com.brave.Browser", "Page - Brave (Private)"),
                      ("com.microsoft.edgemac", "Page - Microsoft Edge (InPrivate)"), ("org.mozilla.firefox", "Page — Private Browsing"), ("org.mozilla.firefox", "Mozilla Firefox — Private Browsing"), ("org.mozilla.firefox", "Seite – Privater Modus")])
    func aPrivateWindowIsKnownByTheEndOfItsTitle(app: String, title: String) throws { #expect(try #require(Browser(app)).isPrivate(title: title)) }

    @Test(arguments: [("com.apple.Safari", "How to use private browsing"), ("com.apple.Safari", "Start Page"), ("com.google.Chrome", "Incognito (Private Browsing) - Google Chrome"), ("com.google.Chrome", "Budget (2026)"), ("org.mozilla.firefox", "Private Browsing - Wikipedia")])
    func aPageAboutItIsNot(app: String, title: String) throws { #expect(try !#require(Browser(app)).isPrivate(title: title)) }

    /// A browser that does not say what it shows is hidden, but only while there is something to hide.
    @Test func whatCannotBeJudgedIsHidden() {
        var window = WindowFacts(), silent = WindowFacts()
        (window.exists, silent.exists, silent.hasAnswered) = (true, true, false)
        var rules = rules("bank.example")
        rules.hidesPrivateBrowsing = false
        #expect(rules.whyHidden(.chrome, window) == nil && rules.whyHidden(.chrome, window, tree: .init()) != nil)
        #expect(rules.whyHidden(nil, window, tree: .init()) == nil && rules.whyHidden(.safari, WindowFacts(), tree: .init()) == nil)
        let start = UIElement(id: ElementID(generation: 1, index: 0), role: "TextField", label: "", hints: ["WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"])
        #expect(rules.whyHidden(.safari, window, tree: .init(elements: [start])) == nil, "an empty start page has nothing to hide")
        rules.sites = []
        #expect(rules.whyHidden(.chrome, silent, tree: .init()) == nil)
        rules.hidesPrivateBrowsing = true
        #expect(rules.whyHidden(.chrome, silent) != nil && rules.whyHidden(nil, silent) == nil)
    }
}

/// Serves one page to every address of this Mac: a magenta one, so that a leak shows.
final class PageServer: Sendable {
    private let listener: NWListener
    let port: UInt16

    init(_ body: String) async throws {
        let listener = try NWListener(using: .tcp, on: .any), ready = AsyncStream<UInt16>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { ready.continuation.yield(listener.port?.rawValue ?? 0) } }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                let head = "HTTP/1.1 200 OK\r\ncontent-type: text/html; charset=utf-8\r\ncontent-length: \(body.utf8.count)\r\nconnection: close\r\n\r\n"
                connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        self.listener = listener
        port = try await ready.stream.first { _ in true } ?? 0
    }
    deinit { listener.cancel() }

    static let magenta = "<!doctype html><title>Secret page</title><body style='background:#ff00ff;height:100vh;margin:0'><button>Pay now</button></body>"
}

extension Live { @Suite struct RuleTests {
    /// Presses an item of a menu of an app, which a test may do.
    private func press(_ item: String, in menu: String, of pid: pid_t) {
        func kids(_ e: AXUIElement) -> [AXUIElement] { AXTree.copy(e, "AXChildren") as? [AXUIElement] ?? [] }
        // An app that is still starting has none yet, and the caller tries again.
        guard let menus = AXTree.element(AXUIElementCreateApplication(pid), "AXMenuBar") else { return }
        for bar in kids(menus) where AXTree.copy(bar, "AXTitle") as? String == menu {
            for found in kids(bar).flatMap(kids) where (AXTree.copy(found, "AXTitle") as? String)?.hasPrefix(item) == true { AXUIElementPerformAction(found, "AXPress" as CFString); return }
        }
    }

    private func browser(_ name: String, _ address: String, isPrivate: Bool = false) async throws -> (pid: pid_t, stop: () -> Void) {
        if name == "Chrome" {
            let app = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
            let process = try TestApp(FileManager.default.fileExists(atPath: app) ? app : NSHomeDirectory() + app, [
                "--user-data-dir=\(NSTemporaryDirectory())chrome-\(UUID().uuidString)", isPrivate ? "--incognito" : "--guest", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--password-store=basic",
                "--disable-component-update", "--window-size=1000,650", "--window-position=200,60", address,
            ])
            return (process.processID, { process.stop() })
        }
        try await waitUntilGone("Safari")
        let open = try TestApp("/usr/bin/open", ["-F", "-a", "Safari"] + (isPrivate ? [] : [address]))
        let pid = try await eventually("Safari", within: .seconds(20)) { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first { $0.isFinishedLaunching }?.processIdentifier }
        // Ended too early, it takes the page along.
        _ = try await eventually("a window of Safari", within: .seconds(20)) { WindowServer.windows().contains { $0.processID == pid && $0.layer == 0 && $0.frame.size.height > 200 } ? true : nil }
        open.stop()
        if isPrivate {
            // A menu can be there before it does anything.
            _ = try await eventually("a private window") { () -> Bool? in
                let titles = (AXTree.copy(AXUIElementCreateApplication(pid), "AXWindows") as? [AXUIElement] ?? []).compactMap { AXTree.copy($0, "AXTitle") as? String }
                if titles.contains(where: { Browser.safari.isPrivate(title: $0) }) { return true }
                press("New Private Window", in: "File", of: pid)
                try await Task.sleep(for: .seconds(1))
                return nil
            }
        } else { NSRunningApplication(processIdentifier: pid)?.activate() }
        return (pid, { quit("com.apple.Safari") })
    }

    /// What is on the screen of a browser must be in nobody's hands: not in front, and not beside a window in front.
    private func expectHidden(_ perception: Perception, _ pid: pid_t, isOnScreen: Bool = true) async throws {
        let front = try await eventually("the page in front", within: .seconds(45)) { () async throws -> Snapshot? in
            let s = try await perception.observe(.full())
            guard s.app.processID == pid, s.notes.contains(where: { $0.contains("cannot be read, shown or used") }) else { throw ConformanceFailure("in front is " + s.outline(maxElements: 3)) }
            return s
        }
        #expect(front.elements.isEmpty && front.screenshot == nil && front.app.windowTitle.isEmpty && front.app.url == nil, "\(front.outline())")
        #expect(perception.isOffLimits(front.app))
        #expect(!front.outline().contains("Secret") && !front.outline().contains("Pay"))
        if isOnScreen { #expect(try await leakIsOnScreen(), "the page was never on screen") }
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("patch", ["0", "640", "60", "40", "plain"], in: MacDesktop())
        try await Task.sleep(for: .milliseconds(300))
        let beside = try await perception.pictured()
        #expect(beside.app.processID == fixture.processID)
        if let picture = Pixels(beside.screenshot) { #expect(picture.leak() == nil) } else { Issue.record("no picture: \(beside.notes)") }
    }

    @Test(arguments: ["Chrome", "Safari"]) func anExcludedSiteIsHiddenAndOthersAreNot(name: String) async throws {
        let server = try await PageServer(PageServer.magenta), perception = Perception(excluded: [])
        let (pid, stop) = try await browser(name, "http://localhost:\(server.port)/")
        defer { stop() }
        var preferences = Preferences()
        preferences.excludedSites = ["bank.example"]
        perception.apply(preferences)
        let open = try await eventually("the page", within: .seconds(60)) { () async throws -> Snapshot? in
            let s = try await perception.observe(.full())
            guard s.app.processID == pid, s.elements.contains(where: { $0.label == "Pay now" }), s.screenshot != nil else { throw ConformanceFailure(s.outline()) }
            return s
        }
        #expect(open.app.url?.contains("localhost") == true && Pixels(open.screenshot)?.leak() != nil && !perception.isOffLimits(open.app))
        // From here on it is on the list, while everything keeps running.
        preferences.excludedSites = ["localhost"]
        perception.apply(preferences)
        #expect(perception.isOffLimits(open.app), "an action that was planned before")
        try await expectHidden(perception, pid)
    }

    @Test(arguments: ["Chrome", "Safari"]) func aPrivateWindowIsHidden(name: String) async throws {
        let server = try await PageServer(PageServer.magenta), perception = Perception(excluded: [])
        let (pid, stop) = try await browser(name, "http://localhost:\(server.port)/", isPrivate: true)
        defer { stop() }
        #expect(Preferences().hidesPrivateBrowsing)
        perception.apply(Preferences())
        try await expectHidden(perception, pid, isOnScreen: name == "Chrome")
    }

    /// Banners and widgets are drawn by the same process. The widgets on this desktop are always there to look for. What a picture
    /// must look like without them comes from macOS itself.
    @Test func whatNotificationCentreDrawsIsInNoPicture() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("patch", ["0", "640", "60", "40", "plain"], in: MacDesktop())
        // What the last test closed is still fading out.
        try await Task.sleep(for: .milliseconds(500))
        let s = try await Perception(excluded: []).pictured(), ours = try #require(Pixels(s.screenshot), "\(s.notes)")
        func picture(without hidden: Set<String>) async throws -> Pixels {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), display = try #require(content.displays.first { $0.displayID == CGMainDisplayID() })
            let config = SCStreamConfiguration()
            (config.width, config.height, config.showsCursor, config.colorSpaceName) = (ours.width, ours.height, false, CGColorSpace.sRGB)
            let filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { hidden.contains($0.bundleIdentifier) }, exceptingWindows: [])
            return Pixels(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
        }
        let open = try await picture(without: []), right = try await picture(without: ["com.apple.notificationcenterui"])
        func differs(_ picture: Pixels, _ x: Int, _ y: Int) -> Bool {
            let a = picture.color(x, y), b = right.color(x, y), distance: Int = abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
            return distance > 60
        }
        // Only where it draws something: the shadows of windows look different in every kind of picture.
        let drawn = stride(from: ours.height / 20, to: ours.height, by: 4).flatMap { y in stride(from: 4, to: ours.width, by: 4).filter { differs(open, $0, y) }.map { ($0, y) } }
        let left = drawn.filter { differs(ours, $0.0, $0.1) }.count
        print("METRIC notification_layer shown=\(drawn.count) in_ours=\(left)")
        #expect(drawn.count > 400, "nothing of it is on the screen, so this proves nothing")
        #expect(left * 20 < drawn.count)
    }

    @Test func theChosenDisplayIsShownAndAMissingOneIsNot() async throws {
        var other = VirtualDisplay(width: 1280, height: 800, retina: false, serial: 7)
        let id = try #require(other?.id)
        other?.move(x: 1280, y: 0)
        try await Task.sleep(for: .milliseconds(700))
        #expect(await MainActor.run { Screens.displays }.count >= 1 && DisplayNames.shared[CGMainDisplayID()] != nil)
        // AppKit only tells an app that runs about a new display, and a test does not.
        let name = "Second display"
        let perception = Perception(excluded: []), fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("patch", ["100", "120", "200", "100"], in: MacDesktop())
        var preferences = Preferences()
        preferences.display = name
        perception.apply(preferences)
        let there = try await eventually("a picture of the chosen display") { () async throws -> Snapshot? in
            DisplayNames.shared.add(id, name)
            let s = try await perception.pictured()
            return s.screenshot?.viewport.screen == Rect(CGDisplayBounds(id)) ? s : nil
        }
        #expect(there.notes.contains { $0.contains("another display") }, "\(there.notes)")
        preferences.display = "A display that is not connected"
        perception.apply(preferences)
        let here = try await perception.pictured()
        #expect(here.screenshot?.viewport.screen == Rect(CGDisplayBounds(CGMainDisplayID())) && !here.notes.contains { $0.contains("another display") })
        fixture.stop()
        other = nil
        _ = try? await eventually("the display is gone", within: .seconds(2)) { WindowServer.displays().count == 1 ? true : nil }
        try await Task.sleep(for: .milliseconds(500))
    }

    // MARK: Where a list goes on

    private func edges(_ s: Snapshot) -> (above: [String], below: [String]) {
        func labels(_ set: Set<Int>) -> [String] { s.elements.filter { set.contains($0.id.index) }.map(\.label) }
        return (labels(s.moreAbove), labels(s.moreBelow))
    }

    @Test func aLongTableSaysWhereItGoesOn() async throws {
        let desktop = MacDesktop(), fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("table", in: desktop)
        let top = try await desktop.observe(.elements)
        #expect(edges(top).above.isEmpty && edges(top).below.count == 1 && edges(top).below.first?.hasPrefix("Item ") == true, "\(edges(top))\n\(top.outline())")
        let item = try #require(top.elements.first { $0.label == "Item 5" }?.id)
        try await desktop.perform(.scroll(.element(item), dx: 0, dy: 400), in: top)
        let middle = try await eventually("scrolled") { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label == "Item 5" } ? nil : s }
        #expect(edges(middle).above.count == 1 && edges(middle).below.count == 1, "\(edges(middle))")
        try await desktop.perform(.scroll(.element(try #require(middle.elements.first { $0.label.hasPrefix("Item ") }?.id)), dx: 0, dy: 100_000), in: middle)
        let end = try await eventually("the end") { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label == "Item 1999" } ? s : nil }
        #expect(edges(end).above.count == 1 && edges(end).below.isEmpty, "\(edges(end))")
    }

    /// Pages forget to name their signs, and still write in their code what they are.
    @Test(arguments: ["Chrome", "Safari"]) func aSignWithoutANameSaysWhatThePageCallsIt(name: String) async throws {
        let sign = "<svg width=20 height=20 aria-hidden=true><path d='M2 2h16v16z'/></svg>"
        let folder = FileManager.default.temporaryDirectory.appending(path: "opendive-signs"), page = folder.appending(path: "signs.html"), desktop = MacDesktop()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Browsers leave a picture that is not there out of the tree.
        try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")).write(to: folder.appending(path: "printer.png"))
        try """
            <!doctype html><title>Signs</title><style>button,a{display:inline-block;padding:6px}</style><p>
            <button class="btn icon-trash">\(sign)</button><button id="archiveButton">\(sign)</button><button class="css-1x2">\(sign)</button>
            <a href="/notifications">\(sign)</a><button><img src="printer.png" width=20 height=20></button><button class="icon-flag" title="Later">\(sign)</button>
            """.write(to: page, atomically: true, encoding: .utf8)
        let (pid, stop) = try await browser(name, page.absoluteString)
        defer { stop() }
        let s = try await eventually("the page", within: .seconds(20)) {
            let s = try await desktop.observe(.elements)
            guard s.app.processID == pid, s.outline().contains("hint: \"archive\"") else { throw ConformanceFailure(s.outline(maxElements: 60)) }
            return s
        }
        let hints = s.elements.filter { ["Button", "Link"].contains($0.role) && $0.label.isEmpty }.compactMap(\.hint)
        print("METRIC web_hints_\(name) \(hints)")
        for hint in ["trash", "archive", "notifications", "printer"] { #expect(hints.contains(hint), "\(hint): \(s.outline(maxElements: 60))") }
        #expect(!s.outline().contains("flag"), "what has a help text needs no guess")
    }

    /// Its address lies over the field as a text of its own. A voice order failed on it: "it is covered by another StaticText of Safari".
    @Test func safarisAddressFieldCanBeClicked() async throws {
        let server = try await PageServer("<!doctype html><title>Address</title><p>Words"), desktop = MacDesktop()
        let (pid, stop) = try await browser("Safari", "http://localhost:\(server.port)/")
        defer { stop() }
        func field(_ s: Snapshot) -> UIElement? { s.elements.first { $0.role == "TextField" && ($0.value ?? "").contains("localhost:\(server.port)") } }
        let s = try await eventually("the page", within: .seconds(20)) { let s = try await desktop.observe(.elements); return s.app.processID == pid && field(s) != nil ? s : nil }
        #expect(field(s)?.isFocused == false)
        try await desktop.perform(.click(.element(try #require(field(s)?.id)), count: 2), in: s)
        _ = try await eventually("the field has the keys") { try await desktop.observe(.elements).elements.contains { $0.isFocused && $0.role == "TextField" } ? true : nil }
    }

    /// With something parked above the page, as many sites do for keyboards and screen readers.
    @Test(arguments: ["Chrome", "Safari"]) func aLongPageSaysWhereItGoesOn(name: String) async throws {
        let rows = (0..<120).map { "<p><a href='#\($0)'>Entry \($0)</a></p>" }.joined()
        let server = try await PageServer("<!doctype html><title>Long page</title><a href='#x' style='position:absolute;top:-80px'>Skip to content</a>" + rows), desktop = MacDesktop()
        let (pid, stop) = try await browser(name, "http://localhost:\(server.port)/")
        defer { stop() }
        func look(_ what: String, _ isRight: @escaping (Snapshot) -> Bool) async throws -> Snapshot {
            try await eventually(what, within: .seconds(20)) {
                let s = try await desktop.observe(.elements)
                guard s.app.processID == pid, isRight(s) else { throw ConformanceFailure(s.outline(maxElements: 60)) }
                return s
            }
        }
        let top = try await look("the page") { $0.elements.contains { $0.label == "Entry 0" } }
        #expect(edges(top).above.isEmpty && edges(top).below.count == 1 && edges(top).below.first?.hasPrefix("Entry") == true, "\(edges(top))")
        // Safari on the rented Mac drops a scroll now and then (board #100). The app says "No effect seen" then, and the model scrolls
        // again. So does this test, and tells how often: what it is about is the list after a scroll.
        var now = top, times = 0
        while times < 4, now.elements.contains(where: { $0.label == "Entry 0" }) {
            times += 1
            try await desktop.perform(.scroll(.element(try #require(now.elements.first { $0.label == "Entry 4" }?.id)), dx: 0, dy: 600), in: now)
            for _ in 0..<30 where now.elements.contains(where: { $0.label == "Entry 0" }) { try await Task.sleep(for: .milliseconds(100)); now = try await desktop.observe(.elements) }
        }
        print("METRIC long_page_\(name) scrolls=\(times)")
        let middle = try await look("scrolled") { s in !s.elements.contains { $0.label == "Entry 0" } && s.elements.contains { $0.label.hasPrefix("Entry") } }
        #expect(edges(middle).above.count == 1 && edges(middle).below.count == 1, "\(edges(middle))")
        try await desktop.perform(.scroll(.element(try #require(middle.elements.first { $0.label.hasPrefix("Entry") }?.id)), dx: 0, dy: 100_000), in: middle)
        let end = try await look("the end") { $0.elements.contains { $0.label == "Entry 119" } }
        #expect(edges(end).above.count == 1 && edges(end).below.isEmpty, "\(edges(end))")
    }
} }
