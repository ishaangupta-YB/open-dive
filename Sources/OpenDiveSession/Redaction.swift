import Foundation
import OpenDiveCore

/// Takes out of a text what has no place in a file.
///
/// It knows shapes, not meanings: keys, card numbers and what follows the word "password". Everything else the
/// person says about their life stays, because a history nobody can read back is worth nothing. The log is deleted
/// by itself, and typed text never gets into it in the first place.
enum Redaction {
    private static let passwords = "pass(?:word|code|phrase|wd)|pwd|pw|kennwort|passwort|contraseña|senha|mot de passe|wachtwoord|hasło|lösenord|adgangskode|passord|şifre|пароль|كلمة المرور|كلمة السر|पासवर्ड"
    private static let others = "pin|cvv|cvc|api[ -]?key|secret|token", verbs = "is|are|ist|lautet|es|est|è|é|jest|är|er"
    private static let value = #"(?:["“„«][^"“”»\n]*["“”»]|["']?\S+)"#

    /// For the memory: only what is secret by its shape.
    static func secrets(_ text: String) -> String {
        replace(in: text, [
            // "The password for the router is …": a few words may stand between.
            (#"(?i)\b(\#(passwords))\b((?:\s+[^\s.,;:!?=]+){1,5}?(?:\s+(?:\#(verbs)):?\s+|:\s+))\#(value)"#, "$1$2[hidden]"),
            (#"(?i)\b(\#(passwords)|\#(others))\b(["']?\s*(?:\#(verbs))\s*:?\s+|\s*[:：=]\s*)\#(value)"#, "$1$2[hidden]"),
            (#"(?i)\b(\#(passwords)|\#(others)|code)\s+["']?(?=\S*[0-9!$%&#@*])\S+"#, "$1 [hidden]"),
            // Written without spaces, so there is no edge of a word to go by.
            (#"(密码|密碼|口令|パスワード|暗証番号|비밀번호|암호)(\s*(?:是|为|為|は|는|은|가|:|：|=)\s*)["'“「『]?[^\s。、，,”」』]+"#, "$1$2[hidden]"),
            (#"\beyJ[\w-]{8,}(?:\.[\w-]+)+"#, "[hidden]"),
            (#"\b(?:sk|pk|rk|ghp|gho|github_pat|xox[a-z]|AKIA|AIza)[-_A-Za-z0-9]{8,}"#, "[hidden]"),
            // Long, with letters and digits mixed: no word looks like that.
            (#"(?<![\w/.@-])(?=[\w+/=-]*[0-9])(?=[\w+/=-]*[A-Za-z])[\w+/=-]{24,}"#, "[hidden]"),
            (#"(?<!\d)\d(?:[ -]?\d){12,18}(?!\d)"#, "[number]"),
        ])
    }

    /// For the log: also who and what it was about, as far as a shape gives it away.
    /// `isOurs` when the words are ours, and quotes stand around the name of a control.
    static func log(_ text: String, isOurs: Bool = false) -> String {
        replace(in: secrets(text), [
            (#"(?i)\b(https?://)(?:[^\s/@]*@)?([^\s/?#]+)[^\s]*"#, "$1$2"),
            (#"[^\s<>"'(),;:，。、@]{1,64}@[^\s<>"'(),;:@]{1,200}\.[A-Za-z0-9-]+"#, "[address]"),
            (#"\+?\d(?:[ ().-]{0,2}\d){3,}"#, "[number]"),
            // What somebody puts in quotes is usually what is to be written.
        ] + (isOurs ? [] : [(#""[^"\n]*"|“[^”\n]*”|„[^“”\n]*[“”]|«[^»\n]*»"#, "[text]")]))
    }

    /// For an answer that is kept whole: line by line, so that its form stays. The same goes as in the rest of the log.
    static func answer(_ text: String) -> String {
        let text = AnswerText.clean(text), most = 20_000
        return text.prefix(most).split(separator: "\n", omittingEmptySubsequences: false).map { $0.count < 8 ? String($0) : whole(String($0)) }.joined(separator: "\n") + (text.count > most ? "…" : "")
    }
    /// A very long line in pieces that `replace` takes.
    private static func whole(_ line: String) -> String {
        guard line.count > longest else { return log(line, isOurs: true) }
        let head = line.prefix(longest), cut = head.lastIndex(where: \.isWhitespace) ?? head.endIndex
        guard cut > line.startIndex else { return log(line, isOurs: true) }
        return log(String(line[..<cut]), isOurs: true) + whole(String(line[cut...]))
    }

    /// Several times what a line of the log or the memory holds.
    private static let longest = 2000
    private static func replace(in text: String, _ rules: [(String, String)]) -> String {
        // Only the beginning is ever kept, and a whole pasted document would take seconds. Not cut inside a word,
        // because half a key no longer looks like one.
        var text = text
        if let end = text.index(text.startIndex, offsetBy: longest, limitedBy: text.endIndex), end < text.endIndex {
            text = String(text[..<(text[..<end].lastIndex(where: \.isWhitespace) ?? end)])
        }
        return rules.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }
}
