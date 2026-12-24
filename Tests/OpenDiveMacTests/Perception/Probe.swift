import AppKit
import ApplicationServices
import Carbon.HIToolbox
@testable import OpenDiveMac
import OpenDiveCore
import ScreenCaptureKit
import Testing

/// Temporary measurements. Deleted once the questions are answered.
func p(_ s: String) { print("METRIC probe \(s)") }
func msSince(_ t: ContinuousClock.Instant) -> Double { (ContinuousClock.now - t) / .milliseconds(1) }
func median(_ x: [Double]) -> Double { x.isEmpty ? -1 : x.sorted()[x.count / 2] }
let machScale: Double = { var i = mach_timebase_info_data_t(); mach_timebase_info(&i); return Double(i.numer) / Double(i.denom) / 1e6 }()

final class ProbeSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    struct Row { var status: Int, shown: UInt64, at: UInt64, dirty: String }
    let lock = NSLock()
    var rows: [Row] = []
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first ?? [:]
        let dirty = (info[.dirtyRects] as? [CFDictionary])?.compactMap { CGRect(dictionaryRepresentation: $0) }.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }.joined(separator: ";") ?? "-"
        lock.withLock { rows.append(Row(status: info[.status] as? Int ?? -1, shown: info[.displayTime] as? UInt64 ?? 0, at: mach_absolute_time(), dirty: dirty)) }
    }
    func stream(_ s: SCStream, didStopWithError e: any Error) { p("stream.stopped \(e)") }
    func drain() -> [Row] { lock.withLock { let r = rows; rows = []; return r } }
}

func jpeg(_ image: CGImage, width: Int, quality: Double = 0.5) -> String {
    let h = image.height * width / image.width
    let c = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: h))
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: quality])!.base64EncodedString()
}

func dump(_ e: AXUIElement, depth: Int = 0, limit: inout Int, max: Int = 12) {
    guard limit > 0, depth < max else { return }
    limit -= 1
    var raw: CFArray?
    let names = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXIdentifier", "AXHelp", "AXSelected", "AXChildren", "AXVisibleRows", "AXPlaceholderValue"]
    AXUIElementCopyMultipleAttributeValues(e, names as CFArray, [], &raw)
    let v = raw as? [AnyObject] ?? []
    guard v.count == names.count else { p("dump.fail"); return }
    func s(_ i: Int) -> String { (v[i] as? String).map { String($0.prefix(40)) } ?? "" }
    var pt = CGPoint.zero, sz = CGSize.zero
    if CFGetTypeID(v[4]) == AXValueGetTypeID() { AXValueGetValue(v[4] as! AXValue, .cgPoint, &pt) }
    if CFGetTypeID(v[5]) == AXValueGetTypeID() { AXValueGetValue(v[5] as! AXValue, .cgSize, &sz) }
    let kids = v[9] as? [AXUIElement] ?? []
    print("TREE " + String(repeating: " ", count: depth) + "\(s(0))/\(s(1)) t=\(s(2)) d=\(s(3)) id=\(s(6)) h=\(s(7)) ph=\(s(11)) \(Int(pt.x)),\(Int(pt.y)) \(Int(sz.width))x\(Int(sz.height)) sel=\(v[8] as? Bool ?? false) kids=\(kids.count) vis=\((v[10] as? [AXUIElement])?.count ?? -1)")
    for k in kids { dump(k, depth: depth + 1, limit: &limit, max: max) }
}

func windowsOnScreen() -> [[String: Any]] { CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] }
func dumpWindows(_ why: String) {
    for w in windowsOnScreen() { print("TREE win[\(why)] #\(w["kCGWindowNumber"]!) \(w["kCGWindowOwnerName"] ?? "?") pid=\(w["kCGWindowOwnerPID"]!) layer=\(w["kCGWindowLayer"]!) a=\(w["kCGWindowAlpha"]!) name=\(w["kCGWindowName"] ?? "-") \((w["kCGWindowBounds"] as? [String: Any])?.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ") ?? "")") }
}

func secureInputOwner() -> String {
    let d = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    return "enabled=\(IsSecureEventInputEnabled()) pid=\(d["kCGSSessionSecureInputPID"] ?? "none")"
}

@discardableResult func openApp(_ path: String, _ urls: [URL] = [], activate: Bool = true, arguments: [String] = []) async throws -> NSRunningApplication {
    let c = NSWorkspace.OpenConfiguration()
    c.activates = activate
    c.arguments = arguments
    let app = URL(filePath: path)
    return urls.isEmpty ? try await NSWorkspace.shared.openApplication(at: app, configuration: c) : try await NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: c)
}

extension Live { @Suite struct PerceptionProbe {
    @Test func a_capture() async throws {
        dumpWindows("start")
        let fixture = FixtureApp(), desktop = MacDesktop()
        defer { fixture.stop() }
        try await fixture.start("grid", in: desktop)
        var times: [Double] = []
        for _ in 0..<5 { let t = ContinuousClock.now; _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true); times.append(msSince(t)) }
        p("content_ms \(times)")
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        for a in content.applications { print("TREE scapp \(a.bundleIdentifier) \(a.applicationName) \(a.processID)") }
        let display = content.displays[0]
        let all = SCContentFilter(display: display, including: content.applications, exceptingWindows: [])
        all.includeMenuBar = true
        let excluding = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        p("scale \(all.pointPixelScale) \(display.frame) menubar_default=\(excluding.includeMenuBar)")
        let config = SCStreamConfiguration()
        config.width = display.width; config.height = display.height; config.showsCursor = false
        for (name, f) in [("including", all), ("excluding", excluding)] {
            var shots: [Double] = [], last: CGImage?
            for _ in 0..<6 { let t = ContinuousClock.now; last = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: config); shots.append(msSince(t)) }
            p("oneshot.\(name) \(shots)")
            print("IMAGE \(name) \(jpeg(last!, width: 512))")
        }

        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 4
        let sink = ProbeSink(), stream = SCStream(filter: all, configuration: config, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "probe"))
        var t = ContinuousClock.now
        try await stream.startCapture()
        p("stream.start_ms \(msSince(t))")
        try await Task.sleep(for: .milliseconds(700))
        func show(_ name: String) {
            let rows = sink.drain()
            var gaps: [Double] = []
            for (a, b) in zip(rows, rows.dropFirst()) { gaps.append(Double(b.at - a.at) * machScale) }
            p("stream.\(name) n=\(rows.count) statuses=\(Dictionary(grouping: rows, by: \.status).mapValues(\.count)) gap_p50=\(median(gaps)) gap_max=\(gaps.max() ?? 0)")
            for r in rows.prefix(8) { print("TREE frame[\(name)] st=\(r.status) age_ms=\(r.shown == 0 ? -1 : (Double(r.at) - Double(r.shown)) * machScale) dirty=\(r.dirty.prefix(120))") }
        }
        show("first")
        try await Task.sleep(for: .milliseconds(1000))
        show("static")
        // Latency of a change: a second fixture appears.
        let other = FixtureApp()
        t = ContinuousClock.now
        try await other.start("patch", ["100", "150", "200", "100"], in: desktop)
        p("patch.started_ms \(msSince(t))")
        try await Task.sleep(for: .milliseconds(300))
        show("patch")
        dumpWindows("patch")
        // Does a filter that includes apps leave out an app that started later?
        let later = try await SCScreenshotManager.captureImage(contentFilter: all, configuration: config)
        print("IMAGE later_app_with_old_filter \(jpeg(later, width: 512))")
        t = ContinuousClock.now
        let c2 = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let f2 = SCContentFilter(display: c2.displays[0], including: c2.applications, exceptingWindows: [])
        f2.includeMenuBar = true
        try await stream.updateContentFilter(f2)
        p("stream.update_filter_ms \(msSince(t))")
        try await Task.sleep(for: .milliseconds(200))
        show("after_update")
        other.stop()
        try await Task.sleep(for: .milliseconds(200))
        show("patch_gone")
        t = ContinuousClock.now
        try await stream.stopCapture()
        p("stream.stop_ms \(msSince(t))")
    }

    @Test func b_axSpeed() async throws {
        let fixture = FixtureApp(), desktop = MacDesktop()
        defer { fixture.stop() }
        try await fixture.start("grid", in: desktop)
        let app = AXUIElementCreateApplication(fixture.processID)
        let window = try #require(AXTree.element(app, "AXFocusedWindow"))
        var nodes: [AXHandle] = [AXHandle(ref: window)], next = 0
        while next < nodes.count { nodes += (AXTree.copy(nodes[next].ref, "AXChildren") as? [AXUIElement] ?? []).map(AXHandle.init); next += 1 }
        p("grid.nodes \(nodes.count)")
        let sets: [String: [String]] = [
            "current10": ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXEnabled", "AXFocused", "AXChildren", "AXURL"],
            "full13": ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXEnabled", "AXFocused", "AXChildren", "AXURL", "AXHelp", "AXIdentifier", "AXPlaceholderValue"],
            "frame9": ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXFrame", "AXEnabled", "AXFocused", "AXChildren", "AXURL"],
            "scan3": ["AXRole", "AXSubrole", "AXChildren"], "value1": ["AXValue"],
        ]
        let list = nodes
        for (name, set) in sets.sorted(by: { $0.key < $1.key }) {
            for threads in [1, 2, 3, 4] {
                var times: [Double] = []
                for _ in 0..<7 {
                    let t = ContinuousClock.now
                    DispatchQueue.concurrentPerform(iterations: threads) { k in
                        for i in stride(from: k, to: list.count, by: threads) { var raw: CFArray?; AXUIElementCopyMultipleAttributeValues(list[i].ref, set as CFArray, [], &raw) }
                    }
                    times.append(msSince(t))
                }
                p("ax.\(name) threads=\(threads) p50=\(median(times)) min=\(times.min()!)")
            }
        }
        for name in ["AXFrame", "AXDefaultButton", "AXTitleUIElement"] {
            var v: CFTypeRef?; p("attr \(name) window=\(AXUIElementCopyAttributeValue(window, name as CFString, &v).rawValue) field=\(AXUIElementCopyAttributeValue(nodes[20].ref, name as CFString, &v).rawValue)")
        }
        var a: [Double] = [], b: [Double] = [], c: [Double] = [], d: [Double] = [], e: [Double] = []
        let system = AXUIElementCreateSystemWide()
        for _ in 0..<30 {
            var t = ContinuousClock.now; _ = NSWorkspace.shared.frontmostApplication?.bundleIdentifier; a.append(msSince(t))
            t = ContinuousClock.now; _ = AXTree.element(system, "AXFocusedApplication"); b.append(msSince(t))
            t = ContinuousClock.now; _ = windowsOnScreen(); c.append(msSince(t))
            t = ContinuousClock.now; _ = CGSessionCopyCurrentDictionary(); d.append(msSince(t))
            t = ContinuousClock.now; var hit: AXUIElement?; AXUIElementCopyElementAtPosition(system, 400, 400, &hit); e.append(msSince(t))
        }
        p("front nsworkspace=\(median(a)) ax=\(median(b)) windowlist=\(median(c)) session=\(median(d)) hittest=\(median(e))")
        // Lag between a switch and each source noticing it.
        let other = try await openApp("/System/Applications/Calculator.app")
        for i in 0..<40 {
            var pid: pid_t = 0
            if let f = AXTree.element(system, "AXFocusedApplication") { AXUIElementGetPid(f, &pid) }
            let ws = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            if i % 4 == 0 { print("TREE switch \(i * 25)ms ws=\(ws == other.processIdentifier) ax=\(pid == other.processIdentifier)") }
            try await Task.sleep(for: .milliseconds(25))
        }
        other.forceTerminate()
    }

    @Test func c_secureAndMenus() async throws {
        let fixture = FixtureApp(), desktop = MacDesktop()
        p("secure.before \(secureInputOwner())")
        try await fixture.start("secure", ["canary-7Q2x"], in: desktop)
        try await Task.sleep(for: .milliseconds(200))
        p("secure.native \(secureInputOwner()) fixture=\(fixture.processID)")
        var limit = 20
        dump(AXUIElementCreateApplication(fixture.processID), limit: &limit, max: 4)
        fixture.stop()
        // An editor, for its menu bar, context menu and a sheet.
        let app = try await MacDesktopTests.openEditor(), ax = AXUIElementCreateApplication(app.processIdentifier)
        limit = 60
        dump(ax, limit: &limit, max: 3)
        let s = try await desktop.observe(.elements), area = try #require(s.elements.first { $0.role == "TextArea" })
        let at = try #require(area.frame).center
        for (type, button) in [(CGEventType.rightMouseDown, CGMouseButton.right), (.rightMouseUp, .right)] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: at.x, y: at.y), mouseButton: button)?.post(tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(500))
        dumpWindows("context menu")
        limit = 90
        dump(ax, limit: &limit, max: 6)
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(at.x + 20), Float(at.y + 20), &hit)
        while let h = hit { p("menu.parent \(AXTree.copy(h, "AXRole") as? String ?? "?") \(AXTree.copy(h, "AXTitle") as? String ?? "")"); hit = AXTree.element(h, "AXParent") }
        if let f = AXTree.element(ax, "AXFocusedUIElement") { p("menu.focused \(AXTree.copy(f, "AXRole") as? String ?? "?")") }
        app.forceTerminate()
    }

    @Test func d_display() async throws {
        for (retina, w, h) in [(true, 1280, 800), (false, 800, 1280)] {
            let t = ContinuousClock.now
            guard let v = VirtualDisplay(width: w, height: h, retina: retina, serial: retina ? 1 : 2) else { p("display none"); continue }
            for _ in 0..<60 where CGDisplayBounds(v.id).width == 0 { try await Task.sleep(for: .milliseconds(50)) }
            p("display retina=\(retina) id=\(v.id) ms=\(msSince(t)) scale=\(v.scale) bounds=\(CGDisplayBounds(v.id))")
            let modes = CGDisplayCopyAllDisplayModes(v.id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
            p("display.modes \(modes.map { "\($0.width)x\($0.height)@\($0.pixelWidth)x\($0.pixelHeight)" })")
            v.move(x: Int32(-w), y: 0)
            try await Task.sleep(for: .milliseconds(500))
            p("display.moved scale=\(v.scale) bounds=\(CGDisplayBounds(v.id)) main=\(CGDisplayBounds(CGMainDisplayID()))")
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            for d in content.displays { p("display.sck \(d.displayID) \(d.frame) scale=\(SCContentFilter(display: d, excludingWindows: []).pointPixelScale)") }
            let fixture = FixtureApp()
            try? await fixture.start("patch", ["\(-w + 100)", "200", "200", "100"], in: MacDesktop())
            dumpWindows("virtual")
            fixture.stop()
            _ = v
        }
    }
} }
