import Foundation

/// What Serena tells Thalia (Binisoft exchange v1, Thalia ≥ 1.17.0) – docs/THALIA.md.
///
/// Only nights recorded in Serena itself (taps, alarm, Serena's own recording, typed in, imported) and
/// Serena's own programs – never anything from Apple Health. Everything of a night counts for its wake-up
/// day (a night ends between 18:00 the evening before and 12:00; a nap gives no fact – see
/// `NightFlow.nights`):
///
/// - `value` `sleep_h` (sum, h, one decimal; all parts of the night, without known time awake),
///   `bedtime` (falling asleep, else going to bed) and `wake_time` (minutes after midnight 0–1439,
///   unit "Uhrzeit"), `sleep_quality` (Serena's 1–5 rating as it is, no unit) – each only when Serena knows it.
/// - `habit.done` per habit met that night: automatic ones (`in_bed_on_time`, `sleep_goal`,
///   `consistent_wake`) and ticked ones (`wind_down`, …, `routine-<uuid>`). Only habits that are on.
/// - Extras (`Extras`, all `agg: last`, not yet in Thalia's table – a v1 reader keeps them as unknown):
///   `sleep_latency_min`, `awake_min`, `morning_energy`, `sleep_debt_h`, `bedtime_spread_min`, and a
///   `habit.done` `program-<uuid>` for every program day done (in the file of its calendar day).
public enum ThaliaFeed {
    public static let appName = "Serena"
    public static var source: String { BinisoftExchange.sourceID(appName) }

    /// The values Serena sends beyond Thalia 1.17's four metrics and the habits. All on in the app; the tests
    /// that compare with Thalia's v18 fixture switch them off, so those four stay byte for byte the same.
    public struct Extras: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let sleepLatency = Extras(rawValue: 1 << 0)
        public static let awake = Extras(rawValue: 1 << 1)
        public static let morningEnergy = Extras(rawValue: 1 << 2)
        public static let sleepDebt = Extras(rawValue: 1 << 3)
        public static let bedtimeSpread = Extras(rawValue: 1 << 4)
        public static let programDays = Extras(rawValue: 1 << 5)
        public static let all: Extras = [.sleepLatency, .awake, .morningEnergy, .sleepDebt, .bedtimeSpread, .programDays]
    }

    /// A program record as plain values: the synced record's id (the same on every device), the program as the
    /// Library shows it (content, title and start day), its ticked tasks and the record's last change.
    public struct ProgramInput: Sendable, Equatable {
        public var id: UUID
        public var program: SleepProgram
        public var done: Set<String>
        public var modifiedAt: Date

        public init(id: UUID, program: SleepProgram, done: Set<String>, modifiedAt: Date) {
            self.id = id
            self.program = program
            self.done = done
            self.modifiedAt = modifiedAt
        }
    }

    /// Everything the feed needs, as plain values from Serena's synced store.
    public struct Input: Sendable {
        /// Diary records – for `sleep_debt_h` and `bedtime_spread_min` also the 13 nights before the first
        /// covered day.
        public var nights: [NightLog]
        public var checks: [HabitCheck]
        public var routines: [CustomRoutine]
        public var settings: SerenaSettings
        /// Program records (not in the trash); the feed keeps one per key and only those that are started.
        public var programs: [ProgramInput]
        public var extras: Extras

        public init(nights: [NightLog], checks: [HabitCheck], routines: [CustomRoutine], settings: SerenaSettings,
                    programs: [ProgramInput] = [], extras: Extras = .all) {
            self.nights = nights
            self.checks = checks
            self.routines = routines
            self.settings = settings
            self.programs = programs
            self.extras = extras
        }
    }

    /// `sleep_debt_h` needs the day's night and at least this many of the 14 nights (`SleepDebt.windowNights`).
    public static let debtMinimumNights = 7
    /// `bedtime_spread_min` looks at the day's night and the nights before it, this many in all …
    public static let spreadWindowNights = 7
    /// … and needs at least this many of them.
    public static let spreadMinimumNights = 4

    /// The extra metrics as Serena means them (id, agg, unit, German name). They are not in Thalia's
    /// `ExchangeMetric.table` yet; Thalia adds them and Serena then copies its new reference file unchanged.
    public static let extraMetrics: [ExchangeMetric] = [
        ExchangeMetric(id: "sleep_latency_min", agg: .last, unit: "min", title: "Einschlafdauer"),
        ExchangeMetric(id: "awake_min", agg: .last, unit: "min", title: "Wach in der Nacht"),
        ExchangeMetric(id: "morning_energy", agg: .last, unit: "", title: "Energie am Morgen"),
        ExchangeMetric(id: "sleep_debt_h", agg: .last, unit: "h", title: "Schlafschuld"),
        ExchangeMetric(id: "bedtime_spread_min", agg: .last, unit: "min", title: "Streuung der Einschlafzeit"),
    ]

    /// The facts per wake day ("2026-11-22") for `days` (usually the last 62 days and today).
    public static func facts(_ input: Input, days: [String], clock: DayClock) -> [String: [ExchangeFact]] {
        guard input.settings.thaliaDeliver else { return [:] }
        let wanted = Set(days)
        let habits = HabitCatalog.active(settings: input.settings, routines: input.routines)
        let byID = Dictionary(habits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // All nights, also those before the covered days: debt and spread look back. A sleep that ended between
        // 12:00 and 18:00 is a nap, not a night: no facts (`NightFlow.nights` already keeps naps out – this only
        // guards against a merge that picked up such an end).
        let nights = NightFlow.nights(input.nights, clock: clock).filter { _, night in
            night.sleepEnd.map { clock.wakeDay(forNightEndingAt: $0) != nil } ?? true
        }
        var result: [String: [ExchangeFact]] = [:]

        for (day, night) in nights where wanted.contains(day) {
            var facts = nightFacts(night, day: day, clock: clock)
            facts += extraFacts(night, day: day, nights: nights, settings: input.settings, extras: input.extras,
                                clock: clock)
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

        // Program days done: in the file of their calendar day.
        if input.extras.contains(.programDays) {
            for (day, facts) in programFacts(input.programs) where wanted.contains(day) {
                result[day, default: []] += facts
            }
        }
        return result.mapValues(sorted)
    }

    // MARK: Nights

    /// Serena's nights by wake day, as the exchange counts them – the diary's rule, `NightFlow.nights`.
    public static func nights(_ logs: [NightLog], clock: DayClock) -> [String: NightLog] {
        NightFlow.nights(logs, clock: clock)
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

    // MARK: Extras

    /// The extra values of the night of `day` – each only when known, never estimated. `nights`: all of
    /// Serena's nights by wake day (debt and spread look back).
    static func extraFacts(_ night: NightLog, day: String, nights: [String: NightLog], settings: SerenaSettings,
                           extras: Extras, clock: DayClock) -> [ExchangeFact] {
        var facts: [ExchangeFact] = []
        let end = night.sleepEnd
        if extras.contains(.sleepLatency), let minutes = latencyMinutes(night), let asleep = night.asleepAt {
            facts.append(value("sleep_latency_min", day: day, value: Double(minutes), unit: "min", at: asleep, clock: clock))
        }
        if extras.contains(.awake), let minutes = awakeMinutes(night) {
            facts.append(value("awake_min", day: day, value: Double(minutes), unit: "min", at: end, clock: clock))
        }
        if extras.contains(.morningEnergy), let energy = energyValue(night) {
            facts.append(value("morning_energy", day: day, value: Double(energy), unit: nil, at: end, clock: clock))
        }
        if extras.contains(.sleepDebt), let hours = debtHours(day: day, nights: nights, goalMinutes: settings.sleepGoalMinutes) {
            facts.append(value("sleep_debt_h", day: day, value: hours, unit: "h", at: end, clock: clock))
        }
        if extras.contains(.bedtimeSpread), let spread = bedtimeSpread(day: day, nights: nights, clock: clock) {
            facts.append(value("bedtime_spread_min", day: day, value: Double(spread), unit: "min", at: night.sleepStart,
                               clock: clock))
        }
        return facts
    }

    /// `sleep_latency_min`: going to bed → falling asleep, whole minutes. Only when both are known, in that
    /// order, and before the end of the night (a night in parts: its first part).
    public static func latencyMinutes(_ night: NightLog) -> Int? {
        guard let inBed = night.inBedAt, let asleep = night.asleepAt, asleep >= inBed else { return nil }
        if let end = night.sleepEnd, asleep >= end { return nil }
        return Int((asleep.timeIntervalSince(inBed) / 60).rounded())
    }

    /// `awake_min`: the time awake Serena knows – the breaks between the parts of the night plus the typed
    /// time awake – in whole minutes. Only once the night is over and when something is known (a night in
    /// parts, or typed time awake – a typed 0 counts). Asleep plus awake is the night from start to end.
    public static func awakeMinutes(_ night: NightLog) -> Int? {
        guard night.sleepEnd != nil else { return nil }
        let parts = night.parts.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        guard parts.count > 1 || night.awakeMinutes != nil else { return nil }
        let breaks = zip(parts, parts.dropFirst()).map { max(0, $1.start.timeIntervalSince($0.end)) }.reduce(0, +)
        return Int((breaks / 60 + max(0, night.awakeMinutes ?? 0)).rounded())
    }

    /// `morning_energy`: the check-in's energy (1 = erschöpft … 5 = voller Energie), clamped to 1–5; nil when
    /// not rated.
    public static func energyValue(_ night: NightLog) -> Int? {
        guard let energy = night.energy, energy > 0 else { return nil }
        return min(5, max(1, energy))
    }

    /// `sleep_debt_h` after the night of `day`, in hours with one decimal: Serena's sleep debt (`SleepDebt`,
    /// 14 nights, the newest weighing most) from the diary alone, against the sleep goal – no naps, nothing
    /// from Apple Health. Only when the night of `day` has hours and at least `debtMinimumNights` of the 14 do.
    public static func debtHours(day: String, nights: [String: NightLog], goalMinutes: Int) -> Double? {
        guard nights[day]?.sleepMinutes != nil else { return nil }
        let totals = (0..<SleepDebt.windowNights).compactMap { age -> SleepTotal? in
            guard let wakeDay = BinisoftExchange.day(day, adding: -age),
                  let minutes = nights[wakeDay]?.sleepMinutes else { return nil }
            return SleepTotal(wakeDay: wakeDay, asleepMinutes: minutes)
        }
        guard totals.count >= debtMinimumNights else { return nil }
        let debt = SleepDebt.compute(totals, needMinutes: Double(goalMinutes), through: day)
        return (debt.minutes / 60 * 10).rounded() / 10
    }

    /// `bedtime_spread_min` for `day`: the standard deviation (whole minutes) of the bedtimes (`bedtime`'s
    /// values) of the last `spreadWindowNights` nights up to this one, around their mean across midnight
    /// (`ClockMinutes.spread`). Only when the night of `day` has a bedtime and at least `spreadMinimumNights` do.
    public static func bedtimeSpread(day: String, nights: [String: NightLog], clock: DayClock) -> Int? {
        guard nights[day]?.sleepStart != nil else { return nil }
        let bedtimes = (0..<spreadWindowNights).compactMap { age -> Int? in
            guard let wakeDay = BinisoftExchange.day(day, adding: -age),
                  let start = nights[wakeDay]?.sleepStart else { return nil }
            return clock.minutesAfterMidnight(start)
        }
        guard bedtimes.count >= spreadMinimumNights, let spread = ClockMinutes.spread(bedtimes) else { return nil }
        return Int(spread.rounded())
    }

    // MARK: Programs

    /// `program-<uuid>` – the synced record's id, lowercased (like `routine-<uuid>`).
    public static func programRef(_ id: UUID) -> String { "program-" + id.uuidString.lowercased() }

    /// One record per program key, as on every device: the newest change, equal dates by the smaller id.
    /// Records without a key are left out.
    public static func deduplicated(_ programs: [ProgramInput]) -> [ProgramInput] {
        Dictionary(grouping: programs.filter { !$0.program.key.isEmpty }, by: \.program.key).values.compactMap { copies in
            copies.min { $0.modifiedAt != $1.modifiedAt ? $0.modifiedAt > $1.modifiedAt : $0.id.uuidString < $1.id.uuidString }
        }.sorted { $0.program.key < $1.program.key }
    }

    /// The programs that count: one per key, started (a real start day).
    static func started(_ programs: [ProgramInput]) -> [ProgramInput] {
        deduplicated(programs).filter { $0.program.startDay.map(BinisoftExchange.isDay) ?? false }
    }

    /// A program's name for Thalia (its key when it has none).
    static func programTitle(_ program: SleepProgram) -> String {
        program.title.isEmpty ? program.key : program.title
    }

    /// `habit.done` for every program day done, by calendar day: the day has tasks and all are ticked (as the
    /// Library's "Tag erledigt"). `ref` `program-<uuid>`, `refTitle` the program's name, `title` "Tag 3 von 7",
    /// no `at` – Serena doesn't store when a task was ticked. Stopped or restarted: the earlier days are gone.
    public static func programFacts(_ programs: [ProgramInput]) -> [String: [ExchangeFact]] {
        var result: [String: [ExchangeFact]] = [:]
        for input in started(programs) {
            let program = input.program
            guard let start = program.startDay else { continue }
            let ref = programRef(input.id)
            for number in Set(program.days.map(\.day)).sorted() where number >= 1 && number <= program.length {
                guard !program.tasks(day: number).isEmpty, program.isDayComplete(number, completed: input.done),
                      let day = BinisoftExchange.day(start, adding: number - 1) else { continue }
                result[day, default: []].append(
                    ExchangeFact(id: "\(ref)-\(day)", kind: ExchangeKind.habitDone.rawValue, ref: ref,
                                 refTitle: programTitle(program), title: "Tag \(number) von \(program.length)", origin: .app))
            }
        }
        return result
    }

    // MARK: Facts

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

    /// `source.json` refs: every habit that is on, also those never met yet, and every started program (value
    /// facts need none). Sorted by id.
    public static func refs(settings: SerenaSettings, routines: [CustomRoutine],
                            programs: [ProgramInput] = []) -> [ExchangeRef] {
        guard settings.thaliaDeliver else { return [] }
        let habits = HabitCatalog.active(settings: settings, routines: routines)
            .map { ExchangeRef(id: $0.id, title: $0.germanTitle, kind: "habit") }
        let programRefs = started(programs)
            .map { ExchangeRef(id: programRef($0.id), title: programTitle($0.program), kind: "habit") }
        return (habits + programRefs).sorted { $0.id < $1.id }
    }
}
