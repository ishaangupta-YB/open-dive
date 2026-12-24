import OpenDiveCore
import Testing

@Suite struct TakeoverTests {
    @Test func ownEventsNeverPause() {
        var d = TakeoverDetector()
        for i in 0..<100 { #expect(d.handle(.pointerMoved(dx: 50, dy: 50), at: .milliseconds(i), isOwn: true) == nil) }
        #expect(d.handle(.escape, at: .seconds(1), isOwn: true) == nil)
    }

    @Test func jitterIsIgnoredButRealMovementPauses() {
        var d = TakeoverDetector()
        for i in 0..<50 { #expect(d.handle(.pointerMoved(dx: 1, dy: 0), at: .milliseconds(i * 100), isOwn: false) == nil) }
        #expect(d.handle(.pointerMoved(dx: 20, dy: 0), at: .seconds(9), isOwn: false) == .pause)
    }

    @Test func doubleEscapeStopsOnlyWithinASecond() {
        var d = TakeoverDetector()
        #expect(d.handle(.escape, at: .seconds(1), isOwn: false) == .pause)
        #expect(d.handle(.escape, at: .milliseconds(1900), isOwn: false) == .stop)
        #expect(d.handle(.escape, at: .seconds(9), isOwn: false) == .pause)
    }
}
