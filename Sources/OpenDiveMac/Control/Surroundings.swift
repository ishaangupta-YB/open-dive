import Carbon.HIToolbox
import CoreGraphics
import OpenDiveCore

/// The things that must hold while the agent works, besides the person leaving the mouse alone.
struct Surroundings: Sendable, Equatable {
    var access: ControlAccess
    /// A password is being typed. The event tap sees no keys then, so Escape would not stop anything.
    var isSecureInput: Bool
    /// Locked, or another person is using the Mac.
    var isAway: Bool
    var isAsleep: Bool
    var displays: [CGRect]
    /// Runs on while the Mac sleeps, unlike `awake`.
    var clock: ContinuousClock.Instant
    var awake: SuspendingClock.Instant

    static func now() -> Self {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        return Self(access: Permissions.accessibility, isSecureInput: IsSecureEventInputEnabled(),
                    isAway: session["CGSSessionScreenIsLocked"] as? Bool ?? false || !(session["kCGSSessionOnConsoleKey"] as? Bool ?? true),
                    isAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0, displays: ids.prefix(Int(count)).map(CGDisplayBounds),
                    clock: .now, awake: .now)
    }

    var needsPause: Bool { access == .none || isSecureInput || isAway || isAsleep }

    /// Something went wrong since `old`, or, without one, is wrong already.
    func isWorse(than old: Self?) -> Bool {
        guard let old else { return needsPause }
        let slept = (clock - old.clock) - (awake - old.awake) > .seconds(1)
        return slept || displays != old.displays || access.isLess(than: old.access) || isSecureInput && !old.isSecureInput
            || isAway && !old.isAway || isAsleep && !old.isAsleep
    }
}

extension ControlAccess {
    func isLess(than other: Self) -> Bool { self != other && (self == .none || other == .full) }
}
