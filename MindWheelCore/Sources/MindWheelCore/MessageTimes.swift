import Foundation

/// When a message was sent, in words that read at a glance: "14:32" today, "Yesterday 14:32", "Mon 14:32" within the
/// week, "12 Dec 14:32" before that. The clock follows the phone's locale and 24-hour setting. Between days the chat
/// shows a separator ("Today", "Yesterday", "Monday", "12 Dec", "12 Dec 2025").
public enum MessageTimes {
    public static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let clock = format(date, template: "jmm", calendar: calendar, locale: locale)
        switch dayDistance(date, now: now, calendar: calendar) {
        case 0: return clock
        case 1: return "Yesterday \(clock)"
        case 2...6: return "\(format(date, template: "EEE", calendar: calendar, locale: locale)) \(clock)"
        default: return "\(format(date, template: "dMMM", calendar: calendar, locale: locale)) \(clock)"
        }
    }

    /// The separator above the first message of a day.
    public static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch dayDistance(date, now: now, calendar: calendar) {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2...6: return format(date, template: "EEEE", calendar: calendar, locale: locale)
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return format(date, template: sameYear ? "dMMM" : "dMMMyyyy", calendar: calendar, locale: locale)
        }
    }

    /// Whether two messages were sent on different days, so a separator goes between them.
    public static func newDay(_ previous: Date?, _ next: Date?, calendar: Calendar = .current) -> Bool {
        guard let next else { return false }
        guard let previous else { return true }
        return !calendar.isDate(previous, inSameDayAs: next)
    }

    /// The separators of a list of message dates: the index of each message that starts a day, with its label.
    public static func separators(_ dates: [Date?], now: Date = Date(), calendar: Calendar = .current,
                                  locale: Locale = .current) -> [Int: String] {
        var out: [Int: String] = [:]
        var last: Date?
        for (i, d) in dates.enumerated() {
            guard let d else { continue }
            if newDay(last, d, calendar: calendar) { out[i] = day(d, now: now, calendar: calendar, locale: locale) }
            last = d
        }
        return out
    }

    /// Whole days from `date` to `now` on the calendar (0 today, 1 yesterday); negative for the future.
    static func dayDistance(_ date: Date, now: Date, calendar: Calendar) -> Int {
        let a = calendar.startOfDay(for: date)
        let b = calendar.startOfDay(for: now)
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    private static func format(_ date: Date, template: String, calendar: Calendar, locale: Locale) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }
}
