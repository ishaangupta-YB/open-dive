import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OpenDiveTestKit
import ScreenCaptureKit
import SwiftUI
import Synchronization
import Testing
@testable import OpenDiveApp

/// A Keychain that forgets.
final class MemoryVault: KeyVault {
    private let items = Mutex<[String: String]>([:])
    func read(_ account: String) -> String? { items.withLock { $0[account] } }
    func write(_ value: String, for account: String) { items.withLock { $0[account] = value } }
    func delete(_ account: String) { items.withLock { $0[account] = nil } }
}

/// A model that says one word, or fails. Counts how often it was asked.
struct OneWordModel: ModelClient {
    let profile = ModelProfile(id: "one word")
    var error: ModelError?
    var delay = Duration.zero
    var asked: @Sendable () -> Void = {}
    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        asked()
        return AsyncThrowingStream { out in
            Task {
                try? await Task.sleep(for: delay)
                if let error { out.finish(throwing: error) } else { out.yield(.text("Done.")); out.finish() }
            }
        }
    }
}

/// Any Mac: what was granted, what was asked, and on which version.
@MainActor final class PretendMac {
    var control = ControlAccess.none, screen = false
    var asked: [String] = [], opened = 0, relaunched = 0
    /// How the box about the first picture is answered. Nil waits for `answer`.
    nonisolated let pictures = Mutex(0)
    nonisolated let answer = Mutex<Bool?>(true)
    var version = MacPrivacy.Version(26, 6)
    nonisolated let (changes, change) = AsyncStream.makeStream(of: Void.self)

    var access: SystemAccess {
        SystemAccess(version: version, control: { self.control }, screen: { self.screen }, ask: { pane, again in self.asked.append("\(pane)\(again ? " again" : "")") }, open: { _ in self.opened += 1 },
                     takeFirstPicture: { [self] in
                         pictures.withLock { $0 += 1 }
                         while true {
                             if let yes = answer.withLock({ $0 }) { if yes { return } else { throw DriverError.permissionLost("Screen Recording") } }
                             try await Task.sleep(for: .milliseconds(5))
                         }
                     },
                     changes: { [changes] in changes }, controlChanges: { AsyncStream { $0.finish() } }, relaunch: { self.relaunched += 1 })
    }
}

@MainActor func context(_ engine: any SessionEngine = ScriptedSession(), environment: [String: String] = [:], defaults: UserDefaults? = nil, history: (any ActionHistory)? = nil, _ change: (inout Preferences) -> Void = { _ in }) -> AppContext {
    let store = PreferenceStore(defaults ?? UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
    change(&store.value)
    return AppContext(session: Session(engine), preferences: store, keys: KeyStore(environment: environment, vault: MemoryVault()), history: history)
}

@MainActor func desk(_ app: AppContext, error: ModelError? = nil, delay: Duration = .zero, asked: @escaping @Sendable () -> Void = {}) -> ModelDesk {
    ModelDesk(preferences: app.preferences, keys: app.keys) { _, _ in OneWordModel(error: error, delay: delay, asked: asked) }
}

@MainActor func soon(_ what: String, _ isSo: () -> Bool) async throws {
    for _ in 0..<400 { if isSo() { return }; try await Task.sleep(for: .milliseconds(5)) }
    throw StageFailure(description: "never happened: \(what)")
}

/// A real window with this view, photographed alone, as it looks on the screen.
@MainActor func photograph(_ view: some View, size: NSSize, title: String, isDark: Bool, to name: String, wait: Duration = .milliseconds(450)) async throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    if !title.contains("Settings") { window.styleMask.remove(.resizable); (window.titlebarAppearsTransparent, window.titleVisibility) = (true, .hidden) }
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    let controller = NSHostingController(rootView: view)
    if !title.contains("Settings") { controller.safeAreaRegions = [] }
    window.contentViewController = controller
    window.title = title
    window.setContentSize(size)
    window.center()
    // As it looks in use: gray buttons belong to windows in the back.
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window.orderFrontRegardless()
    window.makeKey()
    window.makeFirstResponder(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: wait)
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let found = try #require(content.windows.first { $0.windowID == CGWindowID(window.windowNumber) })
    let config = SCStreamConfiguration()
    (config.width, config.height) = (Int(found.frame.width), Int(found.frame.height))
    config.showsCursor = false
    let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: found), configuration: config)
    let folder = URL(filePath: "pictures")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)-\(isDark ? "dark" : "light").png"))
}
