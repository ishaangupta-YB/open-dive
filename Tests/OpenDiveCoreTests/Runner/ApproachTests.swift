import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing

/// The pointer goes there first, and only then is the target looked at for the last time.
@Suite(.timeLimit(.minutes(1))) struct ApproachTests {
    final class Slow: DesktopDriver {
        let desk: FakeDesktop, log = Mutex<[String]>([]), onTheWay: @Sendable (isolated FakeDesktop) -> Void
        init(_ desk: FakeDesktop, onTheWay: @escaping @Sendable (isolated FakeDesktop) -> Void = { _ in }) { (self.desk, self.onTheWay) = (desk, onTheWay) }
        func observe(_ detail: ObservationDetail) async throws -> Snapshot { log.withLock { $0.append("look") }; return try await desk.observe(detail) }
        func perform(_ action: Action, in snapshot: Snapshot) async throws { log.withLock { $0.append("act") }; try await desk.perform(action, in: snapshot) }
        func releaseAll() async { await desk.releaseAll() }
        func approach(_ place: Rect<ScreenSpace>) async throws {
            log.withLock { $0.append("approach \(Int(place.minX))") }
            await desk.configure(onTheWay)
        }
    }

    private static func desk() async -> FakeDesktop {
        let desk = FakeDesktop(items: [.init("Button", "Next", frame: Rect(x: 40, y: 10, width: 80, height: 20)), .init("Link", "Other", frame: Rect(x: 40, y: 50, width: 80, height: 20))])
        await desk.when(click: "Next") { $0.items[0].label = "Next page" }
        return desk
    }
    private static func model() -> ScriptedModel { ScriptedModel([{ h in [.action(.click(h.find("Next"))), .finished(summary: "ok")] }, { _ in [.finished(summary: "It was not done.")] }]) }

    @Test func theLastLookComesAfterThePointer() async throws {
        let driver = Slow(await Self.desk()), events = Mutex<[String]>([])
        let result = await TaskRunner(driver: driver, model: Self.model(), policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }) { event in
            switch event {
            case .approaching(let place): events.withLock { $0.append("approaching \(Int(place.minX))") }
            case .acting: events.withLock { $0.append("acting") }
            default: break
            }
        }.run("go on")
        #expect(result == .completed("ok") && events.withLock { $0 } == ["approaching 40", "acting"])
        let log = driver.log.withLock { $0 }, approach = try #require(log.firstIndex(of: "approach 40")), act = try #require(log.firstIndex(of: "act"))
        #expect(approach < act && log[approach..<act].contains("look"), "\(log)")
    }

    /// A list that sorts itself anew while the pointer is on its way.
    @Test func whatMovesMeanwhileIsNotPressed() async {
        let desk = await Self.desk(), driver = Slow(desk) { $0.items[0].label = "Delete everything" }
        _ = await TaskRunner(driver: driver, model: Self.model(), policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }) { _ in }.run("go on")
        #expect(await desk.performed.isEmpty)
    }
}
