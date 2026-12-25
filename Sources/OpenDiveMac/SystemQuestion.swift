import AppKit
import OpenDiveCore

/// Whether macOS itself is asking the person something: a permission, a password, an "are you sure".
public enum SystemQuestion {
    private static let askers: Set<String> = ["com.apple.UserNotificationCenter", "com.apple.accessibility.universalAccessAuthWarn", "com.apple.SecurityAgent",
                                              "com.apple.LocalAuthentication.UIAgent", "com.apple.coreservices.uiagent"]

    /// Takes a third of a millisecond, so it can be asked twice a second.
    public static var isShown: Bool {
        WindowServer.windows().contains { window in
            window.layer >= 0 && window.frame.size.width > 100 && window.frame.size.height > 60 && NSRunningApplication(processIdentifier: window.processID)?.bundleIdentifier.map(askers.contains) ?? false
        }
    }
}
