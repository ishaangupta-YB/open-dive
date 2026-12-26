import Foundation
import OpenDiveCore

/// What macOS calls the two permissions and what a person has to do for them, by version. Plain data, so that a new
/// macOS is a new row. Only 26.6 was seen by us; the other rows are what Apple writes.
public enum MacPrivacy {
    public struct Version: Sendable, Hashable, Comparable {
        public var major: Int, minor: Int
        public init(_ major: Int, _ minor: Int) { (self.major, self.minor) = (major, minor) }
        public static func < (a: Self, b: Self) -> Bool { (a.major, a.minor) < (b.major, b.minor) }
        public static var current: Version {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            return Version(v.majorVersion, v.minorVersion)
        }
    }

    public struct Pane: Sendable, Hashable {
        /// From this version on.
        public var from: Version
        /// As it stands in System Settings > Privacy & Security.
        public var name: String
        public var steps: [String]
        /// One more thing to know before choosing.
        public var note: String?
        /// Allowing chosen apps only is possible, and then no pointer events arrive.
        public var isPerApp = false
        /// We have seen it on a Mac. Otherwise only the sources say so.
        public var isSeenByUs = false
        public var sources: [String]
    }

    private static let guide = "https://support.apple.com/guide/mac-help/", research = "research/notes/07-macos-platform.md"
    private static let open = "Click Open System Settings in the box that macOS shows.", on = "Switch on \(Brand.name).", password = "Enter your password."
    private static let add = "Not in the list? Click + and choose \(Brand.name) in Applications."

    /// Pressing, typing and reading the text of windows. Newest first.
    public static let control: [Pane] = [
        Pane(from: Version(27, 3), name: "System & App Protection Override",
             steps: ["Switch on \(Brand.name) under System & App Protection Override. " + add, "Click Choose Apps and pick the apps it may control.", password],
             note: "With chosen apps, \(Brand.name) can press buttons and type there, and touch no other app. It cannot move the pointer, so dragging and drawing do not work. "
                 + "Bypass System Protections lets it work everywhere, and gives it full control of your Mac. You can change this later.",
             isPerApp: true, sources: ["https://support.apple.com/en-us/149699", "https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes", research]),
        // Apple's guide for 27 still says "Accessibility"; its release notes say otherwise.
        Pane(from: Version(27, 0), name: "Device Control and Data Access", steps: [open, on + " " + add, password], note: "In some versions the list is still called Accessibility.",
             sources: ["https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes", guide + "mh43185/27/mac/27", research]),
        Pane(from: Version(26, 0), name: "Accessibility", steps: [open, on, password], isSeenByUs: true, sources: [guide + "mh43185/26/mac/26", "plan/BOARD.md #31"]),
        Pane(from: Version(15, 0), name: "Accessibility", steps: [open, on, password], sources: [guide + "mh43185/15.0/mac/15.0"]),
    ]

    /// The user added the app to the lower list, which is only for sound, and wondered (2026-12-26).
    private static let upper = "Switch on \(Brand.name) in the upper list. The lower one is only for sound."
    private static let reopen = "If macOS offers it, click Quit & Reopen. Setup goes on where it was."
    /// Seeing the screen.
    public static let screen: [Pane] = [
        Pane(from: Version(27, 0), name: "Screen & System Audio Recording", steps: [open, upper + " " + add, password + " " + reopen], sources: [guide + "mchld6aa7d23/27/mac/27", research]),
        Pane(from: Version(26, 0), name: "Screen & System Audio Recording", steps: [open, upper, password + " " + reopen], isSeenByUs: true, sources: [guide + "mchld6aa7d23/26/mac/26", "plan/BOARD.md #31"]),
        Pane(from: Version(15, 0), name: "Screen & System Audio Recording", steps: [open, upper, password + " " + reopen], sources: [guide + "mchld6aa7d23/15.0/mac/15.0"]),
    ]

    /// An older or unknown version gets the nearest row.
    public static func pane(_ panes: [Pane], on version: Version = .current) -> Pane { panes.first { version >= $0.from } ?? panes[panes.count - 1] }
}
