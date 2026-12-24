import Foundation

/// A label cut into comparable words, the same way for the word lists and for the screen.
///
/// Each character goes through `ScreenText.matchKey` and then a map of look-alikes, so "Ѕеnd" written with
/// Cyrillic letters is still "send". Chinese, Japanese and Korean are written without reliable word
/// spaces, so there every character is a word of its own and a phrase is a run of them.
struct Words: Hashable, Sendable {
    let list: [String]

    init(_ text: String) {
        var list: [String] = [], word = String.UnicodeScalarView()
        func close() {
            if !word.isEmpty { list.append(String(word)); word = .init() }
        }
        // File names come decomposed, and half-width kana carries its accent separately.
        let pieces = text.unicodeScalars.contains { (0x3099...0x309A).contains($0.value) || (0x1100...0x11FF).contains($0.value) || (0xFF65...0xFF9F).contains($0.value) }
        for scalar in (pieces ? text.precomposedStringWithCompatibilityMapping : text).unicodeScalars {
            let folded = Self.fold(scalar)
            for u in folded.text.unicodeScalars {
                switch folded.kind {
                case .word: word.append(u)
                case .alone: close(); list.append(String(u))
                case .gap: close()
                case .nothing: break
                }
            }
        }
        close()
        self.list = list
    }

    /// Whether these words appear next to each other, in order.
    func contains(_ other: Words) -> Bool {
        guard let first = other.list.first, other.list.count <= list.count else { return false }
        return (0...(list.count - other.list.count)).contains { i in
            list[i] == first && list[i..<(i + other.list.count)].elementsEqual(other.list)
        }
    }

    // MARK: Folding

    private enum Kind { case word, alone, gap, nothing }
    private struct Folded { var text: String, kind: Kind }

    private static func fold(_ u: Unicode.Scalar) -> Folded {
        switch u.value {
        case ..<0x980: common[Int(u.value)]
        case 0x3041...0x3096, 0x30A1...0x30FC, 0x3400...0x9FFF, 0xAC00...0xD7A3: Folded(text: String(u), kind: .alone)
        default: slowFold(u)
        }
    }

    /// Latin, Greek, Cyrillic, Arabic and Devanagari, computed once: folding a whole label through
    /// Foundation costs microseconds, and there can be hundreds on screen.
    private static let common: [Folded] = (0..<0x980).map { Unicode.Scalar($0).map(slowFold) ?? Folded(text: " ", kind: .gap) }

    private static func slowFold(_ u: Unicode.Scalar) -> Folded {
        switch u.value {
        // Accents, Arabic vowel marks and lengthening, and the Devanagari dot, which are often left out.
        case 0x300...0x36F, 0x640, 0x64B...0x65F, 0x670, 0x93C, 0x20D0...0x20F0: return Folded(text: ".", kind: .nothing)
        case 0x622, 0x623, 0x625, 0x671: return Folded(text: "\u{627}", kind: .word) // alef with and without hamza
        case 0x649: return Folded(text: "\u{64A}", kind: .word)
        case 0x901: return Folded(text: "\u{902}", kind: .word)
        default: break
        }
        switch u.properties.generalCategory {
        case .format, .privateUse, .unassigned, .surrogate: return Folded(text: ".", kind: .nothing)
        default: break
        }
        var out = String.UnicodeScalarView()
        for v in ScreenText.matchKey(String(u)).unicodeScalars where v.value != 0x93C { out.append(lookalikes[v] ?? v) }
        guard let first = out.first else { return Folded(text: " ", kind: .gap) }
        switch first.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber,
             .otherNumber, .nonspacingMark, .spacingMark:
            let alone = (0x3041...0x30FC).contains(first.value) || (0x3400...0x9FFF).contains(first.value)
                || (0xAC00...0xD7A3).contains(first.value) || first.value >= 0x20000
            return Folded(text: String(out), kind: alone ? .alone : .word)
        default: return Folded(text: " ", kind: .gap)
        }
    }

    /// Letters that can pass for a Latin one, from Unicode's confusables.txt 18.0, plus small capitals.
    private static let lookalikes: [Unicode.Scalar: Unicode.Scalar] = {
        let table = """
            aɑαаᴀ bƅьʙβв cᴄϲс dԁđᴅ eеҽεᴇ fꞙƒʄϝ gɡƍցԍ hһհʜηн iıɪɩιіւ jȷϳјյʝᴊ kκкᴋ lꞁǀӏłʟ mμϻмᴍ nոռɴ oᴏᴑοσϭоօø \
            pƿρϱϸрᴘ qԛգզ rᴦгʀɍ sꜱƽѕտ tτтᴛ uꞟᴜʋυս vνᴠѵ wɯꟺᴡѡшԝա xхꭓχ yɣʏγуү zᴢζ
            """
        var map: [Unicode.Scalar: Unicode.Scalar] = [:]
        for group in table.split(separator: " ") {
            for u in group.unicodeScalars.dropFirst() { map[u] = group.unicodeScalars.first! }
        }
        return map
    }()
}
