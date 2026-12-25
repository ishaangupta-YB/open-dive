import AppKit
import OpenDiveCore

/// Whether macOS itself is asking the person something: a permission, a password, an "are you sure".
public enum SystemQuestion {
    private static let askers: Set<String> = ["com.apple.UserNotificationCenter", "com.apple.accessibility.universalAccessAuthWarn", "com.apple.SecurityAgent",
                                              "com.apple.LocalAuthentication.UIAgent", "com.apple.coreservices.uiagent"]

    /// Which processes ask, once found out: naming an app costs far more than listing all windows.
    @MainActor private static var known: [pid_t: Bool] = [:]

    /// Cheap enough to be asked twice a second.
    @MainActor public static var isShown: Bool {
        let large = WindowServer.windows().filter { $0.layer >= 0 && $0.frame.size.width > 100 && $0.frame.size.height > 60 }
        known = known.filter { entry in large.contains { $0.processID == entry.key } }
        return large.contains { window in
            if let answer = known[window.processID] { return answer }
            let answer = NSRunningApplication(processIdentifier: window.processID)?.bundleIdentifier.map(askers.contains) ?? false
            known[window.processID] = answer
            return answer
        }
    }
}
