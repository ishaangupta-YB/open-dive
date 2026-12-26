import Foundation

extension DesktopDriver {
    /// A look that is tried again. For an instant no app is in front, or macOS gives no picture: that is no reason to end a
    /// task. Only looks: they change nothing. An action is never repeated by itself, because part of it may have happened.
    func observePatiently(_ detail: ObservationDetail) async throws -> Snapshot {
        for pause in [Duration.milliseconds(100), .milliseconds(400), .milliseconds(1_000)] {
            do { return try await observe(detail) } catch where Patience.mayPass(error) {
                try Task.checkCancellation()
                try await Task.sleep(for: pause)
            }
        }
        return try await observe(detail)
    }
}

private enum Patience {
    /// A permission does not come back by waiting, and the person should hear of it at once.
    static func mayPass(_ error: any Error) -> Bool {
        switch error {
        case is CancellationError, DriverError.permissionLost, DriverError.appNotAllowed: false
        default: true
        }
    }
}
