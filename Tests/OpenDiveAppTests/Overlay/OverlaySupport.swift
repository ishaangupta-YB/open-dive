import AppKit
import Foundation
import OpenDiveCore
import ScreenCaptureKit
import Synchronization
import Testing
@testable import OpenDiveApp

/// The "controls" scene of `Fixtures/Mac`: another app with buttons, which says what was really pressed.
final class ControlsApp: Sendable {
    private struct Running: @unchecked Sendable { let process: Process }
    private let running: Running, pipe: Int32, path = NSTemporaryDirectory() + "opendive-\(UUID().uuidString)", text = Mutex("")
    var processID: pid_t { running.process.processIdentifier }

    init(_ scene: String = "controls") async throws {
        mkfifo(path, 0o600)
        pipe = open(path, O_RDWR) // both, so neither side waits for the other
        let process = Process(), out = Pipe()
        process.executableURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../.build/debug/OpenDiveFixture").standardizedFileURL
        process.arguments = [scene, path]
        process.standardOutput = out
        running = Running(process: process)
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let new = String(decoding: h.availableData, as: UTF8.self)
            guard let self, !new.isEmpty else { h.readabilityHandler = nil; return }
            text.withLock { $0 += new }
        }
        try process.run()
        try await eventually("the controls in front") {
            NSRunningApplication(processIdentifier: self.processID)?.activate()
            return NSWorkspace.shared.frontmostApplication?.processIdentifier == self.processID && self.frame(of: "Target") != nil ? true : nil
        }
    }

    var log: String { text.withLock { $0 } }
    func pressed(_ name: String) -> Int { log.split(separator: "\n").filter { $0.hasPrefix("pressed") && $0.hasSuffix(name) }.count }
    func send(_ command: String) { _ = (command + "\n").withCString { write(pipe, $0, strlen($0)) } }

    /// Where a button is now, from accessibility.
    func frame(of label: String) -> CGRect? {
        func find(_ e: AXUIElement, _ depth: Int) -> CGRect? {
            func value(_ name: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
            if value("AXDescription") as? String == label, let v = value("AXFrame") { var r = CGRect.zero; AXValueGetValue(v as! AXValue, .cgRect, &r); return r }
            guard depth < 6 else { return nil }
            for child in value("AXChildren") as? [AXUIElement] ?? [] { if let hit = find(child, depth + 1) { return hit } }
            return nil
        }
        return find(AXUIElementCreateApplication(processID), 0)
    }

    func stop() {
        guard running.process.isRunning else { return }
        kill(processID, SIGKILL)
        for _ in 0..<200 where running.process.isRunning { usleep(5_000) }
    }
    deinit { stop(); close(pipe); unlink(path) }
}

@discardableResult
func eventually<T: Sendable>(_ what: String, within limit: Duration = .seconds(10), isolation: isolated (any Actor)? = #isolation, _ check: () async throws -> T?) async throws -> T {
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
        if let found = try await check() { return found }
        try await Task.sleep(for: .milliseconds(20))
    }
    throw StageFailure(description: "never happened: \(what)")
}

/// Mouse events as from a mouse: without the agent's tag.
enum Hand {
    static func move(to p: CGPoint) { post(.mouseMoved, p) }
    static func click(at p: CGPoint) { post(.leftMouseDown, p); post(.leftMouseUp, p) }
    private static func post(_ type: CGEventType, _ p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(8_000)
    }
    /// Up to a place and a little to and fro, since a pointer that never moves is not noticed.
    static func rest(at p: CGPoint) { for d in [30.0, 20, 10, 4, 1, 0] { move(to: CGPoint(x: p.x + d, y: p.y)) } }
}

struct Pixels {
    let image: CGImage, width: Int, height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) {
        self.image = image
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        buffer.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        bytes = buffer
    }

    func isRed(_ x: Int, _ y: Int) -> Bool { let i = (y * width + x) * 4; return bytes[i] > 150 && bytes[i + 1] < 90 && bytes[i + 2] < 90 }

    /// The share that has the very grey with which the driver covers what is private.
    var covered: Double {
        let hits = stride(from: 0, to: bytes.count, by: 4).count { i in (0..<3).allSatisfy { abs(Int(bytes[i + $0]) - 128) < 3 } }
        return Double(hits) / Double(width * height)
    }

    /// The share of the picture that is magenta, which nothing on a Mac is.
    var magenta: Double {
        let hits = stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] > 180 && bytes[$0 + 1] < 90 && bytes[$0 + 2] > 180 }
        return Double(hits) / Double(width * height)
    }
}

/// The whole display as any program could take it, with no window left out.
func picture(of display: CGDirectDisplayID = CGMainDisplayID()) async throws -> Pixels {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == display }) else { throw StageFailure(description: "no display") }
    let config = SCStreamConfiguration()
    config.width = display.width
    config.height = display.height
    config.showsCursor = false
    return Pixels(try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config))
}

struct WindowInfo { var id: CGWindowID, processID: pid_t, layer: Int, frame: CGRect }

/// Front to back.
func windowsOnScreen() -> [WindowInfo] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { info in
        guard let id = info[kCGWindowNumber as String] as? CGWindowID, let pid = info[kCGWindowOwnerPID as String] as? pid_t, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return WindowInfo(id: id, processID: pid, layer: info[kCGWindowLayer as String] as? Int ?? 0, frame: frame)
    }
}

extension Overlay {
    /// Fills every display with a colour that must not show up anywhere.
    func paintMagenta() {
        for panel in panels.values {
            let sheet = CALayer()
            sheet.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
            sheet.frame = CGRect(x: 0, y: 0, width: 6_000, height: 6_000)
            panel.scene.root.addSublayer(sheet)
        }
    }

    func close() {
        show(OverlayContent())
        for panel in panels.values { panel.orderOut(nil) }
    }
}

/// For somebody to look at, in `dist`.
func save(_ image: CGImage, _ name: String) throws {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../dist").standardizedFileURL
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
}
