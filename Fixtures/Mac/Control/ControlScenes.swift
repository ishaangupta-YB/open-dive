import AppKit

/// Scenes owned by P1-B. Each takes the path of a pipe and does what the test writes into it, one command
/// per line, so a test can change the screen at an exact moment.
@MainActor let controlScenes: [String: Scene] = ["controls": controlsScene, "fields": fieldsScene, "other": otherScene, "web": webScene]

/// The clock behind `NSEvent.timestamp`, the same in every process.
func uptime() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

/// One log line: what happened, when, and details without spaces.
func record(_ kind: String, _ details: Any...) {
    log(([kind, "\(uptime())"] + details.map { "\($0)" }).joined(separator: " "))
}

func quoted(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "?" }

/// `after 12.5 swap` runs `swap` 12.5 ms later. `freeze 500` blocks the main thread, `quit` and `crash` end the app.
@MainActor func obey(_ pipe: String?, _ run: @escaping @MainActor @Sendable ([String]) -> Void) {
    guard let pipe else { return }
    let perform: @MainActor @Sendable ([String]) -> Void = { words in
        switch words[0] {
        case "freeze": record("frozen"); usleep(UInt32(words[1])! * 1000); record("thawed")
        case "quit": exit(0)
        case "crash": kill(getpid(), SIGKILL) // not abort(), which brings up the crash reporter
        case "front": NSApp.activate(ignoringOtherApps: true)
        default: run(words)
        }
        record("did", words.joined(separator: "_"))
    }
    Thread.detachNewThread {
        guard let handle = FileHandle(forReadingAtPath: pipe) else { return }
        var rest = ""
        while case let data = handle.availableData, !data.isEmpty {
            rest += String(decoding: data, as: UTF8.self)
            while let end = rest.firstIndex(of: "\n") {
                var words = rest[..<end].split(separator: " ").map(String.init)
                rest = String(rest[rest.index(after: end)...])
                var delay = 0.0
                if words.first == "after" { delay = Double(words[1])! / 1000; words.removeFirst(2) }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [words] in MainActor.assumeIsolated { perform(words) } }
            }
        }
    }
}

/// Logs every key, button and scroll event this app is given, wherever in the app it goes.
@MainActor func recordEvents() {
    let names: [NSEvent.EventType: String] = [
        .keyDown: "keyDown", .keyUp: "keyUp", .flagsChanged: "flags", .leftMouseDown: "down", .leftMouseUp: "up",
        .rightMouseDown: "down", .rightMouseUp: "up", .otherMouseDown: "down", .otherMouseUp: "up",
        .leftMouseDragged: "dragged", .scrollWheel: "scroll",
    ]
    NSEvent.addLocalMonitorForEvents(matching: .any) { event in
        guard let name = names[event.type] else { return event }
        let posted = UInt64(event.timestamp * 1e9), flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue
        switch event.type {
        case .keyDown, .keyUp: record("event", posted, name, event.keyCode, flags, quoted(event.characters ?? ""))
        case .flagsChanged: record("event", posted, name, event.keyCode, flags)
        case .scrollWheel: record("event", posted, name, event.scrollingDeltaX, event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
        default:
            // The class properties are what some toolkits read instead of the event.
            record("event", posted, name, event.buttonNumber, event.clickCount, flags, NSEvent.pressedMouseButtons,
                   NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
        }
        return event
    }
}

private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

/// Another app: something else that could come to the front or cover the target.
@MainActor func otherScene(_ arguments: [String]) {
    recordEvents()
    let field = NSTextField()
    field.setAccessibilityLabel("Other field")
    field.widthAnchor.constraint(equalToConstant: 300).isActive = true
    let main = window("Other", [field], size: NSSize(width: 340, height: 80))
    main.setFrameOrigin(NSPoint(x: 20, y: 80))
    main.makeFirstResponder(field)
    var cover: NSPanel?
    obey(arguments.first) { words in
        switch words[0] {
        case "cover": // x y width height [through], from the top left of the main screen
            let n = words.dropFirst().compactMap(Double.init), top = NSScreen.screens[0].frame.maxY
            let panel = NSPanel(contentRect: NSRect(x: n[0], y: top - n[1] - n[3], width: n[2], height: n[3]),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.backgroundColor = .red
            panel.ignoresMouseEvents = words.last == "through"
            panel.isReleasedWhenClosed = false
            panel.orderFrontRegardless()
            cover = panel
        case "bar": // like our own command bar: takes the keyboard while another app stays in front
            let bar = KeyPanel(contentRect: NSRect(x: 40, y: 300, width: 300, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
            bar.contentView?.addSubview(field)
            bar.makeKeyAndOrderFront(nil)
            bar.makeFirstResponder(field)
            retained.append(bar)
        case "uncover": cover?.close(); cover = nil
        case "clear": field.stringValue = ""
        default: break
        }
    }
}
