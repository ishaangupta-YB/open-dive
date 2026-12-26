import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// Whether a provider really reuses what it has already read, which is most of the speed and of the price. Runs only with
/// `CACHE_MODEL`, for example "vercel:deepseek/deepseek-v4.1-flash-1214", and the key for it. Ten turns, well under a cent.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CACHE_MODEL"] != nil)) struct CacheTests {
    @Test func laterTurnsAreMostlyCached() async throws {
        let environment = ProcessInfo.processInfo.environment, client = try ModelFactory.client(environment["CACHE_MODEL"]!, environment: environment)
        var history: [HistoryItem] = [.user("Press Next until the page says that it is the last one, one press at a time. Then finish.")]
        for turn in 1...10 {
            let texts = ["Page \(turn) of 11"] + (0..<60).map { "Entry \($0) of page \(turn): something to read here" }
            let elements = [UIElement(id: ElementID(generation: turn, index: 0), role: "Button", label: "Next")]
                + texts.enumerated().map { UIElement(id: ElementID(generation: turn, index: $0.offset + 1), role: "StaticText", label: $0.element) }
            history.append(.observation(Snapshot(generation: turn, app: AppInfo(bundleID: "a", name: "Reader", windowTitle: "Reader"), elements: elements)))
            var usage = TokenUsage(), record: Int?
            let start = ContinuousClock.now
            for try await event in client.next(history) {
                switch event {
                case .usage(let u): usage = usage + u
                case .turn(let t): if let record { history[record] = .modelTurn(t) } else { record = history.count; history.append(.modelTurn(t)) }
                case .action(let action, _): history.append(.result(action, .verified))
                default: break
                }
            }
            print("CACHE turn \(turn): \(usage.input) in, \(usage.cachedInput) cached = \(usage.cachedInput * 100 / max(usage.input, 1))%, \(ContinuousClock.now - start), $\(usage.dollars ?? -1)")
        }
    }
}
