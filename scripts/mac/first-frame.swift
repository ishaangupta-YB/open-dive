// first-frame.swift <rounds> <name>: how long macOS takes to give the first picture. With Chrome open on the rented Mac up to 14 s (28 December 2026).
// xcrun swiftc -O -o first-frame first-frame.swift; needs the permission to record the screen.
import AppKit
import ScreenCaptureKit
// How long macOS takes to say what is on the screen, to start a capture, to give the first frame, and to give a single picture.
final class Out: NSObject, SCStreamOutput, @unchecked Sendable { var first: ContinuousClock.Instant?; func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) { if first == nil { first = .now } } }
func ms(_ d: Duration) -> Int { Int(d / .milliseconds(1)) }
let rounds = Int(CommandLine.arguments[1])!, name = CommandLine.arguments[2]
for i in 0..<rounds {
    let a = ContinuousClock.now
    let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), b = ContinuousClock.now
    let f = SCContentFilter(display: c.displays[0], excludingApplications: [], exceptingWindows: []), g = SCStreamConfiguration(); (g.width, g.height) = (1280, 800)
    let out = Out(), s = SCStream(filter: f, configuration: g, delegate: nil); try s.addStreamOutput(out, type: .screen, sampleHandlerQueue: DispatchQueue(label: "q"))
    try await s.startCapture(); let d = ContinuousClock.now
    // The single picture is asked for while the stream has not spoken yet.
    let shot = Task { () -> String in let t = ContinuousClock.now; do { let p = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: g); return "\(ms(.now - t)) ms \(p.width)x\(p.height)" } catch { return "\(ms(.now - t)) ms failed: \(error.localizedDescription)" } }
    let old = Task { () -> String in let t = ContinuousClock.now; let p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture"); p.arguments = ["-x", "/tmp/sc.png"]; try? p.run(); while p.isRunning { try? await Task.sleep(for: .milliseconds(5)) }; return "\(ms(.now - t)) ms" }
    for _ in 0..<1500 where out.first == nil { try await Task.sleep(for: .milliseconds(10)) }
    let e = ContinuousClock.now
    try await s.stopCapture(); let h = ContinuousClock.now
    let k = ContinuousClock.now
    print("START \(name) \(i): content \(ms(b-a)) start \(ms(d-b)) first frame \(ms(e-d)) stop \(ms(h-e)) single \(await shot.value), screencapture \(await old.value)"); fflush(stdout)
    try await Task.sleep(for: .seconds(1))
}
