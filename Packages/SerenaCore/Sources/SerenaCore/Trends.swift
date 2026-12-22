import Foundation

/// Which nights a history or trend view shows. Every condition that is set must hold; weekdays are those
/// of the wake day (the night that ends on Monday morning has weekday 1 – label it with
/// `InsightWeekdayPattern.nightName`, "Sonntagnacht"). An empty set is no condition, like nil. Codable,
/// so the app can keep a saved filter; decoding is lenient (a missing or broken field means "no condition").
public struct TrendFilter: Codable, Equatable, Sendable {
    /// First and last wake day, inclusive.
    public var from: String?
    public var to: String?
    /// ISO weekdays of the wake day (1 = Monday … 7 = Sunday); nil or empty = all.
    public var weekdays: Set<Int>?
    /// Nights carrying any of these tags (all of them with `requireAllTags`); empty = no condition.
    public var includedTags: Set<String>
    public var requireAllTags: Bool
    /// Nights carrying any of these tags are left out.
    public var excludedTags: Set<String>
    /// Nights below this score – or without one – are left out.
    public var minimumScore: Double?
    /// `DayOutcome.source` values to keep; nil or empty = all.
    public var sources: Set<String>?

    public init(from: String? = nil, to: String? = nil, weekdays: Set<Int>? = nil, includedTags: Set<String> = [],
                requireAllTags: Bool = false, excludedTags: Set<String> = [], minimumScore: Double? = nil,
                sources: Set<String>? = nil) {
        self.from = from
        self.to = to
        self.weekdays = weekdays
        self.includedTags = includedTags
        self.requireAllTags = requireAllTags
        self.excludedTags = excludedTags
        self.minimumScore = minimumScore
        self.sources = sources
    }

    public static let all = TrendFilter()

    /// The `days` days (1…36,600) up to and including `day`.
    public static func lastDays(_ days: Int, endingOn day: String, clock: DayClock) -> TrendFilter {
        TrendFilter(from: clock.day(day, adding: -(Trends.clampedDays(days) - 1)), to: day)
    }

    /// No condition set (`requireAllTags` alone, or empty sets, change nothing).
    public var isEmpty: Bool {
        from == nil && to == nil && (weekdays?.isEmpty ?? true) && includedTags.isEmpty && excludedTags.isEmpty
            && minimumScore == nil && (sources?.isEmpty ?? true)
    }

    public func matches(_ outcome: DayOutcome, clock: DayClock) -> Bool {
        let day = outcome.wakeDay
        if let from, day < from { return false }
        if let to, day > to { return false }
        if let weekdays, !weekdays.isEmpty, !weekdays.contains(clock.weekday(day)) { return false }
        let tags = Set(outcome.tags)
        if !includedTags.isEmpty {
            if requireAllTags ? !includedTags.isSubset(of: tags) : includedTags.isDisjoint(with: tags) { return false }
        }
        if !excludedTags.isDisjoint(with: tags) { return false }
        if let minimumScore, (outcome.sleepScore ?? -.infinity) < minimumScore { return false }
        if let sources, !sources.isEmpty, !sources.contains(outcome.source ?? "") { return false }
        return true
    }

    public func apply(_ outcomes: [DayOutcome], clock: DayClock) -> [DayOutcome] {
        outcomes.filter { matches($0, clock: clock) }
    }

    private enum CodingKeys: String, CodingKey {
        case from, to, weekdays, includedTags, requireAllTags, excludedTags, minimumScore, sources
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func day(_ key: CodingKeys) -> String? {
            ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap { BinisoftExchange.isDay($0) ? $0 : nil }
        }
        from = day(.from)
        to = day(.to)
        // Only valid weekdays; none left means no condition (not "no night at all").
        weekdays = ((try? c.decodeIfPresent([Int].self, forKey: .weekdays)) ?? nil)
            .map { Set($0.filter { (1...7).contains($0) }) }.flatMap { $0.isEmpty ? nil : $0 }
        includedTags = Set((try? c.decodeIfPresent([String].self, forKey: .includedTags)) ?? [])
        requireAllTags = (try? c.decodeIfPresent(Bool.self, forKey: .requireAllTags)) ?? false
        excludedTags = Set((try? c.decodeIfPresent([String].self, forKey: .excludedTags)) ?? [])
        minimumScore = ((try? c.decodeIfPresent(Double.self, forKey: .minimumScore)) ?? nil).flatMap { $0.isFinite ? $0 : nil }
        sources = ((try? c.decodeIfPresent([String].self, forKey: .sources)) ?? nil).map(Set.init).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Sets are written sorted: equal filters give equal files (no set-order noise in sync or diffs).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(from, forKey: .from)
        try c.encodeIfPresent(to, forKey: .to)
        try c.encodeIfPresent(weekdays?.sorted(), forKey: .weekdays)
        try c.encode(includedTags.sorted(), forKey: .includedTags)
        try c.encode(requireAllTags, forKey: .requireAllTags)
        try c.encode(excludedTags.sorted(), forKey: .excludedTags)
        try c.encodeIfPresent(minimumScore, forKey: .minimumScore)
        try c.encodeIfPresent(sources?.sorted(), forKey: .sources)
    }
}

/// How a list of nights is ordered. Nights without the sorted value go last; ties: the newer night first.
/// Stored as its `id` string ("date.desc", "metric.sleepScore.asc"); an unknown id reads as `.newest`.
public enum TrendSort: Hashable, Sendable, Identifiable, Codable {
    case date(ascending: Bool)
    case metric(OutcomeMetric, ascending: Bool)

    /// Stable key for storage and pickers.
    public var id: String {
        switch self {
        case .date(let ascending): "date." + (ascending ? "asc" : "desc")
        case .metric(let metric, let ascending): "metric.\(metric.rawValue)." + (ascending ? "asc" : "desc")
        }
    }

    public init?(id: String) {
        let parts = id.split(separator: ".").map(String.init)
        guard let direction = parts.last, direction == "asc" || direction == "desc" else { return nil }
        let ascending = direction == "asc"
        if parts.count == 2, parts[0] == "date" {
            self = .date(ascending: ascending)
        } else if parts.count == 3, parts[0] == "metric", let metric = OutcomeMetric(rawValue: parts[1]) {
            self = .metric(metric, ascending: ascending)
        } else {
            return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = TrendSort(id: raw) ?? .newest
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(id)
    }

    public static let newest = TrendSort.date(ascending: false)
    public static let oldest = TrendSort.date(ascending: true)
    public static let bestScore = TrendSort.metric(.sleepScore, ascending: false)
    public static let worstScore = TrendSort.metric(.sleepScore, ascending: true)
    public static let longest = TrendSort.metric(.asleepMinutes, ascending: false)
    public static let shortest = TrendSort.metric(.asleepMinutes, ascending: true)

    /// The choices a sort menu offers.
    public static let presets: [TrendSort] = [.newest, .oldest, .bestScore, .worstScore, .longest, .shortest]

    public var title: String {
        switch self {
        case .date(let ascending): ascending ? "Älteste zuerst" : "Neueste zuerst"
        case .metric(.sleepScore, let ascending): ascending ? "Niedrigster Schlafwert" : "Höchster Schlafwert"
        case .metric(.asleepMinutes, let ascending): ascending ? "Kürzester Schlaf" : "Längster Schlaf"
        case .metric(let metric, let ascending): "\(metric.title): \(ascending ? "niedrigste" : "höchste") zuerst"
        }
    }
}

/// Periods a history is grouped into.
public enum TrendGrouping: String, Codable, CaseIterable, Sendable, Identifiable {
    /// ISO 8601 weeks (Monday to Sunday; week 1 holds the year's first Thursday).
    case week
    case month
    /// The night of the week ("Sonntagnacht" = wake day Monday).
    case weekday

    public var id: String { rawValue }

    /// Lenient: a value a newer build may write reads as `.week`.
    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = TrendGrouping(rawValue: raw) ?? .week
    }

    public var title: String {
        switch self {
        case .week: "Woche"
        case .month: "Monat"
        case .weekday: "Wochentag"
        }
    }
}

/// An ISO 8601 week ("2026-W47").
public struct TrendWeek: Hashable, Comparable, Sendable {
    public var year: Int
    public var week: Int

    public init(year: Int, week: Int) {
        self.year = year
        self.week = week
    }

    /// The week of a day: the week belongs to the year of its Thursday (ISO 8601), so 2027-01-01, a
    /// Friday, is in 2026-W53.
    public init(day: String, clock: DayClock) {
        let thursday = clock.day(day, adding: 4 - clock.weekday(day))
        let year = Int(thursday.prefix(4)) ?? 0
        self.year = year
        week = clock.daysBetween(String(format: "%04d-01-01", year), thursday) / 7 + 1
    }

    public var key: String { String(format: "%04d-W%02d", year, week) }

    /// Monday of this week (`week` taken as 1…53).
    public func monday(clock: DayClock) -> String {
        // 4 January is always in week 1.
        let january4 = String(format: "%04d-01-04", year)
        let firstMonday = clock.day(january4, adding: 1 - clock.weekday(january4))
        return clock.day(firstMonday, adding: (max(1, min(53, week)) - 1) * 7)
    }

    public static func < (a: TrendWeek, b: TrendWeek) -> Bool { (a.year, a.week) < (b.year, b.week) }
}

/// One period of a grouped history with its averages.
public struct TrendGroup: Equatable, Sendable, Identifiable {
    /// "2026-W47", "2026-11", "weekday-1" (ISO weekday of the wake day).
    public var id: String
    /// "KW 47, 2026", "November 2026", "Sonntagnacht" (nights are named after their evening, as in
    /// `InsightWeekdayPattern`).
    public var title: String
    /// First and last day of the period (nil for weekdays).
    public var start: String?
    public var end: String?
    /// The nights in it, in the requested order.
    public var outcomes: [DayOutcome]
    /// Mean per metric over the nights that have it, and how many do.
    public var averages: [OutcomeMetric: Double]
    public var counts: [OutcomeMetric: Int]
    /// Circular means of sleep onset and wake-up (minutes after midnight).
    public var averageBedtime: Int?
    public var averageWakeTime: Int?

    public init(id: String, title: String, start: String?, end: String?, outcomes: [DayOutcome],
                averages: [OutcomeMetric: Double], counts: [OutcomeMetric: Int], averageBedtime: Int?,
                averageWakeTime: Int?) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.outcomes = outcomes
        self.averages = averages
        self.counts = counts
        self.averageBedtime = averageBedtime
        self.averageWakeTime = averageWakeTime
    }

    public var nights: Int { outcomes.count }
    public func average(_ metric: OutcomeMetric) -> Double? { averages[metric] }
}

/// One day of a trend line.
public struct TrendPoint: Equatable, Sendable, Identifiable {
    public var day: String
    /// That night's value (nil = no night or no value).
    public var value: Double?
    /// Mean of the window ending on this day; nil with fewer than the minimum nights in it.
    public var average: Double?
    /// Nights with a value in the window.
    public var count: Int

    public var id: String { day }

    public init(day: String, value: Double?, average: Double?, count: Int) {
        self.day = day
        self.value = value
        self.average = average
        self.count = count
    }
}

/// Two periods to compare.
public enum TrendPeriod: Hashable, Sendable {
    /// Monday up to today against the whole previous week.
    case thisWeekVsLastWeek
    /// The 1st up to today against the whole previous month.
    case thisMonthVsLastMonth
    /// The last n days (today included) against the n days before.
    case lastDays(Int)

    public static let last7Days = TrendPeriod.lastDays(7)
    public static let last30Days = TrendPeriod.lastDays(30)

    /// The periods inside a sentence, as time phrases: "in dieser Woche" / "in der Vorwoche", "in diesem
    /// Monat" / "im Vormonat", "in den letzten 30 Tagen" / "in den 30 Tagen davor" ("heute" / "gestern"
    /// for a single day). `TrendChange.sentence`: "Schlafdauer in dieser Woche: …, 22 min mehr als in der
    /// Vorwoche."
    public var names: (current: String, previous: String) {
        switch self {
        case .thisWeekVsLastWeek: ("in dieser Woche", "in der Vorwoche")
        case .thisMonthVsLastMonth: ("in diesem Monat", "im Vormonat")
        case .lastDays(let n):
            Trends.clampedDays(n) == 1 ? ("heute", "gestern")
                : ("in den letzten \(Trends.clampedDays(n)) Tagen", "in den \(Trends.clampedDays(n)) Tagen davor")
        }
    }

    /// The two day ranges (inclusive). `lastDays` counts at least 1 and at most 36,600 days.
    public func ranges(today: String, clock: DayClock) -> (current: (from: String, to: String), previous: (from: String, to: String)) {
        switch self {
        case .thisWeekVsLastWeek:
            let monday = clock.day(today, adding: 1 - clock.weekday(today))
            return ((monday, today), (clock.day(monday, adding: -7), clock.day(monday, adding: -1)))
        case .thisMonthVsLastMonth:
            let first = String(today.prefix(7)) + "-01"
            let lastOfPrevious = clock.day(first, adding: -1)
            return ((first, today), (String(lastOfPrevious.prefix(7)) + "-01", lastOfPrevious))
        case .lastDays(let n):
            let n = Trends.clampedDays(n)
            return ((clock.day(today, adding: -(n - 1)), today), (clock.day(today, adding: -(2 * n - 1)), clock.day(today, adding: -n)))
        }
    }
}

/// A metric's mean over a range of wake days.
public struct TrendWindow: Equatable, Sendable {
    public var from: String
    public var to: String
    /// nil with fewer than the minimum nights.
    public var mean: Double?
    public var count: Int

    public init(from: String, to: String, mean: Double?, count: Int) {
        self.from = from
        self.to = to
        self.mean = mean
        self.count = count
    }
}

/// Period over period: "Schlafdauer in dieser Woche: 7 h 5 min im Durchschnitt, 22 min mehr als in der Vorwoche."
public struct TrendChange: Equatable, Sendable, Identifiable {
    public var metric: OutcomeMetric
    public var period: TrendPeriod
    public var current: TrendWindow
    public var previous: TrendWindow
    /// current − previous; nil when either side lacks nights.
    public var difference: Double?
    /// current / previous − 1.
    public var relativeChange: Double?

    public var id: String { metric.rawValue }

    public init(metric: OutcomeMetric, period: TrendPeriod, current: TrendWindow, previous: TrendWindow) {
        self.metric = metric
        self.period = period
        self.current = current
        self.previous = previous
        if let a = current.mean, let b = previous.mean {
            difference = a - b
            relativeChange = b != 0 ? a / b - 1 : nil
        } else {
            difference = nil
            relativeChange = nil
        }
    }

    /// The change is at least the metric's smallest meaningful difference.
    public var isNoticeable: Bool {
        guard let difference else { return false }
        if metric.comparesLogs { return abs(relativeChange ?? 0) + 1e-9 >= metric.minimumDifference }
        return abs(difference) + 1e-9 >= metric.minimumDifference
    }

    /// true = better, false = worse, nil = no noticeable change (or unknown).
    public var isImprovement: Bool? {
        guard isNoticeable, let difference else { return nil }
        return metric.higherIsBetter ? difference > 0 : difference < 0
    }

    /// "Schlafdauer in dieser Woche: 7 h 5 min im Durchschnitt, 22 min mehr als in der Vorwoche.",
    /// "Schlafwert in den letzten 7 Tagen: 75 im Durchschnitt, ähnlich wie in den 7 Tagen davor."
    public var sentence: String {
        guard let mean = current.mean, let difference else { return "" }
        let names = period.names
        let head = "\(metric.title) \(names.current): \(metric.formatted(mean)) im Durchschnitt"
        guard isNoticeable else { return head + ", ähnlich wie \(names.previous)." }
        let direction = metric == .asleepMinutes || metric == .latency
            ? (difference > 0 ? "mehr" : "weniger") : (difference > 0 ? "höher" : "niedriger")
        let amount = metric.comparesLogs ? InsightText.percent(abs(relativeChange ?? 0)) : InsightText.amount(metric, difference)
        return head + ", \(amount) \(direction) als \(names.previous)."
    }
}

/// The personal records Serena keeps.
public enum TrendRecordKind: String, Codable, CaseIterable, Sendable {
    case longestSleep, bestScore, highestHRV, bestRecovery, lowestRestingHR, bestEfficiency

    public var metric: OutcomeMetric {
        switch self {
        case .longestSleep: .asleepMinutes
        case .bestScore: .sleepScore
        case .highestHRV: .hrv
        case .bestRecovery: .recovery
        case .lowestRestingHR: .restingHR
        case .bestEfficiency: .efficiency
        }
    }

    public var title: String {
        switch self {
        case .longestSleep: "Längster Schlaf"
        case .bestScore: "Bester Schlafwert"
        case .highestHRV: "Höchste HRV"
        case .bestRecovery: "Beste Erholung"
        case .lowestRestingHR: "Niedrigster Ruhepuls"
        case .bestEfficiency: "Beste Schlafeffizienz"
        }
    }

    /// The direction that wins (the metric's better side).
    var highest: Bool { metric.higherIsBetter }

    func beats(_ a: Double, _ b: Double) -> Bool { highest ? a > b : a < b }
}

public struct TrendRecord: Equatable, Sendable, Identifiable {
    public var kind: TrendRecordKind
    public var wakeDay: String
    public var value: Double
    /// The best value before this night (nil when it was the first).
    public var previous: Double?

    public var id: String { kind.rawValue }

    public init(kind: TrendRecordKind, wakeDay: String, value: Double, previous: Double?) {
        self.kind = kind
        self.wakeDay = wakeDay
        self.value = value
        self.previous = previous
    }

    /// "Längster Schlaf: 9 h 12 min"
    public var text: String { "\(kind.title): \(kind.metric.formatted(value))" }
}

/// Filtering, grouping, sorting and summarizing the night history (the History and Trends screens).
public enum Trends {
    /// Mean per metric over the nights that have it (HRV: arithmetic mean, as Apple Health shows it).
    public static func averages(_ outcomes: [DayOutcome]) -> [OutcomeMetric: Double] {
        summary(outcomes).averages
    }

    /// All `outcomes` as one group ("all"): the summary line above a filtered history.
    public static func overall(_ outcomes: [DayOutcome], sort: TrendSort = .newest) -> TrendGroup {
        let stats = summary(outcomes)
        let days = outcomes.map(\.wakeDay).filter(BinisoftExchange.isDay)
        return TrendGroup(id: "all", title: "Alle Nächte", start: days.min(), end: days.max(),
                          outcomes: sorted(outcomes, by: sort), averages: stats.averages, counts: stats.counts,
                          averageBedtime: stats.bedtime, averageWakeTime: stats.wake)
    }

    /// Nights sorted; nights without the sorted value last, ties newest first.
    public static func sorted(_ outcomes: [DayOutcome], by sort: TrendSort) -> [DayOutcome] {
        switch sort {
        case .date(let ascending):
            return outcomes.sorted { ascending ? $0.wakeDay < $1.wakeDay : $0.wakeDay > $1.wakeDay }
        case .metric(let metric, let ascending):
            return outcomes.sorted { a, b in
                switch (metric.value(in: a), metric.value(in: b)) {
                case let (x?, y?) where x != y: return ascending ? x < y : x > y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return a.wakeDay > b.wakeDay
                }
            }
        }
    }

    /// The history in weeks, months or nights of the week. Weeks and months run newest first unless `sort`
    /// is oldest first; nights of the week from Monday night to Sunday night. Nights inside each group
    /// follow `sort`.
    public static func grouped(_ outcomes: [DayOutcome], by grouping: TrendGrouping, sort: TrendSort = .newest,
                               clock: DayClock) -> [TrendGroup] {
        let valid = outcomes.filter { BinisoftExchange.isDay($0.wakeDay) }
        let keyed = Dictionary(grouping: valid) { outcome -> String in
            switch grouping {
            case .week: TrendWeek(day: outcome.wakeDay, clock: clock).key
            case .month: String(outcome.wakeDay.prefix(7))
            case .weekday: "weekday-\(clock.weekday(outcome.wakeDay))"
            }
        }
        let groups = keyed.map { key, members -> TrendGroup in
            let stats = summary(members)
            let (title, start, end) = describe(key: key, grouping: grouping, sample: members[0].wakeDay, clock: clock)
            return TrendGroup(id: key, title: title, start: start, end: end, outcomes: sorted(members, by: sort),
                              averages: stats.averages, counts: stats.counts, averageBedtime: stats.bedtime,
                              averageWakeTime: stats.wake)
        }
        if grouping == .weekday {
            // By evening: Monday night (wake day Tuesday, 2) first, Sunday night (wake day Monday, 1) last.
            func evening(_ group: TrendGroup) -> Int { ((Int(group.id.dropFirst(8)) ?? 1) + 5) % 7 }
            return groups.sorted { evening($0) < evening($1) }
        }
        let ascending = sort == .oldest
        return groups.sorted { ascending ? $0.id < $1.id : $0.id > $1.id }
    }

    /// One point per calendar day from `from` (default: the first night) to `to` (default: the last), with
    /// the mean of the `window` days ending on it. A mean needs `minimumCount` nights in the window – a
    /// 7-day mean from fewer than 3 nights jumps around too much (Plews et al. 2013 use ≥ 3 per week).
    /// Empty when `from` or `to` is not a valid day, `from` is after `to`, or the range is longer than
    /// 36,600 days.
    public static func rollingAverage(_ outcomes: [DayOutcome], metric: OutcomeMetric, window: Int = 7,
                                      minimumCount: Int = 3, from: String? = nil, to: String? = nil,
                                      clock: DayClock) -> [TrendPoint] {
        var byDay: [String: [Double]] = [:]
        for outcome in outcomes where BinisoftExchange.isDay(outcome.wakeDay) {
            if let value = metric.value(in: outcome) { byDay[outcome.wakeDay, default: []].append(value) }
        }
        let days = outcomes.map(\.wakeDay).filter(BinisoftExchange.isDay).sorted()
        guard let first = from ?? days.first, let last = to ?? days.last, BinisoftExchange.isDay(first),
              BinisoftExchange.isDay(last) else { return [] }
        let length = clock.daysBetween(first, last)
        guard length >= 0, length < maximumDays else { return [] }
        let values = byDay.mapValues(InsightMath.mean)
        // Nights before `first` still count for the first windows; a longer window adds nothing.
        let reach = days.first.map { max(0, clock.daysBetween($0, first)) } ?? 0
        let window = max(1, min(window, length + reach + 1))
        return (0...length).map { offset in
            let day = clock.day(first, adding: offset)
            let inWindow = (0..<window).compactMap { values[clock.day(day, adding: -$0)] }
            return TrendPoint(day: day, value: values[day],
                              average: inWindow.count >= max(1, minimumCount) ? InsightMath.mean(inWindow) : nil,
                              count: inWindow.count)
        }
    }

    /// A metric in one period against the period before.
    public static func change(_ outcomes: [DayOutcome], metric: OutcomeMetric, period: TrendPeriod, today: String,
                              minimumCount: Int = 3, clock: DayClock) -> TrendChange {
        let ranges = period.ranges(today: today, clock: clock)
        func window(_ range: (from: String, to: String)) -> TrendWindow {
            let values = outcomes.filter { $0.wakeDay >= range.from && $0.wakeDay <= range.to }.compactMap { metric.value(in: $0) }
            return TrendWindow(from: range.from, to: range.to,
                               mean: values.count >= max(1, minimumCount) ? InsightMath.mean(values) : nil,
                               count: values.count)
        }
        return TrendChange(metric: metric, period: period, current: window(ranges.current), previous: window(ranges.previous))
    }

    /// `change` for every metric that has enough nights on both sides.
    public static func changes(_ outcomes: [DayOutcome], period: TrendPeriod, today: String, minimumCount: Int = 3,
                               clock: DayClock) -> [TrendChange] {
        OutcomeMetric.allCases
            .map { change(outcomes, metric: $0, period: period, today: today, minimumCount: minimumCount, clock: clock) }
            .filter { $0.difference != nil }
    }

    /// The all-time records. On a tie the first night to reach the value keeps the record.
    public static func personalRecords(_ outcomes: [DayOutcome]) -> [TrendRecord] {
        let chronological = outcomes.filter { BinisoftExchange.isDay($0.wakeDay) }.sorted { $0.wakeDay < $1.wakeDay }
        return TrendRecordKind.allCases.compactMap { kind in
            var record: TrendRecord?
            for outcome in chronological {
                guard let value = kind.metric.value(in: outcome) else { continue }
                if let current = record {
                    if kind.beats(value, current.value) {
                        record = TrendRecord(kind: kind, wakeDay: outcome.wakeDay, value: value, previous: current.value)
                    }
                } else {
                    record = TrendRecord(kind: kind, wakeDay: outcome.wakeDay, value: value, previous: nil)
                }
            }
            return record
        }
    }

    /// Records the night of `wakeDay` set against every night before it – for "Neuer Rekord!" in the
    /// morning. Needs `minimumHistory` earlier nights with the metric, so the first week isn't all records.
    public static func newRecords(_ outcomes: [DayOutcome], on wakeDay: String, minimumHistory: Int = 7) -> [TrendRecord] {
        guard let night = outcomes.first(where: { $0.wakeDay == wakeDay }) else { return [] }
        let earlier = outcomes.filter { $0.wakeDay < wakeDay }
        return TrendRecordKind.allCases.compactMap { kind in
            guard let value = kind.metric.value(in: night) else { return nil }
            let before = earlier.compactMap { kind.metric.value(in: $0) }
            guard before.count >= minimumHistory,
                  let best = kind.highest ? before.max() : before.min(), kind.beats(value, best) else { return nil }
            return TrendRecord(kind: kind, wakeDay: wakeDay, value: value, previous: best)
        }
    }

    // MARK: Internals

    /// Longest day range the trends work with (about 100 years) – keeps day arithmetic far from overflow.
    static let maximumDays = 36_600

    /// A day count clamped to 1…`maximumDays`.
    static func clampedDays(_ days: Int) -> Int { max(1, min(maximumDays, days)) }

    /// Austrian German, as de_AT writes them ("Jänner").
    static let monthNames = ["Jänner", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                             "Oktober", "November", "Dezember"]

    static func summary(_ outcomes: [DayOutcome]) -> (averages: [OutcomeMetric: Double], counts: [OutcomeMetric: Int],
                                                      bedtime: Int?, wake: Int?) {
        var averages: [OutcomeMetric: Double] = [:]
        var counts: [OutcomeMetric: Int] = [:]
        for metric in OutcomeMetric.allCases {
            let values = outcomes.compactMap { metric.value(in: $0) }
            guard !values.isEmpty else { continue }
            averages[metric] = InsightMath.mean(values)
            counts[metric] = values.count
        }
        return (averages, counts, ClockMinutes.mean(outcomes.compactMap(\.bedtime)),
                ClockMinutes.mean(outcomes.compactMap(\.wakeTime)))
    }

    static func describe(key: String, grouping: TrendGrouping, sample: String,
                         clock: DayClock) -> (title: String, start: String?, end: String?) {
        switch grouping {
        case .week:
            let week = TrendWeek(day: sample, clock: clock)
            let monday = week.monday(clock: clock)
            return ("KW \(week.week), \(week.year)", monday, clock.day(monday, adding: 6))
        case .month:
            let month = Int(key.suffix(2)) ?? 1
            let first = key + "-01"
            let nextFirst = month == 12 ? String(format: "%04d-01-01", (Int(key.prefix(4)) ?? 0) + 1)
                : "\(key.prefix(4))-" + String(format: "%02d", month + 1) + "-01"
            return ("\(monthNames[max(0, min(11, month - 1))]) \(key.prefix(4))", first, clock.day(nextFirst, adding: -1))
        case .weekday:
            return (InsightWeekdayPattern.nightName(wakeWeekday: clock.weekday(sample)), nil, nil)
        }
    }
}
