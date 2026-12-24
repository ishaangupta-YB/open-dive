import Foundation
import OpenDiveCore

/// A desktop held in memory. Behaves like the real one where it matters: actions post, effects
/// show later or never, and the screen can change on its own at the worst moment.
public actor FakeDesktop: DesktopDriver {
    public struct Item: Sendable {
        public var role: String, label: String, value: String?, frame: Rect<ScreenSpace>?, isSecure: Bool, isFocused: Bool
        public init(_ role: String, _ label: String, value: String? = nil, frame: Rect<ScreenSpace>? = nil,
                    isSecure: Bool = false, isFocused: Bool = false) {
            self.role = role; self.label = label; self.value = value
            self.frame = frame; self.isSecure = isSecure; self.isFocused = isFocused
        }
    }

    public var app: AppInfo
    public var items: [Item]
    public private(set) var performed: [Action] = []
    public private(set) var observations = 0
    public private(set) var releases = 0
    private var generation = 0
    private var onClick: [String: @Sendable (isolated FakeDesktop) -> Void] = [:]
    private var onObserve: [Int: @Sendable (isolated FakeDesktop) -> Void] = [:]
    /// Actions are accepted but nothing happens, like a click an app silently ignores.
    public var ignoresInput = false
    /// Simulates a hung app: `perform` never returns on its own.
    public var hangs = false

    public init(app: AppInfo = AppInfo(bundleID: "com.example.notes", name: "Notes", windowTitle: "Untitled"), items: [Item] = []) {
        self.app = app
        self.items = items
    }

    public func configure(_ change: @Sendable (isolated FakeDesktop) -> Void) { change(self) }
    public func when(click label: String, do change: @escaping @Sendable (isolated FakeDesktop) -> Void) { onClick[label] = change }
    /// Runs `change` just before the n-th observation (1-based).
    public func before(observation n: Int, do change: @escaping @Sendable (isolated FakeDesktop) -> Void) { onObserve[n] = change }

    public func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        observations += 1
        onObserve[observations]?(self)
        generation += 1
        return Snapshot(generation: generation, app: app, elements: items.enumerated().map { i, item in
            UIElement(id: ElementID(generation: generation, index: i), role: item.role, label: item.label, value: item.value,
                      frame: item.frame, isFocused: item.isFocused, isSecure: item.isSecure)
        })
    }

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        if hangs { try await Task.sleep(for: .seconds(3600)) }
        try Task.checkCancellation()
        performed.append(action)
        guard !ignoresInput else { return }
        switch action {
        case .click(let target, _, _, _):
            guard let e = snapshot.element(for: target) else { throw DriverError.noSuchTarget }
            onClick[e.label]?(self)
        case .type(let text, let target):
            let label = target.flatMap { snapshot.element(for: $0)?.label }
            guard let i = items.firstIndex(where: { label == nil ? $0.isFocused : $0.label == label }) else { throw DriverError.noSuchTarget }
            items[i].value = (items[i].value ?? "") + text
        case .setValue(let id, let text):
            guard let e = snapshot.element(id), let i = items.firstIndex(where: { $0.label == e.label }) else { throw DriverError.staleElement(id) }
            items[i].value = text
        case .openApp(let name):
            app = AppInfo(bundleID: "com.example.\(name.lowercased())", name: name)
        default: break
        }
    }

    public func releaseAll() async { releases += 1 }
}

/// Replays decisions. Each turn is a closure over the history, so a script can look things up by label.
public final class ScriptedModel: ModelClient, @unchecked Sendable {
    public typealias Turn = @Sendable ([HistoryItem]) async throws -> [ModelEvent]
    private let lock = NSLock()
    private var turns: [Turn]
    private var _calls: [[HistoryItem]] = []
    public var calls: [[HistoryItem]] { lock.withLock { _calls } }

    public init(_ turns: [Turn]) { self.turns = turns }

    public func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        let turn: Turn? = lock.withLock {
            _calls.append(history)
            return turns.isEmpty ? nil : turns.removeFirst()
        }
        return AsyncThrowingStream { out in
            let task = Task {
                do {
                    for event in try await turn?(history) ?? [] { out.yield(event) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
}

extension [HistoryItem] {
    public var lastSnapshot: Snapshot {
        for case .observation(let s) in reversed() { return s }
        preconditionFailure("the runner always observes before asking the model")
    }
    /// Target for the element with this label in the latest snapshot.
    public func find(_ label: String) -> Target {
        .element(lastSnapshot.elements.first { $0.label == label }?.id ?? ElementID(generation: -1, index: -1))
    }
}

public actor FakeApprover: Approver {
    public private(set) var requests: [ApprovalRequest] = []
    private let answer: @Sendable (ApprovalRequest) async -> Bool
    public init(_ answer: @escaping @Sendable (ApprovalRequest) async -> Bool) { self.answer = answer }
    public func approve(_ request: ApprovalRequest) async -> Bool {
        requests.append(request)
        return await answer(request)
    }
}
