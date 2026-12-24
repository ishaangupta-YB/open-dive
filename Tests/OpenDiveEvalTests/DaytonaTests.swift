import Foundation
import OpenDiveCore
import OpenDiveEval
import OpenDiveRemote
import OpenDiveTestKit
import Testing

let site = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Fixtures/Web").standardizedFileURL

/// Needs DAYTONA_API_KEY and creates a sandbox, so it runs only when asked for: `OPENDIVE_DAYTONA=1 swift test`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_DAYTONA"] == "1"))
struct DaytonaTests {
    @Test func theRemoteDesktopConforms() async throws {
        let desk = try await DaytonaDesktop.start(#require(Daytona()), site: site)
        let result: [String]
        do {
            let link = try await desk.siteLink()
            let page = FixturePage(url: link.url, headers: link.headers)
            result = await DriverConformance.failures(in: ConformanceWorld(driver: desk) {
                try await page.reset(["view": ["screen": "conformance", "canary": "canary-7Q2x"]], seenBy: desk)
            })
        } catch { result = ["\(error)"] }
        try await desk.shutDown()
        #expect(result.isEmpty, "\(result.joined(separator: "\n"))")
    }
}
