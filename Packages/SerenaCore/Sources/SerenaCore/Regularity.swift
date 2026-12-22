import Foundation

// MARK: - Input: one night, whatever recorded it

/// One main sleep, reduced to what the rhythm features need (regularity, chronotype, energy forecast,
/// bedtime advice). Health nights and diary nights both become this, so every feature reads them the same way.
public struct RhythmNight: Equatable, Sendable {
    /// The day the night ends (Serena's rule, `DayClock`).
    public var wakeDay: String
    /// Falling asleep. Diary nights without "fell asleep" use "went to bed".
    public var onset: Date
    /// The final wake-up.
    public var wake: Date
    /// Minutes actually asleep (total sleep time), at most `spanMinutes`.
    public var asleepMinutes: Double
    /// Minutes from lights out to sleep, when Serena knows both.
    public var latencyMinutes: Double?
    /// The stretches asleep, in time order, for the regularity index. One span onset → wake when nothing finer is known.
    public var asleepSpans: [DateInterval]
    /// The night ended with an alarm. MCTQ reads the body clock from alarm-free free days (Roenneberg et al. 2003).
    public var wokeByAlarm: Bool

    public init(wakeDay: String, onset: Date, wake: Date, asleepMinutes: Double? = nil, latencyMinutes: Double? = nil,
                asleepSpans: [DateInterval]? = nil, wokeByAlarm: Bool = false) {
        let end = max(onset, wake)
        let span = end.timeIntervalSince(onset) / 60
        self.wakeDay = wakeDay
        self.onset = onset
        self.wake = end
        self.asleepMinutes = min(span, max(0, asleepMinutes ?? span))
        self.latencyMinutes = latencyMinutes.map { max(0, $0) }
        self.asleepSpans = RhythmNight.joined(asleepSpans ?? [DateInterval(start: onset, end: end)])
        self.wokeByAlarm = wokeByAlarm
    }

    /// A night read from Apple Health: onset, wake-up, sleep and latency as `NightMetrics` sees them.
    public init(health night: HealthNight) {
        let metrics = NightMetrics(night: night)
        let spans = night.segments
            .filter { $0.stage.isAsleep && $0.end > $0.start }
            .map { DateInterval(start: $0.start, end: $0.end) }
        self.init(wakeDay: night.wakeDay, onset: metrics.sleepOnset, wake: metrics.finalWake,
                  asleepMinutes: metrics.asleepMinutes, latencyMinutes: metrics.latencyMinutes, asleepSpans: spans)
    }

    /// A night from Serena's diary; nil while it is still open or has no times.
    public init?(log: NightLog) {
        let closedParts = !log.parts.isEmpty && log.parts.allSatisfy { $0.end > $0.start }
        guard log.wokeAt != nil || closedParts, let start = log.sleepStart, let end = log.sleepEnd, end > start
        else { return nil }
        var latency: Double?
        if let inBed = log.inBedAt, let asleep = log.asleepAt, asleep >= inBed {
            latency = asleep.timeIntervalSince(inBed) / 60
        }
        let parts = log.parts.filter { $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }
        self.init(wakeDay: log.wakeDay, onset: start, wake: end, asleepMinutes: log.sleepMinutes, latencyMinutes: latency,
                  asleepSpans: parts.isEmpty ? nil : parts, wokeByAlarm: log.origin == .alarm)
    }

    /// Minutes from onset to the final wake-up (MCTQ's "sleep duration": sleep end − sleep onset).
    public var spanMinutes: Double { wake.timeIntervalSince(onset) / 60 }

    /// Mid-sleep: halfway between onset and the final wake-up (MCTQ's MS).
    public var midpoint: Date { onset.addingTimeInterval(wake.timeIntervalSince(onset) / 2) }

    /// One night per wake day: the Health night where there is one (measured beats remembered), else the diary
    /// night (copies merged). A diary night that ended with Serena's alarm marks the Health night as alarm-woken.
    public static func combined(health: [HealthNight], logs: [NightLog]) -> [RhythmNight] {
        var result: [String: RhythmNight] = [:]
        let diary = NightFlow.byWakeDay(logs)
        for (day, log) in diary {
            if let night = RhythmNight(log: log) { result[day] = night }
        }
        for night in health where !night.segments.isEmpty {
            var value = RhythmNight(health: night)
            value.wokeByAlarm = diary[night.wakeDay]?.origin == .alarm
            result[night.wakeDay] = value
        }
        return result.values.sorted { $0.wakeDay < $1.wakeDay }
    }

    /// Nights of the `days` wake days ending with `lastDay` (both included), in wake-day order.
    public static func window(_ nights: [RhythmNight], endingOn lastDay: String, days: Int) -> [RhythmNight] {
        let first = BinisoftExchange.day(lastDay, adding: -(max(1, days) - 1)) ?? lastDay
        return nights.filter { $0.wakeDay >= first && $0.wakeDay <= lastDay }.sorted { $0.wakeDay < $1.wakeDay }
    }

    /// Sorted spans with overlapping or touching ones joined.
    static func joined(_ spans: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                result.append(span)
            }
        }
        return result
    }
}

/// The usual timing of a set of nights: circular means of the clock times, so 23:50 and 00:10 average to 00:00.
public struct UsualSleepTiming: Equatable, Sendable {
    /// Minutes after midnight.
    public var onset: Int
    public var wake: Int
    public var midpoint: Int
    /// Mean minutes asleep.
    public var asleepMinutes: Double
    public var nights: Int

    public init(onset: Int, wake: Int, midpoint: Int, asleepMinutes: Double, nights: Int) {
        self.onset = onset
        self.wake = wake
        self.midpoint = midpoint
        self.asleepMinutes = asleepMinutes
        self.nights = nights
    }

    /// Minutes from the usual onset to the usual wake-up (wraps midnight; 0 is read as a full 24 h day).
    public var spanMinutes: Int {
        let span = ((wake - onset) % 1440 + 1440) % 1440
        return span == 0 ? 1440 : span
    }

    public static func of(_ nights: [RhythmNight], clock: DayClock) -> UsualSleepTiming? {
        guard !nights.isEmpty,
              let onset = ClockMinutes.mean(nights.map { clock.minutesAfterMidnight($0.onset) }),
              let wake = ClockMinutes.mean(nights.map { clock.minutesAfterMidnight($0.wake) }),
              let mid = ClockMinutes.mean(nights.map { clock.minutesAfterMidnight($0.midpoint) })
        else { return nil }
        let asleep = nights.map(\.asleepMinutes).reduce(0, +) / Double(nights.count)
        return UsualSleepTiming(onset: onset, wake: wake, midpoint: mid, asleepMinutes: asleep, nights: nights.count)
    }
}

// MARK: - Regularity

/// How regular sleep is, in four bands of the Sleep Regularity Index.
///
/// The bands follow the UK Biobank distribution (Windred et al. 2024, Sleep 47: ~61,000 adults with wrist
/// accelerometry, median SRI 81, interquartile range 74–86): ≥ 87 is above the top quarter, 80–86 around the
/// middle, 70–79 the lower half, < 70 below the lowest quarter – where the higher health risks were.
public enum RegularityLabel: String, Codable, CaseIterable, Sendable {
    case veryRegular
    case regular
    case somewhatIrregular
    case irregular
    case notEnoughData

    public init(sri: Double) {
        switch sri {
        case 87...: self = .veryRegular
        case 80..<87: self = .regular
        case 70..<80: self = .somewhatIrregular
        default: self = .irregular
        }
    }

    public var title: String {
        switch self {
        case .veryRegular: "Sehr regelmäßig"
        case .regular: "Regelmäßig"
        case .somewhatIrregular: "Etwas unregelmäßig"
        case .irregular: "Unregelmäßig"
        case .notEnoughData: "Noch zu wenige Nächte"
        }
    }
}

/// Sleep regularity over the last 7–28 days: the Sleep Regularity Index plus the spread of bedtime, wake-up
/// and mid-sleep.
///
/// SRI (Phillips et al. 2017, Sci Rep 7:3216): the chance of being in the same state – asleep or awake – at two
/// moments exactly 24 h apart, scaled to −100…100 (100 = the same every day, 0 = random). Serena uses 5-minute
/// epochs; each epoch is asleep when its midpoint lies in an asleep span of a night or a nap. Only day pairs
/// where both days are covered count: a day without a recorded night is unknown, not awake, or missing data
/// would look like "awake both days" and inflate the index.
public struct SleepRegularity: Equatable, Sendable {
    /// −100…100; nil with fewer than `minimumDayPairs` covered day pairs.
    public var sri: Double?
    /// Back-to-back covered days that were compared.
    public var dayPairs: Int
    /// Days in the window that have a night.
    public var coveredDays: Int
    /// Length of the window in days.
    public var days: Int
    /// Standard deviation (minutes) of sleep onset, wake-up and mid-sleep around their circular means;
    /// nil with fewer than `minimumNightsForSpread` nights.
    public var onsetSpread: Double?
    public var wakeSpread: Double?
    public var midpointSpread: Double?
    /// The window's usual timing.
    public var usual: UsualSleepTiming?
    public var label: RegularityLabel
    /// What the numbers mean, in plain words (German).
    public var explanation: String

    public static let epochMinutes = 5
    public static var epochsPerDay: Int { 1440 / epochMinutes }
    /// Fewer pairs make the index jump from night to night (Fischer et al. 2021 found SRI usable from about a week).
    public static let minimumDayPairs = 5
    public static let minimumNightsForSpread = 3
    public static let dayRange = 7...28
    /// A day runs from 18:00 the evening before to 18:00 – its night and its naps (`DayClock`'s night rule).
    public static let dayStartMinutes = (DayClock.nightStartHour - 24) * 60

    public init(sri: Double?, dayPairs: Int, coveredDays: Int, days: Int, onsetSpread: Double?, wakeSpread: Double?,
                midpointSpread: Double?, usual: UsualSleepTiming?, label: RegularityLabel, explanation: String) {
        self.sri = sri
        self.dayPairs = dayPairs
        self.coveredDays = coveredDays
        self.days = days
        self.onsetSpread = onsetSpread
        self.wakeSpread = wakeSpread
        self.midpointSpread = midpointSpread
        self.usual = usual
        self.label = label
        self.explanation = explanation
    }

    /// Regularity of the `days` wake days ending with `lastDay` (clamped to 7…28). Naps count as sleep.
    public static func analyze(nights: [RhythmNight], naps: [Nap] = [], endingOn lastDay: String, days: Int = 14,
                               clock: DayClock) -> SleepRegularity {
        let length = min(dayRange.upperBound, max(dayRange.lowerBound, days))
        let inWindow = RhythmNight.window(nights, endingOn: lastDay, days: length)
            .filter { !$0.asleepSpans.isEmpty }
        let covered = Set(inWindow.map(\.wakeDay))
        let firstDay = clock.day(lastDay, adding: -(length - 1))
        let spans = inWindow.flatMap(\.asleepSpans)
            + naps.filter { $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }
        let index = regularityIndex(spans: spans, coveredDays: covered, from: firstDay, to: lastDay, clock: clock)

        let enough = inWindow.count >= minimumNightsForSpread
        let onsetSpread = enough ? ClockMinutes.spread(inWindow.map { clock.minutesAfterMidnight($0.onset) }) : nil
        let wakeSpread = enough ? ClockMinutes.spread(inWindow.map { clock.minutesAfterMidnight($0.wake) }) : nil
        let midSpread = enough ? ClockMinutes.spread(inWindow.map { clock.minutesAfterMidnight($0.midpoint) }) : nil
        let sri = index.dayPairs >= minimumDayPairs ? index.sri : nil
        let label = sri.map(RegularityLabel.init(sri:)) ?? .notEnoughData
        return SleepRegularity(
            sri: sri, dayPairs: index.dayPairs, coveredDays: covered.count, days: length,
            onsetSpread: onsetSpread, wakeSpread: wakeSpread, midpointSpread: midSpread,
            usual: UsualSleepTiming.of(inWindow, clock: clock), label: label,
            explanation: explain(sri: sri, dayPairs: index.dayPairs, label: label, onsetSpread: onsetSpread,
                                 wakeSpread: wakeSpread))
    }

    /// The raw index over the days `firstDay`…`lastDay`: 200 · P(same state 24 h apart) − 100, from the epoch pairs
    /// whose days are both covered. `sri` is nil when no pair is covered; no minimum applied here.
    public static func regularityIndex(spans: [DateInterval], coveredDays: Set<String>, from firstDay: String,
                                       to lastDay: String, clock: DayClock) -> (sri: Double?, dayPairs: Int) {
        let count = clock.daysBetween(firstDay, lastDay) + 1
        guard count >= 2 else { return (nil, 0) }
        let days = (0..<count).map { clock.day(firstDay, adding: $0) }
        // Window starts per day, one more for the end: contiguous even across a DST change.
        let starts = (0...count).compactMap { i in
            clock.date(day: clock.day(firstDay, adding: i), minutes: dayStartMinutes)
        }
        guard starts.count == count + 1, let origin = starts.first, let end = starts.last else { return (nil, 0) }
        let step = Double(epochMinutes * 60)
        let epochs = Int((end.timeIntervalSince(origin) / step).rounded())
        guard epochs > epochsPerDay else { return (nil, 0) }

        // nil = unknown (day not covered), false = awake, true = asleep.
        var state = [Bool?](repeating: nil, count: epochs)
        for (i, day) in days.enumerated() where coveredDays.contains(day) {
            let from = max(0, Int((starts[i].timeIntervalSince(origin) / step).rounded()))
            let to = min(epochs, Int((starts[i + 1].timeIntervalSince(origin) / step).rounded()))
            for k in from..<max(from, to) { state[k] = false }
        }
        for span in spans {
            // Epoch k is asleep when its midpoint (origin + k·step + step/2) lies in [start, end).
            let first = Int(((span.start.timeIntervalSince(origin) - step / 2) / step).rounded(.up))
            let last = Int(((span.end.timeIntervalSince(origin) - step / 2) / step).rounded(.up)) - 1
            let lower = max(0, first)
            let upper = min(epochs - 1, last)
            guard lower <= upper else { continue }
            for k in lower...upper where state[k] != nil { state[k] = true }
        }

        var same = 0
        var valid = 0
        for k in 0..<(epochs - epochsPerDay) {
            guard let a = state[k], let b = state[k + epochsPerDay] else { continue }
            valid += 1
            if a == b { same += 1 }
        }
        let pairs = zip(days, days.dropFirst()).filter { coveredDays.contains($0.0) && coveredDays.contains($0.1) }.count
        guard valid > 0 else { return (nil, pairs) }
        return (200 * Double(same) / Double(valid) - 100, pairs)
    }

    static func explain(sri: Double?, dayPairs: Int, label: RegularityLabel, onsetSpread: Double?,
                        wakeSpread: Double?) -> String {
        var parts: [String] = []
        if let sri {
            let percent = Int(((sri + 100) / 2).rounded())
            parts.append("Deine Regelmäßigkeit liegt bei \(RhythmText.number(Int(sri.rounded()))) von 100 – "
                + "\(label.title.lowercased()). In \(percent) % der Zeit warst du im selben Zustand wie genau "
                + "24 Stunden davor – wach oder schlafend.")
            switch label {
            case .veryRegular:
                parts.append("Damit schläfst du regelmäßiger als etwa drei von vier Erwachsenen in einer großen "
                    + "britischen Studie (typisch: 81).")
            case .regular:
                parts.append("Das ist ungefähr der typische Wert von Erwachsenen (81 in einer großen britischen Studie).")
            case .somewhatIrregular:
                parts.append("Das liegt unter dem typischen Wert von 81, den Erwachsene in einer großen britischen "
                    + "Studie erreichten.")
            case .irregular:
                parts.append("Das liegt im unregelmäßigen Bereich. In großen Studien ging unregelmäßiger Schlaf mit "
                    + "einer späteren inneren Uhr und schlechterer Gesundheit einher – unabhängig davon, wie lange "
                    + "die Menschen schliefen.")
            case .notEnoughData:
                break
            }
        } else {
            let soFar = switch dayPairs {
            case ...0: "Bisher ist es noch keines."
            case 1: "Bisher ist es eines."
            default: "Bisher sind es \(dayPairs)."
            }
            parts.append("Serena vergleicht jeden Tag mit dem folgenden und braucht für eine Bewertung mindestens "
                + "\(minimumDayPairs) Paare aufeinanderfolgender Nächte. " + soFar)
        }
        if let onsetSpread, let wakeSpread {
            parts.append("Deine Schlafenszeit schwankte um \(RhythmText.about(onsetSpread)), deine Aufwachzeit um "
                + "\(RhythmText.about(wakeSpread)).")
            if label != .veryRegular, max(onsetSpread, wakeSpread) >= 20 {
                parts.append(wakeSpread >= onsetSpread
                    ? "Am meisten schwankte deine Aufwachzeit. Eine feste Aufwachzeit, auch am Wochenende, gibt "
                        + "deiner inneren Uhr den besten Halt."
                    : "Am meisten schwankte deine Schlafenszeit. Wenn du jeden Abend etwa zur gleichen Zeit das Licht "
                        + "ausmachst, hilft das deinem Rhythmus am meisten.")
            }
        }
        return parts.joined(separator: " ")
    }
}

// MARK: - Shared texts

/// Short German texts the rhythm features share ("7 h 15 min", "etwa 35 min").
enum RhythmText {
    /// 435 → "7 h 15 min", 480 → "8 h", 45 → "45 min" (sign dropped).
    static func duration(_ minutes: Int) -> String {
        let m = abs(minutes)
        let h = m / 60
        let r = m % 60
        if h == 0 { return "\(r) min" }
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    static func duration(_ minutes: Double) -> String { duration(Int(minutes.rounded())) }

    /// Rounded to 5 minutes, with "etwa": 37.4 → "etwa 35 min", 2 → "weniger als 5 min".
    static func about(_ minutes: Double) -> String {
        let rounded = Int((minutes / 5).rounded()) * 5
        return rounded == 0 ? "weniger als 5 min" : "etwa " + duration(rounded)
    }

    /// A whole number with a typographic minus: −40 → "−40".
    static func number(_ value: Int) -> String {
        value < 0 ? "−\(-value)" : "\(value)"
    }
}
