import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenDiveCore
@testable import OpenDiveMac
import Synchronization
import Testing

private final class Box: Sendable { let seen = Mutex<[String]>([]) }

/// Temporary: answers questions about macOS before the driver relies on them.
extension Live { @Suite struct ControlProbe {
    static func ms(_ work: () -> Void) -> Double {
        let t = uptime(); work(); return Double(uptime() - t) / 1e6
    }
    static func median(_ n: Int = 30, _ work: () -> Void) -> String {
        let t = (0..<n).map { _ in ms(work) }.sorted()
        return String(format: "p50=%.3f max=%.3f", t[n / 2], t[n - 1])
    }
    static func field(_ name: String, _ desktop: MacDesktop) async throws -> (AXUIElement, CGPoint, pid_t) {
        let s = try await desktop.observe(.elements)
        guard let e = s.elements.first(where: { $0.label == name }), let c = e.frame?.center else { throw DriverError.noSuchTarget }
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(c.x), Float(c.y), &hit)
        guard let hit else { throw DriverError.noSuchTarget }
        return (hit, CGPoint(x: c.x, y: c.y), s.app.processID)
    }
    static func set(_ e: AXUIElement, _ name: String, _ v: CFTypeRef) -> Int32 { AXUIElementSetAttributeValue(e, name as CFString, v).rawValue }
    static func settable(_ e: AXUIElement, _ name: String) -> Bool {
        var b = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, name as CFString, &b) == .success && b.boolValue
    }
    enum Route: String { case ax, pid, hid }
    static func put(_ s: String, _ route: Route, _ e: AXUIElement, _ pid: pid_t, _ source: CGEventSource?) {
        if route == .ax { _ = set(e, "AXSelectedText", s as CFString); return }
        let units = Array(s.utf16)
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)!
            ev.flags = []
            ev.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            ev.setIntegerValueField(.eventSourceUserData, value: InputPoster.tag)
            if route == .pid { ev.postToPid(pid) } else { ev.post(tap: .cghidEventTap) }
        }
    }
    static func chunks(_ s: String, _ n: Int) -> [String] {
        var out: [String] = [], now = ""
        for c in s { if now.utf16.count + String(c).utf16.count > n { out.append(now); now = "" }; now.append(c) }
        return out + (now.isEmpty ? [] : [now])
    }

    @Test func costs() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        let (target, p, pid) = try await Self.field("Target", desktop)
        let wide = AXUIElementCreateSystemWide()
        print("METRIC cost_front \(Self.median { _ = NSWorkspace.shared.frontmostApplication?.processIdentifier })")
        typealias List = @convention(c) (UInt32, UInt32) -> Unmanaged<CFArray>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreate") {
            let list = unsafeBitCast(symbol, to: List.self)
            print("METRIC cost_window_ids \(Self.median { _ = list(1, 0)?.takeRetainedValue() }) count=\(list(1, 0).map { CFArrayGetCount($0.takeRetainedValue()) } ?? -1)")
        }
        print("METRIC cost_window_info \(Self.median { _ = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) })")
        print("METRIC cost_hit_test \(Self.median { var h: AXUIElement?; AXUIElementCopyElementAtPosition(wide, Float(p.x), Float(p.y), &h) })")
        print("METRIC cost_ax_focused_app \(Self.median { _ = AXTree.element(wide, "AXFocusedApplication") })")
        let names = ["AXRole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXEnabled", "AXFocused", "AXWindow"] as CFArray
        print("METRIC cost_ax_batch \(Self.median { var v: CFArray?; AXUIElementCopyMultipleAttributeValues(target, names, [], &v) })")
        print("METRIC cost_trusted \(Self.median { _ = AXIsProcessTrusted() })")
        print("METRIC cost_preflight \(Self.median { _ = CGPreflightPostEventAccess() })")
        print("METRIC cost_secure \(Self.median { _ = IsSecureEventInputEnabled() })")
        for name in ["kAXTrustedCheckOptionTargetBundleIdentifier", "kAXTrustedCheckTargetAllApplications"] {
            print("METRIC symbol \(name) \(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) != nil)")
        }
        // What is on screen, front to back, so covering can be judged.
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
            print("METRIC window \(w["kCGWindowNumber"] ?? 0) layer=\(w["kCGWindowLayer"] ?? 0) owner=\(w["kCGWindowOwnerName"] ?? "") alpha=\(w["kCGWindowAlpha"] ?? 0) bounds=\((w["kCGWindowBounds"] as? [String: Any] ?? [:]).values.map { "\($0)" })")
        }
        print("METRIC hit_equal \(Self.pidOf(target) == pid) \(AXTree.copy(target, "AXRole") as? String ?? "") \(AXTree.copy(target, "AXTitle") as? String ?? "")")
        // Covering by another process, once taking clicks and once letting them through.
        let other = try await Stage("other", in: desktop)
        try await stage.run("reset")
        try await Task.sleep(for: .milliseconds(200))
        for mode in ["", " through"] {
            try await other.run("cover \(p.x - 40) \(p.y - 20) 80 40\(mode)")
            try await Task.sleep(for: .milliseconds(50))
            var h: AXUIElement?
            let err = AXUIElementCopyElementAtPosition(wide, Float(p.x), Float(p.y), &h)
            print("METRIC covered\(mode) err=\(err.rawValue) sameApp=\(h.map(Self.pidOf) == pid) sameElement=\(h.map { CFEqual($0, target) } ?? false)")
            try await other.run("uncover")
        }
        // How soon each source notices another app in front.
        for i in 0..<4 {
            let next = i % 2 == 0 ? other : stage
            let nextPid = next.app.processID, t0 = uptime()
            next.send("front")
            var seen: [String: Double] = [:]
            while uptime() - t0 < 600_000_000, seen.count < 3 {
                let t = Double(uptime() - t0) / 1e6
                if seen["workspace"] == nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == nextPid { seen["workspace"] = t }
                if seen["ax"] == nil, AXTree.element(wide, "AXFocusedApplication").map(Self.pidOf) == nextPid { seen["ax"] = t }
                if seen["windows"] == nil, Self.topPid() == nextPid { seen["windows"] = t }
                usleep(300)
            }
            print("METRIC front_seen_ms \(seen)")
            try await Task.sleep(for: .milliseconds(200))
        }
    }
    static func pidOf(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }
    static func topPid() -> pid_t? {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?
            .first { $0["kCGWindowLayer"] as? Int == 0 }?["kCGWindowOwnerPID"] as? pid_t
    }

    @Test func typingRoutes() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        let source = CGEventSource(stateID: .privateState)
        let texts = ["Plain": "Héllo, wörld! 你好 ✈️ 👩‍👩‍👧 #1 — the end", "Slow": "abcdefghijklmnopqrstuvwxyz0123456789", "Masked": "123456789012",
                     "Formatting": "123456789", "Completing": "an umbrella and a raincoat", "Correcting": "teh \"quick\" dont recieve -- adn thier"]
        for (name, text) in texts.sorted(by: { $0.key < $1.key }) {
            for (route, size) in [(Route.ax, 16), (.ax, 1), (.pid, 16), (.pid, 1), (.hid, 16)] as [(Route, Int)] {
                try await stage.run("clear \(name)")
                try await Task.sleep(for: .milliseconds(80))
                let (_, _, pid) = try await Self.field(name, desktop)
                guard let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement") else { print("METRIC type \(name) no focus"); continue }
                let t0 = uptime()
                for c in Self.chunks(text, size) { Self.put(c, route, e, pid, source); usleep(8000) }
                let took = Double(uptime() - t0) / 1e6
                try await Task.sleep(for: .milliseconds(400))
                let v = try await stage.value(name)
                print("METRIC type \(name) \(route)\(size) shown=\(v.shown == text) seen=\(v.seen == text) ms=\(Int(took)) got=\(v.shown.debugDescription) told=\(v.seen == v.shown ? "same" : v.seen.debugDescription)")
            }
            let (e, _, _) = try await Self.field(name, desktop)
            print("METRIC settable \(name) selected=\(Self.settable(e, "AXSelectedText")) value=\(Self.settable(e, "AXValue")) range=\(Self.settable(e, "AXSelectedTextRange")) role=\(AXTree.copy(e, "AXRole") as? String ?? "")")
        }
        // Replacing a value: directly, and by selecting everything first.
        for how in ["AXValue", "range"] {
            try await stage.run("clear Plain")
            try await Task.sleep(for: .milliseconds(80))
            let (_, _, pid) = try await Self.field("Plain", desktop)
            guard let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement") else { continue }
            _ = Self.set(e, "AXSelectedText", "first" as CFString)
            var codes: [Int32] = []
            if how == "range" {
                var r = CFRange(location: 0, length: 5)
                codes = [Self.set(e, "AXSelectedTextRange", AXValueCreate(.cfRange, &r)!), Self.set(e, "AXSelectedText", "second" as CFString)]
            } else { codes = [Self.set(e, "AXValue", "second" as CFString)] }
            try await Task.sleep(for: .milliseconds(200))
            print("METRIC replace \(how) codes=\(codes) \(try await stage.value("Plain"))")
        }
        // Chords by process, and a real Return.
        try await stage.run("clear Plain")
        let (_, _, pid) = try await Self.field("Plain", desktop)
        if let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement") { _ = Self.set(e, "AXSelectedText", "abc" as CFString) }
        for (code, flags) in [(kVK_ANSI_A, CGEventFlags.maskCommand), (kVK_Delete, CGEventFlags()), (kVK_Return, CGEventFlags()), (kVK_Tab, CGEventFlags())] as [(Int, CGEventFlags)] {
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)!
                ev.flags = flags
                ev.postToPid(pid)
            }
            usleep(50_000)
        }
        print("METRIC chords \(try await stage.value("Plain")) commands=\(stage.records("command").suffix(4).map(\.words)) events=\(stage.records("event").suffix(8).map(\.words))")
    }

    @Test func webTyping() async throws {
        let desktop = MacDesktop(), stage = try await Stage("web", in: desktop)
        try await stage.wait(for: "ready") { $0.kind == "web" }
        let source = CGEventSource(stateID: .privateState), text = "Héllo, wörld! 你好 ✈️ and more text"
        for (route, size) in [(Route.ax, 16), (.pid, 16), (.pid, 1), (.hid, 16)] as [(Route, Int)] {
            try await stage.run("reset")
            try await Task.sleep(for: .milliseconds(300))
            let pid = stage.app.processID
            let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement")
            print("METRIC web focus=\(e.flatMap { AXTree.copy($0, "AXRole") as? String } ?? "none") settable=\(e.map { Self.settable($0, "AXSelectedText") } ?? false)")
            guard let e else { continue }
            for c in Self.chunks(text, size) { Self.put(c, route, e, pid, source); usleep(8000) }
            try await Task.sleep(for: .milliseconds(400))
            let from = stage.mark
            stage.send("value")
            let v = try await stage.wait(for: "web value", since: from) { $0.kind == "web" }
            print("METRIC web_type \(route)\(size) ok=\(v.text(0) == "value " + text) got=\(v.text(0).debugDescription) ax=\((AXTree.copy(e, "AXValue") as? String ?? "nil").debugDescription)")
        }
        // Chrome, when it is installed.
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else { print("METRIC chrome absent"); return }
        let page = FileManager.default.temporaryDirectory.appending(path: "p1b.html")
        try "<title>start</title><input id=i aria-label=Box autofocus style='width:400px'><script>i.oninput=()=>document.title='v:'+i.value</script>".write(to: page, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = chrome.appending(path: "Contents/MacOS/Google Chrome")
        process.arguments = ["--no-first-run", "--no-default-browser-check", "--force-renderer-accessibility", "--user-data-dir=\(NSTemporaryDirectory())p1b-\(UUID().uuidString)", page.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { kill(process.processIdentifier, SIGKILL) }
        let pid = process.processIdentifier, app = AXUIElementCreateApplication(pid)
        for _ in 0..<100 {
            NSRunningApplication(processIdentifier: pid)?.activate()
            if let w = AXTree.element(app, "AXFocusedWindow"), (AXTree.copy(w, "AXTitle") as? String ?? "").hasPrefix("start") { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .seconds(2))
        for route in [Route.pid, .hid, .ax] {
            let e = AXTree.element(app, "AXFocusedUIElement")
            print("METRIC chrome front=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid) focus=\(e.flatMap { AXTree.copy($0, "AXRole") as? String } ?? "none") settable=\(e.map { Self.settable($0, "AXSelectedText") } ?? false)")
            for c in Self.chunks(route.rawValue + " " + text, 16) { Self.put(c, route, e ?? app, pid, source); usleep(8000) }
            try await Task.sleep(for: .milliseconds(500))
            print("METRIC chrome_type \(route) title=\((AXTree.element(app, "AXFocusedWindow").flatMap { AXTree.copy($0, "AXTitle") as? String } ?? "").debugDescription) value=\((e.flatMap { AXTree.copy($0, "AXValue") as? String } ?? "").debugDescription)")
            for (code, flags) in [(kVK_ANSI_A, CGEventFlags.maskCommand), (kVK_Delete, CGEventFlags())] as [(Int, CGEventFlags)] {
                for down in [true, false] {
                    let ev = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)!
                    ev.flags = flags
                    ev.postToPid(pid)
                }
                usleep(50_000)
            }
            print("METRIC chrome_cleared \((e.flatMap { AXTree.copy($0, "AXValue") as? String } ?? "").debugDescription)")
        }
    }

    @Test func mouse() async throws {
        // Every event of the session, to see which of the ones we cause do not carry our tag.
        let box = Box()
        let mask: CGEventMask = [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .leftMouseDragged,
                                 .scrollWheel, .keyDown, .keyUp, .flagsChanged].reduce(0) { $0 | (1 << $1.rawValue) }
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
            let box = Unmanaged<Box>.fromOpaque(info!).takeUnretainedValue()
            box.seen.withLock { $0.append("\(type.rawValue):\(event.getIntegerValueField(.eventSourceUserData) == InputPoster.tag ? "own" : "OTHER"):\(event.timestamp == 0 ? "zero" : "\(Int64(uptime()) - Int64(event.timestamp))")") }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(box).toOpaque())
        let tap = try #require(port)
        nonisolated(unsafe) let shared = tap
        Thread.detachNewThread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, shared, 0), .commonModes)
            CFRunLoopRun()
        }
        defer { CFMachPortInvalidate(tap) }
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        let pad = try await Self.field("Pad", desktop).1, parcel = try await Self.field("Parcel", desktop).1, shelf = try await Self.field("Shelf", desktop).1
        let slider = try await Self.field("Volume", desktop).1, page = try await Self.field("Page", desktop).1
        for (name, id) in [("private", CGEventSourceStateID.privateState), ("hid", .hidSystemState)] {
            let source = CGEventSource(stateID: id)
            func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, clicks: Int64 = 1, flags: CGEventFlags = []) {
                let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)!
                e.flags = flags
                e.setIntegerValueField(.mouseEventClickState, value: clicks)
                e.setIntegerValueField(.eventSourceUserData, value: InputPoster.tag)
                e.post(tap: .cghidEventTap)
            }
            let from = stage.mark, tapFrom = box.seen.withLock { $0.count }
            mouse(.mouseMoved, pad, clicks: 0); usleep(30_000)
            for n in Int64(1)...3 { mouse(.leftMouseDown, pad, clicks: n); usleep(10_000); mouse(.leftMouseUp, pad, clicks: n); usleep(10_000) }
            mouse(.rightMouseDown, pad, .right); usleep(10_000); mouse(.rightMouseUp, pad, .right); usleep(10_000)
            mouse(.otherMouseDown, pad, .center); usleep(10_000); mouse(.otherMouseUp, pad, .center); usleep(10_000)
            mouse(.leftMouseDown, pad, flags: .maskCommand); usleep(10_000); mouse(.leftMouseUp, pad, flags: .maskCommand); usleep(50_000)
            print("METRIC mouse_\(name) \(stage.records("event", since: from).map { $0.words.dropFirst().joined(separator: ",") })")
            print("METRIC lag_\(name) \(stage.records("event", since: from).map { Int64($0.at) - Int64($0.words[0])! })")
            // Real drag session, then a slider.
            for (what, a, b) in [("parcel", parcel, shelf), ("slider", CGPoint(x: slider.x - 90, y: slider.y), CGPoint(x: slider.x + 50, y: slider.y))] {
                let from = stage.mark
                mouse(.mouseMoved, a, clicks: 0); usleep(30_000); mouse(.leftMouseDown, a); usleep(50_000)
                for i in 1...20 { let t = Double(i) / 20; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); usleep(8_000) }
                usleep(100_000); mouse(.leftMouseUp, b); usleep(300_000)
                try await stage.run("volume")
                print("METRIC drag_\(name)_\(what) \(stage.records(since: from).filter { $0.kind != "event" }.map { [$0.kind] + $0.words })")
            }
            // Scroll: down and right by 100 points, in one event and in ten.
            mouse(.mouseMoved, page, clicks: 0); usleep(30_000)
            for (count, size) in [(1, 100), (10, 10)] as [(Int, Int32)] {
                try await stage.run("reset")
                let from = stage.mark
                for _ in 0..<count {
                    let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: -size, wheel2: -size, wheel3: 0)!
                    e.setIntegerValueField(.eventSourceUserData, value: InputPoster.tag)
                    e.post(tap: .cghidEventTap); usleep(8_000)
                }
                usleep(300_000)
                print("METRIC scroll_\(name)_\(count) \(stage.records("scrolled", since: from).last?.words ?? []) first=\(stage.records("event", since: from).first?.words ?? [])")
            }
            let taps = box.seen.withLock { Array($0.dropFirst(tapFrom)) }
            print("METRIC tap_\(name) total=\(taps.count) untagged=\(taps.filter { $0.contains("OTHER") }) sample=\(taps.prefix(4))")
        }
        // Pressing things that open something modal.
        for name in ["Colour", "Ask"] {
            let (e, _, pid) = try await Self.field(name, desktop)
            AXUIElementSetMessagingTimeout(e, 0.25)
            let from = stage.mark, t = uptime(), err = AXUIElementPerformAction(e, "AXPress" as CFString)
            print("METRIC press_\(name) err=\(err.rawValue) ms=\((uptime() - t) / 1_000_000)")
            try await Task.sleep(for: .milliseconds(300))
            let s = try await desktop.observe(.elements)
            print("METRIC after_\(name) \(s.elements.map { "\($0.role):\($0.label)" }.prefix(30))")
            if name == "Colour", let items = AXTree.element(e, "AXMenu") ?? (AXTree.copy(e, "AXChildren") as? [AXUIElement])?.first,
               let list = AXTree.copy(items, "AXChildren") as? [AXUIElement], list.count > 1 {
                print("METRIC press_item err=\(AXUIElementPerformAction(list[1], "AXPress" as CFString).rawValue)")
            } else {
                for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Return), keyDown: down)!.postToPid(pid) }
            }
            try await Task.sleep(for: .milliseconds(400))
            print("METRIC result_\(name) \(stage.records(since: from).filter { $0.kind != "event" }.map { [$0.kind] + $0.words })")
        }
    }

    @Test @MainActor func layouts() async throws {
        let list = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
        func id(_ s: TISInputSource) -> String {
            TISGetInputSourceProperty(s, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        }
        let before = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        print("METRIC layout_now \(id(before))")
        for name in ["French", "Dvorak", "DVORAK-QWERTYCMD", "Russian", "US"] {
            guard let s = list.first(where: { id($0) == "com.apple.keylayout.\(name)" }) else { print("METRIC layout \(name) missing"); continue }
            let a = TISEnableInputSource(s), b = TISSelectInputSource(s)
            try await Task.sleep(for: .milliseconds(200))
            print("METRIC layout \(name) enable=\(a) select=\(b) current=\(id(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())) a=\(KeyboardLayout.code(for: .character("a")).map { "\($0)" } ?? "nil")")
        }
        TISSelectInputSource(before)
    }
}
}
