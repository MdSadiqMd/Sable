import Foundation

extension SMSParser {
    static let isoDate = Rx(#"\b(20[0-9]{2})-([0-9]{1,2})-([0-9]{1,2})\b"#)
    static let numDate = Rx(#"\b([0-9]{1,2})[/-]([0-9]{1,2})[/-]([0-9]{2,4})\b"#)
    static let dayMonth = Rx(
        #"\b([0-9]{1,2})(?:st|nd|rd|th)?[-\s]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[-\s,]*([0-9]{2,4})\b"#)
    static let monthDay = Rx(
        #"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+([0-9]{1,2})(?:st|nd|rd|th)?,?\s+([0-9]{4})\b"#)
    static let timeRule = Rx(#"(?<![-/0-9])\b([01]?[0-9]|2[0-3]):([0-5][0-9])(?::([0-5][0-9]))?\s*(am|pm)?\b"#)
    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// Day, month and year written in the SMS, if any. Not clamped to today: callers decide.
    static func smsDay(_ s: String) -> DateComponents? {
        var c = DateComponents()
        if let m = isoDate.first(s) {
            (c.year, c.month, c.day) = (int(m, 1, s), int(m, 2, s), int(m, 3, s))
        } else if let m = numDate.first(s) {
            (c.day, c.month, c.year) = (int(m, 1, s), int(m, 2, s), int(m, 3, s))
        } else if let m = dayMonth.first(s) {
            (c.day, c.month, c.year) = (int(m, 1, s), month(m, 2, s), int(m, 3, s))
        } else if let m = monthDay.first(s) {
            (c.month, c.day, c.year) = (month(m, 1, s), int(m, 2, s), int(m, 3, s))
        } else {
            return nil
        }
        if let y = c.year, y < 100 { c.year = 2000 + y }
        guard let y = c.year, let mo = c.month, let d = c.day,
            (2000...2100).contains(y), (1...12).contains(mo), (1...31).contains(d)
        else { return nil }
        return c
    }

    static func withTime(_ day: DateComponents, _ s: String) -> DateComponents {
        var c = day
        if let t = timeRule.first(s), var hour = int(t, 1, s) {
            switch capture(t, 4, s)?.lowercased() {
            case "pm" where hour < 12: hour += 12
            case "am" where hour == 12: hour = 0
            default: break
            }
            (c.hour, c.minute, c.second) = (hour, int(t, 2, s), int(t, 3, s) ?? 0)
        } else {
            c.hour = 12
        }
        return c
    }

    /// The SMS's own date and time when it has both. Live SMS usually carry only a date, so the arrival
    /// time is used when that date is today; older messages (pasted later) without a time get noon.
    /// A date or time in the future, or an impossible date (31 Feb), means a misread format: arrival time wins.
    static func txnDate(_ s: String, receivedAt: Date) -> Date {
        let cal = Calendar.current
        guard let c = smsDay(s), let day = cal.date(from: c), cal.component(.day, from: day) == c.day, day <= receivedAt else {
            return receivedAt
        }
        let hasTime = timeRule.matches(s)
        if cal.isDate(day, inSameDayAs: receivedAt) && !hasTime { return receivedAt }
        guard let exact = cal.date(from: withTime(c, s)), exact <= receivedAt else { return receivedAt }
        return exact
    }

    static func int(_ m: NSTextCheckingResult, _ g: Int, _ s: String) -> Int? { capture(m, g, s).flatMap { Int($0) } }
    static func month(_ m: NSTextCheckingResult, _ g: Int, _ s: String) -> Int? {
        capture(m, g, s).flatMap { months.firstIndex(of: $0.lowercased()) }.map { $0 + 1 }
    }
}
