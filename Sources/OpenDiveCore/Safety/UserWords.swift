import Foundation

/// What the person actually said, for telling a recipient they named from one a page suggested.
/// Compares exactly, without look-alike folding: a Cyrillic "аnn" is not the "ann" they meant.
///
/// Worked out when first needed: most steps never ask, and the person may have pasted a whole document.
final class UserWords {
    private let said: [String]
    private lazy var text = "\n" + said.map(Self.plain).joined(separator: "\n") + "\n"
    /// The sites the person gave as an address.
    private(set) lazy var namedSites: Set<String> = {
        let pieces = Set(text.split { $0.isWhitespace || Self.brackets.contains($0) }.filter { $0.contains(".") })
        return Set(pieces.compactMap { WebAddress(Self.afterAt($0.trimmingCharacters(in: CharacterSet(charactersIn: ".:?")))) }.filter { $0.isWeb && !$0.site.isEmpty }.map(\.site))
    }()
    private lazy var names = Set(text.split { !$0.isLetter && !$0.isNumber && $0 != "-" }.map(String.init))
    private lazy var words = Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    private lazy var isSpaceless = text.unicodeScalars.contains { (0x3041...0x9FFF).contains($0.value) }
    private lazy var numbers = Set(Amount.numbers(in: text))

    private static let brackets = Set("\"'<>()[],;!“”„«»。、，")
    private static let gluing = Set("@._%+-")

    init(_ said: [String]) { self.said = said }

    private static func afterAt(_ s: String) -> String { s.lastIndex(of: "@").map { String(s[s.index(after: $0)...]) } ?? s }

    private static func plain(_ s: String) -> String {
        ScreenText.clean(s).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// The whole value, standing on its own. For anything with an e-mail address only the address counts:
    /// the name beside it is chosen by whoever sent it.
    func contain(_ value: String) -> Bool {
        // Most values on a screen do not even share their first word with what was said.
        let start = value.drop { !$0.isLetter && !$0.isNumber }.prefix { $0.isLetter || $0.isNumber }
        guard !start.isEmpty, isSpaceless || value.contains("@") || words.contains(start.lowercased()) else { return false }
        let value = Self.plain(value)
        let emails = Self.emails(in: value)
        return emails.isEmpty ? contains(phrase: value) : emails.allSatisfy(contains(phrase:))
    }

    func contain(amount: String) -> Bool {
        let wanted = Amount.numbers(in: amount)
        return !wanted.isEmpty && wanted.allSatisfy(numbers.contains)
    }

    private func contains(phrase: String) -> Bool {
        guard !phrase.isEmpty else { return false }
        // An address may be glued to others by these; "ann@x.com" is not part of "joann@x.com.evil.io".
        let glue: (Character) -> Bool = { $0.isLetter || $0.isNumber || Self.gluing.contains($0) }
        var from = text.startIndex
        while let r = text.range(of: phrase, range: from..<text.endIndex) {
            let before = text[text.index(before: r.lowerBound)], after = text[r.upperBound]
            let next = text.index(after: r.upperBound)
            let endsSentence = ".".contains(after) && (next == text.endIndex || text[next].isWhitespace)
            if isSpaceless || (!glue(before) && (!glue(after) || endsSentence)) { return true }
            from = text.index(after: r.lowerBound)
        }
        return false
    }

    /// Whether the person named this site, as an address or as a plain name ("open github").
    ///
    /// A plain name may be an ordinary word: "reply to the invoice mail" says nothing about invoice.net. So for
    /// a site nobody has heard of it opens the front page and no more, where nothing can be handed over.
    func name(_ address: WebAddress) -> Bool {
        if namedSites.contains(address.site) { return true }
        // Anyone can register a known name under an unusual ending, so a plain name covers only the usual ones.
        let usual = ["com", "org", "net", "gov", "edu"].contains(address.ending) || (address.ending.count <= 6 && address.ending.split(separator: ".").last?.count == 2
            && !["tk", "ml", "ga", "cf", "gq", "co", "cm", "ws", "cc", "to", "su"].contains(address.ending))
        guard usual, address.name.count >= 3, names.contains(address.name) else { return false }
        return Links.isWellKnown(address) || address.isFrontPage
    }

    static func emails(in text: String) -> [String] {
        guard text.utf8.contains(UInt8(ascii: "@")) else { return [] }
        return text.split { $0.isWhitespace || "<>()[],;:\"'".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { s in
                guard let at = s.firstIndex(of: "@"), at != s.startIndex else { return false }
                return s[s.index(after: at)...].contains(".")
            }
    }
}

/// Money in text, in the notations of the languages the policy knows.
enum Amount {
    private static let symbols: Set<Unicode.Scalar> = Set("$€£¥₹₽₺₩₴₪₫฿₱₦﷼￥＄元円원".unicodeScalars)
    private static let codes: Set<String> = [
        "usd", "eur", "gbp", "jpy", "cny", "rmb", "inr", "rub", "try", "krw", "brl", "mxn", "cad", "aud", "chf", "pln", "sek", "nok", "dkk", "czk", "aed", "sar", "egp",
        "btc", "eth", "usdt", "usdc", "sol", "zł", "zl", "kr", "tl", "руб", "р", "dollars", "dollar", "euro", "euros", "pounds", "ريال", "جنيه", "درهم", "रुपये", "رس",
    ]

    /// Western, Arabic, Persian, Devanagari and full-width digits.
    private static func isDigit(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x30...0x39, 0x660...0x669, 0x6F0...0x6F9, 0x966...0x96F, 0xFF10...0xFF19: true
        default: false
        }
    }

    /// A look at the bytes, because this runs over every text on the screen and most numbers are not money:
    /// a digit with "$", a currency code or something outside ASCII beside it.
    private static func mayHoldMoney(_ text: String) -> Bool {
        var text = text
        let (found, hasOtherDigits) = text.withUTF8 { b -> (Bool, Bool) in
            func digit(_ i: Int) -> Bool { (0x30...0x39).contains(b[i]) }
            /// The word next to a number, read away from it, as a number that does not depend on the direction.
            func isMoney(from start: Int, step: Int) -> Bool {
                var i = start, word: UInt64 = 0, count: UInt64 = 0
                while b.indices.contains(i), (0x41...0x5A).contains(b[i] & 0xDF), count < 8 {
                    let letter = UInt64(b[i] | 0x20)
                    word = step > 0 ? word << 8 | letter : word | letter << (8 * count)
                    i += step
                    count += 1
                }
                if count > 0, !b.indices.contains(i) || b[i] < 0x80 { return asciiCodes.contains(word) }
                return b.indices.contains(i) && (b[i] == 0x24 || b[i] >= 0x80)
            }
            var i = 0, other = false
            while i < b.count {
                other = other || b[i] == 0xD9 || b[i] == 0xDB || b[i] == 0xE0 || b[i] == 0xEF
                guard digit(i) else { i += 1; continue }
                var before = i - 1
                if before >= 0, b[before] == 0x20 || b[before] == 0x2D { before -= 1 }
                if isMoney(from: before, step: -1) { return (true, false) }
                while i < b.count, digit(i) || i + 1 < b.count && digit(i + 1) && [0x2E, 0x2C, 0x27, 0x20].contains(b[i]) { i += 1 }
                if isMoney(from: i < b.count && b[i] == 0x20 ? i + 1 : i, step: 1) { return (true, false) }
            }
            return (false, other)
        }
        return found || hasOtherDigits && text.unicodeScalars.contains(where: isDigit)
    }
    private static let asciiCodes = Set(codes.filter { $0.allSatisfy(\.isASCII) }.map { $0.utf8.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } })

    /// Each amount as written, such as "$1,299.00" or "49,99 €".
    static func all(in text: String) -> [String] {
        // Cheap test first: this runs over every text near a button.
        guard mayHoldMoney(text) else { return [] }
        let chars = Array(text)
        var out: [String] = [], i = 0
        while i < chars.count {
            guard chars[i].unicodeScalars.contains(where: isDigit), chars[i].wholeNumberValue != nil else { i += 1; continue }
            let start = i
            while i < chars.count, chars[i].wholeNumberValue != nil || (".,'’ \u{A0}\u{202F}".contains(chars[i]) && i + 1 < chars.count && chars[i + 1].wholeNumberValue != nil) { i += 1 }
            var from = start, to = i
            // A symbol or code on either side, perhaps after a space.
            var before = start - 1
            if before >= 0, chars[before].isWhitespace || chars[before] == "-" { before -= 1 }
            var after = i
            if after < chars.count, chars[after].isWhitespace { after += 1 }
            var isMoney = false
            if before >= 0, chars[before].unicodeScalars.contains(where: symbols.contains) {
                from = before
                while from > 0, chars[from - 1].isLetter { from -= 1 } // "US$", "R$"
                isMoney = true
            } else if after < chars.count, chars[after].unicodeScalars.contains(where: symbols.contains) {
                to = after + 1
                isMoney = true
            } else if let end = word(chars, from: after, step: 1) {
                to = end
                isMoney = true
            } else if before >= 0, let begin = word(chars, from: before, step: -1) {
                from = begin
                isMoney = true
            }
            if isMoney { out.append(String(chars[from..<to])) }
            i = max(i, to)
        }
        return out
    }

    private static func word(_ chars: [Character], from: Int, step: Int) -> Int? {
        var i = from
        while chars.indices.contains(i), chars[i].isLetter {
            guard abs(i - from) < 8 else { return nil } // longer than any code
            i += step
        }
        let range = step > 0 ? from..<max(i, from) : (i + 1)..<(from + 1)
        guard !range.isEmpty, codes.contains(String(chars[range]).lowercased()) else { return nil }
        return step > 0 ? i : i + 1
    }

    /// Numbers without grouping or trailing zeros, so "$1,299.00" and "1299" compare equal.
    static func numbers(in text: String) -> [String] {
        text.split { $0.wholeNumberValue == nil && !".,'’".contains($0) }.compactMap { piece in
            var digits = piece.map { $0.wholeNumberValue.map { Character(String($0)) } ?? "." }
            while digits.last == "." { digits.removeLast() }
            while digits.first == "." { digits.removeFirst() }
            // A last separator followed by one or two digits is the decimal point; all others only group.
            var cents = ""
            if let point = digits.lastIndex(of: "."), digits.count - point - 1 <= 2 {
                cents = String(digits[(point + 1)...])
                digits = Array(digits[..<point])
            }
            while cents.last == "0" { cents.removeLast() }
            let whole = String(digits.filter { $0 != "." })
            return whole.isEmpty ? nil : cents.isEmpty ? whole : whole + "." + cents
        }
    }
}
