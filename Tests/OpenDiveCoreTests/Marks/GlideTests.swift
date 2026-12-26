import Foundation
import OpenDiveCore
import Testing

@Suite struct GlideTests {
    private static let ways: [(Point<ScreenSpace>, Point<ScreenSpace>)] = [
        (Point(x: 0, y: 0), Point(x: 40, y: 3)), (Point(x: 900, y: 700), Point(x: 100, y: 90)), (Point(x: -800, y: 20), Point(x: 1_700, y: 900)), (Point(x: 5, y: 5), Point(x: 5, y: 600)),
    ]
    private func distance(_ a: Point<ScreenSpace>, _ b: Point<ScreenSpace>) -> Double { hypot(a.x - b.x, a.y - b.y) }

    @Test(arguments: ways) func itBeginsAndEndsWhereItShouldAndGently(_ from: Point<ScreenSpace>, _ to: Point<ScreenSpace>) {
        let glide = Glide(from: from, to: to), way = distance(from, to)
        #expect(distance(glide.place(at: 0), from) < 1e-9 && distance(glide.place(at: 1), to) < 1e-6)
        #expect(glide.place(at: 7) == glide.place(at: 1) && glide.place(at: -1) == glide.place(at: 0))
        // The first and the last frame move it by next to nothing, and the middle is where the way is made.
        #expect(distance(glide.place(at: 0.03), from) < way * 0.02 && distance(glide.place(at: 0.97), to) < way * 0.02)
        let steps = (0..<60).map { distance(glide.place(at: Double($0) / 60), glide.place(at: Double($0 + 1) / 60)) }
        #expect(steps.max()! < way * 0.04, "a jump")
        #expect(zip(steps, steps.dropFirst()).allSatisfy { abs($0 - $1) < way * 0.004 }, "a jerk")
    }

    @Test func itNeverPassesItsGoal() {
        for (from, to) in Self.ways {
            let glide = Glide(from: from, to: to), way = distance(from, to)
            var last = 0.0
            for i in 0...100 {
                let p = glide.place(at: Double(i) / 100), along = ((p.x - from.x) * (to.x - from.x) + (p.y - from.y) * (to.y - from.y)) / way
                #expect(along >= last - 1e-6 && along <= way + 1e-6)
                last = along
            }
        }
    }

    /// The model changed its mind while the pointer was on its way.
    @Test func aNewGoalOnTheWayBendsItAndDoesNotStopIt() {
        let first = Glide(from: Point(x: 0, y: 0), to: Point(x: 1_000, y: 0)), here = first.place(at: 0.5), speed = first.velocity(at: 0.5)
        let second = Glide(from: here, to: Point(x: 500, y: 700), velocity: speed), new = second.velocity(at: 0)
        #expect(hypot(speed.x, speed.y) > 1_000 && abs(new.x - speed.x) < hypot(speed.x, speed.y) * 0.05 && abs(new.y - speed.y) < hypot(speed.x, speed.y) * 0.05)
        #expect(distance(second.place(at: 1), Point(x: 500, y: 700)) < 1e-6)
        // Even a goal just beside it is reached without a trip across the screen.
        let short = Glide(from: here, to: Point(x: here.x, y: here.y + 20), velocity: speed)
        #expect((0...50).allSatisfy { distance(short.place(at: Double($0) / 50), here) < 60 })
    }

    @Test func itTakesLongerForLongerWaysButNeverLong() {
        #expect(Glide.duration(0, .balanced) == 0 && Glide(from: Point(x: 3, y: 3), to: Point(x: 3, y: 3)).place(at: 0.5) == Point(x: 3, y: 3))
        #expect(Glide.duration(30, .balanced) < Glide.duration(300, .balanced) && Glide.duration(300, .balanced) < Glide.duration(1_500, .balanced))
        for way in [10.0, 300, 3_000, 30_000] {
            #expect(Glide.duration(way, .fast) < Glide.duration(way, .balanced) && Glide.duration(way, .balanced) < Glide.duration(way, .deliberate))
            #expect(Glide.duration(way, .balanced) >= 0.30 && Glide.duration(way, .balanced) <= 0.90)
        }
    }

    /// What makes it soothing: it is fastest before the middle, and the last tenth of the way takes a quarter of the time or more.
    @Test func itComesToRestSlowly() {
        for (from, to) in Self.ways {
            let glide = Glide(from: from, to: to), way = distance(from, to)
            let speeds = (0...200).map { hypot(glide.velocity(at: Double($0) / 200).x, glide.velocity(at: Double($0) / 200).y) }
            let fastest = Double(speeds.firstIndex(of: speeds.max()!)!) / 200
            #expect(fastest > 0.35 && fastest < 0.48, "\(fastest)")
            #expect(distance(glide.place(at: 0.72), to) < way * 0.1)
            #expect(speeds.last! == 0 && speeds[196] < speeds.max()! * 0.01)
        }
    }
}
