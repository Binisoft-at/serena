import Foundation

/// How Serena writes numbers – one place, so the app, the watch, the story and the widgets agree.
/// German as written in Austria (de_AT): decimal comma, "92 %", 24-hour clock, typographic minus, and
/// weekday and month names from fixed lists, so Linux and Apple platforms give the same text.
public enum SerenaFormat {
    /// 477 → "7 h 57 min", 480 → "8 h", 45 → "45 min" (sign dropped).
    public static func duration(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let hours = total / 60
        let rest = total % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// 477 → "7h 57min", 45 → "45min" – compact, for tiles and charts.
    public static func short(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let hours = total / 60
        let rest = total % 60
        if hours == 0 { return "\(rest)min" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)min"
    }

    /// Seconds as "4:34:23" (stage tiles).
    public static func clockDuration(seconds: Double) -> String {
        let total = Int(abs(seconds).rounded())
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    /// Signed minutes: +25 → "+25 min", −66 → "−1 h 6 min" (typographic minus).
    public static func signedDuration(_ minutes: Double) -> String {
        let rounded = minutes.rounded()
        if rounded == 0 { return "0 min" }
        return (rounded > 0 ? "+" : "−") + duration(rounded)
    }

    /// Minutes after midnight (may be negative or ≥ 1440) as "22:54".
    public static func clock(_ minutes: Int) -> String {
        let value = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    /// A date's local time as "22:54".
    public static func clock(_ date: Date, clock: DayClock) -> String {
        self.clock(clock.minutesAfterMidnight(date))
    }

    /// 0.917 → "92 %", −0.05 → "−5 %".
    public static func percent(_ fraction: Double) -> String {
        let value = Int((fraction * 100).rounded())
        return value < 0 ? "−\(-value) %" : "\(value) %"
    }

    /// One decimal with a decimal comma: 58.13 → "58,1", −0.34 → "−0,3".
    public static func oneDecimal(_ value: Double) -> String {
        let text = String(format: "%.1f", abs(value)).replacingOccurrences(of: ".", with: ",")
        return value < 0 && text != "0,0" ? "−" + text : text
    }

    /// "1 Nacht", "2 Nächte", "0 Nächte".
    public static func plural(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count) \(count == 1 ? one : many)"
    }

    /// How often: 1 → "einmal", 7 → "7-mal".
    public static func times(_ count: Int) -> String {
        count == 1 ? "einmal" : "\(count)-mal"
    }

    /// A wake day "2026-11-22" as "So., 22. Nov.".
    public static func dayTitle(_ day: String, clock: DayClock) -> String {
        guard let parts = parts(day, clock: clock) else { return day }
        return "\(weekdayShort[parts.weekday - 1]), \(parts.day). \(monthShort[parts.month - 1])"
    }

    /// A wake day as "Sonntag, 22. November" ("22. November 2025" when it is long ago), or "Heute" /
    /// "Gestern" relative to `today`.
    public static func relativeDay(_ day: String, today: String, clock: DayClock) -> String {
        if day == today { return "Heute" }
        if day == clock.day(today, adding: -1) { return "Gestern" }
        guard let parts = parts(day, clock: clock) else { return day }
        if clock.daysBetween(day, today) > 300 {
            return "\(parts.day). \(monthLong[parts.month - 1]) \(parts.year)"
        }
        return "\(weekdayLong[parts.weekday - 1]), \(parts.day). \(monthLong[parts.month - 1])"
    }

    // MARK: German names (de_AT, as Apple's de_AT locale writes them)

    /// Monday first (ISO weekday 1 … 7).
    static let weekdayShort = ["Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa.", "So."]
    static let weekdayLong = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let monthShort = ["Jän.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sept.", "Okt.", "Nov.", "Dez."]
    static let monthLong = ["Jänner", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                            "Oktober", "November", "Dezember"]

    /// Year, month, day and ISO weekday of a valid "yyyy-MM-dd" day.
    private static func parts(_ day: String, clock: DayClock) -> (year: Int, month: Int, day: Int, weekday: Int)? {
        let fields = day.split(separator: "-")
        guard fields.count == 3, let year = Int(fields[0]), let month = Int(fields[1]), let date = Int(fields[2]),
              (1...12).contains(month), clock.startOfDay(day) != nil else { return nil }
        let weekday = clock.weekday(day)
        guard (1...7).contains(weekday) else { return nil }
        return (year, month, date, weekday)
    }
}
