import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac

// Saves screens of real Mac apps for layer 1 of DiveMac. Started by scripts/mac.py <id> record.
//   OpenDiveRecorder <scenes.json> <folder> [name,...|all] [1512x982@2] [times]
// The last one makes a second display of that size, @2 for Retina, moves every window there and adds the size to the name of the scene.
// Every scene: open something, press a few keys if it says so, wait until it is still, look, save, close it again.

struct Scene: Decodable {
    var name: String
    /// Arguments of `open`, such as ["-a", "Notes"].
    var open: [String]
    /// Bundle ID of the app that has to be in front.
    var app: String
    /// Buttons and menus to press by name, one after the other, before the picture.
    var press: [String]?
    var dark: Bool?
    /// Seconds for apps that load slowly.
    var wait: Double?
    /// Stays open for the scene after it.
    var keep: Bool?
}

/// What is saved beside the picture.
struct Saved: Encodable {
    var name: String, app: AppInfo, elements: [UIElement], viewport: Viewport?, sent: Viewport?, isPartial: Bool, notes: [String], moreAbove: [Int], moreBelow: [Int]
}

func say(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
func open(_ arguments: [String]) throws {
    let p = Process()
    p.executableURL = URL(filePath: "/usr/bin/open")
    p.arguments = arguments.map { $0.hasPrefix("~/") ? ($0 as NSString).expandingTildeInPath : $0 }
    try p.run()
    p.waitUntilExit()
}

let arguments = CommandLine.arguments
let scenes = try JSONDecoder().decode([Scene].self, from: Data(contentsOf: URL(filePath: arguments[1]))), folder = URL(filePath: arguments[2])
let wanted = arguments.count > 3 && arguments[3] != "all" ? Set(arguments[3].split(separator: ",").map(String.init)) : nil
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
_ = await MainActor.run { NSApplication.shared }
let large = arguments.count > 4 ? arguments[4] : nil
let sides = large?.split(separator: "@")[0].split(separator: "x").compactMap { Int($0) } ?? []
let second = sides.count == 2 ? VirtualDisplay(width: sides[0], height: sides[1], retina: large?.hasSuffix("@2") ?? false, serial: sides[0]) : nil // macOS remembers the mode of a serial number
if large != nil {
    guard let second else { say("SCENE no such display"); exit(2) }
    second.move(x: Int32(CGDisplayBounds(CGMainDisplayID()).width), y: 0) // beside the first, never a mirror of it (board #55)
    try await Task.sleep(for: .seconds(3))
    say("SCENE display \(CGDisplayBounds(second.id))")
}
/// Large, as somebody with such a screen has it.
func spread(_ app: NSRunningApplication) async throws {
    guard let second else { return }
    var window: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), "AXFocusedWindow" as CFString, &window) == .success, let window else { return }
    let all = CGDisplayBounds(second.id)
    var place = CGPoint(x: all.minX + 40, y: all.minY + 40), size = CGSize(width: all.width * 0.85, height: all.height * 0.85)
    for _ in 0..<2 { // the size is held against the display it is on
        AXUIElementSetAttributeValue(window as! AXUIElement, "AXPosition" as CFString, AXValueCreate(.cgPoint, &place)!)
        AXUIElementSetAttributeValue(window as! AXUIElement, "AXSize" as CFString, AXValueCreate(.cgSize, &size)!)
        try await Task.sleep(for: .milliseconds(700))
    }
}
let desktop = MacDesktop(), all = ObservationDetail.full(ImageLimits(maxLongEdge: 20_000, maxPixels: 100_000_000))

for var scene in scenes where wanted?.contains(scene.name) ?? true {
    if let large { scene.name += "-" + large.replacing("@2", with: "r") }
    do {
        try open(scene.open)
        var screen: Snapshot?
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(500))
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: scene.app).first {
                if !app.isActive { app.activate() }
                if let now = try? await desktop.observe(.elements), now.app.bundleID == scene.app, now.elements.count > 3 { screen = now; break }
            }
        }
        guard screen != nil else { say("SCENE \(scene.name): never came to the front"); continue }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: scene.app).first { try await spread(app) }
        try await Task.sleep(for: .seconds(scene.wait ?? 1.5))
        for name in scene.press ?? [] {
            let now = try await desktop.observe(.elements)
            guard let e = now.elements.first(where: { $0.label == name && $0.isEnabled }) else { say("SCENE \(scene.name): nothing called \(name)"); continue }
            do { try await desktop.perform(.click(.element(e.id)), in: now) } catch { say("SCENE \(scene.name): \(name): \(error)") }
            try await Task.sleep(for: .seconds(1))
        }
        for _ in 0..<3 { await closeNotifications(); try await Task.sleep(for: .milliseconds(300)) }
        // On 2026-12-27 the box "Firefox is an app downloaded from the Internet" stood in 34 pictures.
        if let box = boxOfMacOS() { say("SCENE \(scene.name): VOID, a question of macOS is open (\(box)). Answer it, and begin with this scene again."); exit(3) }
        var last = try await desktop.observe(all)
        for _ in 0..<6 {
            try await Task.sleep(for: .milliseconds(500))
            let next = try await desktop.observe(all), isStill = next.elements.map(\.frame) == last.elements.map(\.frame)
            last = next
            if isStill, next.screenshot != nil { break }
        }
        // The same screen again as the app sends it. The two can differ only by what moves by itself.
        var sent = try await desktop.observe(.full(.standard)).screenshot
        for _ in 0..<10 where sent == nil { try await Task.sleep(for: .milliseconds(300)); sent = try await desktop.observe(.full(.standard)).screenshot }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let saved = Saved(name: scene.name, app: last.app, elements: last.elements, viewport: last.screenshot?.viewport, sent: sent?.viewport, isPartial: last.isPartial, notes: last.notes, moreAbove: last.moreAbove.sorted(), moreBelow: last.moreBelow.sorted())
        try encoder.encode(saved).write(to: folder.appending(path: scene.name + ".json"))
        if let shot = last.screenshot { try shot.data.write(to: folder.appending(path: scene.name + (shot.mimeType == "image/png" ? ".png" : ".jpg"))) }
        if let sent { try sent.data.write(to: folder.appending(path: scene.name + ".sent." + (sent.mimeType == "image/png" ? "png" : "jpg"))) }
        if arguments.contains("times") {
            for isSharp in [false, true] {
                let other = MacDesktop(isSharp: isSharp), clock = ContinuousClock()
                var looks: [Double] = [], prints: [Double] = [], sheet: SignSheet?
                for i in 0..<14 {
                    let start = clock.now, s = try await other.observe(.full(.standard))
                    sheet = await other.signs(in: s)
                    let seen = clock.now
                    _ = try await other.fingerprint()
                    if i > 1, s.screenshot != nil { looks.append((seen - start) / .milliseconds(1)); prints.append((clock.now - seen) / .milliseconds(1)) }
                }
                looks.sort(); prints.sort()
                if !looks.isEmpty { say("TIMES \(scene.name) sharp=\(isSharp): look and sheet p50 \(Int(looks[looks.count / 2])) ms, fingerprint p50 \(Int(prints[prints.count / 2])) ms, sheet \(sheet?.data.count ?? 0) bytes") }
                if let sheet { try sheet.data.write(to: folder.appending(path: scene.name + (isSharp ? ".sharp" : ".soft") + ".jpg")) }
                await other.releaseAll()
                try await Task.sleep(for: .seconds(1))
            }
        }
        let nameless = last.elements.count { $0.label.isEmpty && ["Button", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Link"].contains($0.role) }
        say("SCENE \(scene.name): \(last.elements.count) elements, \(nameless) nameless controls (\(last.elements.count { $0.hint != nil && $0.label.isEmpty }) with a hint), picture \(last.screenshot.map { "\(Int($0.viewport.image.width))x\(Int($0.viewport.image.height))" } ?? "WITHHELD")\(last.isPartial ? ", partial" : "") \(last.notes)")
        if scene.keep != true { NSRunningApplication.runningApplications(withBundleIdentifier: scene.app).first.map { if scene.app != "com.apple.finder" { _ = $0.forceTerminate() } } }
        try await Task.sleep(for: .milliseconds(700))
    } catch { say("SCENE \(scene.name): \(error)") }
}
exit(0)
