import Foundation
import Observation

/// Everything a window may show about the session. A value, so that a fake can produce any of it and a
/// test can compare it. Only the engine makes one; windows read it and send commands.
public struct SessionState: Sendable, Hashable {
    public enum Phase: Sendable, Hashable {
        /// Waiting for an instruction. `ending` tells how the last one went.
        case idle
        /// The microphone is open and no task runs. While one runs, `hearing` tells.
        case listening
        case working
        case paused(Pause)
        /// A step needs the person's yes: `question` is set.
        case review
        /// Nothing can go on until the person does something, such as adding a key. The text is for them.
        case failed(String)
    }

    public enum Pause: Sendable, Hashable {
        /// The person used the mouse or the keyboard.
        case takeover
        /// They pressed pause.
        case asked
        /// Locked, asleep, a password field, or their input could not be seen for a moment.
        case interrupted
    }

    public enum Input: String, Sendable, Hashable, Codable { case typing, voice }

    /// A step that waits for an answer. Answers name the question, so a late click cannot approve the next one.
    public struct Question: Sendable, Hashable, Identifiable {
        public var id: UUID
        public var request: ApprovalRequest
        /// Whether "always allow" may be offered. `Grant.Scope` decides.
        public var mayRemember: Bool
        public init(id: UUID = UUID(), request: ApprovalRequest, mayRemember: Bool = false) {
            self.id = id
            self.request = request
            self.mayRemember = mayRemember
        }
    }

    /// Where the agent is acting now, for the overlay's cursor.
    public struct Cursor: Sendable, Hashable {
        public enum Gesture: String, Sendable, Hashable { case move, press, type, scroll, drag }
        public var at: Point<ScreenSpace>
        public var gesture: Gesture
        /// Goes up with every step, so that two presses at one place are two.
        public var step: Int
        public init(at: Point<ScreenSpace>, gesture: Gesture = .move, step: Int = 0) { self.at = at; self.gesture = gesture; self.step = step }
    }

    /// What the open microphone hears.
    public struct Hearing: Sendable, Hashable {
        /// Until when it is open: as long as a key is held, for one sentence, or until somebody closes it.
        public enum Mode: String, Sendable, Hashable { case held, once, open }
        public var mode: Mode
        /// False while the speech model is still being loaded. What is said meanwhile is not lost.
        public var isReady: Bool
        /// Who else gets the sound, by name. Nil: it stays on this Mac. This must always be visible (S-29).
        public var goesTo: String?
        /// The sentence so far. It may still change, and nothing is done with it before it is over.
        public var text: String
        /// How loud it is, from 0 to 1, for a meter. Changes at most 15 times a second.
        public var level: Double
        public init(text: String = "", level: Double = 0, mode: Mode = .open, isReady: Bool = true, goesTo: String? = nil) {
            (self.text, self.level, self.mode, self.isReady, self.goesTo) = (text, level, mode, isReady, goesTo)
        }
    }

    public struct Queued: Sendable, Hashable, Identifiable {
        public var id: UUID, text: String
        public init(id: UUID = UUID(), text: String) { self.id = id; self.text = text }
    }

    public var phase: Phase = .idle
    /// `voice` from the moment it was asked for until listening ends, for whatever reason.
    public var input: Input = .typing
    /// Set as long as the microphone is open, also while a task runs. This must always be visible (S-24).
    public var hearing: Hearing?
    /// The microphone is closed, and the last word on this sentence is awaited.
    public var understanding: String?
    /// Why listening did not begin, or ended by itself. Gone when it is asked for again.
    public var voiceProblem: VoiceProblem?
    /// A few words about what is happening now, such as "Writing an email". Empty when idle.
    public var label = ""
    /// What the person asked for, while it is being worked on.
    public var instruction: String?
    /// The agent's words to the person in this task: the answer, which only grows, and its remarks on the way there.
    public var reply = Reply()
    /// How the last task ended. Nil while one runs.
    public var ending: TaskResult?
    public var question: Question?
    public var cursor: Cursor?
    public var marks: [Mark] = []
    /// What the person asked bubbles and marks to be drawn in.
    public var color: Mark.Color?
    public var queue: [Queued] = []
    /// Steps and cost of this task, and the cost of the session. A price of nil is unknown, not zero.
    public var steps = 0
    public var spent = TokenUsage()
    public var sessionDollars: Double? = 0
    /// Who is receiving what the agent sees, at this moment. Nil when nothing leaves this Mac (S-29).
    public var sendingTo: String?
    /// Debug recording is on, which the person must always be able to see (S-31).
    public var isRecording = false

    public init() {}

    /// Whether there is a task that stop would end.
    public var hasTask: Bool {
        switch phase {
        case .working, .paused, .review: true
        case .idle, .listening, .failed: false
        }
    }
}

public enum SessionCommand: Sendable, Hashable {
    /// Starts a task. While one is running it corrects that one, and ends a pause.
    case submit(String)
    /// The same, but the agent only points at things and explains. It changes nothing (F-23).
    case showMe(String)
    /// Runs after the current task.
    case enqueue(String)
    case dequeue(SessionState.Queued.ID)
    /// Ends the task and keeps the session. Nothing is posted afterwards.
    case stop
    case pause, resume
    case answer(SessionState.Question.ID, ApprovalAnswer)
    /// Opens the microphone, or closes it at once and forgets the sentence that was not over.
    case use(SessionState.Input)
    /// The talk key went down: the microphone is open until it comes up again, and no silence ends the sentence.
    case talk
    /// It came up at once. The microphone stays open without it, or closes if it was open before.
    case letGoOfKey
    /// The person has said everything: closes the microphone and does what was heard, without waiting for a silence.
    case finishSpeaking
    /// One mark, or all of them.
    case erase(Mark.ID?)
    /// Empties the session's memory.
    case forget
    /// The person has read how the task ended, or what went wrong.
    case dismiss
}

/// What runs behind the windows: `LiveSession` in the app, `ScriptedSession` in tests.
public protocol SessionEngine: Sendable {
    /// The current state at once, then every new one. May skip states nobody could have seen.
    func states() async -> AsyncStream<SessionState>
    func send(_ command: SessionCommand) async
}

/// The one session, as windows see it. There is a single instance, made where the app is put together.
@MainActor @Observable public final class Session {
    public private(set) var state = SessionState()
    /// `state.label` for reading: each text stands long enough, and it is empty as soon as nothing goes on.
    public private(set) var activity = ""
    @ObservationIgnored private var pacer = Pacer()
    @ObservationIgnored private var pacing: Task<Void, Never>?
    @ObservationIgnored private let engine: any SessionEngine
    @ObservationIgnored private var commands: AsyncStream<SessionCommand>.Continuation?

    public init(_ engine: any SessionEngine) {
        self.engine = engine
        let (stream, commands) = AsyncStream.makeStream(of: SessionCommand.self)
        self.commands = commands
        // One after the other, so that they arrive in the order they were given.
        Task { [engine] in for await command in stream { await engine.send(command) } }
        Task { [weak self, engine] in for await state in await engine.states() { self?.receive(state) } }
    }

    private func receive(_ new: SessionState) {
        // The line stands as long as its task, also through a pause.
        if new.hasTask { if new.instruction != state.instruction, !state.hasTask { pacer.clear() }; pacer.show(new.label) } else { pacer.clear() }
        state = new
        pace()
    }

    private func pace() {
        if activity != pacer.shown { activity = pacer.shown }
        pacing?.cancel()
        pacing = pacer.next.map { next in
            Task { [weak self] in
                guard (try? await Task.sleep(until: next, clock: .continuous)) != nil, let self else { return }
                pacer.advance()
                pace()
            }
        }
    }

    deinit { commands?.finish() }

    public func send(_ command: SessionCommand) {
        // Stopping may wait for nothing, not even for a command that is still being carried out.
        if command == .stop { Task { [engine] in await engine.send(.stop) } } else { commands?.yield(command) }
    }
}
