import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

@Suite(.timeLimit(.minutes(1))) struct TimesTests {
    /// Times in their order, and not one word.
    @Test func aSpokenSentenceLeavesItsTimesAndNothingElse() async throws {
        let room = VoiceTests.Room([{ h in [.action(.click(h.find("Next")))] }, finish("The secret page is open.")], items: LiveSessionTests.page)
        await room.bench.desk.when(click: "Next") { $0.items[2].label = "Page 2" }
        await room.listen()
        await room.say("open the secret page")
        await room.bench.until { $0.ending != nil }
        let log = ActionLog(folder: PrivateFolder(url: room.bench.folder)), times = log.sentenceTimes()
        #expect(times.count == 1 && times.first?.succeeded == true)
        let order = SentenceTimes.Moment.allCases.compactMap { times.first?.after[$0] }
        #expect(order == order.sorted() && order.count >= 6, "\(times)")
        #expect(times.first?.after[.firstStep] != nil && times.first?.after[.earlyStart] == nil)
        for name in try FileManager.default.contentsOfDirectory(atPath: room.bench.folder.path + "/times") {
            let text = try String(contentsOfFile: room.bench.folder.path + "/times/" + name, encoding: .utf8).lowercased()
            for word in ["secret", "page", "next", "notes"] { #expect(!text.contains(word), "\(text)") }
        }
        try await room.bench.session.clear()
        #expect(log.sentenceTimes().isEmpty)
    }

    @Test func typedTasksAndNoHistoryLeaveNone() async {
        let typed = Bench([finish("done")])
        _ = await typed.run("do it")
        #expect(ActionLog(folder: PrivateFolder(url: typed.folder)).sentenceTimes().isEmpty)
        let room = VoiceTests.Room([finish("done")], change: { $0.logDays = 0 })
        await room.listen()
        await room.say("do it")
        await room.bench.until { $0.ending != nil }
        #expect(ActionLog(folder: PrivateFolder(url: room.bench.folder)).sentenceTimes().isEmpty)
    }
}
