import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac
import Testing

extension Live {
    /// What people do most, in the browser most people have. Not part of the usual run: Chrome is not on every Mac, and this one searches the web.
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_CHROME"] != nil)) struct ChromeTests {
        /// Three ways a model may take. It happened: the text stood there, Chrome did not know of it, and Return did nothing.
        @Test(arguments: ["type", "type into", "set"]) func aSearchFromTheAddressBar(how: String) async throws {
            let desktop = MacDesktop()
            try await desktop.perform(.openApp("Google Chrome"), in: try await desktop.observe(.elements))
            try await Task.sleep(for: .seconds(1))
            try await desktop.perform(.key(.character("t"), modifiers: .command), in: try await desktop.observe(.elements))
            try await Task.sleep(for: .seconds(1))
            let query = "open dive \(Int.random(in: 1000...9999))"
            var s = try await desktop.observe(.elements)
            let bar = s.elements.first { $0.label.contains("Address and search bar") }
            switch how {
            case "type": try await desktop.perform(.type(query), in: s)
            case "type into": try await desktop.perform(.type(query, into: .element(try #require(bar?.id, "\(s.outline())"))), in: s)
            default: try await desktop.perform(.setValue(try #require(bar?.id, "\(s.outline())"), query), in: s)
            }
            try await desktop.perform(.key(.enter, modifiers: []), in: try await desktop.observe(.elements))
            for _ in 0..<50 where !s.app.windowTitle.contains(query) {
                try await Task.sleep(for: .milliseconds(200))
                s = try await desktop.observe(.elements)
            }
            #expect(s.app.windowTitle.contains(query), "\(s.app.windowTitle)")
            try await desktop.perform(.key(.character("w"), modifiers: .command), in: s)
        }
    }
}
