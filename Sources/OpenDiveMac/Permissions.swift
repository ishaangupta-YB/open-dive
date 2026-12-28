import AppKit
import ApplicationServices
import CoreGraphics
import OpenDiveCore
import OpenDiveModels
import ScreenCaptureKit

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

    // MARK: Asking for them

    /// `OpenDiveModels.MacPrivacy` knows what macOS calls them.
    public enum Pane: Sendable, Hashable { case control, screen, microphone, speech }

    /// Puts up the question of macOS and the app on its list. Never both together: macOS shows one question and drops the other.
    @MainActor public static func ask(for pane: Pane, again: Bool = false) {
        switch pane {
        case .microphone: Task { _ = await VoiceAccess.askForMicrophone() }
        case .speech: Task { _ = await VoiceAccess.askForSpeech() }
        case .control: _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .screen:
            guard !CGRequestScreenCaptureAccess(), again else { return }
            // The request alone sometimes leaves the app off the list on macOS 15 and later (research/notes/07-macos-platform.md, 7).
            Task { _ = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) }
        }
    }

    /// Both links work on macOS 15 to 27.3, whatever the pane is called there.
    @MainActor public static func open(_ pane: Pane) {
        let name = switch pane { case .control: "Privacy_Accessibility"; case .screen: "Privacy_ScreenCapture"; case .microphone: "Privacy_Microphone"; case .speech: "Privacy_SpeechRecognition" }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") { NSWorkspace.shared.open(url) }
    }

    /// Pages of System Settings that are no permissions, but in the way of ours.
    public enum Page: Sendable { case keyboard, menuBar, voices }
    @MainActor public static func open(_ page: Page) {
        let name = switch page { case .keyboard: "Keyboard-Settings.extension"; case .menuBar: "ControlCenter-Settings.extension"; case .voices: "Accessibility-Settings.extension?SpokenContent" }
        if let url = URL(string: "x-apple.systempreferences:com.apple.\(name)") { NSWorkspace.shared.open(url) }
    }

    @MainActor private static var chrome: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") }
    @MainActor public static var canSignInWithChrome: Bool { chrome != nil }

    /// Only the OpenAI authorization page. The choice applies to this login and never changes the Mac's default browser.
    @MainActor static func open(_ signIn: PlanSignIn, using browser: SignInBrowser) async -> Bool {
        switch browser {
        case .system: return NSWorkspace.shared.open(signIn.page)
        case .chrome:
            guard let chrome else { return false }
            do {
                _ = try await NSWorkspace.shared.open([signIn.page], withApplicationAt: chrome, configuration: .init())
                return true
            } catch { return false }
        }
    }

    /// Another copy of us that runs already opens its window, as if its icon had been clicked.
    @MainActor public static func bringForward(_ app: URL) { NSWorkspace.shared.open(app) }

    /// Where the person can solve what keeps voice from working.
    @MainActor public static func open(_ problem: VoiceProblem) { if let url = VoiceAccess.settings(for: problem) { NSWorkspace.shared.open(url) } }

    /// Says when it is worth looking again: when macOS reports that a switch was moved, and once a second for the rest, because
    /// it reports nothing about the screen. Ends with whoever listens, so nothing polls while nobody waits.
    public static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { out in
            let timer = Task { while !Task.isCancelled { out.yield(); try? await Task.sleep(for: .seconds(1)) } }
            let listener = Task { for await _ in controlChanges() { out.yield() } }
            out.onTermination = { _ in timer.cancel(); listener.cancel() }
        }
    }

    /// Only what macOS reports by itself, which costs nothing to wait for. The new answer follows a moment later.
    public static func controlChanges() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { out in
            nonisolated(unsafe) let token = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: nil) { _ in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { out.yield() }
            }
            out.onTermination = { _ in DistributedNotificationCenter.default().removeObserver(token) }
        }
    }

    /// One picture on purpose, so that the question macOS asks about the first one comes now and not in a task. It is too small
    /// to read and is thrown away. Returns when the person has answered and a picture came; throws when they said no.
    public static func takeFirstPicture() async throws {
        let capture = ScreenCapture()
        do {
            while true {
                try Task.checkCancellation()
                guard let display = WindowServer.displays().first else { throw CaptureError.noFrame }
                do {
                    _ = try await capture.frame(of: display.id, area: display.frame, limits: ImageLimits(maxLongEdge: 64, maxPixels: 4_096), hiding: [], windows: [], after: .now)
                    break
                } catch CaptureError.waiting, CaptureError.backingOff, CaptureError.noFrame { try await Task.sleep(for: .milliseconds(400)) }
            }
        } catch {
            await capture.stop()
            throw error
        }
        await capture.stop()
    }

    /// Some permissions only count for a new process. The new one is started before this one ends.
    @MainActor public static func relaunch(from place: URL = Bundle.main.bundleURL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--successor-of", "\(getpid())"] // or the new one would find us running, and leave
        NSWorkspace.shared.openApplication(at: place, configuration: config) { _, error in
            if error == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }
}
