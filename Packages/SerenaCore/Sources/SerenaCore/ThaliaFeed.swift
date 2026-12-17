import Foundation

/// What Serena tells Thalia (Binisoft exchange v1, Thalia ≥ 1.17.0) – docs/THALIA.md.
///
/// Only nights recorded in Serena itself (taps, alarm, Serena's own recording, typed in, imported) –
/// never anything from Apple Health. Everything of a night counts for its wake-up day:
///
/// - `value` `sleep_h` (sum, h, one decimal), `bedtime` and `wake_time` (minutes after midnight,
///   unit "Uhrzeit"), `sleep_quality` (1–5) – each only when Serena knows it.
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
        let nights = NightFlow.byWakeDay(input.nights)
        var result: [String: [ExchangeFact]] = [:]

        for (day, night) in nights where wanted.contains(day) {
            // A sleep that ended between 12:00 and 18:00 is a nap, not a night: no facts.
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
