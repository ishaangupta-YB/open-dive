// Feasibility probe: which computer-use primitives work on this Mac, and how fast?
// Prints one JSON object per line. A failed check is reported, never hidden.
import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation
import ScreenCaptureKit

func emit(_ name: String, _ ok: Bool, _ info: [String: Any] = [:]) {
    var row = info
    row["check"] = name
    row["ok"] = ok
    let data = try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
    print(String(data: data, encoding: .utf8)!)
    fflush(stdout)
}

func ms(_ d: Duration) -> Double {
    let c = d.components
    return ((Double(c.seconds) * 1e3 + Double(c.attoseconds) / 1e15) * 100).rounded() / 100
}

func percentiles(_ xs: [Double]) -> [String: Any] {
    guard !xs.isEmpty else { return ["n": 0] }
    let s = xs.sorted()
    return ["n": s.count, "p50_ms": s[s.count / 2], "p95_ms": s[min(s.count - 1, Int(Double(s.count) * 0.95))], "max_ms": s.last!]
}

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

/// Depth-first walk. `batched` uses one IPC round trip per node instead of one per attribute.
func walk(_ root: AXUIElement, batched: Bool, limit: Int = 5000) -> Int {
    let names = ["AXRole", "AXTitle", "AXValue", "AXPosition", "AXSize", "AXEnabled", "AXChildren"]
    var stack = [root], count = 0
    while let e = stack.popLast(), count < limit {
        count += 1
        var children: [AXUIElement] = []
        if batched {
            var values: CFArray?
            if AXUIElementCopyMultipleAttributeValues(e, names as CFArray, [], &values) == .success,
               let arr = values as? [AnyObject], let last = arr.last as? [AXUIElement] {
                children = last
            }
        } else {
            for n in names { let v = attr(e, n); if n == "AXChildren" { children = v as? [AXUIElement] ?? [] } }
        }
        stack.append(contentsOf: children)
    }
    return count
}

func findRole(_ root: AXUIElement, _ role: String) -> AXUIElement? {
    var queue = [root], seen = 0
    while !queue.isEmpty, seen < 3000 {
        let e = queue.removeFirst(); seen += 1
        if attr(e, "AXRole") as? String == role { return e }
        queue.append(contentsOf: attr(e, "AXChildren") as? [AXUIElement] ?? [])
    }
    return nil
}

final class FrameSink: NSObject, SCStreamOutput, @unchecked Sendable {
    let lock = NSLock()
    var latencies: [Double] = []
    var complete = 0
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let shown = info[.displayTime] as? UInt64 else { return }
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        let now = mach_absolute_time()
        let age = now > shown ? Double(now - shown) * Double(tb.numer) / Double(tb.denom) / 1e6 : 0
        lock.withLock { complete += 1; latencies.append((age * 100).rounded() / 100) }
    }
}

final class TapState: @unchecked Sendable { var tagged = 0; var untagged = 0 }
let tapState = TapState()
let magic: Int64 = 0x0D1E

@main struct Probe {
    static func main() async {
        let clock = ContinuousClock()
        emit("tcc.accessibility", AXIsProcessTrusted())
        emit("tcc.screen_recording", CGPreflightScreenCaptureAccess())
        emit("tcc.post_event", CGPreflightPostEventAccess())
        emit("tcc.listen_event", CGPreflightListenEventAccess())
        emit("tcc.microphone", AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
             ["status": AVCaptureDevice.authorizationStatus(for: .audio).rawValue])
        emit("display", NSScreen.main != nil, ["screens": NSScreen.screens.map { "\($0.frame.size) @\($0.backingScaleFactor)x" }])

        // Capture
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let display = content.displays[0]
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.width = display.width; cfg.height = display.height
            var shots: [Double] = []; var size = ""
            for _ in 0..<30 {
                let t = clock.now
                let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                shots.append(ms(clock.now - t)); size = "\(img.width)x\(img.height)"
            }
            emit("capture.screenshot", true, percentiles(shots).merging(["size": size]) { a, _ in a })

            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60); cfg.showsCursor = false
            let sink = FrameSink()
            let stream = SCStream(filter: filter, configuration: cfg, delegate: nil)
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
            try await stream.startCapture()
            for i in 0..<120 { // moving the pointer/window forces new frames
                CGWarpMouseCursorPosition(CGPoint(x: 100 + i * 3, y: 200 + (i % 7) * 20))
                try await Task.sleep(for: .milliseconds(16))
            }
            try await stream.stopCapture()
            let (n, lat) = sink.lock.withLock { (sink.complete, sink.latencies) }
            emit("capture.stream", n > 0, percentiles(lat).merging(["complete_frames": n]) { a, _ in a })
        } catch { emit("capture", false, ["error": "\(error)"]) }

        // Event tap: can we tell our own events from a person's?
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.mouseMoved.rawValue)
        let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
            callback: { _, _, e, _ in
                if e.getIntegerValueField(.eventSourceUserData) == magic { tapState.tagged += 1 } else { tapState.untagged += 1 }
                return Unmanaged.passUnretained(e)
            }, userInfo: nil)
        if let tap {
            let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
            Thread.detachNewThread { CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes); CGEvent.tapEnable(tap: tap, enable: true); CFRunLoopRun() }
        }
        emit("event_tap.create", tap != nil)

        // Drive TextEdit end to end
        let file = FileManager.default.temporaryDirectory.appending(path: "probe.txt")
        try? "".write(to: file, atomically: true, encoding: .utf8)
        let conf = NSWorkspace.OpenConfiguration(); conf.activates = true
        do {
            let t0 = clock.now
            let app = try await NSWorkspace.shared.open([file], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: conf)
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            var area: AXUIElement?
            for _ in 0..<100 { area = findRole(ax, "AXTextArea"); if area != nil { break }; try await Task.sleep(for: .milliseconds(100)) }
            emit("ax.find_text_area", area != nil, ["open_to_ready_ms": ms(clock.now - t0), "frontmost": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil"])

            for batched in [false, true] {
                var times: [Double] = [], n = 0
                for _ in 0..<10 { let t = clock.now; n = walk(ax, batched: batched); times.append(ms(clock.now - t)) }
                emit("ax.walk.\(batched ? "batched" : "single")", n > 1, percentiles(times).merging(["nodes": n]) { a, _ in a })
            }

            if let area {
                let text = "Héllo from open-dive ✈️ 123"
                let source = CGEventSource(stateID: .privateState)
                let t = clock.now
                for ch in text {
                    let u = Array(String(ch).utf16)
                    for down in [true, false] {
                        let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)!
                        e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
                        e.setIntegerValueField(.eventSourceUserData, value: magic)
                        e.post(tap: .cghidEventTap)
                    }
                }
                var got = ""
                for _ in 0..<200 { got = attr(area, "AXValue") as? String ?? ""; if got == text { break }; try await Task.sleep(for: .milliseconds(10)) }
                emit("input.type_unicode", got == text, ["wanted": text, "got": got, "ms": ms(clock.now - t)])
                try await Task.sleep(for: .milliseconds(200))
                emit("event_tap.identifies_own_events", tapState.tagged > 0, ["tagged": tapState.tagged, "untagged": tapState.untagged])

                let replaced = "set through accessibility"
                let t2 = clock.now
                let r = AXUIElementSetAttributeValue(area, "AXValue" as CFString, replaced as CFString)
                emit("ax.set_value", attr(area, "AXValue") as? String == replaced, ["ax_error": r.rawValue, "ms": ms(clock.now - t2)])
            }
            app.forceTerminate()
        } catch { emit("textedit", false, ["error": "\(error)"]) }

        let audio = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        emit("audio.inputs", !audio.isEmpty, ["devices": audio.map(\.localizedName)])
    }
}
