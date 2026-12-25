import AppKit
import OpenDiveCore

final class OnboardingPart: AppPart {
    private let app: AppContext
    init(_ app: AppContext) { self.app = app }
    func launch() {}
    func show(_ place: AppPlace) -> Bool { false }
}
