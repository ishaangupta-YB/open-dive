import AppKit
import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import ScreenCaptureKit
import Testing

final class ProbeSink: NSObject, SCStreamOutput, @unchecked Sendable {
    let lock = NSLock()
    var rows: [(Int, String)] = []
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first ?? [:]
        let dirty = (info[.dirtyRects] as? [CFDictionary])?.compactMap { CGRect(dictionaryRepresentation: $0) }.map { "\($0)" }.joined(separator: ";") ?? "-"
        lock.withLock { rows.append((info[.status] as? Int ?? -1, dirty)) }
    }
}

extension Live { @Suite struct PerceptionProbe {
    /// Units of dirtyRects in a scaled stream, how calm a still screen is, and whether windows get a sharing badge.
    @Test func stream() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("patch", ["500", "300", "200", "100"], in: MacDesktop())
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let config = SCStreamConfiguration()
        config.width = 512; config.height = 384; config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        let sink = ProbeSink(), stream = SCStream(filter: SCContentFilter(display: content.displays[0], excludingWindows: []), configuration: config, delegate: nil)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "probe"))
        try await stream.startCapture()
        for second in 0..<4 {
            try await Task.sleep(for: .milliseconds(500))
            let rows = sink.lock.withLock { let r = sink.rows; sink.rows = []; return r }
            print("METRIC probe half\(second) statuses=\(Dictionary(grouping: rows, by: \.0).mapValues(\.count)) dirty=\(Array(Set(rows.filter { $0.0 == 0 }.map(\.1)).prefix(3)))")
        }
        print("METRIC probe windows=\(WindowServer.windows().filter { $0.layer == 0 }.map { "\($0.processID == fixture.processID) \($0.frame)" })")
        fixture.stop()
        try await Task.sleep(for: .milliseconds(200))
        print("METRIC probe gone dirty=\(sink.lock.withLock { sink.rows.filter { $0.0 == 0 }.prefix(5).map(\.1) })")
        try await stream.stopCapture()
    }

    @Test func chromeAndElectron() async throws {
        let page = try loginPage()
        let install = ContinuousClock.now, npx = Process()
        npx.executableURL = URL(filePath: "/bin/zsh")
        npx.arguments = ["-lc", "mkdir -p /tmp/el && cd /tmp/el && npm install --no-audit --no-fund electron; node node_modules/electron/install.js; ls node_modules/electron/dist"]
        try npx.run()
        for (name, start) in [("electron", { try TestApp("/tmp/el/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron", [page.path]) })] {
            if name == "electron" {
                while npx.isRunning, milliseconds(since: install) < 60_000 { try await Task.sleep(for: .milliseconds(200)) }
                print("METRIC probe electron install_ms=\(milliseconds(since: install)) running=\(npx.isRunning)")
            }
            guard let app = try? start() else { print("METRIC probe \(name) did not start"); continue }
            defer { app.stop() }
            let begun = ContinuousClock.now, ax = AXUIElementCreateApplication(app.processID)
            var codes: [Int32] = []
            for _ in 0..<80 {
                try await Task.sleep(for: .milliseconds(250))
                guard let window = AXTree.element(ax, "AXFocusedWindow") else { continue }
                if codes.isEmpty { codes = ["AXManualAccessibility", "AXEnhancedUserInterface"].map { AXUIElementSetAttributeValue(ax, $0 as CFString, true as CFBoolean).rawValue } }
                let tree = try AXTree.read([window], for: .elements(generation: 1), windows: [], displays: [Rect(CGDisplayBounds(CGMainDisplayID()))])
                if tree.hasWebContent {
                    print("METRIC probe \(name) ready_ms=\(milliseconds(since: begun)) codes=\(codes) secure=\(tree.secure.map(\.frame)) complete=\(tree.isComplete)")
                    for e in tree.elements { print("TREE \(name) \(e.role)/\(e.subrole) '\(e.label)' \(e.hints) \(e.frame.map { "\($0.minX),\($0.minY) \($0.size.width)x\($0.size.height)" } ?? "-")") }
                    break
                }
            }
            print("METRIC probe \(name) codes=\(codes) after_ms=\(milliseconds(since: begun)) front=\(String(describing: Perception.front())) pid=\(app.processID)")
        }
    }
} }
