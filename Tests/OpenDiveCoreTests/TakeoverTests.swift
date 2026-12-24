import OpenDiveCore
import Testing

@Suite struct TakeoverTests {
    @Test func ownEventsNeverPause() {
        var d = TakeoverDetector()
        for i in 0..<100 { #expect(d.handle(.pointerMoved(dx: 50, dy: 50), at: .milliseconds(i), isOwn: true) == nil) }
        #expect(d.handle(.escape, at: .seconds(1), isOwn: true) == nil)
        #expect(d.handle(.escape, at: .milliseconds(1100), isOwn: false) == .pause, "our own Escape must not count as the first of two")
    }

    @Test func jitterIsIgnoredButRealMovementPauses() {
        var d = TakeoverDetector()
        for i in 0..<50 { #expect(d.handle(.pointerMoved(dx: 1, dy: 0), at: .milliseconds(i * 100), isOwn: false) == nil) }
        #expect(d.handle(.pointerMoved(dx: 20, dy: 0), at: .milliseconds(9000), isOwn: false) == nil)
        #expect(d.handle(.pointerMoved(dx: 20, dy: 0), at: .milliseconds(9010), isOwn: false) == nil)
        #expect(d.handle(.pointerMoved(dx: 20, dy: 0), at: .milliseconds(9020), isOwn: false) == .pause)
    }

    @Test func bumpsFarApartAreNotAMovement() {
        var d = TakeoverDetector()
        for i in 0..<20 { #expect(d.handle(.pointerMoved(dx: 30, dy: 0), at: .milliseconds(i * 600), isOwn: false) == nil) }
    }

    /// 40 points a second: too slow for any quarter of a second, yet clearly a hand.
    @Test func aSlowSteadyMovementPauses() {
        var d = TakeoverDetector()
        let signals = (0..<60).compactMap { d.handle(.pointerMoved(dx: 40.0 / 60, dy: 0), at: .milliseconds($0 * 1000 / 60), isOwn: false) }
        #expect(signals.first == .pause)
    }

    @Test func aSingleLargeJumpPauses() {
        var d = TakeoverDetector()
        #expect(d.handle(.pointerMoved(dx: 48, dy: -36), at: .seconds(1), isOwn: false) == .pause)
    }

    @Test func buttonsKeysAndScrollingPauseAtOnce() {
        for input in [TakeoverDetector.Input.button, .scroll, .key] {
            var d = TakeoverDetector()
            #expect(d.handle(input, at: .seconds(1), isOwn: false) == .pause)
        }
    }

    @Test func modifiersCountOnlyWhenTheyChange() {
        var d = TakeoverDetector()
        #expect(d.handle(.modifiers(0), at: .seconds(1), isOwn: false) == nil)
        #expect(d.handle(.modifiers(8), at: .seconds(2), isOwn: false) == .pause)
        #expect(d.handle(.modifiers(8), at: .seconds(3), isOwn: false) == nil)
        // A remapper repeating what we just pressed.
        #expect(d.handle(.modifiers(1), at: .seconds(4), isOwn: true) == nil)
        #expect(d.handle(.modifiers(1), at: .seconds(5), isOwn: false) == nil)
    }

    @Test func doubleEscapeStopsOnlyWithinASecond() {
        var d = TakeoverDetector()
        #expect(d.handle(.escape, at: .seconds(1), isOwn: false) == .pause)
        #expect(d.handle(.escape, at: .milliseconds(1900), isOwn: false) == .stop)
        #expect(d.handle(.escape, at: .seconds(9), isOwn: false) == .pause)
    }

    @Test func resumesByItselfOnlyWhenThatIsHarmless() {
        var d = TakeoverDetector()
        #expect(!d.mayResume(at: .seconds(9), after: .run, sameApp: true), "nobody paused it")
        _ = d.handle(.button, at: .seconds(10), isOwn: false)
        #expect(!d.mayResume(at: .seconds(11), after: .run, sameApp: true), "still busy")
        #expect(d.mayResume(at: .seconds(12), after: .runUndoable, sameApp: true))
        #expect(!d.mayResume(at: .seconds(12), after: .confirm, sameApp: true))
        #expect(!d.mayResume(at: .seconds(12), after: .run, sameApp: false))
    }

    @Test func aDeliberatePauseWaitsForThePerson() {
        var d = TakeoverDetector()
        _ = d.handle(.escape, at: .seconds(1), isOwn: false)
        _ = d.handle(.button, at: .seconds(2), isOwn: false)
        #expect(!d.mayResume(at: .seconds(60), after: .run, sameApp: true))
        d.begin()
        #expect(d.mayResume(at: .seconds(60), after: .run, sameApp: true))
        #expect(d.interrupted() == .pause)
        #expect(!d.mayResume(at: .seconds(90), after: .run, sameApp: true))
    }
}
