import AppKit
import ApplicationServices
import OpenDiveCore

extension MacDesktop {
    func open(_ name: String) async throws {
        let app = switch AppCandidate.find(name, in: Self.apps()) {
        case .one(let app): app
        case .none: throw DriverError.appNotFound(name)
        case .several(let ids): throw DriverError.unsupported("\(name) could be any of \(ids.joined(separator: ", ")); use one of these")
        }
        guard !isOffLimits(AppInfo(bundleID: app.bundleID, name: name)) else { throw DriverError.unsupported("\(name) is off limits") }
        // A launch cannot be recalled once asked for. So it happens in the background, and coming to the front
        // is a step of its own that a stop still prevents.
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        try input.checkRound()
        try await bringToFront(NSWorkspace.shared.openApplication(at: app.url, configuration: quietly), name)
    }

    func open(_ url: URL) async throws {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: url) else { throw DriverError.unsupported("no app opens \(url.scheme ?? "such") links") }
        guard !isOffLimits(AppInfo(bundleID: Bundle(url: handler)?.bundleIdentifier ?? "", name: "", url: url.absoluteString)) else { throw DriverError.unsupported("this address, or the app for it, is off limits") }
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        try input.checkRound()
        try await bringToFront(NSWorkspace.shared.open(url, configuration: quietly), "the app for the link")
    }

    private func bringToFront(_ app: NSRunningApplication, _ name: String) async throws {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        for i in 0..<100 {
            if i % 10 == 0 {
                // Asked twice over: macOS ignores the first from an app that is not in front itself.
                _ = try input.effect(isPreparation: true) {
                    app.activate()
                    return AXUIElementSetAttributeValue(element, "AXFrontmost" as CFString, true as CFBoolean)
                }
            }
            try await Task.sleep(for: .milliseconds(50))
            if Perception.front()?.processID == app.processIdentifier { return }
        }
        throw DriverError.unsupported("\(name) was opened but did not come to the front")
    }

    /// Everything that can be opened by name: installed in the usual folders, one level of subfolders deep, or running.
    private static func apps() -> [AppCandidate] {
        let files = FileManager.default, home = files.homeDirectoryForCurrentUser
        var bundles: [URL] = []
        for folder in [URL(filePath: "/Applications"), URL(filePath: "/System/Applications"), URL(filePath: "/System/Library/CoreServices/Applications"), home.appending(path: "Applications")] {
            for item in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                if item.pathExtension == "app" { bundles.append(item) } else if item.hasDirectoryPath {
                    bundles += ((try? files.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
                }
            }
        }
        bundles.append(URL(filePath: "/System/Library/CoreServices/Finder.app"))
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        bundles += running.compactMap(\.bundleURL)
        return bundles.compactMap { url in
            guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            let shown = files.displayName(atPath: url.path)
            return AppCandidate(names: [url.deletingPathExtension().lastPathComponent, shown.replacingOccurrences(of: ".app", with: "")], bundleID: id, url: url)
        }
    }
}
