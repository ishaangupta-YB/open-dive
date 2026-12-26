import AppKit
import OpenDiveCore
import OpenDiveModels
import SwiftUI
import Synchronization

/// The Keychain, asked once for each key while the app runs. After an update macOS no longer knows the app and asks for the password
/// before it hands a key out. Without this it would do so for every request to a model.
final class KeyGuard: KeyVault {
    private let vault: any KeyVault
    /// One at a time: two questions of macOS about the same key would lie on top of each other.
    private let known = Mutex<[String: Result<String?, KeyStoreError>]>([:])
    init(_ vault: any KeyVault) { self.vault = vault }

    func read(_ account: String) throws -> String? {
        try known.withLock { known in
            if let now = known[account] { return now }
            let found = Result { try vault.read(account) }.mapError { $0 as? KeyStoreError ?? .init("\($0)") }
            known[account] = found
            return found
        }.get()
    }
    func write(_ value: String, for account: String) throws {
        try vault.write(value, for: account)
        known.withLock { $0[account] = .success(value) }
    }
    func delete(_ account: String) throws {
        try vault.delete(account)
        known.withLock { $0[account] = .success(nil) }
    }
}

/// While macOS asks for the password. Until December 2026 the app waited for the answer before it had opened anything, and seemed dead.
@MainActor enum KeyQuestion {
    /// Reads the keys that are needed first, away from the main thread, and says what is going on if that takes a while.
    static func settle(_ keys: KeyStore, _ providers: [Provider]) async {
        let reading = Task.detached { for provider in providers { _ = try? keys.key(for: provider) } }
        let telling = Task { () -> NSWindow? in
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return nil }
            return show()
        }
        await reading.value
        telling.cancel()
        await telling.value?.close()
    }

    private static func show() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false), view = NSHostingController(rootView: KeyQuestionView())
        view.safeAreaRegions = []
        window.contentViewController = view
        (window.titlebarAppearsTransparent, window.titleVisibility, window.isReleasedWhenClosed) = (true, .hidden, false)
        window.title = Brand.name
        window.setContentSize(view.view.fittingSize)
        // The box of macOS stands a little above the middle.
        if let area = NSScreen.main?.visibleFrame { window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.minY + max(20, area.height * 0.18))) }
        window.orderFrontRegardless()
        return window
    }
}

private struct KeyQuestionView: View {
    var body: some View {
        HStack(spacing: 18) {
            SoftSign(face: Face(symbol: "key.fill", outline: .none, role: .agent, name: "Key"), isBusy: true, size: 64)
            VStack(alignment: .leading, spacing: 5) {
                Text("macOS asks for your Keychain").font(.heading)
                Text("Your API key is in there, and after an update macOS checks with you once. Enter the password of this Mac and choose Always Allow. With Allow it asks again next time.")
                    .font(.second).foregroundStyle(.theme(.mutedForeground)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24).frame(width: 460).foregroundStyle(.theme(.foreground)).background(.theme(.background))
    }
}
