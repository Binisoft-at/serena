import Foundation

/// The window of the score overview: the segment on Heute's „Verlauf“ card, and the range of a Buddy report.
/// Each is a rolling window ending today, cut into bars: 7 days by day, 30 days by ISO week, 90 days by month.
/// The report uses the same windows, so „in den letzten 30 Tagen“ is the same number everywhere.
public enum ScorePeriodKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case days
    case weeks
    case months

    public var id: String { rawValue }

    /// Lenient: a value a newer build may write reads as `.days`.
    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = ScorePeriodKind(rawValue: raw) ?? .days
    }

    /// The kind with this window length (7, 30 or 90 days), for a report range.
    public init?(windowDays: Int) {
        guard let kind = ScorePeriodKind.allCases.first(where: { $0.windowDays == windowDays }) else { return nil }
        self = kind
    }

    /// The picker's label for the segments.
    public static let pickerTitle = "Zeitraum"

    /// The segment: „Tage“, „Wochen“, „Monate“.
    public var title: String {
        switch self {
        case .days: "Tage"
        case .weeks: "Wochen"
        case .months: "Monate"
        }
    }

    /// Days in the window, today included.
    public var windowDays: Int {
        switch self {
        case .days: 7
        case .weeks: 30
        case .months: 90
        }
    }

    /// The window, named explicitly: "7 Tage", "30 Tage", "90 Tage".
    public var windowTitle: String { "\(windowDays) Tage" }

    /// The comparison: the window against the same number of days before it.
    public var period: TrendPeriod { .lastDays(windowDays) }

    /// How the full history groups for this kind (`HistoryView`); nil for days (the Nächte tab).
    public var historyGrouping: TrendGrouping? {
        switch self {
        case .days: nil
        case .weeks: .week
        case .months: .month
        }
    }

    /// The link under the chart.
    public var linkTitle: String {
        switch self {
        case .days: "In Nächte ansehen"
        case .weeks: "Alle Nächte nach Wochen"
        case .months: "Alle Nächte nach Monaten"
        }
    }
}

/// One bar of the score overview: a day, or the part of an ISO week or month inside the window.
public struct ScorePeriodBar: Codable, Equatable, Sendable, Identifiable {
    /// "2026-12-21", "2026-W51", "2026-12".
    public var id: String
    public var kind: ScorePeriodKind
    /// Under the bar: "Mo", "KW 51", "Dez.".
    public var label: String
    /// Above the chart when the bar is selected, and its VoiceOver label: "Mo., 21. Dez.",
    /// "KW 51 · 14.–20. Dez.", "Dezember 2026" (with the days when the window cuts the month:
    /// "Dezember 2026 · 1.–24. Dez.").
    public var title: String
    /// First and last day of the bar inside the window (wake days, inclusive).
    public var start: String
    public var end: String
    /// Mean score of the bar's scored nights; nil without one (no bar, never 0).
    public var score: Double?
    /// Scored nights in the bar (the ones the mean is from).
    public var nights: Int
    /// Some night is recorded in the bar, scored or not.
    public var hasNight: Bool
    /// Mean minutes asleep, and circular means of sleep onset and wake-up (minutes after midnight).
    public var asleepMinutes: Double?
    public var bedtime: Int?
    public var wakeTime: Int?
    /// The bar holds today.
    public var isCurrent: Bool
    /// The window or today cuts the week or month short.
    public var isPartial: Bool

    public init(id: String, kind: ScorePeriodKind, label: String, title: String, start: String, end: String,
                score: Double?, nights: Int, hasNight: Bool, asleepMinutes: Double?, bedtime: Int?, wakeTime: Int?,
                isCurrent: Bool, isPartial: Bool) {
        self.id = id
        self.kind = kind
        self.label = label
        self.title = title
        self.start = start
        self.end = end
        self.score = score
        self.nights = nights
        self.hasNight = hasNight
        self.asleepMinutes = asleepMinutes
        self.bedtime = bedtime
        self.wakeTime = wakeTime
        self.isCurrent = isCurrent
        self.isPartial = isPartial
    }

    /// The score as shown: 81.6 → 82.
    public var roundedScore: Int? { score.map(InsightText.whole) }

    /// Under the selected bar's title: "Schlafwert 82" (a day), "Ø 81 · 6 Nächte" (a week or month),
    /// „Keine Nacht“, or „Kein Schlafwert“ for nights without a score.
    public var valueText: String {
        guard let value = roundedScore, nights > 0 else { return emptyText }
        if kind == .days { return "Schlafwert \(value)" }
        return "Ø \(value) · \(SerenaFormat.plural(nights, "Nacht", "Nächte"))"
    }

    /// VoiceOver: "Schlafwert 82", "Schlafwert im Schnitt 78 aus 6 Nächten", „Keine Nacht“.
    public var accessibilityValue: String {
        guard let value = roundedScore, nights > 0 else { return emptyText }
        if kind == .days { return "Schlafwert \(value)" }
        return "Schlafwert im Schnitt \(value) aus \(nights == 1 ? "1 Nacht" : "\(nights) Nächten")"
    }

    private var emptyText: String { hasNight ? "Kein Schlafwert" : "Keine Nacht" }
}

/// The Sleep Score over a window (Heute's „Verlauf“ and the Buddy report's chart): bars, the window's
/// averages and one comparison sentence. Computed on the fly from the night outcomes; nothing is stored.
public struct ScoreOverview: Codable, Equatable, Sendable {
    /// One average under the chart.
    public struct Figure: Codable, Equatable, Sendable, Identifiable {
        /// "asleep", "bedtime", "wake".
        public var id: String
        public var title: String
        public var value: String

        public init(id: String, title: String, value: String) {
            self.id = id
            self.title = title
            self.value = value
        }
    }

    public var kind: ScorePeriodKind
    /// The window, inclusive: `windowDays` wake days ending on `to`.
    public var from: String
    public var to: String
    /// Oldest to newest, from the first bar with a scored night to the one holding `to` (gaps stay as empty
    /// bars); empty without any scored night in the window.
    public var bars: [ScorePeriodBar]
    /// Mean score of the window's scored nights.
    public var averageScore: Double?
    /// Scored nights in the window.
    public var nights: Int
    /// Means over the window's nights that have them (circular means for the clock times).
    public var averageAsleep: Double?
    public var averageBedtime: Int?
    public var averageWake: Int?
    /// The same number of days before the window (`Trends.change`, at least 3 nights on each side).
    public var previousAverageScore: Double?
    /// Window − previous; nil when a side lacks nights.
    public var difference: Double?
    /// true = higher, false = lower, nil = no noticeable change or unknown.
    public var isImprovement: Bool?
    /// `TrendChange.sentence`: "Schlafwert in den letzten 7 Tagen: 78 im Durchschnitt, ähnlich wie in den 7
    /// Tagen davor."; nil when a side has fewer than 3 nights.
    public var sentence: String?
    /// Some scored night lies before the window, so a window without a chart is a quiet stretch, not a young
    /// history (`emptyStateText`).
    public var hasOlderNights: Bool

    public init(kind: ScorePeriodKind, from: String, to: String, bars: [ScorePeriodBar], averageScore: Double?,
                nights: Int, averageAsleep: Double?, averageBedtime: Int?, averageWake: Int?,
                previousAverageScore: Double?, difference: Double?, isImprovement: Bool?, sentence: String?,
                hasOlderNights: Bool = false) {
        self.kind = kind
        self.from = from
        self.to = to
        self.bars = bars
        self.averageScore = averageScore
        self.nights = nights
        self.averageAsleep = averageAsleep
        self.averageBedtime = averageBedtime
        self.averageWake = averageWake
        self.previousAverageScore = previousAverageScore
        self.difference = difference
        self.isImprovement = isImprovement
        self.sentence = sentence
        self.hasOlderNights = hasOlderNights
    }

    public static let title = "Verlauf"
    public static let subtitle = "Dein Schlafwert über die Zeit"
    /// The chart needs this many scored nights in the window.
    public static let minimumNights = 2
    /// The first-use text: fewer than two scored nights so far.
    public static let emptyText = "Ab zwei Nächten siehst du hier deinen Verlauf."

    /// Enough scored nights for a chart; else the card shows `emptyStateText`.
    public var showsChart: Bool { nights >= Self.minimumNights }

    /// In place of the chart: `emptyText` for a young history; with older scored nights the window by name –
    /// "In den letzten 7 Tagen hat nur eine Nacht einen Schlafwert." or "In den letzten 30 Tagen hat keine
    /// Nacht einen Schlafwert.", so it never reads as if Serena had no history.
    public var emptyStateText: String {
        guard hasOlderNights else { return Self.emptyText }
        let window = "In den letzten \(kind.windowDays) Tagen"
        return nights == 1
            ? "\(window) hat nur eine Nacht einen Schlafwert."
            : "\(window) hat keine Nacht einen Schlafwert."
    }

    /// "Ø 78".
    public var averageText: String? { averageScore.map { "Ø \(InsightText.whole($0))" } }

    /// The window, named explicitly: "Schlafwert · 30 Tage · 12 Nächte".
    public var caption: String {
        "Schlafwert · \(kind.windowTitle) · \(SerenaFormat.plural(nights, "Nacht", "Nächte"))"
    }

    /// The averages under the chart: „Geschlafen“ "Ø 7 h 12 min", „Eingeschlafen“ "Ø 23:15", „Aufgewacht“
    /// "Ø 06:50" – the ones the window has.
    public var figures: [Figure] {
        var result: [Figure] = []
        if let asleep = averageAsleep {
            result.append(Figure(id: "asleep", title: "Geschlafen", value: "Ø \(SerenaFormat.duration(asleep))"))
        }
        if let bedtime = averageBedtime {
            result.append(Figure(id: "bedtime", title: "Eingeschlafen", value: "Ø \(ClockMinutes.text(bedtime))"))
        }
        if let wake = averageWake {
            result.append(Figure(id: "wake", title: "Aufgewacht", value: "Ø \(ClockMinutes.text(wake))"))
        }
        return result
    }

    /// The overview of `outcomes` (any order) for the window of `kind` ending on `today` (Heute passes
    /// today; a report may pass its own last day). Nights without a score don't count in the score figures;
    /// nights after `today` or with an invalid day are ignored.
    public static func make(_ outcomes: [DayOutcome], kind: ScorePeriodKind, today: String, clock: DayClock) -> ScoreOverview {
        guard BinisoftExchange.isDay(today) else {
            return ScoreOverview(kind: kind, from: today, to: today, bars: [], averageScore: nil, nights: 0,
                                 averageAsleep: nil, averageBedtime: nil, averageWake: nil, previousAverageScore: nil,
                                 difference: nil, isImprovement: nil, sentence: nil)
        }
        let window = kind.period.ranges(today: today, clock: clock).current
        let inWindow = outcomes.filter {
            BinisoftExchange.isDay($0.wakeDay) && $0.wakeDay >= window.from && $0.wakeDay <= window.to
        }
        let byDay = Dictionary(grouping: inWindow, by: \.wakeDay)

        // The window's days, cut into bars by day, ISO week or month (in order, oldest first).
        var keys: [String] = []
        var daysByKey: [String: [String]] = [:]
        for offset in 0..<kind.windowDays {
            let day = clock.day(window.from, adding: offset)
            let key = barKey(day, kind: kind, clock: clock)
            if daysByKey[key] == nil { keys.append(key) }
            daysByKey[key, default: []].append(day)
        }
        var bars = keys.compactMap { key -> ScorePeriodBar? in
            guard let days = daysByKey[key], let start = days.first, let end = days.last else { return nil }
            let members = days.flatMap { byDay[$0] ?? [] }
            let stats = Stats(members)
            let text = describe(key: key, kind: kind, start: start, end: end, clock: clock)
            return ScorePeriodBar(id: key, kind: kind, label: text.label, title: text.title, start: start, end: end,
                                  score: stats.score, nights: stats.nights, hasNight: !members.isEmpty,
                                  asleepMinutes: stats.asleep, bedtime: stats.bedtime, wakeTime: stats.wake,
                                  isCurrent: end == window.to, isPartial: text.isPartial)
        }
        // Only from the first bar with a scored night: a young history doesn't start with empty bars.
        if let first = bars.firstIndex(where: { $0.nights > 0 }) {
            bars.removeFirst(first)
        } else {
            bars = []
        }

        let stats = Stats(inWindow)
        let change = Trends.change(outcomes, metric: .sleepScore, period: kind.period, today: today, clock: clock)
        let hasOlderNights = outcomes.contains {
            BinisoftExchange.isDay($0.wakeDay) && $0.wakeDay < window.from
                && OutcomeMetric.sleepScore.value(in: $0) != nil
        }
        return ScoreOverview(kind: kind, from: window.from, to: window.to, bars: bars, averageScore: stats.score,
                             nights: stats.nights, averageAsleep: stats.asleep, averageBedtime: stats.bedtime,
                             averageWake: stats.wake, previousAverageScore: change.previous.mean,
                             difference: change.difference, isImprovement: change.isImprovement,
                             sentence: change.difference == nil ? nil : change.sentence, hasOlderNights: hasOlderNights)
    }

    // MARK: Internals

    /// Means of a set of nights.
    struct Stats {
        var score: Double?
        var nights: Int
        var asleep: Double?
        var bedtime: Int?
        var wake: Int?

        init(_ outcomes: [DayOutcome]) {
            let scores = outcomes.compactMap { OutcomeMetric.sleepScore.value(in: $0) }
            let asleep = outcomes.compactMap { OutcomeMetric.asleepMinutes.value(in: $0) }
            score = scores.isEmpty ? nil : InsightMath.mean(scores)
            nights = scores.count
            self.asleep = asleep.isEmpty ? nil : InsightMath.mean(asleep)
            bedtime = ClockMinutes.mean(outcomes.compactMap(\.bedtime))
            wake = ClockMinutes.mean(outcomes.compactMap(\.wakeTime))
        }
    }

    /// The bar a day belongs to: the day, its ISO week ("2026-W51") or its month ("2026-12").
    static func barKey(_ day: String, kind: ScorePeriodKind, clock: DayClock) -> String {
        switch kind {
        case .days: day
        case .weeks: TrendWeek(day: day, clock: clock).key
        case .months: String(day.prefix(7))
        }
    }

    /// Label, title and whether the window cuts the period short.
    static func describe(key: String, kind: ScorePeriodKind, start: String, end: String,
                         clock: DayClock) -> (label: String, title: String, isPartial: Bool) {
        switch kind {
        case .days:
            let weekday = max(1, min(7, clock.weekday(start)))
            return (ScheduleDay.shortNames[weekday - 1], SerenaFormat.dayTitle(start, clock: clock), false)
        case .weeks:
            let week = TrendWeek(day: start, clock: clock)
            let monday = week.monday(clock: clock)
            let partial = start != monday || end != clock.day(monday, adding: 6)
            return ("KW \(week.week)", "KW \(week.week) · \(rangeText(start, end))", partial)
        case .months:
            let year = Int(key.prefix(4)) ?? 0
            let month = max(1, min(12, Int(key.suffix(2)) ?? 1))
            let first = key + "-01"
            let nextFirst = month == 12 ? String(format: "%04d-01-01", year + 1) : String(format: "%04d-%02d-01", year, month + 1)
            let partial = start != first || end != clock.day(nextFirst, adding: -1)
            let name = "\(SerenaFormat.monthLong[month - 1]) \(year)"
            return (SerenaFormat.monthShort[month - 1], partial ? "\(name) · \(rangeText(start, end))" : name, partial)
        }
    }

    /// "14.–20. Dez.", "28. Dez. – 3. Jän.", "21. Dez." (one day).
    static func rangeText(_ from: String, _ to: String) -> String {
        func parts(_ day: String) -> (month: Int, day: Int) {
            let fields = day.split(separator: "-")
            let month = fields.count == 3 ? max(1, min(12, Int(fields[1]) ?? 1)) : 1
            return (month, fields.count == 3 ? Int(fields[2]) ?? 1 : 1)
        }
        let a = parts(from)
        let b = parts(to)
        let monthA = SerenaFormat.monthShort[a.month - 1]
        if from == to { return "\(a.day). \(monthA)" }
        if from.prefix(7) == to.prefix(7) { return "\(a.day).–\(b.day). \(monthA)" }
        return "\(a.day). \(monthA) – \(b.day). \(SerenaFormat.monthShort[b.month - 1])"
    }
}
