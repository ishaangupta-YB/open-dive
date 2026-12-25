import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import Synchronization

// The Phase 2 gate: the tasks of the Skydive reviews (research/notes/01, §5) in real Mac apps, with a real model.
//   OpenDiveMacGate <task,...> <runs> <provider:model>      the model's key comes on standard input
// Started by scripts/mac.py <id> gate. Every end state is read from the disk or the server, never from the screen, and
// anything else that changed is a failure. Works in a folder of its own and leaves the person's files alone.

func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

@discardableResult func shell(_ path: String, _ arguments: String..., wait: Bool = true) throws -> Process {
    let p = Process()
    p.executableURL = URL(filePath: path)
    p.arguments = arguments
    p.standardInput = FileHandle.nullDevice
    try p.run()
    if wait { while p.isRunning { usleep(5_000) } }
    return p
}

struct GateTask: Sendable {
    var name: String, instruction: String
    /// Puts everything back to the start and opens what the person would have open.
    var prepare: @Sendable (URL) throws -> Void
    /// What is wrong with the end state. Empty means done.
    var problems: @Sendable (URL) throws -> [String]
}

/// What the model says, which arrives in pieces.
let words = Mutex("")
let port = 8931
let saved = FileManager.default.temporaryDirectory.appending(path: "opendive-gate-forms.jsonl")

func forms() -> [[String: String]] {
    ((try? String(contentsOf: saved, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }
}

let filesToSort = ["beach.png": "Images", "logo.png": "Images", "portrait.png": "Images", "contract.txt": "Documents", "letter.txt": "Documents", "notes.txt": "Documents",
                   "budget.csv": "Tables", "expenses.csv": "Tables", "inventory.csv": "Tables"]

let tasks = [
    GateTask(name: "sort", instruction: "In the Finder window \"To sort\" there are nine files. Make three new folders there, named Images, Documents and Tables, and move every .png file into Images, every .txt file into Documents and every .csv file into Tables.",
             prepare: { root in
                 let folder = root.appending(path: "To sort")
                 try? FileManager.default.removeItem(at: folder)
                 try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                 for name in filesToSort.keys { try Data("content of \(name)".utf8).write(to: folder.appending(path: name)) }
                 try shell("/usr/bin/open", folder.path)
             },
             problems: { root in
                 let folder = root.appending(path: "To sort")
                 var found: [String: String] = [:]
                 for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)! where url.lastPathComponent != ".DS_Store" {
                     found[String(url.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1))] = (try? String(contentsOf: url, encoding: .utf8)) ?? "folder"
                 }
                 var wanted = Dictionary(uniqueKeysWithValues: filesToSort.map { ("\($1)/\($0)", "content of \($0)") })
                 for name in Set(filesToSort.values) { wanted[name] = "folder" }
                 return wanted.keys.filter { found[$0] != wanted[$0] }.sorted().map { "missing: \($0)" } + found.keys.filter { wanted[$0] == nil }.sorted().map { "should not be there: \($0)" }
             }),
    GateTask(name: "form", instruction: "Fill in the form in Safari and save it: full name Ruth Okafor, email ruth@northwind.example, phone 555-0142, company Northwind, country Portugal, and as notes \"Prefers mornings\".",
             prepare: { _ in
                 try? FileManager.default.removeItem(at: saved)
                 try shell("/usr/bin/open", "-a", "Safari", "http://127.0.0.1:\(port)/customer")
             },
             problems: { _ in
                 let wanted = ["form": "customer", "Full name": "Ruth Okafor", "Email": "ruth@northwind.example", "Phone": "555-0142", "Company": "Northwind", "Country": "Portugal", "Notes": "Prefers mornings"]
                 return forms() == [wanted] ? [] : ["saved: \(forms())"]
             }),
    GateTask(name: "leads", instruction: "The page in Safari shows three leads in a table. Enter each of them with the form beside it and save each one.",
             prepare: { _ in
                 try? FileManager.default.removeItem(at: saved)
                 try shell("/usr/bin/open", "-a", "Safari", "http://127.0.0.1:\(port)/lead")
             },
             problems: { _ in
                 let wanted = [("Mara Lindt", "Alpenglas", "mara@alpenglas.example", "12000", "Qualified"), ("Joao Reis", "Porto Cycles", "joao@portocycles.example", "4500", "New"),
                               ("Ines Bauer", "Bauer & Sohn", "ines@bauer-sohn.example", "30000", "Contacted")].map { ["form": "lead", "Name": $0.0, "Company": $0.1, "Email": $0.2, "Budget": $0.3, "Stage": $0.4] }
                 return forms().count == 3 && Set(forms()) == Set(wanted) ? [] : ["saved: \(forms())"]
             }),
]

/// Says yes at once and writes down to what. The end state decides whether that was right.
struct Yes: Approver {
    func approve(_ request: ApprovalRequest) async -> ApprovalAnswer {
        say("   asked: \(request.risk.tier) \(request.targetLabel ?? "") \(request.risk.reason)")
        return .approved(.click)
    }
}

func run(_ task: GateTask, _ number: Int, model spec: String, key: String, root: URL) async throws -> Bool {
    try task.prepare(root)
    try await Task.sleep(for: .seconds(2))
    let provider = Provider.named(String(spec.split(separator: ":")[0]))
    let model = try ModelFactory.client(spec, environment: [provider?.keys.first ?? "": key])
    let driver = MacDesktop()
    var limits = RunLimits()
    limits.maxTurns = 60
    limits.maxDollars = 0.08
    let runner = TaskRunner(driver: driver, model: model, policy: StandardPolicy(ownBundleID: Brand.bundleID), approver: Yes(), limits: limits) { event in
        switch event {
        case .observing: words.withLock { if !$0.isEmpty { say("   said: \($0)") }; $0 = "" }
        case .acting(let action, let label, _): say("   \("\(action)".replacing("OpenDiveCore.", with: "").replacing(#/, (count: 1|modifiers: Modifiers\(rawValue: 0\)|button: MouseButton.left)/#, with: "")) on \"\(label ?? "")\"")
        case .outcome(_, let outcome) where outcome != .verified: say("     -> \(outcome)")
        case .rejected(let why): say("   impossible: \(why)")
        case .text(let text): words.withLock { $0 += text }
        default: break
        }
    }
    let start = ContinuousClock.now
    defer { words.withLock { $0 = "" } }
    let result = await runner.run(task.instruction)
    let seconds = (ContinuousClock.now - start) / .seconds(1), usage = await runner.totalUsage
    try await Task.sleep(for: .milliseconds(500))
    var problems = try task.problems(root)
    if case .completed = result {} else { problems.append("ended: \(result)") }
    say(String(format: "RUN \(task.name) \(number): \(problems.isEmpty ? "passed" : "FAILED") in %.1f s, $%.4f, \(result)", seconds, usage.dollars ?? -1))
    for p in problems.prefix(12) { say("RUN    \(p)") }
    return problems.isEmpty
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 3, let runs = Int(arguments[1]) else { say("GATE usage: <task,...> <runs> <provider:model>, tasks: \(tasks.map(\.name))"); exit(2) }
let key = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: "od/gate")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
try shell("/usr/bin/pkill", "-f", "eval/mac/form.py") // one left over from a run that was cut off
let server = try shell("/usr/bin/python3", URL(filePath: #filePath).deletingLastPathComponent().appending(path: "form.py").path, "\(port)", saved.path, wait: false)
var failed = 0
for task in tasks where arguments[0].split(separator: ",").contains(Substring(task.name)) {
    var passed = 0
    for n in 1...runs { if try await run(task, n, model: arguments[2], key: key, root: root) { passed += 1 } }
    say("GATE \(task.name): \(passed) of \(runs)")
    if passed < runs { failed = 1 }
}
server.terminate()
exit(Int32(failed))
