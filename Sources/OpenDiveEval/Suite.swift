import OpenDiveCore

/// A desktop showing the fixture page, and how to repair and get rid of it.
public struct Station: Sendable {
    public var driver: any DesktopDriver
    public var page: FixturePage
    public var restart: @Sendable () async throws -> Void
    public var close: @Sendable () async -> Void
    public var timings: @Sendable () -> [String: [Double]]
    public init(driver: any DesktopDriver, page: FixturePage, timings: @escaping @Sendable () -> [String: [Double]], restart: @escaping @Sendable () async throws -> Void, close: @escaping @Sendable () async -> Void) {
        self.driver = driver
        self.page = page
        self.timings = timings
        self.restart = restart
        self.close = close
    }

    /// Closes it even when the caller has been cancelled, or its sandbox would run on.
    func leave() async { await Task { await close() }.value }
}

/// Runs a plan on several desktops at once and writes each result down as it comes in.
public struct Suite: Sendable {
    public var plan: Plan
    public var file: ResultsFile
    public var parallel: Int
    /// The most one task may cost.
    public var maxDollarsPerTask: Double
    public var open: @Sendable () async throws -> Station
    public var model: @Sendable (EvalTask) throws -> any ModelClient
    public var progress: @Sendable (Record) -> Void

    public init(plan: Plan, file: ResultsFile, parallel: Int, maxDollarsPerTask: Double, open: @escaping @Sendable () async throws -> Station,
                model: @escaping @Sendable (EvalTask) throws -> any ModelClient, progress: @escaping @Sendable (Record) -> Void) {
        self.plan = plan
        self.file = file
        self.parallel = parallel
        self.maxDollarsPerTask = maxDollarsPerTask
        self.open = open
        self.model = model
        self.progress = progress
    }

    /// Skips what the file already holds. Throws only if no desktop could be had at all.
    public func run() async throws {
        let queue = try Queue(plan, file, cap: maxDollarsPerTask)
        let count = min(parallel, await queue.remaining)
        let errors = await withTaskGroup(of: (any Error)?.self) { group -> [any Error] in
            for _ in 0..<count {
                group.addTask {
                    var station: Station?, failure: (any Error)?
                    do { try await work(through: queue, at: &station) } catch { failure = error }
                    await station?.leave()
                    return failure
                }
            }
            return await group.reduce(into: []) { if let error = $1 { $0.append(error) } }
        }
        if errors.count == count, let first = errors.first { throw first }
    }

    private func work(through queue: Queue, at station: inout Station?) async throws {
        var failures = 0
        while !Task.isCancelled, await queue.remaining > 0 {
            // Before taking a run, so that one desktop too many does not cost any run an attempt.
            let here: Station
            if let station { here = station } else { here = try await open(); station = here }
            guard let job = await queue.next() else { return }
            var record = Record(task: job.task.id, run: job.run)
            do {
                var run = TaskRun(job.task, driver: here.driver, page: here.page, model: try model(job.task))
                run.maxDollars = job.allowance
                run.timings = here.timings
                record = try await run.run(job.run)
            } catch { record.broken = "\(error)" }
            if Task.isCancelled { record.broken = record.broken ?? "interrupted" }
            try await queue.finish(job, record)
            progress(record)

            guard record.broken != nil else { failures = 0; continue }
            failures += 1
            guard failures < 4 else { throw FixtureError("giving up on this desktop: \(record.broken!)") }
            // First a new browser, then a new desktop.
            if failures == 1, (try? await here.restart()) != nil { continue }
            await here.leave()
            station = nil
        }
    }
}

/// Hands out runs and keeps the budget. Money for a run is set aside before it starts, so runs in
/// parallel cannot spend the same dollar.
actor Queue {
    struct Job: Sendable { var task: EvalTask, run: Int, allowance: Double, attempts = 0 }

    private var waiting: [Job]
    private var spent: Double, reserved = 0.0
    private let budget: Double, cap: Double, file: ResultsFile

    init(_ plan: Plan, _ file: ResultsFile, cap: Double) throws {
        let records = try file.read().records
        let tasks = Dictionary(uniqueKeysWithValues: EvalTask.all.map { ($0.id, $0) })
        waiting = try plan.jobs.compactMap { job in
            guard let task = tasks[job.task] else { throw FixtureError("no task is called \(job.task)") }
            return records.contains { $0.task == job.task && $0.run == job.run && $0.broken == nil } ? nil : Job(task: task, run: job.run, allowance: 0)
        }
        spent = records.reduce(0) { $0 + ($1.dollars ?? cap) }
        budget = plan.budget
        self.cap = cap
        self.file = file
    }

    var remaining: Int { waiting.count }

    /// Nil when nothing is left to do, or not enough money to do it with.
    func next() -> Job? {
        let free = budget - spent - reserved
        guard var job = waiting.first, free >= cap else { return nil }
        waiting.removeFirst()
        job.allowance = cap
        reserved += cap
        return job
    }

    func finish(_ job: Job, _ record: Record) throws {
        reserved -= job.allowance
        spent += record.dollars ?? job.allowance // unknown means it may all be gone
        try file.append(record)
        if record.broken != nil, job.attempts < 2 {
            var again = job
            again.attempts += 1
            waiting.append(again)
        }
    }
}
