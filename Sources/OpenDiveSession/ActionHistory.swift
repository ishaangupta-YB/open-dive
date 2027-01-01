import Foundation
import OpenDiveCore
import Synchronization

/// What the agent did, for the person to read, and the "always allow" they gave. `LiveSession` is it.
public protocol ActionHistory: Sendable {
    /// Newest first.
    func records() async -> [ActionRecord]
    /// Deletes the log and everything recorded for debugging.
    func clear() async throws
    func grants() async -> [Grant]
    func revoke(_ id: Grant.ID) async
}

/// One line of the log. In words for a person, and without what was typed (F-38).
public struct ActionRecord: Sendable, Hashable, Identifiable, Codable {
    public var id: UUID, date: Date
    /// The app it happened in. Empty for the line that tells how a task ended.
    public var app: String
    /// "Pressed “Send”"
    public var step: String
    /// "Done", "No effect seen", "Refused: …"
    public var outcome: String
    /// What the person had asked for.
    public var instruction: String
    /// What a finished task answered, in Markdown and whole. Only in the line that tells how it ended.
    public var answer: String?
    /// The task it belongs to. Nil in lines written before tasks were told apart.
    public var task: UUID?
    /// What the task cost, when the price is known. Only in the line that tells how it ended.
    public var dollars: Double?
    /// The line that tells how a task ended.
    public var isEnding: Bool { app.isEmpty && step == "Finished" }

    public init(id: UUID = UUID(), date: Date = Date(), app: String, step: String, outcome: String, instruction: String, answer: String? = nil, task: UUID? = nil, dollars: Double? = nil) {
        (self.task, self.dollars) = (task, dollars)
        self.id = id
        self.date = date
        self.app = app
        self.step = step
        self.outcome = outcome
        self.instruction = instruction
        self.answer = answer
    }
}

/// One task in the history: its steps as they followed each other, and what it cost.
public struct HistoryEntry: Identifiable, Sendable, Hashable {
    public var id: UUID, instruction: String, date: Date, steps: [ActionRecord]
    public var dollars: Double? { steps.lazy.compactMap(\.dollars).last }

    /// By task, from lines that are newest first. The same words asked twice are two tasks: older lines name no task,
    /// and there the line that tells how one ended is where the one before it stops.
    public static func entries(from records: some Sequence<ActionRecord>) -> [HistoryEntry] {
        var all: [HistoryEntry] = []
        for record in records {
            let isSame = all.last.map { last in
                if let a = last.steps[0].task, let b = record.task { a == b } else { last.instruction == record.instruction && !record.isEnding }
            } ?? false
            if isSame { all[all.count - 1].steps.insert(record, at: 0) } else { all.append(HistoryEntry(id: record.id, instruction: record.instruction, date: record.date, steps: [record])) }
        }
        return all
    }
}

/// The log on disk: a file for every day, so that old ones can simply be deleted. No pictures, no typed text.
/// With debug recording, `debug` beside it holds what the model was sent.
struct ActionLog: Sendable {
    let folder: PrivateFolder
    private static let days = "log", debug = "debug", times = "times"

    func add(_ record: ActionRecord) throws {
        var record = record
        record.app = ScreenText.clean(record.app, limit: 60)
        (record.step, record.outcome, record.instruction) = (Self.line(record.step, isOurs: true), Self.line(record.outcome), Self.line(record.instruction))
        record.answer = record.answer.map(Redaction.answer)
        try folder.make(Self.days)
        try folder.append(Self.encoder.encode(record) + Data("\n".utf8), to: "\(Self.days)/\(Self.day(record.date)).jsonl")
    }

    func add(_ times: SentenceTimes) throws {
        try folder.make(Self.times)
        try folder.append(Self.encoder.encode(times) + Data("\n".utf8), to: "\(Self.times)/\(Self.day(times.date)).jsonl")
    }
    func sentenceTimes() -> [SentenceTimes] {
        folder.names(in: Self.times).flatMap { name in (folder.read("\(Self.times)/\(name)") ?? Data()).split(separator: UInt8(ascii: "\n")).compactMap { try? Self.decoder.decode(SentenceTimes.self, from: $0) } }
    }

    func records() -> [ActionRecord] {
        folder.names(in: Self.days).reversed().flatMap { name in
            // A line that a crash cut in half is left out.
            (folder.read("\(Self.days)/\(name)") ?? Data()).split(separator: UInt8(ascii: "\n")).reversed().compactMap { try? Self.decoder.decode(ActionRecord.self, from: $0) }
        }
    }

    func clear() throws {
        try folder.remove(Self.days)
        try folder.remove(Self.debug)
        try folder.remove(Self.times)
    }

    /// Nothing gets older than `days` days. With zero, nothing is kept.
    func deleteOld(keeping days: Int, now: Date = Date()) throws {
        guard days > 0 else { return try clear() }
        let oldest = Self.day(now.addingTimeInterval(-86_400 * Double(days)))
        for place in [Self.days, Self.debug, Self.times] {
            for name in folder.names(in: place) where String(name.prefix(oldest.count)) <= oldest { try folder.remove("\(place)/\(name)") }
        }
    }

    /// What a model is about to be sent, as it is. Only when the person turned recording on.
    func record(_ history: [HistoryItem], task: UUID, began: Date, turn: Int) throws {
        let place = "\(Self.debug)/\(Self.day(began))-\(task.uuidString)", name = "\(place)/\(String(format: "%03d", turn))"
        try folder.make(Self.debug)
        try folder.make(place)
        let text = history.map { item -> String in
            switch item {
            case .user(let s): "User: \(s)"
            case .note(let s): "Note: \(s)"
            case .observation(let s): "Screen:\n\(s.outline())"
            case .modelTurn(let t): "Model (\(t.format)): \(String(decoding: t.payload, as: UTF8.self))"
            case .assistantText(let s): "Said: \(s)"
            case .result(let action, let outcome): "Step: \(action) -> \(outcome)"
            }
        }.joined(separator: "\n\n")
        try folder.write(Data(text.utf8), to: name + ".txt")
        if case .observation(let screen)? = history.last(where: { if case .observation = $0 { true } else { false } }), let shot = screen.screenshot {
            try folder.write(shot.data, to: name + (shot.mimeType == "image/png" ? ".png" : ".jpg"))
        }
    }

    private static func line(_ text: String, isOurs: Bool = false) -> String { ScreenText.clean(Redaction.log(text, isOurs: isOurs), limit: 300) }

    private static func day(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()) }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        (e.dateEncodingStrategy, e.outputFormatting) = (.millisecondsSince1970, .sortedKeys)
        return e
    }
    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}
