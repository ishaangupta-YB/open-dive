import ApplicationServices
import CoreGraphics

public enum Permissions {
    public enum Access: Sendable { case none, partial, full }

    /// From macOS 27.3 a user can allow control of chosen apps only. `AXIsProcessTrusted()` is still true
    /// then, but clicks and keys sent to any other app vanish without an error.
    public static var accessibility: Access {
        guard AXIsProcessTrusted() else { return .none }
        return CGPreflightPostEventAccess() ? .full : .partial
    }

    public static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
}
