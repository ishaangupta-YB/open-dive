// Second probe: background control, overlay exclusion, Retina capture, on-device speech.
import AppKit
import ApplicationServices
import AVFoundation
import FoundationModels
import ObjectiveC
import ScreenCaptureKit
import Speech

func emit(_ name: String, _ ok: Bool, _ info: [String: Any] = [:]) {
    var row = info; row["check"] = name; row["ok"] = ok
    print(String(data: try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]), encoding: .utf8)!); fflush(stdout)
}
func ms(_ d: Duration) -> Double { let c = d.components; return ((Double(c.seconds) * 1e3 + Double(c.attoseconds) / 1e15) * 10).rounded() / 10 }
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func find(_ root: AXUIElement, _ match: (AXUIElement) -> Bool) -> AXUIElement? {
    var q = [root], n = 0
    while !q.isEmpty, n < 3000 { let e = q.removeFirst(); n += 1; if match(e) { return e }; q += attr(e, "AXChildren") as? [AXUIElement] ?? [] }
    return nil
}
func center(_ e: AXUIElement) -> CGPoint? {
    guard let p = attr(e, "AXPosition"), let s = attr(e, "AXSize") else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt); AXValueGetValue(s as! AXValue, .cgSize, &sz)
    return CGPoint(x: pt.x + sz.width / 2, y: pt.y + sz.height / 2)
}
func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var px = [UInt8](repeating: 0, count: 4)
    let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(img, in: CGRect(x: -x, y: y - img.height + 1, width: img.width, height: img.height))
    return px.prefix(3).map(Int.init)
}

@MainActor func overlayChecks() async {
    let screen = NSScreen.main!.frame
    let panel = NSPanel(contentRect: NSRect(x: 400, y: screen.height - 500, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver; panel.ignoresMouseEvents = true; panel.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    panel.orderFrontRegardless()
    try? await Task.sleep(for: .milliseconds(700))
    do {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mine = c.windows.filter { $0.owningApplication?.processID == getpid() }
        let cfg = SCStreamConfiguration(); cfg.width = Int(screen.width); cfg.height = Int(screen.height); cfg.showsCursor = false
        let with = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: c.displays[0], excludingWindows: []), configuration: cfg)
        let without = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: c.displays[0], excludingWindows: mine), configuration: cfg)
        let a = pixel(with, 500, 400), b = pixel(without, 500, 400)
        emit("overlay.excluded_from_capture", a[0] > 200 && a[1] < 80 && !(b[0] > 200 && b[1] < 80), ["with": a, "without": b, "own_windows": mine.count])
    } catch { emit("overlay.excluded_from_capture", false, ["error": "\(error)"]) }
    panel.orderOut(nil)
}

func speechCheck(_ path: String) async {
    let locale = Locale(identifier: "en-US")
    let tr = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
    let clock = ContinuousClock()
    do {
        emit("speech.available", SpeechTranscriber.isAvailable, ["installed": await SpeechTranscriber.installedLocales.count, "supported": await SpeechTranscriber.supportedLocales.count])
        guard SpeechTranscriber.isAvailable else { return }
        let t0 = clock.now
        if let req = try await AssetInventory.assetInstallationRequest(supporting: [tr]) { try await req.downloadAndInstall() }
        emit("speech.model_install", true, ["ms": ms(clock.now - t0)])
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let secs = Double(file.length) / file.processingFormat.sampleRate
        let an = SpeechAnalyzer(modules: [tr])
        let t = clock.now
        let collect = Task { () -> (String, Double?) in
            var text = ""; var first: Double?
            for try await r in tr.results { if first == nil { first = ms(clock.now - t) }; if r.isFinal { text += String(r.text.characters) } }
            return (text, first)
        }
        if let last = try await an.analyzeSequence(from: file) { try await an.finalizeAndFinish(through: last) }
        let (text, first) = try await collect.value
        emit("speech.transcribe", !text.isEmpty, ["text": text, "audio_s": secs, "total_ms": ms(clock.now - t), "first_partial_ms": first ?? -1])
    } catch { emit("speech", false, ["error": "\(error)"]) }
}

@main struct Main {
    @MainActor static func main() async {
        NSApplication.shared.setActivationPolicy(.accessory)
        let clock = ContinuousClock()
        // Calculator stays in the background while Finder is frontmost.
        let conf = NSWorkspace.OpenConfiguration(); conf.activates = false
        if let app = try? await NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Applications/Calculator.app"), configuration: conf) {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            var five: AXUIElement?
            for _ in 0..<60 {
                five = find(ax) { attr($0, "AXRole") as? String == "AXButton" && ["5", "Five", "five"].contains((attr($0, "AXDescription") as? String) ?? (attr($0, "AXIdentifier") as? String) ?? "") }
                if five != nil { break }; try? await Task.sleep(for: .milliseconds(100))
            }
            func display() -> String {
                var s: [String] = []
                _ = find(ax) { if attr($0, "AXRole") as? String == "AXStaticText", let v = attr($0, "AXValue") as? String { s.append(v) }; return false }
                return s.joined(separator: "|").replacingOccurrences(of: "\u{200E}", with: "")
            }
            let front = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil" }
            // Put a real app in front, otherwise the only running app counts as frontmost.
            let fg = NSWorkspace.OpenConfiguration(); fg.activates = true
            let blank = FileManager.default.temporaryDirectory.appending(path: "front.txt"); try? "".write(to: blank, atomically: true, encoding: .utf8)
            let editor = try? await NSWorkspace.shared.open([blank], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: fg)
            for _ in 0..<50 where front() != "com.apple.TextEdit" { try? await Task.sleep(for: .milliseconds(100)) }
            defer { editor?.forceTerminate() }
            if let five {
                let t = clock.now
                let r = AXUIElementPerformAction(five, "AXPress" as CFString); let d = ms(clock.now - t)
                try? await Task.sleep(for: .milliseconds(300))
                let v = display(); emit("background.ax_press", v.contains("5") && front() != "com.apple.calculator", ["display": v, "front": front(), "ms": d, "ax_error": r.rawValue])
                for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0x16 /* 6 */, keyDown: down)!; e.postToPid(app.processIdentifier) }
                try? await Task.sleep(for: .milliseconds(300))
                let v2 = display(); emit("background.key_to_pid", v2.contains("56") && front() != "com.apple.calculator", ["display": v2, "front": front()])
                if let p = center(five) {
                    for (type, _) in [(CGEventType.leftMouseDown, 0), (.leftMouseUp, 0)] { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!.postToPid(app.processIdentifier) }
                    try? await Task.sleep(for: .milliseconds(300))
                    let v3 = display(); emit("background.click_to_pid", v3 != v2, ["display": v3, "front": front()])
                }
            } else { emit("background.find_button", false, ["running": app.isTerminated == false]) }
            app.forceTerminate()
        }
        await overlayChecks()
        emit("retina.virtual_display_class", NSClassFromString("CGVirtualDisplay") != nil)
        switch SystemLanguageModel.default.availability {
        case .available: emit("apple_llm", true)
        case .unavailable(let why): emit("apple_llm", false, ["reason": "\(why)"])
        }
        await speechCheck(CommandLine.arguments[1])
    }
}
