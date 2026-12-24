import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// Real replies, recorded by `LiveTests.record`.
@Suite struct RecordingTests {
    private func events(_ recording: Recording, pieces: [Data]) throws -> [ModelEvent] {
        var parser = SSEParser(), reader = recording.format.reader(for: [Exchange(screen: Recording.screen)]), all: [ModelEvent] = []
        for piece in pieces { for data in parser.read(piece) { all += try reader.read(data) } }
        #expect(reader.isComplete)
        return all
    }

    @Test func thereIsOneForEachFormat() {
        #expect(Set(Recording.all.map { "\($0.format.settings.provider.format)" }).count == 4)
    }

    @Test(arguments: Recording.all) func theReplyIsUnderstood(_ recording: Recording) throws {
        let events = try events(recording, pieces: [recording.data])
        #expect(events.rejections.isEmpty)
        #expect(events.usage.input > 1000 && events.usage.output > 0)
        #expect(events.lastTurn != nil)
        if recording.task == "batch" {
            #expect(events.actions.first == .setValue(ElementID(generation: 1, index: 2), "Shopping"))
        } else {
            guard case .click(.point(let p), .left, 1, [])? = events.actions.first else { Issue.record("\(events)"); return }
            let red = Calibration.targets[0].center
            #expect(abs(p.x - red.x) <= 30 && abs(p.y - red.y) <= 30)
        }
    }

    /// The network may cut anywhere, also inside a character or between CR and LF.
    @Test(arguments: Recording.all) func whereTheBytesAreCutDoesNotMatter(_ recording: Recording) throws {
        let data = try recording.data, whole = try events(recording, pieces: [data])
        #expect(try events(recording, pieces: data.map { Data([$0]) }) == whole)
        // One cut at a time as well, for the short ones: the work grows with the square of the length.
        guard data.count < 2500 else { return }
        for cut in 1..<data.count where try events(recording, pieces: [data.prefix(cut), data.dropFirst(cut)]) != whole { Issue.record("cut at \(cut)"); return }
    }

    @Test func recordingsHoldNoIdsOrKeys() throws {
        for recording in Recording.all {
            let text = String(decoding: try recording.data, as: UTF8.self)
            #expect(Recording.scrub(Data(text.utf8)) == Data(text.utf8) || !text.contains(/(toolu|call|chatcmpl|msg|resp)_[A-Za-z0-9]{12,}/), "\(recording)")
            #expect(!text.contains(/sk-[A-Za-z0-9_-]{8,}|vck_|[Bb]earer/), "\(recording)")
        }
    }
}

@Suite struct SSETests {
    private func parse(_ text: String) -> [String] {
        var parser = SSEParser()
        return parser.read(Data(text.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }
    @Test func theCornersOfTheFormat() {
        #expect(parse("data: a\r\n\r\ndata:b\n\ndata: c\rdata: d\r\r") == ["a", "b", "c\nd"])
        #expect(parse(": still working\n\nevent: ping\n\nid: 4\ndata: x\n\n") == ["x"])
        #expect(parse("data:\n\n") == [""])
        #expect(parse("data: 日本 ✈️\n\n") == ["日本 ✈️"])
        #expect(parse("data: unfinished\n").isEmpty)
    }
}
