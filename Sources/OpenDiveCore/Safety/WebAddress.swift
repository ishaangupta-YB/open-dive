import Foundation

/// An address taken apart for judging: what the person would recognise, and what could deceive them.
struct WebAddress: Hashable, Sendable {
    let scheme: String
    /// Readable and lowercase: "münchen.de", not "xn--mnchen-3ya.de".
    let host: String
    /// The part somebody had to register: "example.co.uk" for "www.shop.example.co.uk".
    let site: String
    let path: String
    let query: String
    /// Where single-page shops keep their steps: "#/checkout".
    let fragment: String
    /// "name:password@" in front of the host, which browsers send or attackers use to fake a host.
    let hasUserInfo: Bool

    /// Nil when there is no scheme and host, or no scheme and something that reads like a host.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = Self.hasScheme(trimmed)
        if !hasScheme {
            // What a person types: "example.com/x". File names and versions look similar, so ask for a plausible ending.
            let host = trimmed.prefix { $0 != "/" && $0 != "?" && $0 != "#" && $0 != ":" }
            let ending = host.split(separator: ".").last ?? ""
            guard host.contains("."), !host.contains("@"), ending.count >= 2, ending.allSatisfy(\.isLetter) || ending.hasPrefix("xn--") || Self.isNumeric(String(host)) else { return nil }
        }
        let full = hasScheme ? trimmed : "https://" + trimmed
        if full.utf8.count < 4000, let parts = URLComponents(string: full) { self.init(parts); return }
        // Too long or malformed, which a page can arrange. Then every part is taken by itself, and cut.
        let hash = full.firstIndex(of: "#") ?? full.endIndex, mark = full[..<hash].firstIndex(of: "?") ?? hash
        guard var parts = URLComponents(string: String(full[..<mark])) else { return nil }
        func cut(_ part: Substring) -> String? { part.dropFirst().prefix(4000).addingPercentEncoding(withAllowedCharacters: .alphanumerics) }
        parts.percentEncodedQuery = cut(full[mark..<hash])
        parts.percentEncodedFragment = cut(full[hash...])
        self.init(parts)
    }

    init(_ url: URL) {
        self.init(URLComponents(url: url, resolvingAgainstBaseURL: true) ?? URLComponents())
    }

    private init(_ parts: URLComponents) {
        scheme = parts.scheme?.lowercased() ?? ""
        let raw = (parts.host ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        host = raw.split(separator: ".", omittingEmptySubsequences: false).map { Self.decodePunycode(String($0)) }.joined(separator: ".")
        site = Self.site(of: host)
        path = parts.path
        query = parts.query ?? ""
        fragment = parts.fragment ?? ""
        hasUserInfo = parts.user != nil || parts.password != nil
    }

    /// "https://x" and "mailto:x", but not "localhost:80".
    private static func hasScheme(_ text: String) -> Bool {
        let bytes = text.utf8
        guard let colon = bytes.firstIndex(of: UInt8(ascii: ":")), let first = text.first, first.isASCII, first.isLetter else { return false }
        guard text[..<colon].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+.-".contains($0)) }) else { return false }
        let rest = text[text.index(after: colon)...]
        return rest.hasPrefix("//") || text[..<colon].lowercased() == "file" || rest.first.map { !$0.isNumber && $0 != "/" } ?? false
    }

    var isWeb: Bool { scheme == "http" || scheme == "https" }
    /// chrome://settings, about:config and the like.
    var isBrowserInternal: Bool { ["chrome", "about", "edge", "brave", "opera", "vivaldi", "arc", "chrome-extension", "moz-extension"].contains(scheme) }
    var isNumeric: Bool { Self.isNumeric(host) || host.hasPrefix("[") || host.contains(":") || host == "localhost" }

    var isFrontPage: Bool { (host == site || host == "www." + site) && (path.isEmpty || path == "/") && query.isEmpty && fragment.isEmpty }

    /// The host with every look-alike letter and digit replaced by the plain one it imitates.
    var skeleton: String { Self.skeleton(site) }

    static func skeleton(_ host: String) -> String {
        host.split(separator: ".").map { Words.plainLetters(String($0)) }.joined(separator: ".")
            .replacingOccurrences(of: "0", with: "o").replacingOccurrences(of: "1", with: "l")
            .replacingOccurrences(of: "rn", with: "m").replacingOccurrences(of: "vv", with: "w").replacingOccurrences(of: "i", with: "l")
    }

    /// The name inside the site: "example" for "example.co.uk".
    var name: String { site.split(separator: ".").first.map(String.init) ?? "" }
    var ending: String { site.split(separator: ".").dropFirst().joined(separator: ".") }

    private static func isNumeric(_ host: String) -> Bool {
        host.split(separator: ".").allSatisfy { $0.allSatisfy(\.isNumber) || $0.hasPrefix("0x") } && !host.isEmpty
    }

    /// Two-part endings and hosts where anyone can open a site. Not the full Public Suffix List: a missing
    /// entry only makes two sites look like one that share an ending, so those with free sign-up matter most.
    private static let sharedEndings: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.nz", "co.jp", "ne.jp", "or.jp", "go.jp", "co.kr", "or.kr", "com.br", "com.mx", "com.ar", "com.co",
        "com.tr", "com.cn", "com.hk", "com.tw", "com.sg", "com.my", "co.in", "co.id", "co.th", "co.za", "com.ua", "com.pl", "com.sa", "com.eg", "com.vn", "com.ph", "co.il",
        "github.io", "gitlab.io", "pages.dev", "workers.dev", "vercel.app", "netlify.app", "web.app", "firebaseapp.com", "appspot.com", "run.app", "herokuapp.com", "onrender.com",
        "fly.dev", "blogspot.com", "wordpress.com", "wixsite.com", "weebly.com", "webflow.io", "myshopify.com", "azurewebsites.net", "cloudfront.net", "s3.amazonaws.com",
        "ngrok.io", "ngrok-free.app", "ngrok.app", "trycloudflare.com", "surge.sh", "glitch.me", "replit.app", "repl.co", "duckdns.org", "translate.goog",
    ]

    private static func site(of host: String) -> String {
        let parts = host.split(separator: ".")
        guard parts.count > 2, !isNumeric(host) else { return host }
        for size in [3, 2] where parts.count > size && sharedEndings.contains(parts.suffix(size).joined(separator: ".")) {
            return parts.suffix(size + 1).joined(separator: ".")
        }
        return parts.suffix(sharedEndings.contains(parts.suffix(2).joined(separator: ".")) ? 3 : 2).joined(separator: ".")
    }

    /// RFC 3492. Foundation encodes such hosts and offers no way back.
    static func decodePunycode(_ label: String) -> String {
        guard label.hasPrefix("xn--") else { return label }
        let body = label.dropFirst(4)
        let split = body.lastIndex(of: "-")
        var out = split.map { Array(body[..<$0].unicodeScalars) } ?? []
        var n = 128, i = 0, bias = 72, input = Array((split.map { body[body.index(after: $0)...] } ?? body).utf8)[...]
        while !input.isEmpty {
            let start = i
            var weight = 1, k = 36
            while true {
                guard let c = input.popFirst() else { return label }
                let digit = switch c { case 97...122: Int(c) - 97; case 48...57: Int(c) - 22; default: -1 }
                guard digit >= 0, digit <= (Int(Int32.max) - i) / weight else { return label }
                i += digit * weight
                let t = min(max(k - bias, 1), 26)
                if digit < t { break }
                guard weight <= Int(Int32.max) / (36 - t) else { return label }
                weight *= 36 - t
                k += 36
            }
            let count = out.count + 1
            var delta = start == 0 ? (i - start) / 700 : (i - start) / 2
            delta += delta / count
            k = 0
            while delta > 455 { delta /= 35; k += 36 }
            bias = k + 36 * delta / (delta + 38)
            n += i / count
            i %= count
            guard let scalar = Unicode.Scalar(UInt32(n)) else { return label }
            out.insert(scalar, at: i)
            i += 1
        }
        return String(String.UnicodeScalarView(out))
    }
}
