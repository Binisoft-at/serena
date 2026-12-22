import Foundation

/// One night, fully analysed: Apple Health's night (device only) and/or Serena's diary night, with its
/// metrics, vitals, score, need and debt.
///
/// Stored per wake day in the device-only cache (`HealthDay`) – never synced, because it is derived from
/// Apple Health (App Store guideline 5.1.3(ii)).
public struct NightAnalysis: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    /// The night from Apple Health (stages, sources); nil for a diary-only night.
    public var night: HealthNight?
    /// The diary night's id when Serena has one for this wake day.
    public var diaryID: UUID?
    public var metrics: NightMetrics?
    public var vitals: NightVitals?
    public var score: SleepScore?
    /// The need this night was judged against (base + strain + debt payback − naps).
    public var need: SleepNeed?
    /// The sleep debt after this night (the morning's debt).
    public var debt: SleepDebt?
    /// Lights-out or out-of-bed came from the diary (Apple Watch no longer writes "in bed").
    public var usesDiaryTimes: Bool
    /// Naps of the day before (minutes asleep).
    public var napMinutes: Double

    public var id: String { wakeDay }
    public var asleepMinutes: Double? { metrics?.asleepMinutes }
    /// Where the night's figures come from, for the UI ("Apple Watch", "Sleep Cycle", "Schlaftagebuch"):
    /// `SleepSource.displayName`, so an Apple device never shows its owner's name.
    public var sourceName: String { night?.source.displayName ?? "Schlaftagebuch" }
    public var isDiaryOnly: Bool { night == nil }

    public init(wakeDay: String, night: HealthNight? = nil, diaryID: UUID? = nil, metrics: NightMetrics? = nil,
                vitals: NightVitals? = nil, score: SleepScore? = nil, need: SleepNeed? = nil, debt: SleepDebt? = nil,
                usesDiaryTimes: Bool = false, napMinutes: Double = 0) {
        self.wakeDay = wakeDay
        self.night = night
        self.diaryID = diaryID
        self.metrics = metrics
        self.vitals = vitals
        self.score = score
        self.need = need
        self.debt = debt
        self.usesDiaryTimes = usesDiaryTimes
        self.napMinutes = napMinutes
    }

    private enum CodingKeys: String, CodingKey {
        case wakeDay, night, diaryID, metrics, vitals, score, need, debt, usesDiaryTimes, napMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wakeDay = try c.decode(String.self, forKey: .wakeDay)
        night = try? c.decodeIfPresent(HealthNight.self, forKey: .night)
        diaryID = try? c.decodeIfPresent(UUID.self, forKey: .diaryID)
        metrics = try? c.decodeIfPresent(NightMetrics.self, forKey: .metrics)
        vitals = try? c.decodeIfPresent(NightVitals.self, forKey: .vitals)
        score = try? c.decodeIfPresent(SleepScore.self, forKey: .score)
        need = try? c.decodeIfPresent(SleepNeed.self, forKey: .need)
        debt = try? c.decodeIfPresent(SleepDebt.self, forKey: .debt)
        usesDiaryTimes = (try? c.decodeIfPresent(Bool.self, forKey: .usesDiaryTimes)) ?? false
        napMinutes = (try? c.decodeIfPresent(Double.self, forKey: .napMinutes)) ?? 0
    }
}

/// What the analysis needs: plain values the app read from Apple Health and Serena's store.
public struct AnalysisInput: Sendable {
    public var nights: [HealthNight]
    public var naps: [Nap]
    /// Vitals by wake day (`NightVitalsBuilder`).
    public var vitals: [String: NightVitals]
    public var strain: [DayStrain]
    /// Serena's diary nights (copies of the same night may repeat; they are merged).
    public var logs: [NightLog]
    public var settings: SerenaSettings
    public var clock: DayClock
    public var now: Date
    /// Nights for which a source wrote only "in bed" (`NightBuilder.Result.inBedOnly`).
    public var inBedOnly: [InBedOnlyNight]

    public init(nights: [HealthNight] = [], naps: [Nap] = [], vitals: [String: NightVitals] = [:],
                strain: [DayStrain] = [], logs: [NightLog] = [], settings: SerenaSettings = SerenaSettings(),
                clock: DayClock = .current, now: Date = Date(), inBedOnly: [InBedOnlyNight] = []) {
        self.nights = nights
        self.naps = naps
        self.vitals = vitals
        self.strain = strain
        self.logs = logs
        self.settings = settings
        self.clock = clock
        self.now = now
        self.inBedOnly = inBedOnly
    }

    /// Age from the birth year in the settings (for age-adjusted ranges).
    public var age: Int? {
        guard let year = settings.birthYear else { return nil }
        let current = clock.calendar.component(.year, from: now)
        let age = current - year
        return (5...110).contains(age) ? age : nil
    }
}

/// Tonight: the plan for the next wake-up and what it takes to be rested.
public struct TonightOutlook: Equatable, Sendable {
    public var wakeDay: String
    public var plan: NightPlan
    public var need: SleepNeed
    /// The debt going into tonight.
    public var debt: SleepDebt
    /// Lights out and wind-down for the planned wake time; nil without a wake time.
    public var bedtime: BedtimeRecommendation?

    public init(wakeDay: String, plan: NightPlan, need: SleepNeed, debt: SleepDebt, bedtime: BedtimeRecommendation?) {
        self.wakeDay = wakeDay
        self.plan = plan
        self.need = need
        self.debt = debt
        self.bedtime = bedtime
    }
}

/// The whole picture at one moment: every analysed night plus rhythm, tonight and today's energy.
public struct SleepAnalysis: Sendable {
    /// By wake day.
    public var nights: [String: NightAnalysis]
    /// Wake days with a night, newest first.
    public var days: [String]
    public var rhythmNights: [RhythmNight]
    public var regularity: SleepRegularity
    public var chronotype: Chronotype?
    public var tonight: TonightOutlook
    /// Today's energy curve (from last night); nil before the first night.
    public var energy: EnergyForecast?
    public var bestSchedule: BestSchedule
    public var scheduleCheck: [ScheduleCheck]
    public var typicalLatencyMinutes: Double
    /// Wake days without an analysed night (Health or diary) for which a source wrote only "in bed":
    /// shown as incomplete, never scored.
    public var inBedOnly: [String: InBedOnlyNight]

    /// The most recent analysed night (last night, usually).
    public var latest: NightAnalysis? { days.first.flatMap { nights[$0] } }

    /// The most recent in-bed-only night when it is newer than every analysed night – e.g. this morning's,
    /// when the only source wrote "in bed" and no sleep. Show it as incomplete (`InBedOnlyNight.message`),
    /// never with a score; nil otherwise. A `NightAnalysis` itself is never in-bed-only: those days are
    /// only in `inBedOnly`.
    public var latestInBedOnly: InBedOnlyNight? {
        let newest = inBedOnly.values.max { $0.wakeDay < $1.wakeDay }
        guard let newest else { return nil }
        if let latestDay = days.first, latestDay >= newest.wakeDay { return nil }
        return newest
    }

    public init(nights: [String: NightAnalysis], days: [String], rhythmNights: [RhythmNight], regularity: SleepRegularity,
                chronotype: Chronotype?, tonight: TonightOutlook, energy: EnergyForecast?, bestSchedule: BestSchedule,
                scheduleCheck: [ScheduleCheck], typicalLatencyMinutes: Double, inBedOnly: [String: InBedOnlyNight] = [:]) {
        self.nights = nights
        self.days = days
        self.rhythmNights = rhythmNights
        self.regularity = regularity
        self.chronotype = chronotype
        self.tonight = tonight
        self.energy = energy
        self.bestSchedule = bestSchedule
        self.scheduleCheck = scheduleCheck
        self.typicalLatencyMinutes = typicalLatencyMinutes
        self.inBedOnly = inBedOnly
    }
}

/// The analysis pipeline: Apple Health nights and the diary → metrics → need and debt → score,
/// then rhythm (regularity, chronotype), tonight's bedtime and today's energy.
///
/// The order matters: the score needs the night's need, and the need needs the debt of the nights before.
/// Everything is deterministic and runs off the main thread in the app.
public enum DayAnalysis {
    /// Diary times only count when they are this close to what the watch measured.
    public static let diaryTolerance: TimeInterval = 3 * 3600

    public static func run(_ input: AnalysisInput) -> SleepAnalysis {
        let clock = input.clock
        let settings = input.settings
        let logs = NightFlow.byWakeDay(input.logs)
        let health = Dictionary(input.nights.map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Metrics per wake day: Apple Health first (with the diary's lights-out), else the diary.
        var metricsByDay: [String: (metrics: NightMetrics, usesDiary: Bool)] = [:]
        for (day, night) in health {
            if let adjusted = metrics(for: night, log: logs[day]) { metricsByDay[day] = adjusted }
        }
        for (day, log) in logs where metricsByDay[day] == nil && log.wokeAt != nil {
            if let metrics = SleepScore.metrics(from: log), metrics.asleepMinutes > 0 {
                metricsByDay[day] = (metrics, true)
            }
        }

        // 2. Totals, need and debt.
        let asleep = metricsByDay.mapValues { $0.metrics.asleepMinutes }
        let totals = SleepTotal.totals(asleepMinutes: asleep, naps: input.naps, settings: settings, clock: clock)
        var napsByNight: [String: Double] = [:]
        for nap in input.naps {
            napsByNight[clock.day(nap.day, adding: 1), default: 0] += max(0, nap.asleepMinutes)
        }
        let midpoints = metricsByDay.mapValues { SleepScore.midpointMinutes($0.metrics, clock: clock) }
        let wakes = metricsByDay.mapValues { clock.minutesAfterMidnight($0.metrics.finalWake) }
        let age = input.age

        // 3. Each night.
        var nights: [String: NightAnalysis] = [:]
        for day in metricsByDay.keys.sorted() {
            guard let entry = metricsByDay[day] else { continue }
            let naps = napsByNight[day] ?? 0
            let (need, _) = SleepNeed.forNight(day, settings: settings, history: totals, strain: input.strain, napMinutes: naps)
            let debt = SleepDebt.compute(totals, needMinutes: Double(need.base.minutes), through: day)
            let plan = settings.plan(wakeDay: day, clock: clock)
            let score = SleepScore.compute(metrics: entry.metrics, needMinutes: Double(need.totalMinutes),
                                           regularMidpoint: SleepScore.regularMidpoint(midpoints: midpoints, before: day),
                                           regularWake: SleepScore.regularClockTime(wakes, before: day),
                                           targetBedtime: plan.bedtime, age: age, clock: clock)
            let vitals = input.vitals[day]
            nights[day] = NightAnalysis(wakeDay: day, night: health[day], diaryID: logs[day]?.id, metrics: entry.metrics,
                                        vitals: vitals, score: score, need: need, debt: debt,
                                        usesDiaryTimes: entry.usesDiary, napMinutes: naps)
        }
        let days = nights.keys.sorted(by: >)

        // 4. Rhythm.
        let today = clock.day(input.now)
        let rhythm = RhythmNight.combined(health: input.nights, logs: Array(logs.values))
        let lastDay = days.first ?? today
        let regularity = SleepRegularity.analyze(nights: rhythm, naps: input.naps, endingOn: lastDay, days: 14, clock: clock)
        let chronotype = Chronotype.estimate(nights: rhythm, settings: settings, endingOn: lastDay, clock: clock)
        let latency = BedtimeAdvisor.typicalLatency(rhythm)

        // 5. Tonight.
        let tonightDay = tonightWakeDay(now: input.now, logs: Array(logs.values), clock: clock)
        let napsToday = napsByNight[tonightDay] ?? 0
        let (tonightNeed, tonightDebt) = SleepNeed.forNight(tonightDay, settings: settings, history: totals,
                                                           strain: input.strain, napMinutes: napsToday)
        let tonightPlan = settings.plan(wakeDay: tonightDay, clock: clock)
        let bedtime = BedtimeAdvisor.recommend(plan: tonightPlan, needMinutes: Double(tonightNeed.totalMinutes),
                                               latencyMinutes: latency, settings: settings, clock: clock)
        let tonight = TonightOutlook(wakeDay: tonightDay, plan: tonightPlan, need: tonightNeed, debt: tonightDebt,
                                     bedtime: bedtime)

        // 6. Today's energy, from last night.
        var energy: EnergyForecast?
        if let lastNight = rhythm.first(where: { $0.wakeDay == today }) {
            let debtHours = (nights[today]?.debt?.minutes ?? 0) / 60
            energy = EnergyForecast.forecast(EnergyForecast.Inputs(lastNight: lastNight, recent: rhythm,
                                                                   debtHours: debtHours, clock: clock), clock: clock)
        }

        let baseNeed = Double(tonightNeed.base.minutes)
        let best = BedtimeAdvisor.bestSchedule(chronotype: chronotype, usual: regularity.usual, needMinutes: baseNeed,
                                               latencyMinutes: latency, settings: settings)
        let check = BedtimeAdvisor.checkSchedule(settings: settings, needMinutes: baseNeed, latencyMinutes: latency)

        let inBedOnly = Dictionary(input.inBedOnly.filter { nights[$0.wakeDay] == nil }.map { ($0.wakeDay, $0) },
                                   uniquingKeysWith: { first, _ in first })
        return SleepAnalysis(nights: nights, days: days, rhythmNights: rhythm, regularity: regularity,
                             chronotype: chronotype, tonight: tonight, energy: energy, bestSchedule: best,
                             scheduleCheck: check, typicalLatencyMinutes: latency, inBedOnly: inBedOnly)
    }

    /// The wake day "tonight" ends on: the open night's while one runs, else before 05:00 the current
    /// night's (it's still night), else tomorrow's.
    public static func tonightWakeDay(now: Date, logs: [NightLog], clock: DayClock) -> String {
        if let open = NightFlow.openNight(at: now, nights: logs) { return open.wakeDay }
        let today = clock.day(now)
        return clock.hour(now) < 5 ? today : clock.day(today, adding: 1)
    }

    /// A Health night's metrics with one in-bed window, never a mix of sources: the window a tracking
    /// source measured (`InBedOrigin.primary` or `.tracker`) comes first; else the diary's lights-out and
    /// out-of-bed when they fit (Apple Watch has not written "in bed" since watchOS 11, so latency and
    /// efficiency often need them); else an Apple device's "in bed" (the iPhone's bedtime).
    public static func metrics(for night: HealthNight, log: NightLog?) -> (metrics: NightMetrics, usesDiary: Bool)? {
        let tracked = night.inBedOrigin == .primary || night.inBedOrigin == .tracker
        var inBedStart = night.inBedStart
        var inBedEnd = night.inBedEnd
        var usesDiary = false
        if let log, let firstAsleep = night.firstAsleep, let lastAsleep = night.lastAsleep {
            if !(tracked && night.inBedStart != nil), let lightsOut = log.inBedAt ?? log.asleepAt,
               lightsOut <= firstAsleep, firstAsleep.timeIntervalSince(lightsOut) <= diaryTolerance {
                inBedStart = lightsOut
                usesDiary = true
            }
            if !(tracked && night.inBedEnd != nil), let up = log.outOfBedAt ?? log.wokeAt, up >= lastAsleep,
               up.timeIntervalSince(lastAsleep) <= diaryTolerance {
                inBedEnd = up
                usesDiary = true
            }
        }
        guard let metrics = NightMetrics(segments: night.segments, inBedStart: inBedStart, inBedEnd: inBedEnd) else {
            return nil
        }
        return (metrics, usesDiary)
    }
}
