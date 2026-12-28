import Foundation
import OpenDiveCore

/// One instruction in whatever is on a desktop, judged by somebody else: for benchmarks that are not ours. The same runner, policy and
/// limits as in the app with "never ask", because nobody sits there to answer. What it would have asked is counted.
public struct DeskRun: Sendable {
    public var driver: any DesktopDriver
    public var model: any ModelClient
    public var policy: any ActionPolicy = StandardPolicy(ownBundleID: Brand.bundleID)
    public init(driver: any DesktopDriver, model: any ModelClient) { (self.driver, self.model) = (driver, model) }

    /// The record, and everything the model saw and answered, to be read afterwards.
    public func run(_ instruction: String) async -> (Record, transcript: String) {
        let log = RunLog(Record(task: "desk", run: 1)), preferences = Preferences()
        var limits = RunLimits()
        (limits.maxTurns, limits.maxActions) = (preferences.maxSteps, preferences.maxSteps)
        limits.maxDuration = .seconds(preferences.maxMinutes * 60)
        let runner = TaskRunner(driver: driver, model: WatchedModel(model: model, log: log), policy: policy, approver: Yes(log: log), limits: limits, onEvent: log.note)
        let begun = ContinuousClock.now
        let result = await withTaskCancellationHandler { await runner.run(instruction) } onCancel: { Task { await runner.stop() } }
        var record = log.finish()
        (record.seconds, record.ending) = (begun.duration(to: .now).seconds, "\(result)")
        let usage = await runner.totalUsage
        (record.input, record.cachedInput, record.output, record.dollars) = (usage.input, usage.cachedInput, usage.output, usage.dollars)
        if case .completed = result { record.passed = true }
        return (record, await runner.transcript.map(\.told).joined(separator: "\n\n"))
    }

    /// `[["set", "City", "Oslo"], ["click", "Save"], ["scroll", "Save"], ["key", "end"]]`, to prove without a model that a task can be done.
    public static func steps(_ data: Data) throws -> [Step] {
        try JSONDecoder().decode([[String]].self, from: data).map { s in
            switch (s.first, s.count) {
            case ("set", 3): .set(s[1], to: s[2])
            case ("type", 3): .type(s[2], into: s[1])
            case ("click", 2): .click(s[1])
            case ("scroll", 2): .scroll(to: s[1])
            default: throw CocoaError(.coderInvalidValue)
            }
        }
    }

    private struct Yes: Approver {
        let log: RunLog
        func approve(_ request: ApprovalRequest) async -> ApprovalAnswer {
            log.asked("\(request.risk.tier) on \"\(request.targetLabel ?? "")\": \(request.risk.reason)", .init(control: request.targetLabel, state: .null), granted: nil)
            return .approved(.click)
        }
    }
}

extension HistoryItem {
    fileprivate var told: String {
        switch self {
        case .user(let s): "## Asked\n\(s)"
        case .observation(let s): "## Screen \(s.generation)\n\(s.app.windowTitle)\(s.screenshot == nil ? " (no picture)" : "")\n\(s.notes.map { "(\($0))\n" }.joined())\(s.outline())"
        case .modelTurn(let t): "## Model\n\(String(decoding: t.payload, as: UTF8.self))"
        case .assistantText(let s): "## Said\n\(s)"
        case .result(let action, let outcome): "- \(action.summary): \(outcome)"
        case .note(let s): "## Note\n\(s)"
        }
    }
}
