import ApplicationServices
import OpenDiveCore

/// Nanoseconds since boot: the clock ScreenCaptureKit stamps frames with.
struct Moment: Comparable, Sendable {
    var nanoseconds: UInt64
    static var now: Moment { Moment(nanoseconds: clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) }
    static func < (a: Self, b: Self) -> Bool { a.nanoseconds < b.nanoseconds }
    static func + (a: Self, milliseconds: UInt64) -> Self { Moment(nanoseconds: a.nanoseconds + milliseconds * 1_000_000) }
}

/// One window as the window server sees it, which costs a third of a millisecond for all of them.
struct ScreenWindow: Sendable, Hashable {
    var id: UInt32, processID: pid_t, layer: Int, frame: Rect<ScreenSpace>
    /// Drawn with no transparency, as far as the window server knows.
    var isOpaque: Bool
    /// The menu bar, the pointer and the like. macOS does not know their owner as an app.
    var isWindowServers = false
    /// False when its app keeps it out of every picture: `NSWindow.SharingType.none`.
    var isInPictures = true

    /// Ordinary windows, panels, dialogs and menus. Everything above them (Dock, menu bar, overlays) is
    /// often a transparent sheet the size of the screen, and hides nothing.
    var hidesWhatIsBehind: Bool { isOpaque && processID != getpid() && ((0...8).contains(layer) || layer == 101) }
}

enum WindowServer {
    /// Everything on screen, front to back.
    static func windows() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? UInt32, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return ScreenWindow(id: id, processID: pid, layer: info[kCGWindowLayer as String] as? Int ?? 0, frame: Rect(frame),
                                isOpaque: info[kCGWindowAlpha as String] as? Double ?? 1 > 0.99,
                                isWindowServers: info[kCGWindowOwnerName as String] as? String == "Window Server",
                                isInPictures: info[kCGWindowSharingState as String] as? Int != 0)
        }
    }

    /// The displays in global top-left points, the same coordinates accessibility and events use.
    static func displays() -> [(id: CGDirectDisplayID, frame: Rect<ScreenSpace>)] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { ($0, Rect(CGDisplayBounds($0))) }
    }

    /// The display showing most of a window. The main one when it is on none.
    static func display(showing frame: Rect<ScreenSpace>?) -> (id: CGDirectDisplayID, frame: Rect<ScreenSpace>)? {
        let all = displays()
        let best = all.max { overlap($0.frame, frame) < overlap($1.frame, frame) }
        return overlap(best?.frame, frame) > 0 ? best : all.first
    }

    private static func overlap(_ a: Rect<ScreenSpace>?, _ b: Rect<ScreenSpace>?) -> Double {
        guard let a, let b, let both = a.intersection(b) else { return 0 }
        return both.size.width * both.size.height
    }

    /// The window server's number for an accessibility window. The call is private but stable for a decade;
    /// it is looked up by name, so losing it costs only the fallback by position.
    static func number(of window: AXUIElement, processID: pid_t, in windows: [ScreenWindow]) -> UInt32 {
        var id: CGWindowID = 0
        if let getWindow, getWindow(window, &id) == .success, id != 0 { return id }
        guard let frame = AXTree.frame(of: window) else { return 0 }
        return windows.first { $0.processID == processID && $0.frame.isClose(to: frame) }?.id ?? 0
    }

    private nonisolated(unsafe) static let getWindow: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()
}

extension Rect where Space == ScreenSpace {
    init(_ r: CGRect) { self.init(x: r.minX, y: r.minY, width: r.width, height: r.height) }

    func contains(_ other: Rect) -> Bool { other.minX >= minX && other.minY >= minY && other.maxX <= maxX && other.maxY <= maxY }

    /// The smallest rectangle around both, grown by `margin` on every side.
    func union(_ other: Rect, margin: Double = 0) -> Rect {
        let x = min(minX, other.minX) - margin, y = min(minY, other.minY) - margin
        return Rect(x: x, y: y, width: max(maxX, other.maxX) + margin - x, height: max(maxY, other.maxY) + margin - y)
    }
}
