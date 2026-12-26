import AppKit
import Foundation
@testable import OpenDiveApp
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import SwiftUI

// Shows the app's real windows on a scripted session:  OpenDiveStage <example> [bar|setup|settings:<page>]
// Lines on standard input change what is shown: an example's name, or "place <place>".
// "icon <folder>" draws the app's icon in every size that iconutil wants, for scripts/make-icon.sh. Every command the windows
// send comes out on standard output, one per line, after "command ". Preferences are thrown away at the end.

func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

func place(_ name: String) -> AppPlace? {
    switch name {
    case "bar": .bar
    case "setup": .setup
    default: name.hasPrefix("settings") ? .settings(SettingsPage(rawValue: String(name.dropFirst(9))) ?? .general) : nil
    }
}

@MainActor final class Stage: NSObject, NSApplicationDelegate {
    let engine = ScriptedSession { command, _ in say("command \(command)") }
    private var app: AppContext?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments.dropFirst(), store = "stage-\(ProcessInfo.processInfo.processIdentifier)"
        let app = AppContext(session: Session(engine), preferences: PreferenceStore(UserDefaults(suiteName: store)!), keys: KeyStore())
        self.app = app
        app.launch()
        obey(arguments.first ?? "idle")
        if let name = arguments.dropFirst().first { obey("place \(name)") }
        say("ready")
        Thread { while let line = readLine() { DispatchQueue.main.async { self.obey(line) } } }.start()
    }

    private func obey(_ line: String) {
        if line.hasPrefix("place "), let place = place(String(line.dropFirst(6))) { app?.show(place) }
        else if let example = SessionState.examples.first(where: { $0.name == line }) { engine.show(example.state) }
        else if line.hasPrefix("icon ") { drawIcon(into: URL(filePath: String(line.dropFirst(5)))) }
        else if obeyOverlay(line, engine) {}
        else if let app, obeyBar(line, app) {}
        else { say("unknown: \(line)") }
    }
}

/// The sign with the room around it that macOS expects: 824 of 1024.
@MainActor func drawIcon(into folder: URL) {
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = Double(size * scale), mark = pixels * 824 / 1_024
            let renderer = ImageRenderer(content: AppMark(size: mark).shadow(color: .black.opacity(0.28), radius: pixels * 0.012, y: pixels * 0.01).frame(width: pixels, height: pixels))
            guard let image = renderer.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return say("no picture of \(size)") }
            do { try png.write(to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png")) } catch { return say("\(error)") }
        }
    }
    say("drawn")
}

let application = NSApplication.shared
let stage = Stage()
application.delegate = stage
application.setActivationPolicy(.accessory)
application.run()
