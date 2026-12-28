import Foundation
import OpenDiveCore
import Synchronization

/// Keeps to what a free service allows in a minute, also from one run to the next, and says how long it waited: that is the
/// service's time and not the agent's. The times of the last requests stand in a file.
public final class PacedModel: ModelClient {
    public var profile: ModelProfile { model.profile }
    private let model: any ModelClient, perMinute: Int, window: Double, file: URL
    private let state = Mutex<(waited: [Double], requests: Int)>(([], 0))

    public init(_ model: any ModelClient, perMinute: Int, file: URL, window: Double = 61) {
        (self.model, self.perMinute, self.file, self.window) = (model, max(1, perMinute), file, window)
    }

    /// Seconds for each request that had to wait.
    public var waited: [Double] { state.withLock { $0.waited } }

    public func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    let pause = self.pause(at: Date().timeIntervalSince1970)
                    if pause > 0 { try await Task.sleep(for: .seconds(pause)) }
                    for try await event in model.next(history) { out.yield(event) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    /// How long this request has to wait, and books it for then.
    func pause(at now: Double) -> Double {
        state.withLock { s in
            let earlier = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { Double($0) }.filter { $0 > now - window }
            let free = earlier.count < perMinute ? now : max(now, earlier.sorted()[earlier.count - perMinute] + window)
            try? (earlier + [free]).map { "\($0)" }.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            if free > now { s.waited.append(free - now) }
            s.requests += 1
            return free - now
        }
    }
}
