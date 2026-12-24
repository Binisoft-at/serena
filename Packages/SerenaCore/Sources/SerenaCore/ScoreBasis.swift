import Foundation

/// What the watch needs to score a night with no iPhone around: the parts of `SleepScore.compute` that depend on
/// the history of the nights before, as the iPhone computed them for that night ahead of time.
///
/// Every history-dependent input of the score of wake day W is known the evening before: the need
/// (`DayAnalysis.run` step 5 runs `SleepNeed.forNight` for tonight with the same inputs step 3 uses for W the
/// next morning: the nights before W, the day's strain and naps) and the regular midpoint and wake-up (the 14
/// days before W). The rest comes from the night itself and the settings the watch has (target bedtime, age).
/// So the iPhone sends this small value with its brief (`SerenaBrief.scoreBasis`) and the watch runs
/// `WatchScore` on its own Health night – the same number as the iPhone's, contributors included, as long as
/// the day's strain was complete when the basis was made (`ScoreBasisTests`).
///
/// Derived from Apple Health: it travels only over WatchConnectivity and stays in device-only UserDefaults on
/// the watch – never in iCloud, KVS or the App Group file.
public struct ScoreBasis: Codable, Equatable, Sendable {
    /// The night it is for (its wake-up day).
    public var wakeDay: String
    /// The night's sleep need (`SleepNeed.totalMinutes`: base + strain + debt payback − naps).
    public var needMinutes: Int
    /// The usual sleep midpoint of the 14 days before (`SleepScore.regularMidpoint`); nil in the first nights.
    public var regularMidpoint: Int?
    /// The usual final wake-up of the 14 days before (`SleepScore.regularClockTime`); nil in the first nights.
    public var regularWake: Int?
    /// When the iPhone made it (a later one for the same night replaces an earlier one).
    public var madeAt: Date

    /// A basis for an earlier night still serves this many days later (approximately: the need and the regular
    /// times move a little from night to night); older ones don't.
    public static let reachDays = 3
    /// The watch keeps the bases of this many wake days: after 05:00 the iPhone's brief already carries the next
    /// night's, while this morning's is still needed.
    public static let cacheLimit = 3

    public init(wakeDay: String, needMinutes: Int, regularMidpoint: Int? = nil, regularWake: Int? = nil,
                madeAt: Date = Date()) {
        self.wakeDay = wakeDay
        self.needMinutes = needMinutes
        self.regularMidpoint = regularMidpoint
        self.regularWake = regularWake
        self.madeAt = madeAt
    }

    private enum CodingKeys: String, CodingKey {
        case wakeDay, needMinutes, regularMidpoint, regularWake, madeAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wakeDay = try c.decode(String.self, forKey: .wakeDay)
        needMinutes = try c.decode(Int.self, forKey: .needMinutes)
        regularMidpoint = try? c.decodeIfPresent(Int.self, forKey: .regularMidpoint)
        regularWake = try? c.decodeIfPresent(Int.self, forKey: .regularWake)
        madeAt = (try? c.decodeIfPresent(Date.self, forKey: .madeAt)) ?? Date(timeIntervalSince1970: 0)
    }

    /// The basis for tonight's night (`SleepAnalysis.tonight`): its need, and the regular times from every
    /// analysed night (the same days `DayAnalysis.run` takes them from, since it analyses each one).
    public static func make(analysis: SleepAnalysis, clock: DayClock, now: Date) -> ScoreBasis {
        let wakeDay = analysis.tonight.wakeDay
        let metrics = analysis.nights.compactMapValues(\.metrics)
        let midpoints = metrics.mapValues { SleepScore.midpointMinutes($0, clock: clock) }
        let wakes = metrics.mapValues { clock.minutesAfterMidnight($0.finalWake) }
        return ScoreBasis(wakeDay: wakeDay, needMinutes: analysis.tonight.need.totalMinutes,
                          regularMidpoint: SleepScore.regularMidpoint(midpoints: midpoints, before: wakeDay),
                          regularWake: SleepScore.regularClockTime(wakes, before: wakeDay), madeAt: now)
    }

    /// Whether this basis may score the night of `day`: its own night, or a later one within `reachDays`. Never
    /// an earlier night (the basis already counts it as history).
    public func serves(_ day: String) -> Bool {
        guard let night = BinisoftExchange.civilDays(day), let own = BinisoftExchange.civilDays(wakeDay) else {
            return false
        }
        return (0...Self.reachDays).contains(night - own)
    }

    /// Made for exactly the night of `day` – the watch's score then equals the iPhone's; otherwise approximate.
    public func isExact(for day: String) -> Bool { wakeDay == day }

    /// The basis to score the night of `day` with: its own, else the newest one within `reachDays` before it;
    /// nil when there is none (the face then waits: `BriefFace.pending`).
    public static func best(for day: String, in bases: [ScoreBasis]) -> ScoreBasis? {
        bases.filter { $0.serves(day) }.max { ($0.wakeDay, $0.madeAt) < ($1.wakeDay, $1.madeAt) }
    }

    /// The watch's cache after `new` arrived: one basis per wake day (the latest made), the newest
    /// `cacheLimit` days, newest first.
    public static func keeping(_ bases: [ScoreBasis], adding new: ScoreBasis? = nil) -> [ScoreBasis] {
        var byDay: [String: ScoreBasis] = [:]
        for basis in bases + [new].compactMap({ $0 }) where BinisoftExchange.isDay(basis.wakeDay) {
            if let kept = byDay[basis.wakeDay], kept.madeAt > basis.madeAt { continue }
            byDay[basis.wakeDay] = basis
        }
        return Array(byDay.values.sorted { $0.wakeDay > $1.wakeDay }.prefix(cacheLimit))
    }

    /// JSON of a cache (`keeping`), for device-only UserDefaults on the watch.
    public static func encoded(_ bases: [ScoreBasis]) -> Data? {
        try? JSONEncoder().encode(bases)
    }

    /// A cache back from `encoded`; anything unreadable is an empty cache.
    public static func decodedList(_ data: Data?) -> [ScoreBasis] {
        guard let data, let bases = try? JSONDecoder().decode([ScoreBasis].self, from: data) else { return [] }
        return bases
    }
}

/// The watch's own score of a night: the night it read from its own Apple Health store (or its diary night)
/// with the iPhone's `ScoreBasis` – the same steps as `DayAnalysis.run` takes for one day (metrics with the
/// diary's lights-out, the diary fallback, `SleepScore.compute`), so the result equals the iPhone's
/// `SerenaBrief.lastNight` for that night, apart from `device` (`.watch`) and `headline` (nil: the watch
/// shows `whyLine`); with a basis of an earlier night it is `isApproximate`. Pure; the watch app decides when to
/// read Health and how to merge (`SerenaBrief.merged`).
public enum WatchScore {
    /// The night of `night` (or `log`, for a diary-only night), scored with `basis`; nil without a night that has
    /// metrics, without a basis or with one that doesn't serve the night (`ScoreBasis.serves`).
    /// - Parameters:
    ///   - night: the watch's Health night for the wake day (`HealthDayRecord.night`), nil when Health has none.
    ///   - log: the diary night of the same wake day (`NightFlow.byWakeDay`); a log of another day is ignored.
    ///     A diary-only night counts only once it has ended (`wokeAt`), as on the iPhone.
    ///   - now: the moment of the computation (the age from the birth year, as `AnalysisInput.age`).
    public static func lastNight(night: HealthNight?, log: NightLog?, basis: ScoreBasis?, settings: SerenaSettings,
                                 clock: DayClock, now: Date) -> SerenaBrief.LastNight? {
        guard let wakeDay = night?.wakeDay ?? log?.wakeDay else { return nil }
        let log = log?.wakeDay == wakeDay ? log : nil
        guard let basis, basis.serves(wakeDay) else { return nil }
        // Step 1 of `DayAnalysis.run`: Health first (with the diary's lights-out), else the ended diary night.
        var entry = night.flatMap { DayAnalysis.metrics(for: $0, log: log) }
        if entry == nil, let log, log.wokeAt != nil, let metrics = SleepScore.metrics(from: log), metrics.asleepMinutes > 0 {
            entry = (metrics, true)
        }
        guard let entry else { return nil }
        // Step 3, with the history-dependent inputs from the basis.
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        let age = AnalysisInput(settings: settings, clock: clock, now: now).age
        let score = SleepScore.compute(metrics: entry.metrics, needMinutes: Double(basis.needMinutes),
                                       regularMidpoint: basis.regularMidpoint, regularWake: basis.regularWake,
                                       targetBedtime: plan.bedtime, age: age, clock: clock)
        let analysed = NightAnalysis(wakeDay: wakeDay, night: night, diaryID: log?.id, metrics: entry.metrics,
                                     score: score, usesDiaryTimes: entry.usesDiary)
        var result = SerenaBrief.LastNight(analysed, headline: nil, device: .watch)
        // A basis of an earlier night gives a number close to the iPhone's, not exactly it: flagged (critique §1).
        if !basis.isExact(for: wakeDay) { result?.isApproximate = true }
        return result
    }

    /// The night of `wakeDay` from the watch's reads: its Health record of that day, its diary (merged per wake
    /// day, as `DayAnalysis.run` does) and its cache of bases (`ScoreBasis.best`). What the watch's engine calls,
    /// normally with `wakeDay` = today.
    public static func lastNight(wakeDay: String, records: [HealthDayRecord], logs: [NightLog], bases: [ScoreBasis],
                                 settings: SerenaSettings, clock: DayClock, now: Date) -> SerenaBrief.LastNight? {
        let night = records.compactMap(\.night).first { $0.wakeDay == wakeDay }
        let log = NightFlow.byWakeDay(logs)[wakeDay]
        guard night != nil || log != nil else { return nil }
        return lastNight(night: night, log: log, basis: ScoreBasis.best(for: wakeDay, in: bases), settings: settings,
                         clock: clock, now: now)
    }
}

/// When the watch reads Health again in the background while this morning's score is still missing.
///
/// Attempts follow the morning's anchor – the wake sign (alarm stopped, "Ich bin wach") or else the planned wake
/// time – at +10, 25, 45, 75, 120, 180, 240 and 300 minutes: at most 3 in any hour, under watchOS's budget of
/// about 4 background tasks an hour (shared with HealthKit deliveries). Every attempt is at least 5 minutes
/// ahead. With today's score, or once the window is over, the next one is tomorrow's anchor + 10 minutes.
/// Only one refresh is scheduled at a time (a new one replaces it), so the engine asks again after each run.
public enum WatchScoreSchedule {
    /// Minutes after the anchor.
    public static let offsets = [10, 25, 45, 75, 120, 180, 240, 300]
    /// Never sooner than this from now.
    public static let minimumLead: TimeInterval = 5 * 60
    /// The anchor without a plan: 07:00.
    public static let defaultWakeMinutes = 7 * 60

    /// The next background refresh.
    /// - Parameters:
    ///   - todayHasScore: this morning's night is scored from Health (nothing left to wait for).
    ///   - anchor: today's anchor (`anchor(wakeDay:…)` for today); nil → 07:00.
    ///   - tomorrowAnchor: tomorrow's anchor (the plan's wake time); nil → 07:00.
    public static func nextRefresh(now: Date, todayHasScore: Bool, anchor: Date?, tomorrowAnchor: Date?,
                                   clock: DayClock) -> Date {
        let earliest = now.addingTimeInterval(minimumLead)
        let today = clock.day(now)
        if !todayHasScore, let start = anchor ?? clock.date(day: today, minutes: defaultWakeMinutes) {
            let next = offsets.map { start.addingTimeInterval(Double($0) * 60) }.first { $0 >= earliest }
            if let next { return next }
        }
        let tomorrow = tomorrowAnchor ?? clock.date(day: clock.day(today, adding: 1), minutes: defaultWakeMinutes)
        guard let first = tomorrow?.addingTimeInterval(Double(offsets[0]) * 60) else {
            return now.addingTimeInterval(24 * 3600)
        }
        return max(first, earliest)
    }

    /// The anchor of the night of `wakeDay`: its diary wake-up (the alarm stopped on either device, "Ich bin
    /// wach") or else the planned wake time.
    public static func anchor(wakeDay: String, logs: [NightLog], settings: SerenaSettings, clock: DayClock) -> Date? {
        NightFlow.byWakeDay(logs)[wakeDay]?.wokeAt ?? settings.plan(wakeDay: wakeDay, clock: clock).wakeDate(clock: clock)
    }
}

extension SerenaBrief {
    /// The night of `day` is scored and there is nothing left to wait for – `todayHasScore` of
    /// `WatchScoreSchedule.nextRefresh`: a night from Apple Health, or any night when Health isn't the usual
    /// source (its night won't come).
    public func hasSettledNight(on day: String) -> Bool {
        guard let night = lastNight, night.wakeDay == day, night.score != nil else { return false }
        return night.basis == .health || healthIsUsual != true
    }
}
