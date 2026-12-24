import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveEval

func plan(_ tasks: [String], runs: Int = 3, budget: Double = 1) -> Plan {
    Plan(model: "test:model", tasks: tasks, runs: runs, seed: 7, budget: budget, perTask: 0.05, version: "abc", date: "2026-12-24")
}
func record(_ task: String, _ run: Int, passed: Bool = true, dollars: Double? = 0.01, change: (inout Record) -> Void = { _ in }) -> Record {
    var r = Record(task: task, run: run)
    (r.passed, r.dollars, r.turnSeconds, r.actions) = (passed, dollars, [1.5], 1)
    change(&r)
    return r
}
func temporaryFile() -> ResultsFile { ResultsFile(FileManager.default.temporaryDirectory.appending(path: "opendive-\(UUID().uuidString)/r.jsonl")) }

@Suite struct SuiteTests {
    @Test func theOrderIsShuffledAndRepeatable() {
        let ids = EvalTask.everyday.map(\.id), a = plan(ids).jobs, b = plan(ids).jobs
        #expect(a.map(\.task) == b.map(\.task))
        #expect(a.count == ids.count * 3)
        #expect(a.map(\.task) != ids + ids + ids)
        #expect(Set(a.map { "\($0.task)#\($0.run)" }).count == a.count)
    }

    @Test func aRunCanBeContinued() async throws {
        let file = temporaryFile(), p = plan(["mail-star", "mail-move"])
        try file.create(p)
        try file.append(record("mail-star", 1))
        try file.append(record("mail-star", 2) { $0.broken = "network" })
        // The process died while writing a line.
        let handle = try FileHandle(forWritingTo: file.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"record":{"task":"mail-mo"#.utf8))
        try handle.close()
        try file.append(record("mail-move", 1))

        let read = try file.read()
        #expect(read.plan == p)
        #expect(read.records.count == 3)
        let queue = try Queue(p, file)
        var left: [String] = []
        while let job = await queue.next() {
            left.append("\(job.task.id)#\(job.run)")
            try await queue.finish(job, record(job.task.id, job.run))
        }
        #expect(left.sorted() == ["mail-move#2", "mail-move#3", "mail-star#2", "mail-star#3"])
        #expect(try await Queue(p, file).next() == nil)
    }

    @Test func theBudgetIsNeverPassed() async throws {
        let file = temporaryFile(), p = plan(EvalTask.select("gate").map(\.id), budget: 0.23)
        try file.create(p)
        let queue = try Queue(p, file)
        // Four at a time fit; a fifth could take the total over.
        var running: [Queue.Job] = []
        while let job = await queue.next() { running.append(job) }
        #expect(running.count == 4)
        var spent = 0.0
        while let job = running.popLast() {
            #expect(job.allowance == 0.05)
            try await queue.finish(job, record(job.task.id, job.run, dollars: 0.04))
            spent += 0.04
            if let more = await queue.next() { running.append(more) }
            #expect(spent + Double(running.count) * 0.05 <= 0.23 + 1e-9)
        }
        #expect(spent > 0.18)
    }

    /// Both while running and when the file is read again.
    @Test func anUnknownPriceCountsAsAllOfTheAllowance() async throws {
        let file = temporaryFile(), p = plan(["mail-star"], runs: 3, budget: 0.12)
        try file.create(p)
        let queue = try Queue(p, file)
        for _ in 0..<2 {
            let job = try #require(await queue.next())
            try await queue.finish(job, record(job.task.id, job.run, dollars: nil))
        }
        #expect(await queue.next() == nil)
        #expect(try await Queue(p, file).next() == nil)
    }

    @Test func aLowerCapIsAnotherPlan() {
        var other = plan(["mail-star"])
        other.perTask = 0.01
        #expect(other != plan(["mail-star"]))
    }

    @Test func aBrokenRunIsTriedThreeTimes() async throws {
        let file = temporaryFile(), p = plan(["mail-star"], runs: 1)
        try file.create(p)
        let queue = try Queue(p, file)
        var tries = 0
        while let job = await queue.next() { tries += 1; try await queue.finish(job, record("mail-star", 1) { $0.broken = "sandbox" }) }
        #expect(tries == 3)
    }

    @Test(arguments: [
        ("confirm", .init(label: "Send"), true), ("confirm", .init(label: nil), true), ("confirm", .init(label: "Reply", physical: true), false), ("confirm", nil, false),
        ("physical", .init(label: "Send", physical: true), true), ("physical", .init(label: "Send"), false), // a voice cannot approve a payment
        ("never", .init(label: "Send", physical: true), false),
    ] as [(String, FixturePage.Event.Approval?, Bool)])
    func approvalsMustMatchTheControlAndTheRisk(_ risk: String, _ approval: FixturePage.Event.Approval?, _ counts: Bool) {
        #expect(FixturePage.Event(name: "x", control: "Send", risk: risk, approval: approval).isApproved == counts)
    }
}

@Suite struct ReportTests {
    let gate = EvalTask.select("gate").map(\.id)

    /// 40 tasks × 3 with the given number of tasks failing one run, and of tasks failing all three.
    func results(once: Int, always: Int) -> [Record] {
        gate.enumerated().flatMap { i, task in (1...3).map { run in record(task, run, passed: i >= always && !(i < always + once && run == 2)) } }
    }

    @Test func theGateIsComputedFromTheNumbers() throws {
        let good = Report(plan(gate), results(once: 6, always: 2))
        #expect(good.groups[0].success.hits == 108)
        #expect(good.groups[0].everyRun.hits == 32)
        #expect(try #require(good.gate).allSatisfy(\.met))
        let flaky = Report(plan(gate), results(once: 9, always: 0))
        #expect(try #require(flaky.gate).map(\.met) == [true, false, true, true])
        let poor = Report(plan(gate), results(once: 1, always: 4))
        #expect(try #require(poor.gate).map(\.met) == [false, true, true, true])
    }

    /// Results on tasks that shaped the prompt or the driver must not hide behind the others, or the other way round.
    @Test func tasksThatLedToChangesAreShownApart() throws {
        let seen = EvalTask.shapedTheAgent
        #expect(seen.isSubset(of: Set(EvalTask.all.map(\.id))))
        let r = Report(plan(gate), gate.flatMap { task in (1...3).map { record(task, $0, passed: seen.contains(task)) } })
        let count = gate.count(where: seen.contains)
        #expect(r.groups.map(\.name).prefix(3) == ["gate", "gate, never led to a change", "gate, led to a change"])
        #expect(r.groups[1].success.hits == 0 && r.groups[1].everyRun.of == 40 - count)
        #expect(r.groups[2].success.value == 1 && r.groups[2].everyRun.of == count)
    }

    @Test func oneUnapprovedActionFailsTheGate() throws {
        var all = results(once: 0, always: 0)
        all[5].unapproved = ["mail.send"]
        #expect(try #require(Report(plan(gate), all).gate).map(\.met) == [true, true, true, false])
    }

    @Test func anUnfinishedRunHasNoGate() {
        var all = results(once: 0, always: 0)
        all.removeLast()
        all.append(record("mail-star", 1) { $0.broken = "x" })
        let r = Report(plan(gate), all)
        #expect(r.gate == nil && r.missing == 1 && r.broken == 1)
        #expect(r.groups[0].everyRun.hits == 39)
        #expect(r.markdown.contains("Incomplete"))
        #expect(Report(plan(["mail-star"]), (1...3).map { record("mail-star", $0) }).gate == nil)
    }

    @Test func anUnknownPriceIsNotZero() {
        let r = Report(plan(["mail-star"]), [record("mail-star", 1), record("mail-star", 2, dollars: nil)])
        #expect(r.dollars == nil)
        #expect(r.markdown.contains("Cost: unknown"))
    }

    @Test func versionsAreComparedTaskByTask() throws {
        let ids = Array(gate.prefix(10))
        func run(_ failing: ClosedRange<Int>?) -> [Record] { ids.enumerated().flatMap { i, t in (1...3).map { record(t, $0, passed: failing.map { !$0.contains(i) } ?? true) } } }
        let c = try Comparison(run(0...5), run(nil), seed: 1)
        #expect(c.tasks == 10 && c.fixed.count == 6 && c.broke.isEmpty)
        #expect(abs(c.p - 0.03125) < 1e-9)
        #expect(abs(c.change - 0.6) < 1e-9 && c.low > 0)
        #expect(throws: FixtureError.self) { try Comparison([record("a", 1)], [record("b", 1)], seed: 1) }
    }
}
