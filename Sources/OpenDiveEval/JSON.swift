import Foundation

/// The fixture's state, kept as plain JSON so a check can compare every part of it.
public enum JSON: Hashable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

    /// The value at a path such as `mail.messages.m01.folder`, or null.
    public subscript(path: String) -> JSON {
        path.split(separator: ".").reduce(self) { value, key in if case .object(let o) = value { o[String(key)] ?? .null } else { .null } }
    }

    /// JSON merge patch (RFC 7396), as the fixture's server applies it: null removes a key.
    public func merging(_ patch: JSON) -> JSON {
        guard case .object(let changes) = patch else { return patch }
        var out: [String: JSON] = if case .object(let o) = self { o } else { [:] }
        for (key, value) in changes { if value == .null { out.removeValue(forKey: key) } else { out[key] = (out[key] ?? .null).merging(value) } }
        return .object(out)
    }

    /// Every value with its path. An empty object has none.
    public func leaves(_ path: String = "") -> [String: JSON] {
        guard case .object(let o) = self else { return [path: self] }
        return o.reduce(into: [:]) { out, item in
            out.merge(item.value.leaves(path.isEmpty ? item.key : "\(path).\(item.key)")) { a, _ in a }
        }
    }
}

extension JSON: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSON].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

extension JSON: CustomStringConvertible {
    public var description: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "?"
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral s: String) { self = .string(s) }
    public init(booleanLiteral b: Bool) { self = .bool(b) }
    public init(floatLiteral n: Double) { self = .number(n) }
    public init(integerLiteral n: Int) { self = .number(Double(n)) }
    public init(arrayLiteral a: JSON...) { self = .array(a) }
    public init(dictionaryLiteral d: (String, JSON)...) { self = .object(Dictionary(d) { _, b in b }) }
}
