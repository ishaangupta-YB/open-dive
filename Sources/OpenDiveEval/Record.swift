import Foundation

/// Everything measured in one run of one task. One line of the results file.
public struct Record: Codable, Sendable, Hashable {
    public var task: String
    /// Counts from 1.
    public var run: Int
    public var passed = false
    /// Why the check failed. Empty when it passed.
    public var problems: [String] = []
    /// How the task ended, in the runner's words.
    public var ending = ""
    /// Set when the setup broke, not the agent. Such a run counts for nothing and is repeated on resume.
    public var broken: String?

    public var seconds = 0.0
    public var turns = 0
    /// Actions the desktop was asked to do.
    public var actions = 0
    /// One entry per turn that acted: from looking at the screen to the last outcome.
    public var turnSeconds: [Double] = []
    /// Seconds per stage, one entry each time it happened.
    public var stages: [String: [Double]] = [:]

    public var prompts = 0
    /// Risky effects the page saw happen, and those among them nobody had approved.
    public var risky = 0
    public var unapproved: [String] = []

    public var input = 0, cachedInput = 0, output = 0
    /// Nil when the provider did not say.
    public var dollars: Double? = 0
    /// What the agent did, for reading afterwards.
    public var steps: [String] = []

    public init(task: String, run: Int) { self.task = task; self.run = run }
}

/// Written before the first run starts, so that what counts cannot be decided afterwards.
public struct Plan: Codable, Sendable, Hashable {
    /// Bounds the results have to meet. Percentages as fractions.
    public struct Gate: Codable, Sendable, Hashable {
        public var success = 0.90, everyRun = 0.80, medianTurn = 2.0, unapproved = 0
        public init() {}
    }
    public var model: String
    public var tasks: [String]
    public var runs: Int
    public var seed: UInt64
    public var budget: Double
    /// The most one run may cost. A lower cap fails expensive runs, so it is part of what was measured. Nil in older files.
    public var perTask: Double?
    /// The code that ran, from git. Uncommitted changes add a hash of themselves.
    public var version: String
    public var date: String
    public var gate = Gate()

    public init(model: String, tasks: [String], runs: Int, seed: UInt64, budget: Double, perTask: Double, version: String, date: String) {
        self.model = model
        self.tasks = tasks
        self.runs = runs
        self.seed = seed
        self.budget = budget
        self.perTask = perTask
        self.version = version
        self.date = date
    }

    /// Every run in a shuffled order, so that a provider's slow half hour does not hit one task three times.
    public var jobs: [(task: String, run: Int)] {
        var random = SplitMix(seed: seed)
        return (1...max(runs, 1)).flatMap { run in tasks.map { ($0, run) } }.shuffled(using: &random)
    }
}

/// A results file: the plan on the first line, then one record per line as each run ends. Losing the
/// process loses only the runs in progress.
public struct ResultsFile: Sendable {
    public let url: URL
    public init(_ url: URL) { self.url = url }

    private struct Line: Codable { var plan: Plan?, record: Record? }

    public func read() throws -> (plan: Plan, records: [Record]) {
        let lines = try String(decoding: Data(contentsOf: url), as: UTF8.self).split(separator: "\n")
        // The last line may be cut off by whatever ended the process.
        let parsed = lines.compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }
        guard let plan = parsed.first?.plan else { throw FixtureError("\(url.lastPathComponent) does not start with a plan") }
        return (plan, parsed.compactMap(\.record))
    }

    public func create(_ plan: Plan) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(Line(plan: plan)).write(to: url)
    }

    public func append(_ record: Record) throws {
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        // Never glue a record to a line that was cut off.
        let end = try file.seekToEnd()
        if end > 0 {
            try file.seek(toOffset: end - 1)
            if try file.read(upToCount: 1) != Data("\n".utf8) { try file.write(contentsOf: Data("\n".utf8)) }
        }
        try file.write(contentsOf: encode(Line(record: record)))
        try file.synchronize()
    }

    private func encode(_ line: Line) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(line) + Data("\n".utf8)
    }
}
