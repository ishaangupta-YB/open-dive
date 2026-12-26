import AppKit
import OpenDiveCore
import OpenDiveMac

/// Which build this is. The scripts see to it that no two builds have the same (`scripts/make-app.sh`).
struct AppVersion: Comparable, Hashable {
    var name = "0", build = 0, commit = ""

    init(name: String, build: Int, commit: String = "") { (self.name, self.build, self.commit) = (name, build, commit) }
    init(_ info: [String: Any]?) {
        name = info?["CFBundleShortVersionString"] as? String ?? "0"
        build = (info?["CFBundleVersion"] as? String).flatMap(Int.init) ?? 0
        commit = info?["OpenDiveCommit"] as? String ?? ""
    }
    /// Read from the disk, since a bundle that was replaced is remembered as it was.
    init(app url: URL) { self.init(NSDictionary(contentsOf: url.appending(path: "Contents/Info.plist")) as? [String: Any]) }
    static let current = AppVersion(Bundle.main.infoDictionary)

    /// "0.10" comes after "0.9".
    static func < (a: Self, b: Self) -> Bool {
        let order = a.name.compare(b.name, options: .numeric)
        return order == .orderedSame ? a.build < b.build : order == .orderedAscending
    }
    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.build == b.build }
    func hash(into h: inout Hasher) { h.combine(name); h.combine(build) }
    var text: String { "\(name) (build \(build))" }
}

/// One Mac, one Open Dive: only one runs, and the others that lie around are named.
@MainActor enum Installation {
    struct Copy: Identifiable, Hashable {
        let url: URL, version: AppVersion
        var id: String { url.path }
        /// Where it is, for a person: "Downloads".
        var place: String { url.deletingLastPathComponent().path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~") }
    }

    private static let successor = "--successor-of"

    /// Before anything else. False when another one runs that should go on: it has come forward, and this one ends.
    static func mayRun() -> Bool {
        guard let id = Bundle.main.bundleIdentifier, id == Brand.bundleID else { return true }
        let arguments = CommandLine.arguments, expected = arguments.firstIndex(of: successor).flatMap { arguments.indices.contains($0 + 1) ? pid_t(arguments[$0 + 1]) : nil }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: id) where other != .current {
            // It has started us itself, and is on its way out.
            if other.processIdentifier == expected { wait(for: other); continue }
            if let url = other.bundleURL, AppVersion(app: url) >= .current {
                NSWorkspace.shared.open(url) // it opens its window, as if its icon had been clicked
                RunLoop.main.run(until: .now + 0.5) // the order is on its way only while we are there
                return false
            }
            other.terminate()
            wait(for: other)
        }
        return true
    }

    private static func wait(for other: NSRunningApplication) {
        for _ in 0..<60 where !other.isTerminated { RunLoop.main.run(until: .now + 0.05) }
        if !other.isTerminated { other.forceTerminate() }
        for _ in 0..<20 where !other.isTerminated { RunLoop.main.run(until: .now + 0.05) }
    }

    /// The other ones macOS knows of. Not those on a disk image, which cannot be thrown away one by one, nor in the Trash.
    static func copies() -> [Copy] {
        let own = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return NSWorkspace.shared.urlsForApplications(withBundleIdentifier: Brand.bundleID).map { $0.resolvingSymlinksInPath() }
            .filter { $0.path != own && !$0.path.hasPrefix("/Volumes/") && !$0.path.contains("/.Trash/") && !$0.path.contains("/AppTranslocation/") && FileManager.default.fileExists(atPath: $0.path) }
            .map { Copy(url: $0, version: AppVersion(app: $0)) }.sorted { $0.id < $1.id }
    }

    static func trash(_ copy: Copy) throws { try FileManager.default.trashItem(at: copy.url, resultingItemURL: nil) }

    /// Opened on the disk image, or in Downloads, from where macOS runs it at a hidden place. Permissions given there are lost.
    static var isLoose: Bool {
        let path = Bundle.main.bundlePath
        return Bundle.main.bundleIdentifier == Brand.bundleID && (path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/"))
    }

    /// Takes the place of the one in Applications, which goes to the Trash, and goes on from there.
    static func moveToApplications() throws {
        let files = FileManager.default, all = URL(filePath: "/Applications"), own = files.homeDirectoryForCurrentUser.appending(path: "Applications")
        let folder = files.isWritableFile(atPath: all.path) ? all : own, target = folder.appending(path: "\(Brand.name).app"), new = folder.appending(path: ".\(Brand.name)-\(UUID().uuidString).app")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // All of it is there before the old one goes.
        try files.copyItem(at: Bundle.main.bundleURL, to: new)
        do {
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: nil) }
            try files.moveItem(at: new, to: target)
        } catch {
            try? files.removeItem(at: new)
            throw error
        }
        Permissions.relaunch(from: target)
    }
}
