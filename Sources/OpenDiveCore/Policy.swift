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

    /// Something the person would want to hear about beforehand, whatever they chose short of `Approvals.never`: money, messages,
    /// files that leave, things that are gone, accounts and permissions. Not a step that is only unclear, or an edit.
    public var isImportant: Bool {
        guard tier < .confirmPhysically else { return true }
        return switch kind {
        case .none, .edit, .unknown: false
        case .send, .pay, .delete, .security, .credentials, .install, .terminal, .sharing, .upload, .terms, .captcha, .ownWindow: true
        }
    }

    /// The stricter of two. On a tie, the more important, and then the first.
    public static func stricter(_ a: Self, _ b: Self) -> Self { b.tier > a.tier || b.tier == a.tier && b.tier >= .confirm && b.isImportant && !a.isImportant ? b : a }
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

/// The rules of research/notes/09-safety-privacy-legal.md. Safety/Assessor.swift holds them, Phrases.swift the
/// words in sixteen languages and Places.swift the apps and sites.
public struct StandardPolicy: ActionPolicy {
    public var ownBundleID: String
    /// Takes some 10 ms the first time, because it builds the word lists. Better here than before the first click.
    public init(ownBundleID: String) {
        self.ownBundleID = ownBundleID
        _ = Lexicon.shared
    }

    public func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment {
        let scene = Scene(snapshot, task)
        var risk = Assessor(scene: scene, ownBundleID: ownBundleID).assess(action)
        risk.reason = ScreenText.clean(risk.reason)
        // Also for harmless steps: the provider or the judge may still turn one into a question.
        if risk.tier != .never {
            risk.details = ApprovalDetails(scene: scene).details(of: action, kind: risk.kind)
            if let stranger = risk.details.first(where: { $0.isRecipient && $0.origin != .user }) {
                risk.reason += "; \(ScreenText.clean(stranger.value, limit: 80)) comes from the screen, not from you"
            }
        }
        return risk
    }
}
