import ApplicationServices
import CoreGraphics
import OpenDiveCore

public enum Permissions {
    /// From macOS 27.3 a user can allow control of chosen apps only. `AXIsProcessTrusted()` is still true
    /// then, but clicks and keys sent to any other app vanish without an error.
    public static var accessibility: ControlAccess {
        ControlAccess(trusted: AXIsProcessTrusted(), trustedForAll: isTrustedForAll, canPost: CGPreflightPostEventAccess())
    }

    public static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    /// Nil when this macOS cannot tell apps apart. The names are looked up at run time, so that a build with
    /// any SDK runs on any version.
    private static var isTrustedForAll: Bool? {
        guard let option = constant("kAXTrustedCheckOptionTargetBundleIdentifier"), let all = constant("kAXTrustedCheckTargetAllApplications") else { return nil }
        return AXIsProcessTrustedWithOptions([option: all] as CFDictionary)
    }

    private static func constant(_ name: String) -> String? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)?.load(as: Unmanaged<CFString>.self).takeUnretainedValue() as String?
    }
}
