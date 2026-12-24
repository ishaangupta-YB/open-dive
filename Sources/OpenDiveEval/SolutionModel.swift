import Foundation
import OpenDiveCore

/// Plays a scripted solution through the real loop. It looks at each result like a model would, so it
/// waits for slow controls and repeats a step that had no effect.
public final class SolutionModel: ModelClient, @unchecked Sendable {
    public let profile = ModelProfile(id: "solution", trust: .standard)
    private let lock = NSLock()
    private let steps: [Step]
    private var next = 0, tries = 0

    public init(_ steps: [Step]) { self.steps = steps }

    public func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        let events = lock.withLock { decide(history) }
        return AsyncThrowingStream { out in
            for event in events { out.yield(event) }
            out.finish()
        }
    }

    private func decide(_ history: [HistoryItem]) -> [ModelEvent] {
        if next < steps.count, case .result(let action, let outcome)? = history.last(where: { if case .result = $0 { true } else { false } }), tries > 0 {
            var done = outcome == .verified
            if case .refused = steps[next] { if case .refused = outcome { done = true } else { done = false } }
            if case .wait = action { done = false }
            if case .scroll = steps[next] { done = false }
            if done { next += 1; tries = 0 }
        }
        guard case .observation(let screen)? = history.last(where: { if case .observation = $0 { true } else { false } }) else { return [] }
        while next < steps.count, case .scroll(let label) = steps[next], screen.find(label) != nil { next += 1; tries = 0 }
        guard next < steps.count else { return [.finished(summary: "solved")] }
        tries += 1
        guard tries <= 25 else { return [.rejected("step \(next + 1) is stuck: \(steps[next])")] }
        return [.action(steps[next].action(in: screen) ?? .wait(milliseconds: 150))]
    }
}
