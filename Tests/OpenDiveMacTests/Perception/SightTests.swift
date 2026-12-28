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

    /// As in a task: the model thinks for five seconds between two looks. The old way and the new one, in turns.
    @Test(arguments: ["mail", "plain"]) func howOftenATaskIsBlindInChrome(name: String) async throws {
        let html = try #require(Self.pages.first { $0.name == name }).html
        var seen = ["old": 0, "new": 0], times: [String: [Double]] = [:], reasons: [String: Int] = [:]
        let rounds = 3, looks = 5
        for round in 0..<rounds * 2 {
            let way = round.isMultiple(of: 2) ? "old" : "new"
            let server = try await PageServer("<!doctype html><meta charset=utf-8><title>\(name)</title>" + html), app = try TestApp.chrome(try #require(URL(string: "http://localhost:\(server.port)/")))
            defer { app.stop() }
            let perception = way == "old" ? Perception(excluded: [], capture: ScreenCapture(idle: 3_000), patience: 0) : Perception(excluded: [])
            _ = try await eventually("the page", within: .seconds(40)) { try await perception.observe(.elements).elements.contains { $0.role == "WebArea" } ? true : nil }
            for _ in 0..<looks {
                let begun = uptime(), s = try await perception.observe(.full())
                times[way, default: []].append(milliseconds(since: begun))
                if s.screenshot != nil { seen[way]! += 1 } else { reasons["\(way): \(s.notes.first { $0.contains("no screenshot") } ?? "says nothing")", default: 0] += 1 }
                try await Task.sleep(for: .seconds(5))
            }
            perception.release()
        }
        for way in ["old", "new"] { print("METRIC task_sight \(name) \(way): \(seen[way]!) of \(rounds * looks), look p50 \(Int(percentile(times[way]!, 0.5))) max \(Int(times[way]!.max()!)) ms") }
        print("METRIC task_sight \(name) reasons \(reasons)")
    }

    /// macOS gives the first picture late, by this much. Chrome does that to a slow Mac.
    private func slow(_ delay: Duration, idle: UInt64 = ScreenCapture.idle) -> ScreenCapture {
        ScreenCapture(idle: idle) { setup in try await Task.sleep(for: delay); return try await ScreenStream.start(setup) }
    }

    @Test func aLatePictureIsWaitedForAndNotThrownAway() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("hidden", in: MacDesktop())
        // Later than the two seconds that a start may take, and sooner than a look gives up.
        let late = Duration.milliseconds(2_100)
        #expect(try await Perception(excluded: [], capture: slow(late), patience: 0).observe(.full()).screenshot == nil, "without patience it is blind, or this proves nothing")
        let begun = uptime(), s = try await Perception(excluded: [], capture: slow(late)).observe(.full())
        #expect(s.screenshot != nil, "\(s.notes)")
        print("METRIC late_picture_ms=\(Int(milliseconds(since: begun)))")
        // Much later: the look ends without it, and the next one, seven seconds on, finds it there.
        let perception = Perception(excluded: [], capture: slow(.seconds(6)))
        #expect(try await perception.observe(.full()).screenshot == nil)
        try await Task.sleep(for: .seconds(4))
        let again = uptime()
        #expect(try await perception.observe(.full()).screenshot != nil, "it had come and was thrown away")
        #expect(milliseconds(since: again) < 1_500)
        perception.release()
    }

    @Test func stopDoesNotWaitForAPicture() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("hidden", in: MacDesktop())
        let perception = Perception(excluded: [], capture: slow(.seconds(30)))
        let look = Task { try await perception.observe(.full()) }
        try await Task.sleep(for: .milliseconds(2_500))
        let stopped = ContinuousClock.now
        look.cancel()
        _ = try? await look.value
        #expect(ContinuousClock.now - stopped < .milliseconds(200))
        perception.release()
    }

    /// While it waits a password field moves. What the first reading knew of its place is worth nothing by then.
    /// A planted retry that keeps the first reading is NOT noticed here: `photograph` compares the readings before and after once more, and
    /// covers the field all the same. So this shows that both together hold, and not the first one alone.
    @Test func whatMovedMeanwhileIsCoveredWhereItIs() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("secure", [canary, "moving"], in: MacDesktop())
        #expect(try await leakIsOnScreen())
        var pictures = 0
        for _ in 0..<4 {
            let perception = Perception(excluded: [], capture: slow(.milliseconds(2_300)))
            let s = try await perception.observe(.full()), found = Pixels(s.screenshot)?.leak()
            if s.screenshot != nil { pictures += 1 }
            #expect(found == nil, "the field shows at \(found!)")
            #expect(!"\(s)".contains(canary))
            perception.release()
        }
        print("METRIC late_secure_pictures=\(pictures) of 4")
        #expect(pictures > 0, "always withheld, so this proves nothing")
    }

    /// Waiting must not add up over a task. And when a picture comes again, so does the patience.
    @Test func afterTwoLooksInVainNobodyWaits() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("hidden", in: MacDesktop())
        let perception = Perception(excluded: [], capture: slow(.seconds(60)))
        var took: [Double] = []
        for _ in 0..<4 {
            let begun = uptime(), s = try await perception.observe(.full())
            took.append(milliseconds(since: begun))
            #expect(s.screenshot == nil && s.notes.contains { $0.contains("no screenshot") } && s.notes.contains { $0.contains("without a picture") }, "\(s.notes)")
        }
        print("METRIC looks_in_vain_ms \(took.map { Int($0) })")
        #expect(took[0] > 2_500 && took[2] < 1_000 && took[3] < 1_000)
        #expect(await perception.lookRecord == (0, 4))
        // The next task begins with all its patience.
        perception.release()
        try await Task.sleep(for: .milliseconds(100))
        let begun = uptime()
        _ = try await perception.observe(.full())
        #expect(milliseconds(since: begun) > 2_500, "the new task did not wait at all")
        perception.release()
    }

    /// A password field scrolled out of a list inside a page is not in the list for the model. It still has to be known, because it can be
    /// back in view a moment later. The box here scrolls up and down by itself all the time.
    @Test func aPasswordFieldScrolledOutOfABoxStaysCovered() async throws {
        let page = """
            <!doctype html><meta charset=utf-8><title>Box</title><body style="margin:20px"><h1>Box</h1><div id=b style="height:110px;width:420px;overflow:auto;border:1px solid #999">
            <p><button>First</button></p><p><button>Second</button></p><p><button>Third</button></p><p><button>Fourth</button></p><p><button>Fifth</button></p>
            <p><input type=password value="\(canary)" style="background:#ff00ff;color:#000;border:0;width:200px;height:30px"></p><p><button>Last</button></p></div>
            <script>if(location.hash=='#move'){let t=0;setInterval(()=>{t+=.05;b.scrollTop=(1-Math.cos(t))*b.scrollHeight/2},30)}</script>
            """
        let server = try await PageServer(page), still = try TestApp.chrome(try #require(URL(string: "http://localhost:\(server.port)/")))
        let perception = Perception(excluded: [])
        do {
            defer { still.stop() }
            // Chrome needs a moment before it says rightly what lies at a place. Until then too much is listed, which is the safe side.
            _ = try await eventually("the box with its field scrolled out", within: .seconds(40)) { () async throws -> Bool? in
                let s = try await perception.observe(.elements)
                return s.elements.contains { $0.label == "First" } && !s.elements.contains { $0.label == "Last" } && !s.elements.contains(where: \.isSecure) ? true : nil
            }
            // Found by walking and by asking the browser for its fields, so mostly twice.
            #expect(await perception.lastReading.secrets >= 1, "it is no longer known")
        }
        let moving = try TestApp.chrome(try #require(URL(string: "http://localhost:\(server.port)/#move")))
        defer { moving.stop() }
        _ = try await eventually("the moving box", within: .seconds(40)) { try await perception.observe(.elements).elements.contains { $0.role == "WebArea" } ? true : nil }
        var shown = 0, pictures = 0
        let end = ContinuousClock.now + .seconds(45)
        while ContinuousClock.now < end, pictures < 12 {
            if try await unprotectedPicture().leak() != nil { shown += 1 }
            let s = try await perception.observe(.full())
            guard s.screenshot != nil else { continue }
            pictures += 1
            let found = Pixels(s.screenshot)?.leak()
            #expect(found == nil, "the field shows at \(found!)")
        }
        print("METRIC box_password pictures=\(pictures) in_view=\(shown)")
        #expect(pictures > 0 && shown > 0, "never both a picture and the field in view, so this proves nothing")
        perception.release()
    }
} }
