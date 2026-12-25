import AppKit
import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import ScreenCaptureKit

let canary = "canary-7Q2x"

/// Waits until `check` returns something. Real apps answer late.
func eventually<T: Sendable>(_ what: String, within limit: Duration = .seconds(10), _ check: () async throws -> T?) async throws -> T {
    let deadline = ContinuousClock.now + limit
    var last = "it was not so"
    while ContinuousClock.now < deadline {
        do { if let found = try await check() { return found } } catch { last = "\(error)" }
        try await Task.sleep(for: .milliseconds(50))
    }
    throw ConformanceFailure("never happened: \(what): \(last)")
}

/// An image as rows of RGB, for looking for colours.
struct Pixels {
    let width: Int, height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        buffer.withUnsafeMutableBytes {
            let context = CGContext(data: $0.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        bytes = buffer
    }

    init?(_ shot: Screenshot?) {
        guard let shot, let image = NSBitmapImageRep(data: shot.data)?.cgImage else { return nil }
        self.init(image)
    }

    func color(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
        let i = (min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)) * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
    }

    /// Where the leak colour of the fixtures shows, in pixels. The last rows are not looked at when they may
    /// show the Dock, because one of its icons has the same colour.
    func leak(aboveDock: Bool = true) -> CGRect? {
        var box: CGRect?
        bytes.withUnsafeBufferPointer { b in
            for y in 0..<(aboveDock ? height - 75 : height) {
                for x in 0..<width where b[(y * width + x) * 4] > 180 && b[(y * width + x) * 4 + 1] < 90 && b[(y * width + x) * 4 + 2] > 180 {
                    let dot = CGRect(x: x, y: y, width: 1, height: 1)
                    box = box?.union(dot) ?? dot
                }
            }
        }
        return box
    }
}

/// The whole main display with nothing hidden: proof that there was something to leak.
func unprotectedPicture() async throws -> Pixels {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw ConformanceFailure("no display") }
    let config = SCStreamConfiguration()
    config.width = display.width
    config.height = display.height
    config.showsCursor = false
    return Pixels(try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config))
}

extension Perception {
    /// A full look, repeated while macOS has not started the capture or fails to, which can take nine seconds on a virtual Mac.
    /// A picture that is missing for any other reason is returned as it is.
    nonisolated func pictured(_ limits: ImageLimits = .standard) async throws -> Snapshot {
        let limit = ContinuousClock.now + .seconds(20)
        while true {
            let s = try await observe(.full(limits))
            if s.screenshot != nil || ContinuousClock.now > limit || !s.notes.contains(where: { $0.contains("no screenshot yet") || $0.contains("could not be captured") }) { return s }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}

/// Whether the leak colour is on the screen at all. A single picture can be half a second old.
func leakIsOnScreen() async throws -> Bool {
    for _ in 0..<20 {
        if try await unprotectedPicture().leak() != nil { return true }
        try await Task.sleep(for: .milliseconds(50))
    }
    return false
}

/// Types like a person would, into whatever has the focus.
func typeOnKeyboard(_ text: String) {
    for c in text {
        let units = Array(String(c).utf16)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
        }
        usleep(5_000)
    }
}

/// A page with a password field in the leak colour, text nobody can see, and ordinary controls.
func loginPage() throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "opendive-login.html")
    try """
    <!doctype html><title>Login page</title><h1>Sign in</h1><p>plain text</p><p style="opacity:0">clear text</p>
    <p style="position:absolute;left:-9999px">outside text</p><p style="display:none">gone text</p><p style="color:white">pale text</p>
    <label>User <input value=bob></label>
    <label>Password <input id=p type=password value="\(canary)" autofocus style="background:#ff00ff;color:#000;border:0;outline:0;width:200px;height:30px"></label>
    <button type=button onclick="document.getElementById('p').type='text'">Show</button>
    <button>Continue</button> <a href="https://example.com">Link here</a>
    <div style="position:absolute;left:-500px;top:0;width:10px"><input type=password aria-label="Second" value="\(canary)" style="position:absolute;left:700px;top:300px;background:#ff00ff;border:0"></div>
    <div style="height:3000px"></div><p>far below</p>
    """.write(to: file, atomically: true, encoding: .utf8)
    return file
}

/// An app started for a test. Launched directly, because LaunchServices can keep a first launch waiting for minutes.
final class TestApp {
    private let process = Process()
    var processID: pid_t { process.processIdentifier }

    init(_ path: String, _ arguments: [String]) throws {
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    static func chrome(_ page: URL) throws -> TestApp {
        // A Mac where the tests may not write to /Applications has it in the home folder.
        let app = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        return try TestApp(FileManager.default.fileExists(atPath: app) ? app : NSHomeDirectory() + app, [
            "--user-data-dir=\(NSTemporaryDirectory())chrome-\(UUID().uuidString)", "--guest", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--password-store=basic", page.absoluteString,
        ])
    }

    /// The runner has no Electron app, so this fetches Electron itself.
    static func electron(_ page: URL) throws -> TestApp {
        let folder = NSTemporaryDirectory() + "electron", setup = Process()
        setup.executableURL = URL(filePath: "/bin/zsh")
        setup.arguments = ["-lc", "mkdir -p '\(folder)' && cd '\(folder)' && npm install --silent --no-audit --no-fund electron@45 && node node_modules/electron/install.js"]
        try setup.run()
        setup.waitUntilExit()
        return try TestApp(folder + "/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron", [page.path])
    }

    static func safari(_ page: URL) throws -> TestApp { try TestApp("/usr/bin/open", ["-a", "Safari", page.path]) }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        let limit = Moment.now + 2_000
        while process.isRunning, Moment.now < limit { usleep(20_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}

/// LaunchServices can keep a first launch waiting for minutes, so this gives up.
func openApp(_ path: String) async throws -> NSRunningApplication {
    try await waitUntilGone(URL(filePath: path).deletingPathExtension().lastPathComponent)
    return try await bounded(.seconds(10)) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        return try await NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: config)
    }
}

func quit(_ bundleID: String) {
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) { app.forceTerminate() }
}
