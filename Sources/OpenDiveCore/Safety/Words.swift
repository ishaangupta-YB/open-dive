import Foundation

/// A label cut into comparable words, the same way for the word lists and for the screen.
///
/// Each character goes through `ScreenText.matchKey` and then a map of look-alikes, so "Ѕеnd" written with
/// Cyrillic letters is still "send". Chinese, Japanese and Korean are written without reliable word
/// spaces, so there every character is a word of its own and a phrase is a run of them.
struct Words: Hashable, Sendable {
    /// Words by number, because hundreds of labels are compared per action and strings are slow to hash.
    let list: [Word]

    struct Word: Hashable, Sendable {
        let number: UInt64
        /// A single character of a script without word spaces, which is its own number.
        var isCharacter: Bool { number < 0x11_0000 }
        static func of(_ character: Unicode.Scalar) -> Word { Word(number: UInt64(character.value)) }
    }

    init(_ text: String) {
        var list: [Word] = []
        list.reserveCapacity(8)
        var hash = Self.seed
        func close() {
            if hash != Self.seed { list.append(Word(number: hash | 1 << 63)); hash = Self.seed }
        }
        func add(_ scalar: UInt32, _ kind: Kind) {
            switch kind {
            case .word: hash = (hash ^ UInt64(scalar)) &* 0x100_0000_01B3
            case .alone: close(); list.append(Word(number: UInt64(scalar)))
            case .gap: close()
            case .nothing: break
            }
        }
        let common = Self.common
        // File names come decomposed, and half-width kana carries its accent separately.
        let pieces = text.unicodeScalars.contains { $0.value >= 0x1100 && ((0x3099...0x309A).contains($0.value) || (0x1100...0x11FF).contains($0.value) || (0xFF65...0xFF9F).contains($0.value)) }
        for u in (pieces ? text.precomposedStringWithCompatibilityMapping : text).unicodeScalars {
            switch u.value {
            case ..<0x980:
                let folded = common[Int(u.value)]
                add(folded.first, folded.kind)
                if folded.second != 0 { add(folded.second, folded.kind) }
            case 0x3041...0x3096, 0x30A1...0x30FC, 0x3400...0x9FFF, 0xAC00...0xD7A3: add(u.value, .alone)
            case 0x2010...0x2027, 0x20A0...0x20BF, 0x3000...0x3003: close() // punctuation and currency signs
            default:
                let (scalars, kind) = Self.fold(u)
                for v in scalars { add(v, kind) }
            }
        }
        close()
        self.list = list
    }

    // MARK: Folding

    private static let seed: UInt64 = 0xCBF2_9CE4_8422_2325
    private enum Kind { case word, alone, gap, nothing }

    /// Latin, Greek, Cyrillic, Arabic and Devanagari, worked out once: folding a label through Foundation
    /// costs microseconds. None of these characters becomes more than two.
    private static let common: [(first: UInt32, second: UInt32, kind: Kind)] = (0..<0x980).map { value in
        guard let (scalars, kind) = Unicode.Scalar(value).map(fold), let first = scalars.first else { return (0, 0, .gap) }
        return (first, scalars.count > 1 ? scalars[1] : 0, kind)
    }

    private static func fold(_ u: Unicode.Scalar) -> ([UInt32], Kind) {
        switch u.value {
        // Accents, Arabic vowel marks and lengthening, and the Devanagari dot, which are often left out.
        case 0x300...0x36F, 0x640, 0x64B...0x65F, 0x670, 0x93C, 0x20D0...0x20F0: return ([0], .nothing)
        case 0x622, 0x623, 0x625, 0x671: return ([0x627], .word) // alef with and without hamza
        case 0x649: return ([0x64A], .word)
        case 0x901: return ([0x902], .word)
        default: break
        }
        // Variation selectors, fillers and joiners show nothing.
        if u.properties.isDefaultIgnorableCodePoint { return ([0], .nothing) }
        switch u.value { // white on black letters
        case 0x1F150...0x1F169: return ([u.value - 0x1F150 + 0x61], .word)
        case 0x1F170...0x1F189: return ([u.value - 0x1F170 + 0x61], .word)
        default: break
        }
        switch u.properties.generalCategory {
        case .format, .privateUse, .unassigned, .surrogate: return ([0], .nothing)
        default: break
        }
        let out = ScreenText.matchKey(String(u)).unicodeScalars.filter { $0.value != 0x93C }.map { (lookalikes[$0] ?? $0) }
        guard let first = out.first else { return ([0], .gap) }
        switch first.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber,
             .otherNumber, .nonspacingMark, .spacingMark:
            let alone = (0x3041...0x30FC).contains(first.value) || (0x3400...0x9FFF).contains(first.value)
                || (0xAC00...0xD7A3).contains(first.value) || first.value >= 0x20000
            return (out.map(\.value), alone ? .alone : .word)
        default: return ([0], .gap)
        }
    }

    /// The Latin letters a text imitates, for comparing host names.
    static func plainLetters(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.flatMap { u -> [Unicode.Scalar] in
            let (scalars, kind) = fold(u)
            return kind == .word || kind == .alone ? scalars.compactMap(Unicode.Scalar.init) : []
        }))
    }

    /// Letters that can pass for a Latin one, from Unicode's confusables.txt 18.0, plus small capitals.
    private static let lookalikes: [Unicode.Scalar: Unicode.Scalar] = {
        let table = """
            aɑαаᴀ bƅьʙβв cᴄϲс dԁđᴅ eеҽεᴇ fꞙƒʄϝ gɡƍցԍ hһհʜηн iıɪɩιіւ jȷϳјյʝᴊ kκкᴋ lꞁǀӏłʟ mμϻмᴍ nոռɴ oᴏᴑοσϭоօø \
            pƿρϱϸрᴘ qԛգզ rᴦгʀɍ sꜱƽѕտ tτтᴛ uꞟᴜʋυս vνᴠѵ wɯꟺᴡѡшԝա xхꭓχ yɣʏγуү zᴢζ \
            aᎪᗅꓮᗩ bᏏᑲᖯᏴᗷꓐ cꮯᏟꓚ dᏧᑯꓒᎠᗞᗪꓓ eᎬꓰ fᖴꓝ gᏀᏳꓖ hᏂᎻᕼꓧ iꭵᎥ jᎫᒍꓙ kᏦꓗ lꓲᏞᒪꓡ mᎷᗰꓟ nꓠ oꓳ pᏢᑭꓑ \
            rꮁᎡᏒᖇꓣ sꮪᏕᏚꓢ tᎢꓔ uᑌꓴ vꮩᏙᐯꓦ wꮃꮤᎳᏔꓪ x᙮ᕁᕽ᙭ꓫ yᎩᎽꓬ zꮓᏃꓜ
            """
        var map: [Unicode.Scalar: Unicode.Scalar] = [:]
        for group in table.split(separator: " ") {
            for u in group.unicodeScalars.dropFirst() { map[u] = group.unicodeScalars.first! }
        }
        return map
    }()
}
