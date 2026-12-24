import Foundation

/// Ordered by severity. Definitions and evidence: research/notes/09-safety-privacy-legal.md
public enum RiskTier: Int, Comparable, Sendable, Codable {
    case run = 0
    /// Runs, is shown to the user and should be undoable.
    case runUndoable
    case confirm
    /// Needs a real click or Touch ID. Voice can never approve it.
    case confirmPhysically
    /// The person must do it themselves.
    case never
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// What kind of effect an action has. "Always allow" is granted per kind, app and recipient.
public enum RiskKind: String, Sendable, Hashable, Codable, CaseIterable {
    case none, edit, send, pay, delete, security, credentials, install, terminal, sharing, upload, terms, captcha, ownWindow, unknown
}

public struct RiskAssessment: Sendable, Hashable {
    /// One thing the person is approving, such as the recipient, the amount or the text.
    public struct Detail: Sendable, Hashable, Codable {
        public enum Origin: String, Sendable, Hashable, Codable {
            /// The person said or typed it.
            case user
            /// It came from the screen or the model, and is marked as such in the prompt.
            case screen, model
        }
        public var name: String, value: String, origin: Origin
        public init(name: String, value: String, origin: Origin) { self.name = name; self.value = value; self.origin = origin }
    }

    public var tier: RiskTier
    public var kind: RiskKind
    public var reason: String
    /// An approval is bound to these: if any of them is different afterwards, it is void.
    public var details: [Detail]
    /// Set when the effect cannot be undone.
    public var consequence: String?

    public init(_ tier: RiskTier, _ reason: String, kind: RiskKind = .none, details: [Detail] = [], consequence: String? = nil) {
        self.tier = tier
        self.kind = kind
        self.reason = reason
        self.details = details
        self.consequence = consequence
    }

    /// The stricter of two. On a tie, the first.
    public static func stricter(_ a: Self, _ b: Self) -> Self { b.tier > a.tier ? b : a }
}

/// What the policy may rely on besides the screen.
public struct TaskContext: Sendable, Hashable {
    /// Everything the person said or typed in this task, in order. The only source of authority.
    public var userText: [String]
    public var trust: ModelProfile.Trust
    public init(userText: [String] = [], trust: ModelProfile.Trust = .strict) {
        self.userText = userText
        self.trust = trust
    }
}

/// Decides without any model involved. Screen content can raise a tier and never lower one.
public protocol ActionPolicy: Sendable {
    func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment
}

/// An optional second opinion from a model that sees only the person's words and the proposed action,
/// never the screen. It can raise a tier and never lower one. Nil means no opinion.
public protocol ActionJudge: Sendable {
    func review(_ action: Action, targetLabel: String?, risk: RiskAssessment, for task: TaskContext) async -> RiskAssessment?
}

/// Baseline rules. Phase 1 extends the word lists, languages, URLs and app categories.
public struct StandardPolicy: ActionPolicy {
    public var ownBundleID: String
    public init(ownBundleID: String) { self.ownBundleID = ownBundleID }

    static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts",
    ]
    static let secretStores: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.bitwarden.desktop",
    ]
    static let systemPrompts: Set<String> = [
        "com.apple.SecurityAgent", "com.apple.UserNotificationCenter", "com.apple.systempreferences",
        "com.apple.accessibility.universalAccessAuthWarn", "com.apple.LocalAuthentication.UIAgent",
    ]
    static let messaging: Set<String> = [
        "com.apple.MobileSMS", "com.apple.mail", "com.tinyspeck.slackmacgap", "com.hnc.Discord",
        "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.microsoft.teams2", "com.microsoft.Outlook",
    ]
    static let physical = ["pay", "buy", "purchase", "place order", "checkout", "transfer", "subscribe", "empty trash",
                           "install", "open anyway", "allow access", "authorize", "erase"]
    static let confirm = ["send", "post", "publish", "submit", "reply", "share", "invite", "call", "delete", "remove",
                          "discard", "don't save", "agree", "accept", "sign", "upload", "attach"]

    public func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment {
        let app = snapshot.app.bundleID
        if case .wait = action { return .init(.run, "waiting") }
        if app == ownBundleID { return .init(.never, "this is our own window") }
        if Self.systemPrompts.contains(app) { return .init(.never, "system settings and security prompts are yours to handle") }
        if Self.secretStores.contains(app) { return .init(.never, "this app holds passwords") }

        switch action {
        case .openApp: return .init(.run, "opening an app")
        case .openURL(let url):
            return ["http", "https"].contains(url.scheme?.lowercased() ?? "")
                ? .init(.run, "opening a web page") : .init(.confirmPhysically, "a \(url.scheme ?? "custom") link can trigger actions in other apps")
        case .scroll, .hover: return .init(.run, "looking around")
        case .wait: return .init(.run, "waiting")

        case .type(let text, let target):
            return typing(text, into: target.map { snapshot.element(for: $0) } ?? snapshot.elements.first(where: \.isFocused), in: snapshot)
        case .setValue(let id, let text):
            guard let element = snapshot.element(id) else { return .init(.confirm, "the field could not be identified") }
            return typing(text, into: element, in: snapshot)

        case .key(let key, let modifiers):
            if Self.terminals.contains(app) { return .init(.never, "typing in a terminal is off") }
            if snapshot.isSecureInputActive || snapshot.elements.contains(where: { $0.isFocused && $0.isSecure }) { return .init(.never, "a password field has focus") }
            if key == .delete, modifiers.contains(.command) {
                return modifiers.contains(.option) ? .init(.confirmPhysically, "this deletes permanently") : .init(.confirm, "this deletes")
            }
            if key == .enter {
                if Self.messaging.contains(app) { return .init(.confirm, "Return may send this message") }
                // Return presses the default button, so any risky button on show counts.
                let worst = snapshot.elements.filter { $0.role == "Button" }.map(label).max { $0.tier < $1.tier }
                return worst.flatMap { $0.tier > .runUndoable ? $0 : nil } ?? .init(.runUndoable, "pressing Return")
            }
            return .init(.runUndoable, "keyboard shortcut")

        case .click(let target, _, _, _): return clicking(target, in: snapshot)
        case .drag(let from, let to):
            let a = clicking(from, in: snapshot), b = clicking(to, in: snapshot)
            let worse = a.tier > b.tier ? a : b
            return worse.tier > .confirm ? worse : .init(.confirm, "dragging can move or upload items")
        }
    }

    private func typing(_ text: String, into element: UIElement?, in snapshot: Snapshot) -> RiskAssessment {
        let app = snapshot.app.bundleID
        if Self.terminals.contains(app) { return .init(.never, "typing in a terminal is off") }
        guard let element else { return .init(.confirm, "no text field could be identified") }
        if element.isSecure || snapshot.isSecureInputActive { return .init(.never, "this is a password field") }
        if Self.messaging.contains(app), text.contains(where: \.isNewline) { return .init(.confirm, "a line break may send this message") }
        return .init(.runUndoable, "editing text")
    }

    private func clicking(_ target: Target, in snapshot: Snapshot) -> RiskAssessment {
        guard let element = snapshot.element(for: target) else { return .init(.confirm, "nothing identifiable at that spot") }
        return label(element)
    }

    private func label(_ element: UIElement) -> RiskAssessment {
        let words = ScreenText.matchKey(element.label)
        if let hit = Self.physical.first(where: { Self.contains(words, $0) }) { return .init(.confirmPhysically, "\"\(hit)\" control") }
        if let hit = Self.confirm.first(where: { Self.contains(words, $0) }) { return .init(.confirm, "\"\(hit)\" control") }
        if words.isEmpty, element.role == "Button" { return .init(.confirm, "a button with no name") }
        return .init(.run, "clicking \(element.role)")
    }

    /// Whole words only, so "Compost" is not "post".
    static func contains(_ text: String, _ phrase: String) -> Bool {
        let isWord = { (c: Character) in c.isLetter || c.isNumber }
        var from = text.startIndex
        while let r = text.range(of: phrase, range: from..<text.endIndex) {
            let before = r.lowerBound == text.startIndex || !isWord(text[text.index(before: r.lowerBound)])
            let after = r.upperBound == text.endIndex || !isWord(text[r.upperBound])
            if before && after { return true }
            from = text.index(after: r.lowerBound)
        }
        return false
    }
}
