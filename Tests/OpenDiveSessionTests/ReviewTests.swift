import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

/// Found by the review of P2-D.
@Suite(.timeLimit(.minutes(1))) struct ReviewTests {
    static let page = LiveSessionTests.page
    static let still = SteeringTests.still, send = SteeringTests.send

    /// It closed the lock file twice, and by the second time the number could belong to somebody's connection.
    @Test func aRefusedSecondSessionClosesNothingOfOthers() throws {
        let folder = PrivateFolder(url: MemoryTests.folder())
        let first = try SessionLock(in: folder)
        let isOver = Mutex(false), lost = Mutex(0), done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            while !isOver.withLock({ $0 }) {
                let file = open("/dev/null", O_RDONLY | O_CLOEXEC)
                for _ in 0..<20 { sched_yield() }
                if close(file) != 0 { lost.withLock { $0 += 1 } }
            }
            done.signal()
        }
        for _ in 0..<20_000 { #expect(throws: PrivateFolder.Failure.self) { try SessionLock(in: folder) } }
        isOver.withLock { $0 = true }
        done.wait()
        #expect(lost.withLock { $0 } == 0)
        withExtendedLifetime(first) {}
    }

    /// A stop takes a moment, and "forget" may be said in it.
    @Test func whatIsForgottenDuringAStopStaysForgotten() async {
        let folder = MemoryTests.folder()
        let bench = Bench([Self.still], driver: SluggishDesk(Timeline()), folder: folder)
        await bench.session.send(.submit("sort my files"))
        await bench.until { $0.sendingTo != nil }
        async let stopped: Void = bench.session.send(.stop)
        await bench.until { $0.label == "Stopping" }
        await bench.session.send(.forget)
        await stopped
        #expect(!FileManager.default.fileExists(atPath: folder.path + "/memory.json"))
    }

    @Test func forgettingLeavesNoHalfWrittenFile() throws {
        let folder = PrivateFolder(url: MemoryTests.folder())
        try folder.make()
        try folder.write(Data("old".utf8), to: Memory.file)
        try Data("cut off by a crash".utf8).write(to: folder.url.appending(path: Memory.file + ".new"))
        try folder.remove(Memory.file)
        #expect(folder.names(in: "").isEmpty)
    }

    /// Somebody who dictates a lot, and corrects it twice, says more than the note is long.
    @Test func theNewestTaskIsRememberedHoweverLong() throws {
        var memory = Memory()
        let long = String(repeating: "word ", count: 100)
        memory.keep(.init(id: UUID(), date: Date(), said: ["the first"], ending: "Done"))
        memory.keep(.init(id: UUID(), date: Date(), said: Array(repeating: "the second " + long, count: 6), did: Array(repeating: long, count: 12), ending: long))
        let note = try #require(memory.note)
        #expect(note.contains("the second") && note.count < 5000)
    }

    /// The log must not claim a yes that nobody gave.
    @Test func aQuestionTakenBackIsNoAgreement() async {
        let bench = Bench([Self.send, { h in [.action(.type("a", into: h.find("Body")))] }, finish("ok")], items: Self.page)
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .review }
        await bench.session.send(.submit("no, write something"))
        await bench.until { !$0.hasTask }
        #expect(await bench.session.records().map(\.outcome) == ["Done: ok", "Done"])
    }
}
