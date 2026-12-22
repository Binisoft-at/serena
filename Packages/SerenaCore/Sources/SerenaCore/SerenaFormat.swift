import Foundation

/// How Serena writes numbers – one place, so the app, the watch, the story and the widgets agree.
public enum SerenaFormat {
    /// 477 → "7 h 57 min", 480 → "8 h", 45 → "45 min" (sign dropped).
    public static func duration(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let hours = total / 60
        let rest = total % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// 477 → "7h 57m" – compact, for tiles and charts.
    public static func short(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let hours = total / 60
        let rest = total % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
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

    /// 0.917 → "92 %".
    public static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded())) %"
    }

    /// One decimal: 58.13 → "58.1".
    public static func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// A wake day "2026-11-22" as "Sun 22 Nov".
    public static func dayTitle(_ day: String, clock: DayClock) -> String {
        guard let date = clock.date(day: day, minutes: 12 * 60) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = clock.timeZone
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: date)
    }

    /// A wake day as "22 November" (or "Today" / "Yesterday" relative to `today`).
    public static func relativeDay(_ day: String, today: String, clock: DayClock) -> String {
        if day == today { return "Today" }
        if day == clock.day(today, adding: -1) { return "Yesterday" }
        guard let date = clock.date(day: day, minutes: 12 * 60) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = clock.timeZone
        formatter.dateFormat = clock.daysBetween(day, today) > 300 ? "d MMMM yyyy" : "EEEE, d MMMM"
        return formatter.string(from: date)
    }
}
