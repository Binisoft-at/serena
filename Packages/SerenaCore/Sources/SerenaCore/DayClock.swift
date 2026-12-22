import Foundation

/// Calendar days and clock times in one time zone (the device's, unless a test says otherwise).
///
/// Serena's rule for nights (the same one Thalia uses for Apple Health): everything that belongs to a
/// night counts for the day the night **ends** – the wake-up day. A night of wake day D ends between
/// 18:00 on D-1 and 12:00 on D. Something that ends between 12:00 and 18:00 is a nap, not a night.
public struct DayClock: Sendable {
    public let timeZone: TimeZone
    public let calendar: Calendar

    /// Hour (local) from which an ending sleep counts for the next day: 18:00.
    public static let nightStartHour = 18
    /// Hour (local) until which an ending sleep counts as the night of that day: 12:00.
    public static let nightEndHour = 12

    public init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    public static var current: DayClock { DayClock() }

    /// "2026-11-22" – the calendar day of `date` here.
    public func day(_ date: Date) -> String {
        ExchangeDate.day(date, timeZone: timeZone)
    }

    /// Minutes after local midnight, 0…1439 (23:20 → 1400, 00:40 → 40).
    public func minutesAfterMidnight(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return ((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) % 1440
    }

    /// Local hour 0…23.
    public func hour(_ date: Date) -> Int {
        calendar.component(.hour, from: date)
    }

    /// The moment the clock shows `minutes` after midnight on `day` ("2026-11-22", 410 → 06:50 that day).
    /// Minutes may be negative or ≥ 1440 (then it lands on the day before/after: -360 → 18:00 the day
    /// before). Wall-clock time, also on the days daylight saving time starts or ends: 06:50 stays 06:50
    /// (a time the clock skips, 02:30 in spring, becomes 03:30).
    public func date(day: String, minutes: Int) -> Date? {
        var days = minutes / 1440
        var rest = minutes % 1440
        if rest < 0 {
            days -= 1
            rest += 1440
        }
        // More than ~1,000 years away is no time Serena deals with.
        guard abs(days) <= 400_000, let start = BinisoftExchange.civilDays(day) else { return nil }
        let target = BinisoftExchange.dayString(ordinal: start + days)
        let parts = target.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(timeZone: timeZone, year: y, month: m, day: d, hour: rest / 60, minute: rest % 60))
    }

    /// Local midnight at the start of `day`.
    public func startOfDay(_ day: String) -> Date? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              BinisoftExchange.isDay(day) else { return nil }
        return calendar.date(from: DateComponents(timeZone: timeZone, year: y, month: m, day: d))
    }

    /// `day` plus `offset` days.
    public func day(_ day: String, adding offset: Int) -> String {
        BinisoftExchange.day(day, adding: offset) ?? day
    }

    /// Days from `from` to `to` ("2026-11-20" → "2026-11-22" = 2).
    public func daysBetween(_ from: String, _ to: String) -> Int {
        guard let a = BinisoftExchange.civilDays(from), let b = BinisoftExchange.civilDays(to) else { return 0 }
        return b - a
    }

    /// ISO weekday of a day: 1 = Monday … 7 = Sunday.
    public func weekday(_ day: String) -> Int {
        guard let ordinal = BinisoftExchange.civilDays(day) else { return 1 }
        // 1970-01-01 was a Thursday (ISO 4).
        let mod = ((ordinal % 7) + 7) % 7
        return ((mod + 3) % 7) + 1
    }

    /// Saturday or Sunday.
    public func isWeekend(_ day: String) -> Bool { weekday(day) >= 6 }

    /// The wake day of a sleep that ends at `end`, or nil when it is a nap (ends 12:00–18:00).
    public func wakeDay(forNightEndingAt end: Date) -> String? {
        let hour = self.hour(end)
        if hour < Self.nightEndHour { return day(end) }
        if hour >= Self.nightStartHour { return day(day(end), adding: 1) }
        return nil
    }

    /// The night a check-off or event at `date` belongs to: before 12:00 the night that just ended
    /// (today), from 12:00 on the coming night (tomorrow).
    public func nightDay(for date: Date) -> String {
        hour(date) < Self.nightEndHour ? day(date) : day(day(date), adding: 1)
    }

    /// The window in which a night of `wakeDay` ends: [D-1 18:00, D 12:00).
    public func nightEndWindow(wakeDay: String) -> ClosedRange<Date>? {
        guard let from = date(day: wakeDay, minutes: -(24 - Self.nightStartHour) * 60),
              let to = date(day: wakeDay, minutes: Self.nightEndHour * 60) else { return nil }
        return from...to.addingTimeInterval(-1)
    }

    /// "2026-11-22T06:50:00+01:00" (exchange form, no fractions).
    public func stamp(_ date: Date) -> String {
        ExchangeDate.string(date, timeZone: timeZone)
    }
}

/// Clock times as minutes after midnight, with a night-friendly average (23:30 and 00:30 → 00:00).
public enum ClockMinutes {
    /// 1400 → "23:20".
    public static func text(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// "23:20" or "6:50" → 1400 / 410; nil for anything else.
    public static func parse(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let parts = t.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        return h * 60 + m
    }

    /// Minutes relative to noon, so evening and early-morning times compare on one line:
    /// 18:00 → -1080+…; used for averages and spreads of bedtimes (–720…+719 around midnight).
    public static func aroundMidnight(_ minutes: Int) -> Int {
        let m = ((minutes % 1440) + 1440) % 1440
        return m >= 720 ? m - 1440 : m
    }

    /// Back from `aroundMidnight` to 0…1439.
    public static func fromAroundMidnight(_ value: Double) -> Int {
        let rounded = Int(value.rounded())
        return ((rounded % 1440) + 1440) % 1440
    }

    /// Circular mean of clock times (handles midnight): [1410, 30] → 0.
    public static func mean(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        var x = 0.0
        var y = 0.0
        for v in values {
            let angle = Double(v) / 1440 * 2 * .pi
            x += cos(angle)
            y += sin(angle)
        }
        guard abs(x) > 1e-9 || abs(y) > 1e-9 else { return nil }
        var angle = atan2(y, x)
        if angle < 0 { angle += 2 * .pi }
        return Int((angle / (2 * .pi) * 1440).rounded()) % 1440
    }

    /// Spread (standard deviation, minutes) of clock times around their circular mean.
    public static func spread(_ values: [Int]) -> Double? {
        guard values.count >= 2, let center = mean(values) else { return nil }
        let diffs = values.map { Double(signedDifference($0, center)) }
        let variance = diffs.map { $0 * $0 }.reduce(0, +) / Double(diffs.count - 1)
        return variance.squareRoot()
    }

    /// Shortest signed difference a − b on the clock (-720…720).
    public static func signedDifference(_ a: Int, _ b: Int) -> Int {
        var d = (a - b) % 1440
        if d > 720 { d -= 1440 }
        if d < -720 { d += 1440 }
        return d
    }
}
