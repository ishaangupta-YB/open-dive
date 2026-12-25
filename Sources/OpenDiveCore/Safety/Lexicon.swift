import Foundation
import Synchronization

/// What a phrase on a control or a field says about it.
enum Sense: UInt8, CaseIterable, Sendable {
    // Effects
    case send, reply, share, call, invite, delete, discard, overwrite, purge, forever, pay, subscribe, install, get, grant, allow, terms
    case upload, autofill, reveal, password, bypass, warning, captcha, run, tools, program
    // Fields
    case card, code, recipient, cc, bcc, payee, sender, composer, address, terminal, search, field
    // How to read the rest
    case proceed, commit, save, open, dismiss, total, benign, negation, filler
}

/// A set of senses in one number.
struct Senses: Hashable, Sendable, ExpressibleByArrayLiteral {
    private var bits: UInt64 = 0
    init(arrayLiteral senses: Sense...) { for s in senses { insert(s) } }
    mutating func insert(_ s: Sense) { bits |= 1 << s.rawValue }
    mutating func formUnion(_ other: Senses) { bits |= other.bits }
    func contains(_ s: Sense) -> Bool { bits & 1 << s.rawValue != 0 }
    var isEmpty: Bool { bits == 0 }
    func isDisjoint(with other: Senses) -> Bool { bits & other.bits == 0 }
}

/// Finds phrases in labels. The lists are in Phrases.swift.
///
/// Notation, chosen so that nouns do not look like verbs ("Post" the button, "Post code" the field):
/// `=word` must be the whole label. `^word` must stand where its language puts the verb: first in English
/// or Russian, last in Turkish or Japanese. `+word` is the same but never alone: Spanish "Aceptar" is only OK,
/// "Aceptar oferta" accepts something. Anything else may stand anywhere, as whole words.
struct Lexicon: Sendable {
    struct Hit: Hashable, Sendable {
        var sense: Sense
        var range: Range<Int>
        /// Stands where a command stands, rather than in the middle of a sentence.
        var leads: Bool
    }

    static let shared = Lexicon(Phrases.all)

    private enum Order { case first, last, either }
    private enum Position { case anywhere, leading, followed, whole }
    private struct Entry { var sense: Sense, order: Order, position: Position }
    private struct Node { var next: [Words.Word: Int] = [:]; var entries: [Entry] = [] }
    private var nodes = [Node()]

    init(_ phrases: [(Sense, String)]) {
        for (sense, table) in phrases {
            for line in table.split(separator: "\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                precondition(parts.count == 2, "a line of phrases starts with its language: \(line)")
                let order: Order = switch parts[0].trimmingCharacters(in: .whitespaces) {
                case "tr", "ja", "ko", "hi": .last
                case "de", "nl", "zh", "any": .either
                default: .first
                }
                for phrase in parts[1].split(separator: "|") {
                    let text = phrase.trimmingCharacters(in: .whitespaces)
                    let position: Position = text.hasPrefix("=") ? .whole : text.hasPrefix("^") ? .leading : text.hasPrefix("+") ? .followed : .anywhere
                    insert(Words(text), Entry(sense: sense, order: order, position: position))
                }
            }
        }
    }

    private mutating func insert(_ words: Words, _ entry: Entry) {
        var node = 0
        for word in words.list {
            if let next = nodes[node].next[word] { node = next } else {
                nodes.append(Node())
                nodes[node].next[word] = nodes.count - 1
                node = nodes.count - 1
            }
        }
        precondition(node != 0, "an empty phrase would match everything")
        nodes[node].entries.append(entry)
    }

    func hits(in words: Words) -> [Hit] {
        let list = words.list
        var raw: [(Entry, Range<Int>)] = []
        for start in list.indices {
            var node = 0, i = start
            while i < list.count, let next = nodes[node].next[list[i]] {
                node = next
                i += 1
                for entry in nodes[node].entries { raw.append((entry, start..<i)) }
            }
        }
        guard !raw.isEmpty else { return [] }

        // "Click here to", "Yes," and the like do not move a verb from first place.
        var opening = 0
        while let filler = raw.filter({ $0.0.sense == .filler && $0.1.lowerBound == opening }).max(by: { $0.1.count < $1.1.count }) { opening = filler.1.upperBound }
        let harmless = raw.filter { $0.0.sense == .benign }.map(\.1), negations = raw.filter { $0.0.sense == .negation }.map(\.1.upperBound)

        var out: [Hit] = raw.compactMap { entry, range in
            guard entry.sense != .benign, entry.sense != .negation, entry.sense != .filler else { return nil }
            if harmless.contains(where: { $0.count > range.count && $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }) { return nil }
            if negations.contains(range.lowerBound) { return nil }
            let first = range.lowerBound <= opening
            // A verb ending such as する or 하기 may follow.
            let last = range.upperBound == list.count || (entry.order != .first && list.count - range.upperBound <= 5 && list[range.upperBound...].allSatisfy(Self.isEnding))
            let leads = switch entry.order { case .first: first; case .last: last; case .either: first || last }
            switch entry.position {
            case .anywhere: break
            case .leading: guard leads else { return nil }
            case .followed: guard leads, range.count < list.count else { return nil }
            case .whole: guard first, last else { return nil }
            }
            return Hit(sense: entry.sense, range: range, leads: leads)
        }
        if out.contains(where: { $0.sense == .forever }) {
            for i in out.indices where out[i].sense == .delete { out[i].sense = .purge }
        }
        return out
    }

    func senses(in text: String) -> Senses { hits(in: Words(text)).reduce(into: []) { $0.insert($1.sense) } }

    /// The same few hundred labels come back several times per action. Kept by hash, so no text stays behind.
    static func senses(in text: String, isIdentifier: Bool = false) -> Senses {
        // Bytes, because hashing a string normalises every accent first.
        var hasher = Hasher(), bytes = text
        bytes.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        hasher.combine(isIdentifier)
        let key = hasher.finalize()
        if let known = seen.withLock({ $0[key] }) { return known }
        let senses = shared.senses(in: isIdentifier ? Scene.splitIdentifier(text) : text)
        seen.withLock { seen in
            if seen.count > 8192 { seen.removeAll(keepingCapacity: true) }
            seen[key] = senses
        }
        return senses
    }
    private static let seen = Mutex(Dictionary<Int, Senses>(minimumCapacity: 8192))

    private static let koreanEndings = Set("하기합니다해요세할까됨".unicodeScalars.map(Words.Word.of))
    private static func isEnding(_ word: Words.Word) -> Bool {
        (0x3041...0x309F).contains(word.number) || koreanEndings.contains(word)
    }
}
