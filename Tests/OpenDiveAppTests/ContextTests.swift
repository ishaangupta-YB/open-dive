import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveApp

@MainActor @Suite struct ContextTests {
    @Test func everyPartIsMadeAndAPlaceReachesItsOwner() {
        final class Finder: AppPart {
            var shown: [AppPlace] = []
            init(_ app: AppContext) {}
            func launch() {}
            func show(_ place: AppPlace) -> Bool { shown.append(place); return place == .bar }
        }
        let app = AppContext(session: Session(ScriptedSession()), preferences: PreferenceStore(UserDefaults(suiteName: UUID().uuidString)!), keys: KeyStore())
        app.launch([Finder.self, Finder.self])
        app.show(.bar)
        app.show(.setup)
        #expect(app.parts.map { ($0 as! Finder).shown } == [[.bar, .setup], [.setup]])
    }
}
