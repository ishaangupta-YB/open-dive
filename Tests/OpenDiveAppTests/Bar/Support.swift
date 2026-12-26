import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenDiveCore
import Synchronization
import Testing

/// What the stage says about its two windows, in points from the top left.
struct Windows {
    struct Window { var frame: CGRect, hasKeyboard: Bool, isShown: Bool }
    var bar: Window, question: Window, front: pid_t
    init(_ line: String) {
        let w = line.split(separator: " ").map(String.init)
        func window(_ i: Int) -> Window {
            Window(frame: CGRect(x: Double(w[i])!, y: Double(w[i + 1])!, width: Double(w[i + 2])!, height: Double(w[i + 3])!), hasKeyboard: w[i + 4] == "key", isShown: w[i + 5] == "shown")
        }
        (bar, question, front) = (window(2), window(9), pid_t(w[16])!)
    }
}

extension StageApp {
    /// Tells it something and waits for its answer.
    func ask(_ line: String, _ prefix: String) async throws -> String {
        let from = lines.count
        tell(line)
        for _ in 0..<600 {
            if let hit = lines.dropFirst(from).first(where: { $0.hasPrefix(prefix) }) { return hit }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw StageFailure(description: "no answer to \"\(line)\", only \(lines.suffix(45))")
    }

    func windows() async throws -> Windows { Windows(try await ask("where", "where")) }

    /// Shows a state and waits until the windows have settled in it.
    @discardableResult func show(_ lines: String...) async throws -> Windows {
        lines.forEach(tell)
        var last = CGRect.zero
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(60))
            let now = try await windows()
            if now.bar.frame.union(now.question.frame) == last { return now }
            last = now.bar.frame.union(now.question.frame)
        }
        throw StageFailure(description: "the windows never settled")
    }

    var commands: [String] { lines.filter { $0.hasPrefix("command ") }.map { String($0.dropFirst(8)) } }

    func waitForCommand(_ start: String, after count: Int = 0) async throws {
        for _ in 0..<200 { if commands.dropFirst(count).contains(where: { $0.hasPrefix(start) }) { return }; try await Task.sleep(for: .milliseconds(10)) }
        throw StageFailure(description: "no command \(start), only \(commands)")
    }

    // MARK: As accessibility sees it

    struct Element { var ref: AXUIElement, role: String, label: String, value: String }

    /// Everything in the app's windows, top down.
    var elements: [Element] {
        func text(_ e: AXUIElement, _ name: String) -> String { copy(e, name) as? String ?? "" }
        func below(_ e: AXUIElement) -> [Element] {
            [Element(ref: e, role: text(e, "AXRole"), label: [text(e, "AXDescription"), text(e, "AXTitle")].first { !$0.isEmpty } ?? "", value: text(e, "AXValue"))]
                + (copy(e, "AXChildren") as? [AXUIElement] ?? []).flatMap(below)
        }
        return (copy(AXUIElementCreateApplication(processID), "AXWindows") as? [AXUIElement] ?? []).flatMap(below)
    }

    /// The middle of a button.
    func center(_ button: String) throws -> CGPoint {
        guard let e = elements.first(where: { $0.role == "AXButton" && $0.label == button }) else { throw StageFailure(description: "no button \(button) in \(elements.map(\.label))") }
        var p = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(copy(e.ref, "AXPosition") as! AXValue, .cgPoint, &p)
        AXValueGetValue(copy(e.ref, "AXSize") as! AXValue, .cgSize, &size)
        return CGPoint(x: p.x + size.width / 2, y: p.y + size.height / 2)
    }

    /// Settings is an ordinary window, and an app without a Dock icon does not come to the front by itself.
    func comeToTheFront() async throws {
        for _ in 0..<100 where focus().app != processID {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(processID), "AXFrontmost" as CFString, kCFBooleanTrue)
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func press(_ label: String) throws -> AXError {
        guard let e = elements.first(where: { $0.role == "AXButton" && $0.label == label }) else { throw StageFailure(description: "no button \(label) in \(elements.map(\.label))") }
        return AXUIElementPerformAction(e.ref, "AXPress" as CFString)
    }
}

func copy(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
}

/// ⌃Space also goes to the next keyboard on a Mac that has several. Tests that press it put the old one back.
@MainActor final class Keyboard {
    private let old = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    /// Also waits until the list of keyboards that macOS shows meanwhile is gone. It swallows the next click.
    func restore() async throws {
        TISSelectInputSource(old)
        try await Task.sleep(for: .milliseconds(1500))
    }
}

/// The app in front and what has the focus in it.
func focus() -> (app: pid_t, element: AXUIElement?) {
    let app = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    return (app, copy(AXUIElementCreateApplication(app), "AXFocusedUIElement").map { $0 as! AXUIElement })
}

/// Who gets the keys that are typed now.
func keyboardOwner() -> pid_t {
    var pid: pid_t = 0
    if let app = copy(AXUIElementCreateSystemWide(), "AXFocusedApplication") { AXUIElementGetPid(app as! AXUIElement, &pid) }
    return pid
}

func owner(at p: CGPoint) -> pid_t {
    var hit: AXUIElement?, pid: pid_t = 0
    if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success, let hit { AXUIElementGetPid(hit, &pid) }
    return pid
}

/// Posts events as any program can.
enum Program {
    static func press(_ p: CGPoint, _ type: CGEventType) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
    static func click(_ p: CGPoint, tag: Int64 = 0) {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            e?.setIntegerValueField(.eventSourceUserData, value: tag)
            // Claims to be hardware. The window server writes the truth over it.
            e?.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
            e?.setIntegerValueField(.eventSourceStateID, value: 1)
            e?.post(tap: .cghidEventTap)
        }
    }
    static func key(_ code: Int, _ flags: CGEventFlags = [], to pid: pid_t? = nil) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = flags
            e?.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
            e?.setIntegerValueField(.eventSourceStateID, value: 1)
            if let pid { e?.postToPid(pid) } else { e?.post(tap: .cghidEventTap) }
        }
    }
    static func type(_ s: String) {
        for c in s { for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down), units = Array(String(c).utf16)
            e?.flags = []
            e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            e?.post(tap: .cghidEventTap)
        } }
    }
}

/// The app the person works in: the Mac tests' scene with text fields.
final class OtherApp {
    private let process = Process()
    private let pipe = Pipe()
    var processID: pid_t { process.processIdentifier }

    init() async throws {
        process.executableURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../.build/debug/OpenDiveFixture").standardizedFileURL
        process.arguments = ["fields", "/dev/null"]
        process.standardOutput = pipe
        try process.run()
        for _ in 0..<200 {
            if focus().app == processID, copy(AXUIElementCreateApplication(processID), "AXFocusedWindow") != nil { return }
            NSRunningApplication(processIdentifier: processID)?.activate()
            try await Task.sleep(for: .milliseconds(25))
        }
        throw StageFailure(description: "the other app never came to the front")
    }

    func stop() {
        kill(processID, SIGKILL)
        for _ in 0..<200 where process.isRunning { usleep(5_000) }
    }
    deinit { if process.isRunning { stop() } }
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    let sorted = values.sorted()
    return sorted.isEmpty ? 0 : sorted[max(0, min(sorted.count - 1, Int((Double(sorted.count) * p).rounded(.up)) - 1))]
}

func milliseconds(_ d: Duration) -> Double { Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000 }
