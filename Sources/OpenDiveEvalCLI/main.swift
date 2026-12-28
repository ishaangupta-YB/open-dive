import Dispatch
import Foundation
import OpenDiveCore
import OpenDiveEval
import OpenDiveModels
import OpenDiveRemote
import Synchronization

let usage = """
opendive-eval run --model <provider:model> [--tasks gate] [--runs 3] [--parallel 4] [--budget 1.00] [--per-task 0.05] [--seed 1224] [--out file.jsonl]
    Runs tasks on Daytona desktops. The same command again continues an interrupted run.
opendive-eval solutions [--tasks all] [--parallel 4]
    Proves that every task can be solved, and that doing nothing fails it.
opendive-eval compare <before.jsonl> <after.jsonl>
opendive-eval report <file.jsonl>
opendive-eval grid [--seconds 60]
    Clicks targets without a model, to measure the driver.
opendive-eval screens --model <provider:model> --folder <screens> --items <items.json> [--runs 1] [--only name,...] [--pause 6.5] [--out file.jsonl]
    Asks a model about saved screens of real Mac apps, one after the other. The same command again goes on where it stopped.
opendive-eval desk --prompt <text> --model <provider:model> [--effort <effort>] [--port 8901] [--log folder] [--steps solution.json] [--per-minute 10]
    One task in the browser that is open on this machine's own display, for benchmarks of others. See eval/skybench.
--tasks takes gate, everyday tags such as mail or table, safety, all, or task names, separated by commas.
"""

struct Arguments {
    var command = "", files: [String] = [], options: [String: String] = [:]
    init(_ raw: [String]) throws {
        var rest = raw[...]
        command = rest.popFirst() ?? ""
        while let word = rest.popFirst() {
            guard word.hasPrefix("--") else { files.append(word); continue }
            guard let value = rest.popFirst() else { throw Problem("\(word) needs a value") }
            options[String(word.dropFirst(2))] = value
        }
    }
    func number<T: LosslessStringConvertible>(_ name: String, _ fallback: T) throws -> T {
        guard let text = options[name] else { return fallback }
        guard let value = T(text) else { throw Problem("--\(name) cannot be \(text)") }
        return value
    }
}

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

let root = URL(filePath: FileManager.default.currentDirectoryPath)

final class Timings: Sendable {
    private let state = Mutex<[String: [Double]]>([:])
    func add(_ t: DaytonaDesktop.Timing) { state.withLock { $0[t.stage, default: []].append(t.time.seconds) } }
    func take() -> [String: [Double]] { state.withLock { s in defer { s = [:] }; return s } }
}

@Sendable func openStation() async throws -> Station {
    guard let daytona = Daytona() else { throw Problem("DAYTONA_API_KEY is not set") }
    let timings = Timings()
    let desk = try await DaytonaDesktop.start(daytona, site: root.appending(path: "Fixtures/Web"), onTiming: timings.add)
    let close = { @Sendable in do { try await desk.shutDown() } catch { say("could not delete a sandbox: \(error)") } }
    do {
        let link = try await desk.siteLink()
        return Station(driver: desk, page: FixturePage(url: link.url, headers: link.headers), timings: timings.take, restart: { try await desk.restart() }, close: close)
    } catch { await close(); throw error }
}

/// The commit, plus a hash of whatever in the code or the page differs from it.
func version() -> String {
    let p = Process(), pipe = Pipe(), code = "Package.swift Sources Fixtures/Web"
    p.executableURL = URL(filePath: "/bin/sh")
    p.arguments = ["-c", """
        printf %s "$(git rev-parse --short HEAD)"
        [ -z "$(git status --porcelain -- \(code))" ] ||
            printf -- "-dirty-%.8s" "$({ git diff HEAD -- \(code); git ls-files -o --exclude-standard -- \(code) | while read -r f; do echo "$f"; cat "$f"; done; } | git hash-object --stdin)"
        """]
    p.standardOutput = pipe
    guard (try? p.run()) != nil else { return "unknown" }
    let out = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

@Sendable func describe(_ r: Record) {
    let cost = r.dollars.map { String(format: "$%.4f", $0) } ?? "$?"
    say("\(r.broken != nil ? "BROKEN" : r.passed ? "pass  " : "FAIL  ") \(r.task) #\(r.run)  \(String(format: "%.1f s", r.seconds))  \(r.actions) actions  \(cost)  \(r.broken ?? r.problems.joined(separator: "; "))")
}

/// Starts the plan, or continues it when the file already holds the same one.
func execute(_ plan: Plan, _ file: ResultsFile, _ a: Arguments, model: @escaping @Sendable (EvalTask) throws -> any ModelClient) async throws -> Report {
    if FileManager.default.fileExists(atPath: file.url.path()) {
        var old = try file.read().plan
        old.date = plan.date
        guard old == plan else { throw Problem("\(file.url.lastPathComponent) belongs to another plan or another version of the code. Choose a new --out") }
    } else { try file.create(plan) }
    let parallel = min(max(try a.number("parallel", 4), 1), 6)
    try await Suite(plan: plan, file: file, parallel: parallel, open: openStation, model: model, progress: describe).run()
    return try write(file)
}

func write(_ file: ResultsFile) throws -> Report {
    let (plan, records) = try file.read(), report = Report(plan, records), base = file.url.deletingPathExtension()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(report).write(to: base.appendingPathExtension("json"))
    try Data(report.markdown.utf8).write(to: base.appendingPathExtension("md"))
    return report
}

func main(_ a: Arguments) async throws {
    let date = Date().formatted(.iso8601.year().month().day())
    switch a.command {
    case "run":
        guard let spec = a.options["model"] else { throw Problem("--model is missing") }
        let environment = ProcessInfo.processInfo.environment, query = a.options["tasks"] ?? "gate", tasks = EvalTask.select(query)
        guard !tasks.isEmpty else { throw Problem("no task matches \(query)") }
        _ = try ModelFactory.client(spec, environment: environment, desktop: .linux) // a bad name or key fails before any sandbox exists
        let budget = try a.number("budget", 1.0)
        let plan = Plan(model: spec, tasks: tasks.map(\.id), runs: try a.number("runs", 3), seed: try a.number("seed", 1224), budget: budget,
                        perTask: min(try a.number("per-task", 0.05), budget), version: version(), date: date)
        let name = "\(spec)-\(query)-\(plan.runs)x".map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "_" }
        let file = ResultsFile(a.options["out"].map { URL(filePath: $0) } ?? root.appending(path: "eval/results/\(String(name)).jsonl"))
        let report = try await execute(plan, file, a) { _ in
            try ModelFactory.client(spec, environment: environment, desktop: .linux)
        }
        print(report.markdown)
        say("written to \(file.url.deletingPathExtension().path()).{jsonl,json,md}")

    case "solutions":
        let tasks = EvalTask.select(a.options["tasks"] ?? "all"), folder = FileManager.default.temporaryDirectory.appending(path: "opendive-\(UUID().uuidString)")
        func prove(_ name: String, _ steps: @escaping @Sendable (EvalTask) -> [Step]) async throws -> Report {
            let plan = Plan(model: name, tasks: tasks.map(\.id), runs: try a.number("runs", 1), seed: 1, budget: 0, perTask: 0, version: version(), date: date)
            return try await execute(plan, ResultsFile(folder.appending(path: "\(name).jsonl")), a) { SolutionModel(steps($0)) }
        }
        let solved = try await prove("solution") { $0.solution }, idle = try await prove("nothing") { _ in [] }
        print(solved.markdown)
        let planned = solved.plan.jobs.count, passed = planned - solved.missing - solved.failures.count, caught = idle.failures.count
        print("solutions: \(passed) of \(planned) pass. Doing nothing: \(caught) of \(planned) fail, as they should.")
        guard passed == planned, caught == planned else { throw Problem("some tasks are not proven") }

    case "compare":
        guard a.files.count == 2 else { throw Problem("compare needs two files") }
        let (x, y) = (try ResultsFile(URL(filePath: a.files[0])).read(), try ResultsFile(URL(filePath: a.files[1])).read())
        print("\(x.plan.model) (\(x.plan.version)) → \(y.plan.model) (\(y.plan.version))")
        print(try Comparison(x.records, y.records, seed: x.plan.seed).text)

    case "report":
        guard let file = a.files.first else { throw Problem("report needs a file") }
        print(try write(ResultsFile(URL(filePath: file))).markdown)

    case "grid":
        let station = try await openStation(), each = Duration.seconds(try a.number("seconds", 60) / 2)
        var result: [Grid] = [], failure: (any Error)?
        do {
            for (mode, speed) in [("still", 0.0), ("drifting", 60)] { result.append(try await Grid.run(mode, speed: speed, for: each, driver: station.driver, page: station.page)) }
        } catch { failure = error }
        await station.close()
        if let failure { throw failure }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(result), as: UTF8.self))

    case "screens":
        guard let spec = a.options["model"], let folder = a.options["folder"].map({ URL(filePath: $0) }), let list = a.options["items"] else { throw Problem("screens needs --model, --folder and --items") }
        let model = try ModelFactory.client(spec, environment: ProcessInfo.processInfo.environment, desktop: .mac, effort: a.options["effort"])
        let only = a.options["only"].map { Set($0.split(separator: ",").map(String.init)) }
        let items = try JSONDecoder().decode([ScreenItem].self, from: Data(contentsOf: URL(filePath: list))).filter { only?.contains($0.id) ?? only?.contains($0.screen) ?? true }
        let out = URL(filePath: a.options["out"] ?? "eval/results/screens.jsonl"), pause = Duration.seconds(try a.number("pause", 6.5)), runs = try a.number("runs", 1)
        func results() -> [ScreenResult] { ((try? String(contentsOf: out, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(ScreenResult.self, from: Data($0.utf8)) } }
        let done = Set(results().filter { $0.verdict != .broken }.map { "\($0.id) \($0.run)" })
        if !FileManager.default.fileExists(atPath: out.path()) { try Data().write(to: out) }
        let file = try FileHandle(forWritingTo: out)
        try file.seekToEnd()
        var random = SplitMix(seed: 1227), failures = 0
        for (item, run) in (1...max(1, runs)).flatMap({ run in items.map { ($0, run) } }).shuffled(using: &random) where !done.contains("\(item.id) \(run)") {
            let screen = try JSONDecoder().decode(SavedScreen.self, from: Data(contentsOf: folder.appending(path: item.screen + ".json")))
            let result = await ScreenScore.ask(item, run: run, on: screen, picture: try? Data(contentsOf: folder.appending(path: item.screen + ".sent.jpg")),
                                                 signs: try? Data(contentsOf: folder.appending(path: item.screen + ".signs.jpg")), model)
            try file.write(contentsOf: JSONEncoder().encode(result) + Data("\n".utf8))
            say("\(result.verdict.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)) \(item.id)  \(String(format: "%.1f s", result.seconds))  \(result.said.prefix(110))")
            failures = result.verdict == .broken ? failures + 1 : 0
            guard failures < 5 else { say("five requests in a row failed. The same command goes on later."); break }
            try await Task.sleep(for: failures > 0 ? .seconds(60) : pause)
        }
        print(ScreenScore.report(items, results()))

    case "desk":
        guard let prompt = a.options["prompt"], let port = try Int(exactly: a.number("port", 8901)) else { throw Problem("desk needs --prompt") }
        let model: any ModelClient
        if let steps = a.options["steps"] { model = SolutionModel(try DeskRun.steps(Data(contentsOf: URL(filePath: steps)))) } else {
            guard let spec = a.options["model"] else { throw Problem("desk needs --model or --steps") }
            model = try ModelFactory.client(spec, environment: ProcessInfo.processInfo.environment, desktop: .linux, effort: a.options["effort"])
        }
        let timings = Timings()
        let paced = try a.options["per-minute"].map { _ in PacedModel(model, perMinute: try a.number("per-minute", 10), file: FileManager.default.temporaryDirectory.appending(path: "opendive-pace")) }
        let run = DeskRun(driver: try await DaytonaDesktop.attach(port: port, onTiming: timings.add), model: paced ?? model)
        let (record, transcript) = await run.run(prompt)
        if let folder = a.options["log"].map({ URL(filePath: $0, directoryHint: .isDirectory) }) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            var record = record
            for (stage, seconds) in timings.take() { record.stages["observe: \(stage)"] = seconds }
            record.stages["waited for the free service"] = paced?.waited ?? []
            try encoder.encode(record).write(to: folder.appending(path: "record.json"))
            try Data(transcript.utf8).write(to: folder.appending(path: "transcript.md"))
        }
        describe(record)

    default: throw Problem(usage)
    }
}

let work = Task {
    do { try await main(Arguments(Array(CommandLine.arguments.dropFirst()))) } catch {
        say("\(error)")
        exit(1)
    }
    exit(0)
}
// Ctrl-C still deletes the sandboxes, and the finished runs are already on disk.
let interrupts = [SIGINT, SIGTERM].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { say("stopping"); work.cancel() }
    source.resume()
    return source
}
dispatchMain()
