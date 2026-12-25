import Foundation
import OpenDiveCore
import OpenDiveModels

/// What a session is made of. The app, the evaluation, the command line and MCP all fill in this one list, so none
/// of them can forget the policy, the watcher or a limit.
public struct SessionParts: Sendable {
    public var driver: any DesktopDriver
    public var watcher: any PersonWatcher
    public var keys: KeyStore
    /// Asked at the start of every task, so a change counts from the next one on.
    public var preferences: @Sendable () async -> Preferences
    /// Makes the model for `provider:model`, told the person's custom instructions.
    public var model: @Sendable (_ spec: String, _ keys: KeyStore, _ instructions: String) throws -> any ModelClient
    public var ownBundleID: String
    /// Where the session may keep its memory and log. Only the owner can read it.
    public var folder: URL

    public init(driver: any DesktopDriver, watcher: any PersonWatcher, keys: KeyStore, preferences: @escaping @Sendable () async -> Preferences,
                model: @escaping @Sendable (String, KeyStore, String) throws -> any ModelClient = { try ModelFactory.client($0, keys: $1, instructions: $2) },
                ownBundleID: String = Brand.bundleID, folder: URL) {
        self.driver = driver
        self.watcher = watcher
        self.keys = keys
        self.preferences = preferences
        self.model = model
        self.ownBundleID = ownBundleID
        self.folder = folder
    }
}

/// The session behind the windows. P2-D builds it; until then it says that it cannot do anything.
public actor LiveSession: SessionEngine {
    private let parts: SessionParts
    public init(_ parts: SessionParts) { self.parts = parts }

    public func states() async -> AsyncStream<SessionState> {
        AsyncStream { out in
            var state = SessionState()
            state.phase = .failed("The session is not built yet.")
            out.yield(state)
        }
    }

    public func send(_ command: SessionCommand) async {}
}
