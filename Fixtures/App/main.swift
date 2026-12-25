import AppKit
import Foundation
@testable import OpenDiveApp
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit

// Shows the app's real windows on a scripted session:  OpenDiveStage <example> [bar|setup|settings:<page>]
// Lines on standard input change what is shown: an example's name, or "place <place>". Every command the windows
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
        else if obeyOverlay(line, engine) {}
        else if let app, obeyBar(line, app) {}
        else { say("unknown: \(line)") }
    }
}

let application = NSApplication.shared
let stage = Stage()
application.delegate = stage
application.setActivationPolicy(.accessory)
application.run()
