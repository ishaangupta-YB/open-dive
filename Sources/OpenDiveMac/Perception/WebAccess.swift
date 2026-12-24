import AppKit
import ApplicationServices

/// Chromium and Electron build the accessibility tree of a page only when somebody asks for it.
struct WebAccess {
    private struct Asked { var launch: Date?, times = 0, next = Moment(nanoseconds: 0), isReady = false }
    private var asked: [pid_t: Asked] = [:]
    private var chromium: [URL: Bool] = [:]

    /// Asks for the tree when it is missing. True while the page cannot be read yet.
    mutating func isWaiting(for app: NSRunningApplication, hasWebContent: Bool) -> Bool {
        guard let bundle = app.bundleURL else { return false }
        let isChromium = chromium[bundle] ?? Self.isChromium(bundle)
        chromium[bundle] = isChromium
        guard isChromium else { return false }
        var state = asked[app.processIdentifier] ?? Asked()
        // A process ID can be used again by another launch.
        if state.launch != app.launchDate { state = Asked(launch: app.launchDate) }
        defer { asked[app.processIdentifier] = state }
        if hasWebContent { state.isReady = true }
        guard !state.isReady else { return false }
        // Every request restarts Chrome's own two second countdown, so asking often means never getting it.
        if Moment.now >= state.next, state.times < 6 {
            state.next = .now + 5_000 << UInt64(state.times)
            state.times += 1
            let e = AXUIElementCreateApplication(app.processIdentifier)
            // The second attribute also changes how window managers move the app's windows, so it comes second.
            if AXUIElementSetAttributeValue(e, "AXManualAccessibility" as CFString, true as CFBoolean) != .success {
                AXUIElementSetAttributeValue(e, "AXEnhancedUserInterface" as CFString, true as CFBoolean)
            }
        }
        return true
    }

    /// Every Chromium build ships its Unicode tables inside its framework.
    private static func isChromium(_ bundle: URL) -> Bool {
        let folder = bundle.appending(path: "Contents/Frameworks")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { $0.hasSuffix("Framework.framework") && FileManager.default.fileExists(atPath: folder.appending(path: "\($0)/Resources/icudtl.dat").path) }
    }
}
