import Foundation
import OpenDiveCore
import OpenDiveModels
import Synchronization

/// The rules of the app, and on top of them the promise of "show me": nothing is changed (F-23).
final class SessionPolicy: ActionPolicy {
    private let base: StandardPolicy
    /// May change in the middle of a task, when the person corrects it.
    let showsOnly: Mutex<Bool>
    /// The person said not to act. Holds for the whole task once said: nothing they say later is taken for permission by guessing.
    let keepsHandsOff: Mutex<Bool>

    init(ownBundleID: String, showsOnly: Bool, keepsHandsOff: Bool = false) {
        base = StandardPolicy(ownBundleID: ownBundleID)
        self.showsOnly = Mutex(showsOnly)
        self.keepsHandsOff = Mutex(keepsHandsOff)
    }

    func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment {
        if case .wait = action {} else if keepsHandsOff.withLock({ $0 }) { return .init(.never, "the user said not to act. Answer from what is on the screen now, or say that it cannot be seen there") }
        else if showsOnly.withLock({ $0 }) { return .init(.never, "the user asked to be shown, not to have it done. Point it out instead") }
        return base.assess(action, in: snapshot, for: task)
    }

    static let doNote = "Now the user wants it done, and no longer only shown."
    /// The prompt says that a person confirms every risky step, which is not so then.
    static let unaskedNote = "The user has chosen not to be asked before a step. Nobody checks what you send, pay, delete, install or share before it happens, so do it only if the user's own words call for exactly that. If you are unsure of the recipient, the amount or what will be lost, finish and say what you need to know."
    static let handsOffNote = "The user said not to act. Change nothing: no clicks, no typing, no scrolling, no opening, no switching apps. Answer from what is on the screen now and finish. If the answer is not there, say so."
    static let showNote = "The user wants to be shown, not to have it done. Change nothing: no clicks, no typing, no scrolling, no opening. Point things out with the draw tool on what is on the screen now, explain in a few words, and finish."
}

/// Tells the session while a request with the screen in it is open (S-29).
struct WatchedModel: ModelClient {
    let model: any ModelClient
    /// Nil when nothing may be sent any more.
    /// Otherwise the request's number, and the history without what they have hidden since.
    let opens: @Sendable ([HistoryItem]) async -> (request: Int, history: [HistoryItem])?
    let closes: @Sendable (Int) async -> Void
    var profile: ModelProfile { model.profile }

    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        AsyncThrowingStream { out in
            let task = Task {
                guard let (request, history) = await opens(history) else { return out.finish(throwing: CancellationError()) }
                var failure: (any Error)?
                do {
                    try Task.checkCancellation()
                    for try await event in model.next(history) { out.yield(event) }
                } catch { failure = error }
                await closes(request)
                out.finish(throwing: failure)
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
}

/// Why a task cannot begin, for the person.
struct Problem: Error {
    let text: String
    init(_ text: String) { self.text = Words.sentence(text) }
}

/// Everything about the task that is running. Belongs to the session's actor.
final class Job {
    let id = UUID(), began = Date()
    var said: [String]
    var did: [String] = []
    let policy: SessionPolicy
    var preferences = Preferences()
    var usage = TokenUsage()
    /// What was used before the request that is open, or was last. The difference is what a turn takes.
    var usageBefore = TokenUsage()
    /// The most this task may cost.
    var cap: Double?

    /// Nil while the task is being put together. What the person says until then waits in `corrections`.
    var runner: TaskRunner?
    var corrections: [(text: String, notes: [String])] = []
    var approver: RememberingApprover?
    var trust = ModelProfile.Trust.strict

    /// Why it should be paused, and whether it is. The runner needs a moment to follow, and may be told something else meanwhile.
    var hold: SessionState.Pause?
    var isHeld = false, isAligning = false, waitsForQuiet = false
    var question: (id: UUID, answer: CheckedContinuation<ApprovalAnswer, Never>)?

    /// The step between its beginning and its outcome, and what was asked about it.
    var step: RunnerEvent.Step?
    var asked: ApprovalRequest?
    /// When the pause began, and whether it is only there because they reached for the talk key.
    var heldAt = ContinuousClock.now, isHeldByKey = false
    /// It was not put to the person, because they chose never to be asked.
    var wentUnasked = false
    var lastTier = RiskTier.run
    /// The app the agent was working in.
    var appID: String?
    var requests: Set<Int> = [], hasAsked = false, turn = 0
    /// Said when the task had just ended: the next one.
    var followUp: (text: String, showsOnly: Bool)?
    var forgets = 0
    /// Began because the person did something just now, so that their hand is still moving. Not from the queue.
    var isByPerson = true
    /// Began while they were still speaking: nobody is told how it ends, and no model is asked.
    var isEarly = false
    /// The same model has already been asked with more time to think.
    var thinksHarder = false
    /// They said it aloud. What of it was done before they had finished.
    var isSpoken = false, doneEarly: String?
    /// What the model has said in this turn and nobody has read aloud.
    var unspoken = "", isAnswering = false
    /// Of the sentence that began it. Nil when it was typed.
    var times: SentenceTimes?
    /// Corrections on their way to the runner.
    var hearing = 0
    var isHearing: Bool { hearing > 0 }

    init(_ text: String, showsOnly: Bool, ownBundleID: String) {
        said = [text]
        policy = SessionPolicy(ownBundleID: ownBundleID, showsOnly: showsOnly, keepsHandsOff: Words.forbidsActing(text))
    }
}
