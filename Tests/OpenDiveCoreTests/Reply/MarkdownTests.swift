import Testing
@testable import OpenDiveCore

@Suite struct MarkdownTests {
    typealias Span = Markdown.Span
    static let whole = """
    ## Your **three** invoices

    The *newest* is from `Acme GmbH`, and ~~two~~ one is ***overdue***!

    1. Pay **Acme**
       - by Friday
         - at the latest
       - in euros
    2. File the rest
    - [ ] ask Ann
    - [x] ask Ben

    | Name | Sum | Note |
    |:-----|----:|:---:|
    | Acme | 84.20 | **late** |
    | Blue | 7 | `a|b` |

    > A quote
    > with *two* lines

    ---

    ```swift
    let a = [1, 2] // **not bold**
      indented
    ```

    See [the page](https://shop.example/x?y=1) and ![chart](https://evil.example/p.png?secret=1).
    """

    @Test func theUsualThings() {
        let b = Markdown(Self.whole).blocks
        #expect(b[0] == .heading(2, [Span("Your "), Span("three", isBold: true), Span(" invoices")]))
        #expect(b[1] == .paragraph([Span("The "), Span("newest", isItalic: true), Span(" is from "), Span("Acme GmbH", isCode: true), Span(", and "), Span("two", isStruck: true), Span(" one is "), Span("overdue", isBold: true, isItalic: true), Span("!")]))
        #expect(b[2] == .item(marker: "1.", depth: 0, [Span("Pay "), Span("Acme", isBold: true)]))
        #expect(b[3...8].map { if case .item(let m, let d, let l) = $0 { "\(m)\(d)\(Markdown.plain(l))" } else { "?" } } == ["•1by Friday", "•2at the latest", "•1in euros", "2.0File the rest", "☐0ask Ann", "☑0ask Ben"])
        guard case .table(let sides, let header, let rows) = b[9] else { Issue.record("\(b[9])"); return }
        #expect(sides == [.left, .right, .center] && header.map(Markdown.plain) == ["Name", "Sum", "Note"])
        #expect(rows == [[[Span("Acme")], [Span("84.20")], [Span("late", isBold: true)]], [[Span("Blue")], [Span("7")], [Span("a|b", isCode: true)]]])
        #expect(b[10] == .quote([.paragraph([Span("A quote\nwith "), Span("two", isItalic: true), Span(" lines")])]))
        #expect(b[11] == .rule && b[12] == .code(language: "swift", "let a = [1, 2] // **not bold**\n  indented"))
        #expect(Markdown.plain(b[13].line) == "See the page (shop.example) and (a picture: chart).")
        #expect(b.count == 14)
    }

    /// Cut anywhere, no mark shows that is only meant for us, and every block but the last stays what it is.
    @Test func whileItIsWritten() {
        let final = Markdown(Self.whole).blocks
        for n in 0...Self.whole.count {
            let cut = String(Self.whole.prefix(n)), open = Markdown(cut, isOpen: true)
            for (i, block) in open.blocks.dropLast().enumerated() { #expect(block == final[i], "after \(n): \(cut.suffix(30))") }
            #expect(open.blocks.count <= final.count)
            let shown = open.blocks.map(Self.shown).joined(separator: "\n")
            #expect(!shown.contains(where: { "*`#|~[]_>".contains($0) }) && !shown.contains("http") && !shown.contains("---"), "after \(n) (\(cut.suffix(12))): \(shown.suffix(60))")
        }
    }

    @Test func whatOnlyLooksLikeAMark() {
        for text in ["5 * 3 = 15 and 5*3", "file_name_here.txt", "2 ** 3", "a ~ b", "[1] says so", "#hashtag", "1984 was a year", "C:\\Users", "* not closed", "it costs $5 - or 6"] where !text.hasPrefix("* ") {
            #expect(Markdown(text).plain == text)
        }
        #expect(Markdown("this **never ends").plain == "this **never ends")
        #expect(Markdown(#"\*as it is\*"#).plain == "*as it is*")
        #expect(Markdown("one\ntwo").blocks == [.paragraph([Span("one\ntwo")])], "a line break of the model's is one")
    }

    /// Nothing in it could be pressed or fetched, and an address is never hidden behind other words.
    @Test func noAddressIsHidden() {
        #expect(Markdown("[your bank](https://evil.example/login)").plain == "your bank (evil.example)")
        #expect(Markdown("[evil.example](https://evil.example)").plain == "evil.example")
        #expect(Markdown("![](https://evil.example/?q=secret)").plain == "(a picture)")
        #expect(Markdown("<img src='https://evil.example'>").plain == "<img src='https://evil.example'>")
    }

    @Test func forTheEar() {
        #expect(Markdown("# Result\n\nYou have **three** new messages.\n\n- a").opening == "You have three new messages.")
        #expect(Markdown("- `one`\n- two").opening == "one")
    }

    /// Nothing a hostile page could make a model say may hang or crash us.
    @Test func anythingAtAll() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            let text = String((0..<Int.random(in: 0...120, using: &random)).map { _ in "*_~`[]()!|-#> \n\\1.a:x".randomElement(using: &random)! })
            for isOpen in [false, true] { _ = Markdown(text, isOpen: isOpen).plain }
        }
        let start = ContinuousClock.now
        for hard in [String(repeating: "[", count: 3000), String(repeating: "*a", count: 3000), String(repeating: "`", count: 3000), String(repeating: "`a``b", count: 800), String(repeating: ">", count: 3000), String(repeating: "![a](", count: 800)] { _ = Markdown(hard, isOpen: true).plain }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    private static func shown(_ block: Markdown.Block) -> String {
        switch block {
        case .code, .rule: ""
        case .quote(let b): b.map(shown).joined()
        case .table(_, let h, let r): (h + r.joined()).flatMap { $0 }.filter { !$0.isCode }.map(\.text).joined(separator: " ")
        case .heading, .paragraph, .item: block.line.filter { !$0.isCode }.map(\.text).joined()
        }
    }
}

extension Markdown.Block { fileprivate var line: Markdown.Line { switch self { case .heading(_, let l), .paragraph(let l), .item(_, _, let l): l; default: [] } } }
