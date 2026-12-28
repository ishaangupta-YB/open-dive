import Foundation
@testable import OpenDiveEval
import Testing

struct PacedModelTests {
    @Test func theLimitHoldsAcrossRunsAndTheWaitIsCounted() {
        let file = FileManager.default.temporaryDirectory.appending(path: "pace-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let first = PacedModel(SolutionModel([]), perMinute: 3, file: file, window: 60)
        #expect([1000, 1001, 1002].map(first.pause) == [0, 0, 0])
        #expect(first.pause(at: 1003) == 57) // a minute after the first
        let next = PacedModel(SolutionModel([]), perMinute: 3, file: file, window: 60)
        #expect(next.pause(at: 1004) == 57) // another run counts them too
        #expect(next.pause(at: 1200) == 0)
        #expect(first.waited == [57] && next.waited == [57])
    }
}
