import Foundation

/// What changes on a screen by itself. Taken out before two looks at the same thing are compared, and only
/// where it cannot be mistaken for content: "Report (1)" and "Report (2)" are different documents.
public enum Volatile {
    /// A window title without its count of unread messages: at the start, after a mailbox ("Inbox (3) - Mail"),
    /// or spelled out ("3 new items"). A number anywhere else belongs to the name.
    public static func steady(_ title: String) -> String {
        var title = ScreenText.clean(title)
        guard title.contains(where: { $0.isNumber || "*•!".contains($0) }) else { return title }
        if let start = title.range(of: "^([*•!]\\s*)?(\\(\\d{1,3}\\+?\\)\\s*)?", options: .regularExpression), !ApprovalDetails.isFileName(title) { title.removeSubrange(start) }
        title = title.replacingOccurrences(of: ",?\\s*[-–—|]?\\s*\\d+\\+? (new|unread)( (items?|messages?|notifications?))?(?=\\s*([-–—|]|$))", with: "", options: .regularExpression)
        if let hit = title.range(of: "\\s*\\(\\d+\\+?\\)", options: .regularExpression) {
            let before = title[..<hit.lowerBound], after = title[hit.upperBound...]
            let endsPart = after.isEmpty || after.range(of: "^\\s*[-–—|]", options: .regularExpression) != nil
            let name = before.split { "-–—|".contains($0) }.last.map(String.init) ?? ""
            if endsPart, Lexicon.senses(in: name).contains(.inbox) { title.removeSubrange(hit) }
        }
        return title.trimmingCharacters(in: .whitespaces)
    }

    /// Running text without countdowns and without how long ago something was.
    static func still(_ text: String) -> String {
        guard text.contains(where: \.isNumber) else { return text }
        return pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "…")
    }

    private static let pattern: NSRegularExpression = {
        let second = "(?:seconds?|secs?|sekunden?|secondes?|segundos?|secondi|secondo|seconden|sekund[yaę]?|секунд[ыау]?|saniye|秒|초|ثانية|ثوان|सेकंड)"
        let unit = "\\p{L}+"
        return try! NSRegularExpression(pattern: """
            (?<![\\d:.,])(?:[0-4]|00):[0-5]\\d(?![\\d:])(?!\\s?[ap]\\.?m)\
            |\\d+\\s*\(second)(?!\\p{L})\
            |\\d+\\s*\(unit)\\s(?:ago|fa|geleden|temu|назад|önce|पहले)(?!\\p{L})\
            |\\d+\\s*(?:分钟?|小时|小時|時間|天|日|分鐘|분|시간|일)\\s*(?:前|전)\
            |(?<!\\p{L})(?:vor|il y a|hace|há|منذ)\\s\\d+\\s\(unit)
            """, options: .caseInsensitive)
    }()
}
