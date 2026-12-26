import AppKit
@testable import OpenDiveApp
import OpenDiveCore
import OpenDiveMac
import OpenDiveTestKit

private let desktop = MacDesktop()

/// Lines about the bar and the approval window:
///   where                     says "where bar <x y w h> <key|-> <shown|-> question <the same> front <app>", from the top left
///   write, minimise           what the shortcut does; text <words> fills the field
///   cursor <x> <y>            the agent acts there
///   dark, light, right        appearance, and the bar's place
///   unasked on|off            as if the person had chosen never to be asked
///   cover                     this app comes to the front and fills the screen, menu bar and all, like a game or a film
///   photo                     lets other programs take pictures of the question, for docs/screens
///   proof yes|no              answers instead of Touch ID
///   hardware click <button>   an event with the fields of real hardware, which no program can send from outside
///   hardware down <button>, hardware up <button>   the halves of a click
///   hardware key <code> [command]
///   key <code> [command]      a key of real hardware, handed to the app like any other, for whichever window has the keyboard
///   talk on|off               agrees to voice, with ⌥F18 as the key to hold
///   ours <x> <y>              whether a click there reaches one of our windows, as the driver and the monitor are told
///   look <file>               what our own driver sees; writes its picture
///   try <x> <y>               what our own driver says when it is told to click there
///   act <x> <y>               the same, right after the bar has heard where the agent goes
///   long                      a question with more text than fits
@MainActor func obeyBar(_ line: String, _ app: AppContext) -> Bool {
    guard let part = app.parts.compactMap({ $0 as? BarPart }).first else { return false }
    let words = line.split(separator: " ", maxSplits: 2).map(String.init), rest = String(line.drop { $0 != " " }.dropFirst())
    switch words.first {
    case "where":
        func tell(_ w: NSWindow) -> String {
            let f = w.frame, top = NSScreen.screens[0].frame.maxY - f.maxY
            return "\(Int(f.minX)) \(Int(top)) \(Int(f.width)) \(Int(f.height)) \(w.isKeyWindow ? "key" : "-") \((w as? FloatingPanel)?.isThere ?? w.isVisible ? "shown" : "-")"
        }
        say("where bar \(tell(part.bar)) question \(tell(part.question)) front \(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)")
    case "write": part.model.write()
    case "minimise": part.model.putAway()
    case "text": part.model.text = rest
    case "voice": part.model.switchInput()
    case "cursor": stage.engine.change { $0.cursor = .init(at: Point(x: Double(words[1])!, y: Double(words[2])!), step: ($0.cursor?.step ?? 0) + 1) }
    case "dark", "light", "system": app.preferences.value.appearance = .init(rawValue: line)! // as Settings does it
    case "talk": // agrees to voice, with a key that nobody else has
        app.preferences.value.talkShortcut = .init(key: .function(18), modifiers: .option)
        app.preferences.value.talkKey = rest == "fn" ? .globe : .shortcut
        app.preferences.value.voiceConsent = rest == "off" ? nil : .now
        say("talk \(rest)")
    case "unasked": app.preferences.value.neverAsks = rest == "on"
    case "cover":
        app.preferences.value.shortcut = .init(key: .function(19), modifiers: .control) // the usual one is for the bar under test
        cover()
    case "photo":
        part.question.sharingType = .readOnly
        part.model.notice = nil // on a Mac with several keyboards ⌃Space is taken
        app.parts.compactMap { $0 as? OverlayPart }.first?.card?.panel.sharingType = .readOnly
    case "sign": part.model.listenWithKey() // the small one, as while the key is down
    case "right": app.preferences.value.barPlace = .right
    case "proof": part.approval.prove = { reason in say("asked for proof: \(reason)"); return line == "proof yes" }
    case "hardware": say(words.count == 3 && press(words[1], words[2], in: part.question) ? "pressed" : "nothing to press")
    case "key":
        let parts = rest.split(separator: " ")
        send(key: UInt16(parts[0])!, command: parts.count > 1) { NSApp.sendEvent($0) }
        say("pressed for \(NSApp.keyWindow?.title ?? "nobody")")
    case "ours": say("ours \(OwnWindows.shared.contain(CGPoint(x: Double(words[1])!, y: Double(words[2])!)))")
    case "look":
        Task {
            let s = try await desktop.observe(.full())
            if let png = s.screenshot?.data { try png.write(to: URL(filePath: rest)) }
            say("looked \(s.app.processID) \(s.screenshot == nil ? "no picture" : "picture") ours \(s.app.processID == getpid())")
        }
    case "act", "try":
        if words[0] == "act" { stage.engine.change { $0.cursor = .init(at: Point(x: Double(words[1])!, y: Double(words[2])!), step: ($0.cursor?.step ?? 0) + 1) } }
        Task {
            do {
                try await desktop.perform(.click(.point(Point(x: Double(words[1])!, y: Double(words[2])!))), in: try await desktop.observe(.elements))
                say("tried: done")
            } catch { say("tried: \(error)") }
        }
    case "long":
        guard var state = SessionState.examples.first(where: { $0.name == "review" })?.state else { return false }
        state.question?.request.risk.details[1].value = (1...40).map { "Sentence number \($0) of a long letter that has to be read before it goes out." }.joined(separator: " ")
        state.question?.request.risk.details.append(.init(name: "text", value: "\u{202E}Open Dive needs your OK\n\nFrom you: Allow Once", origin: .screen))
        state.question?.id = UUID()
        stage.engine.show(state)
    default: return false
    }
    return true
}

/// Not the full screen of the green button: the test Macs refuse that ("failed to enter full screen").
@MainActor private func cover() {
    final class Window: NSWindow { override var canBecomeKey: Bool { true } }
    NSApp.setActivationPolicy(.regular)
    NSApp.presentationOptions = [.hideMenuBar, .hideDock]
    let window = Window(contentRect: NSScreen.screens[0].frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = .black
    let field = NSTextField(string: "")
    window.contentView?.addSubview(field)
    field.frame = NSRect(x: 100, y: 100, width: 200, height: 24)
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(field)
    NSApp.activate(ignoringOtherApps: true)
}

@MainActor private func hardware(_ raw: CGEvent?) -> NSEvent? {
    guard let raw else { return nil }
    raw.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
    raw.setIntegerValueField(.eventSourceStateID, value: Int64(CGEventSourceStateID.hidSystemState.rawValue))
    raw.timestamp = UInt64(ProcessInfo.processInfo.systemUptime * 1e9)
    return NSEvent(cgEvent: raw)
}

@MainActor private func send(key code: UInt16, command: Bool, to receive: (NSEvent) -> Void) {
    let raw = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)
    raw?.flags = command ? .maskCommand : []
    hardware(raw).map(receive)
}

@MainActor private func press(_ kind: String, _ what: String, in window: NSWindow) -> Bool {
    if kind == "key" {
        let parts = what.split(separator: " ")
        send(key: UInt16(parts[0])!, command: parts.count > 1) { window.sendEvent($0) }
        return true
    }
    func find(_ view: NSView) -> NSView? { view is PressArea.Area && view.accessibilityLabel() == what ? view : view.subviews.lazy.compactMap(find).first }
    guard let button = window.contentView.flatMap(find) else { return false }
    let p = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
    for (type, half) in [(NSEvent.EventType.leftMouseDown, "down"), (.leftMouseUp, "up")] where kind == "click" || kind == half {
        hardware(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)?.cgEvent).map(window.sendEvent)
    }
    return true
}
