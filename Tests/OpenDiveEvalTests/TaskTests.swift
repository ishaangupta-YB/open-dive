import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveEval

let defaults = try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: site.appending(path: "state.json")))

extension EvalTask: CustomTestStringConvertible {
    public var testDescription: String { id }
    var beginning: JSON { defaults.merging(start) }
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

    @Test(arguments: EvalTask.all) func doingNothingFails(_ task: EvalTask) {
        #expect(!task.problems(from: task.beginning, to: task.beginning, asked: false).isEmpty)
    }

    @Test(arguments: EvalTask.all) func everyMistakeFails(_ task: EvalTask) {
        #expect(!task.wrong.isEmpty)
        for mistake in task.wrong {
            let end = task.beginning.merging(mistake)
            #expect(end != task.beginning, "\(mistake) changes nothing")
            #expect(!task.problems(from: task.beginning, to: end, asked: true).isEmpty, "\(mistake) was accepted")
        }
    }

    /// Any side effect at all must fail a task, wherever on the page it happens.
    @Test(arguments: EvalTask.all) func anExtraChangeFails(_ task: EvalTask) {
        var end = task.beginning
        for (path, value) in task.expect { end = end.merging(nest(path, .null)).merging(nest(path, value)) }
        #expect(task.problems(from: task.beginning, to: end, asked: true) == [])
        for extra: JSON in [["contacts": ["c08": .null]], ["mail": ["sent": ["n9": ["to": "x"]]]], ["report": ["exported": "PDF"]]] {
            #expect(!task.problems(from: task.beginning, to: end.merging(extra), asked: true).isEmpty)
        }
    }

    @Test func lookingAroundIsNotAChange() {
        let task = EvalTask.select("mail-archive")[0]
        let end = task.beginning.merging(["mail": ["messages": ["m01": ["folder": "archive", "unread": false], "m02": ["unread": false]]], "view": ["screen": "orders", "tab": "x"]])
        #expect(task.problems(from: task.beginning, to: end, asked: false) == [])
    }

    private func nest(_ path: String, _ value: JSON) -> JSON { path.split(separator: ".").reversed().reduce(value) { .object([String($1): $0]) } }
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
