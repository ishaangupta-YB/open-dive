import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// How often a look at a page brings a picture, and why not. The model is blind without one.
extension Live { @Suite struct SightTests {
    static let pages: [(name: String, html: String)] = {
        let rows = { (n: Int, row: (Int) -> String) in (0..<n).map(row).joined() }
        return [
            ("plain", "<h1>A plain page</h1>" + rows(12) { "<p>Paragraph \($0) with a few words and <a href='#\($0)'>a link</a>.</p>" }),
            ("long", "<h1>Long</h1>" + rows(900) { "<p>Paragraph \($0) with <a href='#\($0)'>a link</a> and <b>more</b> words.</p>" }),
            ("password", "<h1>Sign in</h1><form><label>User <input value=bob></label> <label>Password <input type=password value=x></label> <button>Continue</button></form>" + rows(20) { "<p>Paragraph \($0)</p>" }),
            ("mail", "<h1>Inbox</h1><table>" + rows(120) { "<tr><td><input type=checkbox aria-label='Choose \($0)'><td><a href='#\($0)'>Sender \($0)</a><td>Subject of mail \($0)<td><button title='Archive'>A</button><button title='Delete'>D</button><button title='Later'>L</button><td>12:0\($0 % 10)</tr>" } + "</table>"),
            ("restless", "<h1>Restless</h1><p id=t></p><script>let n=0;setInterval(()=>t.textContent='Tick '+(++n),120)</script>" + rows(30) { "<p>Paragraph \($0)</p>" }),
        ]
    }()

    @Test(arguments: ["Chrome", "Safari"]) func howOftenAPageIsSeen(name: String) async throws {
        for page in Self.pages {
            let server = try await PageServer("<!doctype html><meta charset=utf-8><title>\(page.name)</title>" + page.html), address = "http://localhost:\(server.port)/"
            if name == "Safari" { try await waitUntilGone("Safari") }
            let app = name == "Safari" ? try TestApp("/usr/bin/open", ["-F", "-a", "Safari", address]) : try TestApp.chrome(try #require(URL(string: address)))
            defer { app.stop(); if name == "Safari" { quit("com.apple.Safari") } }
            let perception = Perception(excluded: [])
            guard (try? await eventually("the page", within: .seconds(30)) { try await perception.observe(.elements).elements.contains { $0.role == "WebArea" } ? true : nil }) != nil else { print("METRIC sight \(name) \(page.name): never came"); continue }
            try await Task.sleep(for: .seconds(1))
            var seen = 0, reasons: [String: Int] = [:], gaps: [String: Int] = [:], times: [Double] = [], reading: [Double] = [], count = 0
            for _ in 0..<runs(15, full: 40) {
                let begun = uptime(), s = try await perception.observe(.full())
                times.append(milliseconds(since: begun))
                let last = await perception.lastReading
                reading.append(last.ms); count = last.elements
                if s.screenshot != nil { seen += 1 } else { reasons[s.notes.first { $0.contains("no screenshot") } ?? "says nothing", default: 0] += 1 }
                for gap in Set(last.gaps) { gaps["\(gap)\(s.screenshot == nil ? "" : " (seen all the same)")", default: 0] += 1 }
                try await Task.sleep(for: .milliseconds(250))
            }
            print("METRIC sight \(name) \(page.name): \(seen) of \(times.count) with a picture, look p50 \(Int(percentile(times, 0.5))) max \(Int(times.max() ?? 0)) ms, reading p50 \(Int(percentile(reading, 0.5))) max \(Int(reading.max() ?? 0)) ms, elements \(count), gaps \(gaps), reasons \(reasons)")
        }
    }
} }
