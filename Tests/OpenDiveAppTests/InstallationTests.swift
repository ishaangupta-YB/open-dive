import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveApp

@MainActor @Suite struct InstallationTests {
    @Test func laterVersionsAreNewer() {
        func v(_ name: String, _ build: Int) -> AppVersion { AppVersion(name: name, build: build) }
        #expect(v("0.9.0", 500) < v("0.10.0", 2) && v("0.2.0", 367) < v("0.2.0", 368) && !(v("0.2.0", 368) < v("0.2.0", 368)))
        #expect(v("0.0.1", 1) < v("0.2.0", 1), "the first test build")
    }

    @Test func aVersionIsReadFromTheDisk() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).app"), contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        #expect(AppVersion(app: app) == AppVersion(name: "0", build: 0), "one that cannot be read is older than all others")
        let info: NSDictionary = ["CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "367", "OpenDiveCommit": "abc1234"]
        try info.write(to: contents.appending(path: "Info.plist"))
        let read = AppVersion(app: app)
        #expect(read == AppVersion(name: "0.2.0", build: 367) && read.commit == "abc1234" && read.text == "0.2.0 (build 367)")
    }
}
