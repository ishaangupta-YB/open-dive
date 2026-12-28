import Foundation

/// An answer in the blocks it is drawn in. Only what a model really writes: headings, lists, tables, code, quotes, rules
/// and marks inside a line. There is nothing here that could load a picture or open an address, so no window can.
///
/// While an answer is still being written, its open end is held back or closed, so that no raw mark ever shows. Every block
/// before the last is final.
public struct Markdown: Sendable, Hashable {
    public struct Span: Sendable, Hashable {
        public var text: String, isBold = false, isItalic = false, isCode = false, isStruck = false
        public init(_ text: String, isBold: Bool = false, isItalic: Bool = false, isCode: Bool = false, isStruck: Bool = false) {
            (self.text, self.isBold, self.isItalic, self.isCode, self.isStruck) = (text, isBold, isItalic, isCode, isStruck)
        }
    }
    public typealias Line = [Span]
    public enum Side: Sendable, Hashable { case left, center, right }

    public indirect enum Block: Sendable, Hashable {
        case heading(Int, Line)
        case paragraph(Line)
        /// One entry of a list. `marker` is "•", "3.", "☐" or "☑".
        case item(marker: String, depth: Int, Line)
        case code(language: String, String)
        case quote([Block])
        case table(sides: [Side], header: [Line], rows: [[Line]])
        case rule
    }

    public private(set) var blocks: [Block] = []

    public init(_ text: String, isOpen: Bool = false) {
        blocks = Self.blocks(text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init), isOpen: isOpen, depth: 0)
    }

    // MARK: Without marks

    /// For the clipboard of an app that knows no Markdown, and for the ear.
    public var plain: String { blocks.map(Self.plain).joined(separator: "\n") }

    /// The first words that are a sentence and not a heading, a table or code.
    public var opening: String {
        for case .paragraph(let line) in blocks { return Self.plain(line) }
        for case .item(_, _, let line) in blocks { return Self.plain(line) }
        for case .heading(_, let line) in blocks { return Self.plain(line) }
        return ""
    }

    public static func plain(_ line: Line) -> String { line.map(\.text).joined() }
    private static func plain(_ block: Block) -> String {
        switch block {
        case .heading(_, let line), .paragraph(let line): plain(line)
        case .item(let marker, let depth, let line): String(repeating: "  ", count: depth) + marker + " " + plain(line)
        case .code(_, let text): text
        case .quote(let blocks): blocks.map(plain).joined(separator: "\n")
        case .table(_, let header, let rows): ([header] + rows).map { $0.map(plain).joined(separator: "\t") }.joined(separator: "\n")
        case .rule: ""
        }
    }

    // MARK: Blocks

    private static let deepest = 4

    private static func blocks(_ lines: [String], isOpen: Bool, depth: Int) -> [Block] {
        var lines = lines, out: [Block] = [], i = 0
        var words: [String] = [] // of a paragraph or an entry
        var entry: (marker: String, depth: Int)?, indents: [Int] = []
        func isLast(_ i: Int) -> Bool { isOpen && i == lines.count - 1 }
        func flush(isLast: Bool = false) {
            defer { (words, entry) = ([], nil) }
            guard !words.isEmpty || entry != nil else { return }
            let line = spans(words.joined(separator: "\n"), isOpen: isLast)
            if let entry { if !line.isEmpty || !isLast { out.append(.item(marker: entry.marker, depth: entry.depth, line)) } } else if !line.isEmpty { out.append(.paragraph(line)) }
        }
        // A line that may still become something else is not shown yet.
        if isOpen, let last = lines.last, mayBecomeSomething(last) { lines[lines.count - 1] = "" }

        while i < lines.count {
            let line = lines[i], bare = line.trimmingCharacters(in: .whitespaces), indent = indentation(line)
            if bare.isEmpty {
                // A blank line ends a paragraph. After an entry an indented one may follow that belongs to it.
                if entry != nil, i + 1 < lines.count, indentation(lines[i + 1]) >= 2, starts(lines[i + 1]) == nil, !lines[i + 1].allSatisfy(\.isWhitespace) { words.append("") } else { flush(); if i + 1 < lines.count, starts(lines[i + 1]) == nil { indents = [] } }
                i += 1
                continue
            }
            switch starts(line) {
            case .fence(let mark, let language):
                flush()
                if isLast(i) { i += 1; continue } // the language is still being written
                var code: [String] = [], isClosed = false
                i += 1
                while i < lines.count {
                    let next = lines[i].trimmingCharacters(in: .whitespaces)
                    if next.count >= mark.count, next.allSatisfy({ $0 == mark.first }) { isClosed = true; i += 1; break }
                    // The end of the block, half written.
                    if isLast(i), !next.isEmpty, next.allSatisfy({ $0 == mark.first }) { i += 1; break }
                    code.append(String(lines[i].drop { $0 == " " }.count + indent >= lines[i].count ? lines[i].drop { $0 == " " } : lines[i].dropFirst(indent)))
                    i += 1
                }
                if !isClosed, isOpen, code.last?.isEmpty == true { code.removeLast() }
                out.append(.code(language: language, code.joined(separator: "\n")))
            case .heading(let level, let text):
                flush()
                indents = []
                out.append(.heading(level, spans(text, isOpen: isLast(i))))
                i += 1
            case .rule:
                flush()
                out.append(.rule)
                i += 1
            case .quote:
                flush()
                var inner: [String] = []
                while i < lines.count, case .quote(let text)? = starts(lines[i]) { inner.append(text); i += 1 }
                let isEnd = isOpen && i >= lines.count
                let blocks = depth < deepest ? Self.blocks(inner, isOpen: isEnd, depth: depth + 1) : [.paragraph([Span(inner.joined(separator: "\n"))])]
                if !blocks.isEmpty { out.append(.quote(blocks)) }
            case .entry(let marker, let text):
                flush()
                while let last = indents.last, last > indent { indents.removeLast() }
                if indents.last.map({ indent >= $0 + 2 }) ?? true { indents.append(indent) }
                entry = (marker, min(indents.count - 1, deepest))
                words = [text]
                i += 1
            case .row:
                flush()
                if i + 1 < lines.count, let sides = sides(lines[i + 1]), !isLast(i + 1) || isWhole(lines[i + 1]) {
                    let header = cells(line, count: sides.count, isOpen: false)
                    var rows: [[Line]] = []
                    i += 2
                    while i < lines.count, case .row? = starts(lines[i]) { rows.append(cells(lines[i], count: sides.count, isOpen: isLast(i))); i += 1 }
                    // A longer row makes its column wider and moves all the others, so a table is shown when it is whole.
                    let mayGoOn = isOpen && (i >= lines.count || i == lines.count - 1 && lines[i].allSatisfy(\.isWhitespace))
                    if !mayGoOn { out.append(.table(sides: sides, header: header, rows: rows)) }
                } else if isOpen, i + 2 >= lines.count {
                    i = lines.count // whether it is a table shows with the next line
                } else {
                    out.append(.paragraph(spans(line, isOpen: false)))
                    i += 1
                }
            case nil:
                words.append(entry == nil ? bare : bare)
                i += 1
            }
        }
        flush(isLast: isOpen)
        return out
    }

    private enum Start { case fence(String, String), heading(Int, String), rule, quote(String), entry(String, String), row }

    /// What a line begins. Nil for ordinary words.
    private static func starts(_ line: String) -> Start? {
        let bare = line.trimmingCharacters(in: .whitespaces)
        guard let first = bare.first else { return nil }
        let run = bare.prefix { $0 == first }.count, rest = bare.dropFirst(run)
        switch first {
        case "`" where run >= 3 && !rest.contains("`"), "~" where run >= 3: return .fence(String(repeating: first, count: run), rest.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? "")
        case "#" where run <= 6 && (rest.isEmpty || rest.first == " "):
            var text = rest.trimmingCharacters(in: .whitespaces)
            if text.hasSuffix("#"), let end = text.lastIndex(where: { $0 != "#" }), text[end] == " " { text = String(text[..<end]).trimmingCharacters(in: .whitespaces) }
            return .heading(run, text)
        case ">": return .quote(String(bare.dropFirst().drop { $0 == ">" }.trimmingPrefix(" ")))
        case "|": return .row
        case "-" where isRule(bare, "-"), "*" where isRule(bare, "*"), "_" where isRule(bare, "_"): return .rule
        case "-" where rest.first == " " && run == 1, "*" where rest.first == " " && run == 1, "+" where rest.first == " " && run == 1:
            let text = rest.trimmingCharacters(in: .whitespaces)
            for (box, sign) in [("[ ]", "☐"), ("[x]", "☑"), ("[X]", "☑")] where text.hasPrefix(box) { return .entry(sign, text.dropFirst(3).trimmingCharacters(in: .whitespaces)) }
            return .entry("•", text)
        case "•" where rest.first == " ": return .entry("•", rest.trimmingCharacters(in: .whitespaces))
        case _ where first.isASCII && first.isNumber:
            let number = bare.prefix { $0.isASCII && $0.isNumber }, after = bare.dropFirst(number.count)
            guard number.count < 4, let dot = after.first, dot == "." || dot == ")", after.dropFirst().first == " " else { return nil }
            return .entry("\(number).", after.dropFirst(2).trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    private static func isRule(_ line: String, _ mark: Character) -> Bool { line.allSatisfy { $0 == mark || $0 == " " } && line.count { $0 == mark } >= 3 }
    private static func indentation(_ line: String) -> Int { line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } }

    /// The last line of an open text, when it is nothing but the beginning of a mark.
    private static func mayBecomeSomething(_ line: String) -> Bool {
        let bare = line.trimmingCharacters(in: .whitespaces)
        guard !bare.isEmpty else { return false }
        if bare.allSatisfy({ "-*_+#>`~=•".contains($0) || $0 == " " }) { return !bare.hasPrefix("```") && !bare.hasPrefix("~~~") }
        // "1", "1.", "- [", "- [ ]"
        let digits = bare.drop { $0.isASCII && $0.isNumber }
        if digits.isEmpty || digits == "." || digits == ")" { return bare.count < 5 }
        return bare.count < 6 && bare.contains(#/^[-*+] \[[ xX]?\]?$/#)
    }

    // MARK: Tables

    /// Nil when the line is not the one below a table's header.
    private static func sides(_ line: String) -> [Side]? {
        guard case .row? = starts(line) else { return nil }
        let parts = pieces(line)
        guard !parts.isEmpty, parts.allSatisfy({ $0.contains("-") && $0.allSatisfy { "-: ".contains($0) } }) else { return nil }
        return parts.map { let p = $0.trimmingCharacters(in: .whitespaces); return p.hasSuffix(":") ? (p.hasPrefix(":") ? .center : .right) : .left }
    }
    private static func isWhole(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasSuffix("|") }

    private static func cells(_ line: String, count: Int, isOpen: Bool) -> [Line] {
        let parts = pieces(line)
        return (0..<count).map { $0 < parts.count ? spans(parts[$0].trimmingCharacters(in: .whitespaces), isOpen: isOpen && $0 == parts.count - 1) : [] }
    }

    /// A bar inside code or after a backslash is a bar.
    private static func pieces(_ line: String) -> [String] {
        var out = [""], isCode = false, isEscaped = false
        let bare = line.trimmingCharacters(in: .whitespaces)
        for c in bare.dropFirst() {
            if c == "|", !isCode, !isEscaped { out.append("") } else {
                if c == "|", isEscaped { out[out.count - 1].removeLast() }
                out[out.count - 1].append(c)
            }
            if c == "`", !isEscaped { isCode.toggle() }
            isEscaped = c == "\\" && !isEscaped
        }
        if out.last?.allSatisfy(\.isWhitespace) == true { out.removeLast() }
        return out
    }

    // MARK: Inside a line

    private enum Piece { case words(String), code(String), mark(Character, Int, opens: Bool, closes: Bool) }

    static func spans(_ text: String, isOpen: Bool) -> Line {
        var c = Array(text)
        if isOpen { while let last = c.last, "*_~`[!\\".contains(last) { c.removeLast() } }
        var pieces: [Piece] = [], words = "", i = 0
        func flush() { if !words.isEmpty { pieces.append(.words(words)); words = "" } }
        while i < c.count {
            let ch = c[i]
            switch ch {
            case "\\" where i + 1 < c.count && c[i + 1].isASCII && (c[i + 1].isPunctuation || c[i + 1].isSymbol):
                words.append(c[i + 1])
                i += 2
            case "`":
                let n = run(c, i), end = closing(c, i + n, n)
                if let end {
                    flush()
                    pieces.append(.code(unpadded(String(c[(i + n)..<end]))))
                    i = end + n
                } else if isOpen {
                    flush()
                    pieces.append(.code(String(c[(i + n)...]).trimmingCharacters(in: .whitespaces)))
                    i = c.count
                } else {
                    words += String(repeating: "`", count: n)
                    i += n
                }
            case "!" where i + 1 < c.count && c[i + 1] == "[", "[":
                let isPicture = ch == "!", start = isPicture ? i + 1 : i
                switch link(c, start, isOpen: isOpen) {
                case .none: words.append(ch); i += 1
                case .some(let link):
                    flush()
                    // Where it leads stands beside it, in words: nobody can press it, and nobody shall be told a wrong address.
                    if isPicture { pieces.append(.words(link.label.isEmpty ? "(a picture)" : "(a picture: \(link.label))")) } else {
                        pieces.append(.words(link.label))
                        if let host = link.host, !link.label.lowercased().contains(host.lowercased()) { pieces.append(.words(" (\(host))")) }
                    }
                    i = link.end
                }
            case "*", "_", "~":
                let n = run(c, i), before = i > 0 ? c[i - 1] : " ", after = i + n < c.count ? c[i + n] : " "
                func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber }
                // "5*3" and "file_name" are no marks.
                let opens = !after.isWhitespace && !isWord(before), closes = !before.isWhitespace && (ch != "_" || !isWord(after))
                if ch == "~" && n != 2 || !opens && !closes || n > 3 { words += String(repeating: ch, count: n) } else {
                    flush()
                    pieces.append(.mark(ch, n, opens: opens, closes: closes))
                }
                i += n
            default:
                words.append(ch)
                i += 1
            }
        }
        flush()
        return styled(pieces, isOpen: isOpen)
    }

    private static func styled(_ pieces: [Piece], isOpen: Bool) -> Line {
        var left = pieces.map { if case .mark(_, let n, _, _) = $0 { n } else { 0 } }
        var openers: [Int] = [], ranges: [(from: Int, to: Int, mark: Character, n: Int)] = []
        for (i, piece) in pieces.enumerated() {
            guard case .mark(let ch, _, let opens, let closes) = piece else { continue }
            if closes {
                while left[i] > 0, let at = openers.lastIndex(where: { if case .mark(ch, _, _, _) = pieces[$0] { left[$0] > 0 } else { false } }) {
                    let from = openers[at], n = min(2, left[from], left[i])
                    ranges.append((from, i, ch, n))
                    (left[from], left[i]) = (left[from] - n, left[i] - n)
                    openers.removeSubrange((left[from] > 0 ? at + 1 : at)...)
                }
            }
            if opens, left[i] > 0 { openers.append(i) }
        }
        if isOpen {
            for from in openers {
                guard case .mark(let ch, _, _, _) = pieces[from] else { continue }
                while left[from] > 0 { let n = min(2, left[from]); ranges.append((from, pieces.count, ch, n)); left[from] -= n }
            }
        }
        var out: Line = []
        for (i, piece) in pieces.enumerated() {
            var span: Span
            switch piece {
            case .words(let text): span = Span(text)
            case .code(let text): span = Span(text, isCode: true)
            case .mark(let ch, _, _, _): span = Span(String(repeating: ch, count: left[i]))
            }
            guard !span.text.isEmpty else { continue }
            for r in ranges where r.from < i && i < r.to {
                if r.mark == "~" { span.isStruck = true } else if r.n == 2 { span.isBold = true } else { span.isItalic = true }
            }
            if let last = out.last, last.isBold == span.isBold, last.isItalic == span.isItalic, last.isCode == span.isCode, last.isStruck == span.isStruck, !span.isCode { out[out.count - 1].text += span.text } else { out.append(span) }
        }
        return out
    }

    private static func run(_ c: [Character], _ i: Int) -> Int { var n = i; while n < c.count, c[n] == c[i] { n += 1 }; return n - i }
    private static func closing(_ c: [Character], _ from: Int, _ n: Int) -> Int? {
        var i = from
        while i < c.count { if c[i] == "`" { let m = run(c, i); if m == n { return i }; i += m } else { i += 1 } }
        return nil
    }
    /// "`` a`b ``" is written with a space on both sides, and those do not count.
    private static func unpadded(_ s: String) -> String { s.count > 2 && s.hasPrefix(" ") && s.hasSuffix(" ") && !s.allSatisfy { $0 == " " } ? String(s.dropFirst().dropLast()) : s }

    /// `[label](address)` at `i`. Of an open one the label is shown, and of the address nothing.
    private static func link(_ c: [Character], _ i: Int, isOpen: Bool) -> (label: String, host: String?, end: Int)? {
        var depth = 0, end = i
        while end < c.count { if c[end] == "[" { depth += 1 } else if c[end] == "]" { depth -= 1; if depth == 0 { break } }; end += 1 }
        func label(_ to: Int) -> String { plain(spans(String(c[(i + 1)..<to]), isOpen: isOpen)) }
        guard end < c.count else { return isOpen && !c[i...].contains("\n") ? (label(c.count), nil, c.count) : nil }
        guard end + 1 < c.count else { return isOpen ? (label(end), nil, c.count) : nil }
        guard c[end + 1] == "(" else { return nil }
        var close = end + 2, open = 1
        while close < c.count { if c[close] == "(" { open += 1 } else if c[close] == ")" { open -= 1; if open == 0 { break } }; close += 1 }
        guard close < c.count else { return isOpen ? (label(end), nil, c.count) : nil }
        let address = String(c[(end + 2)..<close]).split(separator: " ").first.map(String.init) ?? ""
        return (label(end), URL(string: address)?.host.map { ScreenText.clean($0, limit: 60) }, close + 1)
    }
}
