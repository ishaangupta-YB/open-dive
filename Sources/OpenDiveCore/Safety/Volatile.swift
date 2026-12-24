import Foundation

/// Tells a clock from a change. Two texts are the same when they are equal, and otherwise only when nothing but
/// time explains the difference: a timer that ran for as long as really passed, "2 minutes ago" a tick later,
/// or the count of unread messages in a window title. Anything else is a different text.
public enum Volatile {
    public static func isSame(_ a: String, _ b: String, after elapsed: Duration) -> Bool {
        guard a != b else { return true }
        let old = Times(a), new = Times(b), seconds = Double(max(elapsed, .zero).components.seconds)
        guard old.rest == new.rest, old.found.count == new.found.count, !old.found.isEmpty else { return false }
        return zip(old.found, new.found).allSatisfy { x, y in
            guard x.unit == y.unit else { return false }
            let moved = Double(y.value - x.value)
            return switch x.unit {
            // Up or down, by what the clock on the wall did. A second late or early is how screens are drawn.
            case .second: abs(moved) <= 3 || abs(abs(moved) - seconds) <= 3
            // "9:41" runs down as a timer in seconds, and up as the time of day in minutes.
            case .shortTime where moved < 0: -moved <= 3 || abs(-moved - seconds) <= 3
            case .shortTime, .minuteAgo: (0...(seconds / 60).rounded(.down) + 1).contains(moved)
            case .hourAgo: (0...(seconds / 3600).rounded(.down) + 1).contains(moved)
            }
        }
    }

    /// Only what the page shows may run on. What is sent, to whom and for how much is compared letter by letter.
    public static func isSame(_ a: [RiskAssessment.Detail], _ b: [RiskAssessment.Detail], after elapsed: Duration) -> Bool {
        typealias Name = RiskAssessment.Detail.Name
        return a.count == b.count && zip(a, b).allSatisfy { x, y in
            guard x.name == y.name, x.origin == y.origin else { return false }
            return switch x.name {
            case Name.conversation: isSameTitle(x.value, y.value)
            case Name.question, Name.item, Name.option, Name.shown: isSame(x.value, y.value, after: elapsed)
            case Name.slider: isSame(x.value, y.value, after: elapsed) || isPlaying(x.value, y.value, after: elapsed)
            default: x.value == y.value
            }
        }
    }

    /// A film played on: only the first number grew, by the seconds that passed.
    private static func isPlaying(_ a: String, _ b: String, after elapsed: Duration) -> Bool {
        func split(_ s: String) -> (String, Double, String)? {
            guard let r = s.range(of: "\\d+(\\.\\d+)?", options: .regularExpression), let n = Double(s[r]) else { return nil }
            return (String(s[..<r.lowerBound]), n, String(s[r.upperBound...]))
        }
        guard let x = split(a), let y = split(b), x.0 == y.0, x.2 == y.2 else { return false }
        return y.1 >= x.1 && abs(y.1 - x.1 - Double(elapsed.components.seconds)) <= 3
    }

    /// "(3) Ann" and "(4) Ann", "Chat (3) | Teams" and "Chat (4) | Teams". Not "(212) 555-0100", which is a phone number,
    /// and not "Report (1)" at the end, which is a document.
    static func isSameTitle(_ a: String, _ b: String) -> Bool { a == b || withoutCount(a) == withoutCount(b) }

    private static func withoutCount(_ title: String) -> String {
        guard title.contains("("), !ApprovalDetails.isFileName(title) else { return title }
        return title.replacingOccurrences(of: "^\\(\\d{1,4}\\+?\\)\\s+(?!\\d)|\\s*\\(\\d{1,4}\\+?\\)(?=\\s*[-–—|·]\\s)", with: "", options: .regularExpression)
    }

    /// The times in a text, and the text without them.
    private struct Times {
        enum Unit { case second, shortTime, minuteAgo, hourAgo }
        var found: [(unit: Unit, value: Int)] = []
        var rest = ""

        init(_ text: String) {
            var from = text.startIndex
            for match in Self.pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                func group(_ name: String) -> String? { Range(match.range(withName: name), in: text).map { String(text[$0]) } }
                guard let range = Range(match.range, in: text) else { continue }
                let numbers = text[range].split { !$0.isNumber }.compactMap { Int($0) }
                let unit: Unit = group("minute") != nil ? .minuteAgo : group("hour") != nil ? .hourAgo : numbers.count == 2 ? .shortTime : .second
                rest += text[from..<range.lowerBound] + "\u{0}"
                from = range.upperBound
                found.append((unit, numbers.reduce(0) { $0 * 60 + $1 }))
            }
            rest += text[from...]
        }

        private static let pattern: NSRegularExpression = {
            let second = "(?:seconds?|secs?|sekunden?|secondes?|segundos?|second[io]|seconden|sekund[yaę]?|секунд[ыау]?|saniye|秒|초|ثانية|ثوان|सेकंड)"
            let minute = "(?:minutes?|mins?|minuten?|minutos?|minut[oiyęa]?|минут[ыау]?|dakika|分钟?|分鐘|분|دقيقة|دقائق|मिनट)", hour = "(?:hours?|hrs?|stunden?|heures?|horas?|or[ae]|uur|godzin[yaę]?|час(?:а|ов)?|saat|時間|小时|小時|시간|ساعة|ساعات|घंटे?)"
            let after = "\\s?(?:ago|fa|geleden|temu|назад|önce|前|전|पहले)(?!\\p{L})", before = "(?<!\\p{L})(?:vor|il y a|hace|há|منذ)\\s\\d{1,2}\\s"
            return try! NSRegularExpression(pattern: """
                (?<![\\d:.,])\\d{1,3}:[0-5]\\d(?::[0-5]\\d)?(?![\\d:])\
                |(?<![\\d:.,])\\d{1,3}\\s?\(second)(?!\\p{L})\
                |(?<minute>(?<![\\d:.,])\\d{1,2}\\s?\(minute)\(after)|\(before)\(minute)(?!\\p{L}))\
                |(?<hour>(?<![\\d:.,])\\d{1,2}\\s?\(hour)\(after)|\(before)\(hour)(?!\\p{L}))
                """, options: .caseInsensitive)
        }()
    }
}
