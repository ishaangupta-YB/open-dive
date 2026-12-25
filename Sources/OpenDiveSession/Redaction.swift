import Foundation

/// Takes out of a text what has no place in a file.
///
/// It knows shapes, not meanings: keys, card numbers and what follows the word "password". Everything else the
/// person says about their life stays, because a history nobody can read back is worth nothing. The log is deleted
/// by itself, and typed text never gets into it in the first place.
enum Redaction {
    /// For the memory: only what is secret by its shape.
    static func secrets(_ text: String) -> String {
        replace(in: text, [
            (#"(?i)\b(pass(word|code|phrase)|pwd|pin|cvv|cvc|kennwort|passwort|contraseña|senha|mot de passe|api[ -]?key|secret|token)\b(["']?\s*(?:is|are|ist|es|est|é)\s+|\s*[:=]\s*)["']?\S+"#, "$1$3[hidden]"),
            (#"(?i)\b(pass(word|code|phrase)|pwd|pin|cvv|cvc|kennwort|passwort|contraseña|senha|mot de passe|api[ -]?key|secret|token|code)\s+["']?(?=\S*[0-9!$%&#@*])\S+"#, "$1 [hidden]"),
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
            (#"[^\s<>"'(),;:]+@[^\s<>"'(),;:]+\.[A-Za-z0-9-]+"#, "[address]"),
            (#"\+?\d(?:[ ().-]{0,2}\d){3,}"#, "[number]"),
            // What somebody puts in quotes is usually what is to be written.
        ] + (isOurs ? [] : [(#""[^"\n]*"|“[^”\n]*”|„[^“”\n]*[“”]|«[^»\n]*»"#, "[text]")]))
    }

    private static func replace(in text: String, _ rules: [(String, String)]) -> String {
        rules.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }
}
