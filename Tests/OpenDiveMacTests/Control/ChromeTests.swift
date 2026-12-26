import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac
import Testing

extension Live {
    /// What people do most, in the browser most people have. Not part of the usual run: Chrome is not on every Mac, and this one searches the web.
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_CHROME"] != nil)) struct ChromeTests {
        @Test(arguments: ["type", "set"]) func aSearchFromTheAddressBar(how: String) async throws {
            let desktop = MacDesktop()
            try await desktop.perform(.openApp("Google Chrome"), in: try await desktop.observe(.elements))
            try await Task.sleep(for: .seconds(2))
            try await desktop.perform(.key(.character("t"), modifiers: .command), in: try await desktop.observe(.elements))
            try await Task.sleep(for: .seconds(1))
            try await desktop.perform(.key(.character("l"), modifiers: .command), in: try await desktop.observe(.elements))
            try await Task.sleep(for: .milliseconds(500))
            var s = try await desktop.observe(.full())
            if let png = s.screenshot?.data { try png.write(to: URL(filePath: "/tmp/chrome-\(how).png")) }
            print("SEEN before", s.app.windowTitle, s.screenshot?.data.count as Any, s.elements.first { $0.isFocused }.map { "\($0.role) \($0.label) \($0.value ?? "")" } ?? "nothing focused")
            let query = "open dive \(how) \(Int.random(in: 1000...9999))"
            if how == "set" {
                let bar = try #require(s.elements.first { $0.label.contains("Address and search bar") })
                try await desktop.perform(.setValue(bar.id, query), in: s)
            } else { try await desktop.perform(.type(query), in: s) }
            for wait in [100, 700, 2_000] {
                try await Task.sleep(for: .milliseconds(wait))
                s = try await desktop.observe(.full())
                if let png = s.screenshot?.data { try png.write(to: URL(filePath: "/tmp/chrome-\(how)-\(wait).png")) }
                print("SEEN typed", wait, s.app.windowTitle, s.elements.first { $0.isFocused }.map { "\($0.role) \($0.label) \($0.value ?? "")" } ?? "nothing focused")
                try await desktop.perform(.key(.enter, modifiers: []), in: s)
                try await Task.sleep(for: .seconds(3))
                s = try await desktop.observe(.elements)
                print("SEEN after enter", s.app.windowTitle)
                if s.app.windowTitle.contains(query) { break }
            }
            #expect(s.app.windowTitle.contains(query))
        }
    }
}
