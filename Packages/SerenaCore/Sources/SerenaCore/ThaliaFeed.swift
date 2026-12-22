import Foundation

/// What Serena tells Thalia (Binisoft exchange v1, Thalia ≥ 1.17.0) – docs/THALIA.md.
///
/// Only nights recorded in Serena itself (taps, alarm, Serena's own recording, typed in, imported) –
/// never anything from Apple Health. Everything of a night counts for its wake-up day (a night ends
/// between 18:00 the evening before and 12:00; a nap gives no fact – see `nights`):
///
/// - `value` `sleep_h` (sum, h, one decimal; all parts of the night, without known time awake),
///   `bedtime` (falling asleep, else going to bed) and `wake_time` (minutes after midnight 0–1439,
///   unit "Uhrzeit"), `sleep_quality` (Serena's 1–5 rating as it is, no unit) – each only when Serena knows it.
/// - `habit.done` per habit met that night: automatic ones (`in_bed_on_time`, `sleep_goal`,
///   `consistent_wake`) and ticked ones (`wind_down`, …, `routine-<uuid>`). Only habits that are on.
public enum ThaliaFeed {
    public static let appName = "Serena"
    public static var source: String { BinisoftExchange.sourceID(appName) }

    /// Everything the feed needs, as plain values from Serena's synced store.
    public struct Input: Sendable {
        public var nights: [NightLog]
        public var checks: [HabitCheck]
        public var routines: [CustomRoutine]
        public var settings: SerenaSettings

        public init(nights: [NightLog], checks: [HabitCheck], routines: [CustomRoutine], settings: SerenaSettings) {
            self.nights = nights
            self.checks = checks
            self.routines = routines
            self.settings = settings
        }
    }

    /// The facts per wake day ("2026-11-22") for `days` (usually the last 62 days and today).
    public static func facts(_ input: Input, days: [String], clock: DayClock) -> [String: [ExchangeFact]] {
        guard input.settings.thaliaDeliver else { return [:] }
        let wanted = Set(days)
        let habits = HabitCatalog.active(settings: input.settings, routines: input.routines)
        let byID = Dictionary(habits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nights = self.nights(input.nights.filter { wanted.contains($0.wakeDay) }, clock: clock)
        var result: [String: [ExchangeFact]] = [:]

        for (day, night) in nights {
            // A sleep that ended between 12:00 and 18:00 is a nap, not a night: no facts (`nights` already
            // keeps naps out – this only guards against a merge that picked up such an end).
            if let end = night.sleepEnd, clock.wakeDay(forNightEndingAt: end) == nil { continue }
            var facts = nightFacts(night, day: day, clock: clock)
            let plan = input.settings.plan(wakeDay: day, clock: clock)
            for habit in habits where habit.isAutomatic {
                if let at = HabitCatalog.automaticMet(habit.rule, night: night, plan: plan, settings: input.settings,
                                                      clock: clock) {
                    facts.append(habitFact(habit, day: day, at: at, clock: clock))
                }
            }
            if !facts.isEmpty { result[day, default: []] += facts }
        }

        // Ticked habits: one fact per habit and night (the first tick counts).
        let ticked = Dictionary(grouping: input.checks.filter { wanted.contains($0.wakeDay) }) { "\($0.habit)|\($0.wakeDay)" }
        for (_, group) in ticked {
            guard let first = group.min(by: { $0.doneAt < $1.doneAt }),
                  let habit = byID[first.habit], !habit.isAutomatic else { continue }
            result[first.wakeDay, default: []].append(habitFact(habit, day: first.wakeDay, at: first.doneAt, clock: clock))
        }
        return result.mapValues(sorted)
    }

    // MARK: Nights

    /// Serena's nights by wake day, as the exchange counts them – only what Serena knows for sure:
    ///
    /// - A nap (a sleep that ended between 12:00 and 18:00) is no night: its times never count and never
    ///   stand in for the night. Its rating, tags and note stay – the day's check-in may sit on it.
    /// - Back in bed and not up yet (a second part still open): the end of the night and its hours are not
    ///   known yet, only its start.
    /// - Copies of one sleep (two devices that both started it before they synced – their times overlap)
    ///   are merged like in the diary (`NightFlow.merged`).
    /// - Separate sleeps of one wake day that don't overlap (up for more than three hours in between, a nap
    ///   that ended before 12:00) are parts of the one night: their hours add up, it starts with the first
    ///   and ends with the last. A sleep still going on after one that ended counts once it has ended.
    ///
    /// The same records give the same nights on every device (fixed order, no dependence on fetch order).
    public static func nights(_ logs: [NightLog], clock: DayClock) -> [String: NightLog] {
        Dictionary(grouping: logs, by: \.wakeDay).compactMapValues { night(of: $0, clock: clock) }
    }

    /// The one night of a wake day from all its records (see `nights`).
    static func night(of records: [NightLog], clock: DayClock) -> NightLog? {
        let records = records.map { known($0, clock: clock) }
        var untimed = records.filter { $0.sleepStart == nil }
        var sleeps = self.sleeps(records.filter { $0.sleepStart != nil })
        if sleeps.count > 1, let open = sleeps.last, let last = NightFlow.merged(newestFirst(open)), !isOver(last) {
            sleeps.removeLast()
            untimed += open.map(withoutTimes)
        }
        guard sleeps.count > 1 else { return NightFlow.merged(newestFirst((sleeps.first ?? []) + untimed)) }

        let parts = sleeps.compactMap { NightFlow.merged(newestFirst($0)) }
        guard let first = parts.first, let last = parts.last,
              var night = NightFlow.merged(newestFirst(untimed + parts)) else { return nil }
        night.inBedAt = first.inBedAt
        night.asleepAt = first.asleepAt
        night.wokeAt = last.wokeAt
        night.outOfBedAt = last.outOfBedAt
        night.parts = parts.flatMap { sleep -> [NightPart] in
            if !sleep.parts.isEmpty { return sleep.parts }
            guard let start = sleep.sleepStart, let end = sleep.wokeAt, end > start else { return [] }
            return [NightPart(start: start, end: end)]
        }
        if night.inBedAt == nil, night.asleepAt == nil { night.inBedAt = night.parts.map(\.start).min() }
        let awake = parts.compactMap(\.awakeMinutes)
        night.awakeMinutes = awake.isEmpty ? nil : awake.reduce(0, +)
        return night
    }

    /// One record with only what the exchange may use: a nap loses its times, an open second part (back in
    /// bed, not up yet) its end.
    static func known(_ log: NightLog, clock: DayClock) -> NightLog {
        var log = log
        if log.wokeAt == nil, let last = log.parts.last, last.end <= last.start {
            if log.inBedAt == nil, log.asleepAt == nil { log.inBedAt = log.parts.map(\.start).min() }
            log.parts = []
        }
        if let end = log.sleepEnd, clock.wakeDay(forNightEndingAt: end) == nil {
            log = withoutTimes(log)
        }
        return log
    }

    /// The night has ended: Serena knows the wake-up (or the end of its last part).
    static func isOver(_ log: NightLog) -> Bool {
        if log.wokeAt != nil { return true }
        guard let last = log.parts.last else { return false }
        return last.end > last.start
    }

    /// A record's rating, tags and note without any time.
    static func withoutTimes(_ log: NightLog) -> NightLog {
        var log = log
        log.inBedAt = nil
        log.asleepAt = nil
        log.wokeAt = nil
        log.outOfBedAt = nil
        log.parts = []
        log.awakeMinutes = nil
        return log
    }

    /// Records with times grouped into sleeps, in time order: records whose times overlap are copies of
    /// one sleep. A sleep not over yet reaches into the future, so it can only be the last.
    static func sleeps(_ records: [NightLog]) -> [[NightLog]] {
        let spans = records.compactMap { log -> (start: Date, end: Date, log: NightLog)? in
            guard let start = log.sleepStart else { return nil }
            let end = isOver(log) ? max(start, log.sleepEnd ?? start) : Date.distantFuture
            return (start, end, log)
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.log.id.uuidString < $1.log.id.uuidString }
        var groups: [[NightLog]] = []
        var groupEnd = Date.distantPast
        for span in spans {
            if !groups.isEmpty, span.start < groupEnd {
                groups[groups.count - 1].append(span.log)
                groupEnd = max(groupEnd, span.end)
            } else {
                groups.append([span.log])
                groupEnd = span.end
            }
        }
        return groups
    }

    /// Newest first, equal dates by id – `NightFlow.merged` sorts stably, so every device merges alike.
    static func newestFirst(_ logs: [NightLog]) -> [NightLog] {
        logs.sorted { $0.modifiedAt != $1.modifiedAt ? $0.modifiedAt > $1.modifiedAt : $0.id.uuidString < $1.id.uuidString }
    }

    /// `sleep_h`, `bedtime`, `wake_time`, `sleep_quality` of one night – each only when known.
    public static func nightFacts(_ night: NightLog, day: String, clock: DayClock) -> [ExchangeFact] {
        var facts: [ExchangeFact] = []
        let end = night.sleepEnd
        if let hours = night.sleepHours {
            facts.append(value("sleep_h", day: day, value: hours, unit: "h", at: end, clock: clock))
        }
        if let start = night.sleepStart {
            facts.append(value("bedtime", day: day, value: Double(clock.minutesAfterMidnight(start)), unit: "Uhrzeit",
                               at: start, clock: clock))
        }
        if let end {
            facts.append(value("wake_time", day: day, value: Double(clock.minutesAfterMidnight(end)), unit: "Uhrzeit",
                               at: end, clock: clock))
        }
        if let quality = night.qualityValue {
            facts.append(value("sleep_quality", day: day, value: Double(quality), unit: nil, at: end, clock: clock))
        }
        return facts
    }

    static func value(_ metric: String, day: String, value: Double, unit: String?, at: Date?, clock: DayClock) -> ExchangeFact {
        ExchangeFact(id: "\(metric)-\(day)", kind: ExchangeKind.value.rawValue, ref: metric, value: value, unit: unit,
                     metric: metric, at: at.map(clock.stamp), origin: .app)
    }

    static func habitFact(_ habit: HabitDefinition, day: String, at: Date, clock: DayClock) -> ExchangeFact {
        ExchangeFact(id: "\(habit.id)-\(day)", kind: ExchangeKind.habitDone.rawValue, ref: habit.id,
                     refTitle: habit.germanTitle, at: clock.stamp(at), origin: .app)
    }

    /// The fixed order every device writes: by `at`, then `id`.
    public static func sorted(_ facts: [ExchangeFact]) -> [ExchangeFact] {
        facts.sorted { ($0.at ?? "", $0.id) < ($1.at ?? "", $1.id) }
    }

    /// `source.json` refs: every habit that is on, also those never met yet (the four metrics need none).
    public static func refs(settings: SerenaSettings, routines: [CustomRoutine]) -> [ExchangeRef] {
        guard settings.thaliaDeliver else { return [] }
        return HabitCatalog.active(settings: settings, routines: routines)
            .map { ExchangeRef(id: $0.id, title: $0.germanTitle, kind: "habit") }
            .sorted { $0.id < $1.id }
    }
}
