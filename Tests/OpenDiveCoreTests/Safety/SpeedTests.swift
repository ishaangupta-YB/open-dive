import Foundation
import Testing
@testable import OpenDiveCore

/// The policy runs up to four times per action, so it has to cost nothing beside the 50 ms of a look at the
/// screen. The target is 2 ms for 400 elements in a release build:
/// `swift test -c release -Xswiftc -enable-testing --filter SpeedTests`
@Suite(.serialized) struct SpeedTests {
    /// A dense shop or mail page, with labels in the scripts that are slowest to fold.
    static let page: Snapshot = {
        let texts = Corpus.labels(Corpus.unseen).map(\.text)
        var things: [Thing] = [.init("WebArea", "Übersicht")]
        for i in 1..<400 {
            let role = i % 16 == 6 ? "TextField" : ["StaticText", "Link", "Button", "Image", "StaticText", "Row", "StaticText", "StaticText"][i % 8]
            things.append(.init(role, i % 9 == 0 ? "ab \(i),99 €" : texts[(i * 37) % texts.count], value: role == "TextField" ? "Wert \(i)" : nil, hints: ["item-\(i)", "Kurzinfo zu diesem Eintrag"],
                                in: i % 5 == 0 ? i / 2 : 0, frame: Rect(x: Double(i % 4) * 300, y: Double(i / 4) * 22, width: 280, height: 20), focused: i == 6))
        }
        things[1] = .init("Button", "Weiter", in: 0, frame: Rect(x: 300, y: 0, width: 80, height: 20))
        return Snapshot(app: "com.apple.Safari", title: "Übersicht", url: "https://shop.example/warenkorb?x=1", things)
    }()

    /// Debug builds are ten times slower and only check that it runs.
    #if DEBUG
    static let rounds = 3
    #else
    static let rounds = 40
    #endif

    @Test func underTwoMilliseconds() async {
        let s = Self.page, task = TaskContext(userText: Array(repeating: "Bestell bitte bei shop.example zwei Karten für ann@example.com, höchstens 40 Euro.", count: 5), trust: .standard)
        let actions: [(String, Action)] = [
            ("click a link", s.click(9)), ("click on a point", .click(.point(Point(x: 350, y: 300)))), ("confirm a purchase", s.click(1)), ("press Return", .key(.enter)),
            ("type a line", .type("Guten Tag")), ("drag", .drag(from: s.target(3), to: s.target(80))), ("open an address", .openURL(URL(string: "https://shop.example/a?b=Kurzinfo12345678")!)),
        ]
        for (name, action) in actions {
            _ = Policy.standard.assess(action, in: s, for: task)
            await Task.yield()
            Self.report(name, (0..<Self.rounds).map { _ in s }, action, task)
        }
        // A page never seen before, so nothing is remembered from an earlier look.
        let fresh = (0..<Self.rounds).map { round in
            var page = s
            let word = " " + String(Unicode.Scalar(UInt8(97 + round % 26))) + (round < 26 ? "x" : "y")
            for i in page.elements.indices { page.elements[i].label += word; page.elements[i].hints = page.elements[i].hints.map { $0 + word } }
            return page
        }
        Self.report("confirm a purchase on a new page", fresh, s.click(1), task)
        let build = ContinuousClock().measure { _ = Lexicon(Phrases.all) }
        print("METRIC policy/word lists, once per launch: \(build)")
    }

    static func report(_ name: String, _ pages: [Snapshot], _ action: Action, _ task: TaskContext) {
        let times = pages.map { page in ContinuousClock().measure { _ = Policy.standard.assess(action, in: page, for: task) } }.sorted().map { Double($0.components.attoseconds) / 1e15 }
        print("METRIC policy/\(name): median \(String(format: "%.3f", times[times.count / 2])) ms, 95th percentile \(String(format: "%.3f", times[times.count * 95 / 100])) ms")
        #if !DEBUG
        if !name.contains("new page") { #expect(times[times.count / 2] < 2, "\(name)") }
        #endif
    }
}
