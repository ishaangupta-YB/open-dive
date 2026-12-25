import Foundation
import OpenDiveCore

/// One small real request, to see whether a key and a model work together. It carries a fixed sentence and a drawn picture,
/// nothing from the screen.
public struct KeyCheck: Sendable, Hashable, Codable {
    /// `provider:model`.
    public var spec: String
    public var date: Date
    /// Until the first word. Nil when it failed.
    public var seconds: Double?
    /// For the person. Never contains the key.
    public var problem: String?
    public var passed: Bool { problem == nil }

    public init(spec: String, date: Date = Date(), seconds: Double? = nil, problem: String? = nil) {
        (self.spec, self.date, self.seconds, self.problem) = (spec, date, seconds, problem)
    }

    /// The picture is what the agent depends on, so a model that cannot take one fails here and not in the first task.
    static var question: [HistoryItem] {
        let snapshot = Snapshot(generation: 1, app: AppInfo(bundleID: "dev.opendive.check", name: "Connection test"), elements: [], screenshot: Calibration.picture)
        return [.user("This only tests the connection. Do nothing on the screen and finish at once."), .observation(snapshot)]
    }

    /// Ends with the first thing the model says, so it costs little and nothing it asks for is ever done.
    public static func run(_ spec: String, make: @Sendable () throws -> any ModelClient) async throws -> KeyCheck {
        let clock = ContinuousClock(), start = clock.now
        do {
            for try await event in try make().next(question) {
                switch event {
                case .usage, .turn: continue
                case .text, .action, .look, .show, .rejected, .finished: return KeyCheck(spec: spec, seconds: (clock.now - start) / .seconds(1))
                }
            }
            try Task.checkCancellation()
            return KeyCheck(spec: spec, problem: "The model answered with nothing. Try another model.")
        } catch let error as CancellationError { throw error } catch { return KeyCheck(spec: spec, problem: sentence("\(error)")) }
    }

    /// Errors are written to follow something else.
    private static func sentence(_ text: String) -> String {
        let first = text.prefix(1).uppercased() + text.dropFirst()
        return first.hasSuffix(".") ? first : first + "."
    }
}
