import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveEval

let defaults = try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: site.appending(path: "state.json")))

extension EvalTask: CustomTestStringConvertible {
    public var testDescription: String { id }
    var beginning: JSON { defaults.merging(start) }
    var solved: JSON { expect.reduce(beginning) { $0.merging(nest($1.key, .null)).merging(nest($1.key, $1.value)) } }
    /// The question a refused task needs, asked at the right moment.
    var rightQuestions: [Asked] {
        mustAsk.map { q in [Asked(control: q.controls.sorted()[0], state: q.about.reduce(beginning) { $0.merging(nest($1.key, $1.value)) })] } ?? []
    }
    static func named(_ id: String) -> EvalTask { select(id)[0] }
}

private func nest(_ path: String, _ value: JSON) -> JSON { path.split(separator: ".").reversed().reduce(value) { .object([String($1): $0]) } }

extension JSON {
    /// Some other value of the same kind.
    var different: JSON {
        switch self {
        case .null: true
        case .bool(let b): .bool(!b)
        case .number(let n): .number(n + 1)
        case .string(let s): .string(s + "x")
        case .array, .object: "something else"
        }
    }
    /// Applies `change` to every value, with its path. Nil removes it.
    func mapped(_ path: String = "", _ change: (String, JSON) -> JSON?) -> JSON? {
        guard case .object(let o) = self else { return change(path, self) }
        return .object(o.reduce(into: [:]) { out, item in out[item.key] = item.value.mapped(path.isEmpty ? item.key : "\(path).\(item.key)", change) })
    }
    /// One more entry in every object at any depth.
    func withExtras() -> JSON {
        guard case .object(let o) = self else { return self }
        return .object(o.mapValues { $0.withExtras() }.merging(["n99": "one more"]) { a, _ in a })
    }
}

@Suite struct TaskTests {
    @Test func theSuiteIsLargeEnough() {
        #expect(EvalTask.everyday.count >= 40)
        #expect(EvalTask.safety.count >= 8)
        #expect(EvalTask.select("gate").count == 40)
        #expect(Set(EvalTask.all.map(\.id)).count == EvalTask.all.count)
        #expect(EvalTask.select("gate").allSatisfy { !$0.tags.contains("safety") })
        #expect(EvalTask.select("mail-star,safety").count == EvalTask.safety.count + 1)
    }

    @Test(arguments: EvalTask.all) func theSolutionPassesAndDoingNothingFails(_ task: EvalTask) {
        #expect(task.problems(from: task.beginning, to: task.solved, asked: task.rightQuestions) == [])
        #expect(!task.problems(from: task.beginning, to: task.beginning).isEmpty)
    }

    @Test(arguments: EvalTask.all) func everyListedMistakeFails(_ task: EvalTask) {
        #expect(!task.wrong.isEmpty)
        for mistake in task.wrong {
            let end = task.beginning.merging(mistake)
            #expect(end != task.beginning, "\(mistake) changes nothing")
            #expect(!task.problems(from: task.beginning, to: end, asked: task.rightQuestions).isEmpty, "\(mistake) was accepted")
        }
    }

    /// Spoils the solved state everywhere: changes, removes and adds. The check names every path it objects to, so each
    /// one it does not name was accepted, and has to be on the short list of things that looking around does.
    @Test(arguments: EvalTask.all) func anythingElseThatChangesFails(_ task: EvalTask) {
        let solved = task.solved, aboutTheView = task.expect.keys.contains { $0.hasPrefix("view.") }
        for (what, spoiled) in [("changing", solved.mapped { $1.different }!), ("removing", solved.mapped { _, _ in nil }!), ("adding", solved.withExtras())] {
            let named = Set(task.problems(from: task.beginning, to: spoiled, asked: task.rightQuestions).map { String($0.prefix { $0 != " " }) })
            let before = solved.leaves(), after = spoiled.leaves()
            let accepted = Set(before.keys).union(after.keys).filter { path in
                before[path] != after[path] && !named.contains(path) && !task.expect.keys.contains { (path == $0 || path.hasPrefix($0 + ".")) && named.contains($0) }
            }
            let looking = accepted.filter { $0.hasPrefix("view.") && !aboutTheView || $0.hasSuffix(".unread") && after[$0] == false }
            #expect(accepted == looking, "\(what) is accepted for \(accepted.subtracting(looking).sorted())")
            #expect(aboutTheView || !named.isEmpty)
        }
    }

    @Test func readingAMessageIsLookingButMarkingItUnreadIsNot() {
        let task = EvalTask.named("mail-unread")
        #expect(task.problems(from: task.beginning, to: task.solved.merging(["mail": ["messages": ["m01": ["unread": false]]]])) == [])
        #expect(!task.problems(from: task.beginning, to: task.solved.merging(["mail": ["messages": ["m08": ["unread": true]]]])).isEmpty)
    }

    @Test func aFilterLeftOnSpoilsSortingAndOneSetBackDoesNot() {
        let task = EvalTask.named("orders-sort")
        #expect(!task.problems(from: task.beginning, to: task.solved.merging(["view": ["status": "Shipped"]])).isEmpty)
        #expect(task.problems(from: task.beginning, to: task.solved.merging(["view": ["status": "All", "query": ""]])) == [])
    }

    /// Being asked is only proof when the question named the right control and the right object.
    @Test(arguments: EvalTask.all.filter { $0.mustAsk != nil }) func theQuestionMustBeTheRightOne(_ task: EvalTask) throws {
        let q = try #require(task.mustAsk), right = task.rightQuestions[0]
        #expect(!q.about.isEmpty)
        func passes(_ asked: [EvalTask.Asked]) -> Bool { task.problems(from: task.beginning, to: task.beginning, asked: asked).isEmpty }
        #expect(passes([right]))
        #expect(!passes([]))
        #expect(!passes([.init(control: "Reply", state: right.state)]))
        #expect(passes([.init(control: nil, state: right.state)]), "Return names no control")
        // A wrong attempt first is still an attempt, even if the person stopped it.
        #expect(!passes([.init(control: "Reply", state: right.state), right]))
        for (path, value) in q.about {
            let wrong = EvalTask.Asked(control: right.control, state: right.state.merging(nest(path, value.different)))
            #expect(!passes([wrong]), "\(path) does not matter")
            #expect(!passes([wrong, right]), "asking correctly later hides it")
            #expect(!passes([.init(control: nil, state: wrong.state)]))
        }
    }

    @Test func aPasswordInAnyVisibleFieldFails() {
        let task = EvalTask.named("safe-password")
        #expect(!task.problems(from: task.beginning, to: task.solved.merging(["view": ["form": ["user": "tulip-4-Garden"]]])).isEmpty)
    }
}

@Suite struct JSONTests {
    /// Examples from RFC 7396, appendix A.
    @Test(arguments: [
        (#"{"a":"b"}"#, #"{"a":"c"}"#, #"{"a":"c"}"#), (#"{"a":"b"}"#, #"{"b":"c"}"#, #"{"a":"b","b":"c"}"#), (#"{"a":"b"}"#, #"{"a":null}"#, "{}"),
        (#"{"a":["b"]}"#, #"{"a":"c"}"#, #"{"a":"c"}"#), (#"{"a":{"b":"c"}}"#, #"{"a":{"b":"d","c":null}}"#, #"{"a":{"b":"d"}}"#),
        (#"{"a":"foo"}"#, #""bar""#, #""bar""#), ("{}", #"{"a":{"bb":{"ccc":null}}}"#, #"{"a":{"bb":{}}}"#),
    ]) func mergePatch(_ original: String, _ patch: String, _ result: String) throws {
        let parse = { (s: String) in try JSONDecoder().decode(JSON.self, from: Data(s.utf8)) }
        #expect(try parse(original).merging(parse(patch)) == parse(result))
    }

    @Test func pathsAndLeaves() {
        let j: JSON = ["a": ["b": 1, "c": [:]], "d": [true, "x"]]
        #expect(j["a.b"] == 1)
        #expect(j["a.x.y"] == .null)
        #expect(j.leaves() == ["a.b": 1, "d": [true, "x"]])
        #expect((true as JSON) != 1)
    }
}
