import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import ScreenCaptureKit
import Testing

final class ProbeSink: NSObject, SCStreamOutput, @unchecked Sendable {
    let lock = NSLock()
    var rows: [String] = []
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first ?? [:]
        lock.withLock { rows.append(info.filter { $0.key != .dirtyRects && $0.key != .displayTime }.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: " ").replacingOccurrences(of: "\n", with: "")) }
    }
}

extension Live { @Suite struct PerceptionProbe {
    /// What a frame says about the display it came from, on both displays, and when that display goes away.
    @Test func frameInfo() async throws {
        var second = VirtualDisplay(width: 1280, height: 800, retina: true, serial: 77)
        try await Task.sleep(for: .milliseconds(900))
        let sinks = [ProbeSink(), ProbeSink()]
        var streams: [SCStream] = []
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        for (display, sink) in zip(content.displays, sinks) {
            let config = SCStreamConfiguration()
            config.width = 700; config.height = 500; config.preservesAspectRatio = false
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "probe"))
            try await stream.startCapture()
            streams.append(stream)
        }
        func show(_ when: String) {
            for (i, sink) in sinks.enumerated() {
                let rows = sink.lock.withLock { let r = sink.rows; sink.rows = []; return r }
                print("METRIC info \(when) \(i) \(content.displays.indices.contains(i) ? "\(content.displays[i].frame)" : "") cg=\(WindowServer.displays().map { "\($0.id) \($0.frame.size)" }) n=\(rows.count) \(Array(Set(rows)).suffix(3))")
            }
        }
        try await Task.sleep(for: .milliseconds(500))
        show("both")
        second = nil
        _ = second
        try await Task.sleep(for: .milliseconds(1_500))
        show("after")
        let again = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        print("METRIC info sck=\(again.displays.map { "\($0.frame)" }) cg=\(WindowServer.displays().map(\.frame.size))")
        for stream in streams { try? await stream.stopCapture() }
    }
} }
