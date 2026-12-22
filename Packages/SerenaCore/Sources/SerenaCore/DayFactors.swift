import Foundation

/// One calendar day's context as plain values – what happened during the day that may shape the night
/// after it. The app fills it from Apple Health (caffeine, workouts, steps, daylight, mindful minutes)
/// and from Serena's diary (tags). Everything is optional: nil means "unknown", 0 means "none".
///
/// Alignment: the factors of day D belong to the night that **ends** on D+1 (its wake day). Caffeine at
/// 15:00 on Saturday, a run on Saturday evening and Saturday's daylight all act on the Saturday-to-Sunday
/// night. The diary keeps tags on the night (wake day D+1), so `tags` here are that night's tags –
/// `DayFactors.withDiaryTags` does the shift so the app doesn't have to.
public struct DayFactors: Codable, Equatable, Sendable, Identifiable {
    /// The calendar day these factors happened on ("2026-11-21").
    public var day: String
    /// Total caffeine (mg).
    public var caffeineMg: Double?
    /// The last caffeine of the day (for "late caffeine").
    public var lastCaffeineAt: Date?
    /// Standard drinks of alcohol (Apple Health "number of alcoholic beverages").
    public var alcoholDrinks: Double?
    /// Exercise minutes (Apple's exercise ring).
    public var exerciseMinutes: Double?
    /// Active energy (kcal).
    public var activeEnergyKcal: Double?
    /// When the day's last workout ended (for "late workout").
    public var lastWorkoutEnd: Date?
    public var steps: Double?
    /// Time in daylight (minutes, Apple Watch).
    public var daylightMinutes: Double?
    /// Mindful minutes (meditation, breathing).
    public var mindfulMinutes: Double?
    /// Daytime naps (minutes asleep, `Nap.asleepMinutes` of the day).
    public var napMinutes: Double?
    /// Diary tags (`NightTag` ids) of the night after this day.
    public var tags: [String]

    public var id: String { day }

    public init(day: String, caffeineMg: Double? = nil, lastCaffeineAt: Date? = nil, alcoholDrinks: Double? = nil,
                exerciseMinutes: Double? = nil, activeEnergyKcal: Double? = nil, lastWorkoutEnd: Date? = nil,
                steps: Double? = nil, daylightMinutes: Double? = nil, mindfulMinutes: Double? = nil,
                napMinutes: Double? = nil, tags: [String] = []) {
        self.day = day
        self.caffeineMg = caffeineMg
        self.lastCaffeineAt = lastCaffeineAt
        self.alcoholDrinks = alcoholDrinks
        self.exerciseMinutes = exerciseMinutes
        self.activeEnergyKcal = activeEnergyKcal
        self.lastWorkoutEnd = lastWorkoutEnd
        self.steps = steps
        self.daylightMinutes = daylightMinutes
        self.mindfulMinutes = mindfulMinutes
        self.napMinutes = napMinutes
        self.tags = tags
    }

    // MARK: Derived

    /// A workout that ends less than this long before the usual bedtime counts as late. Stutz et al. 2019
    /// (meta-analysis, Sports Med) found evening exercise harmless overall, but vigorous exercise ending
    /// within about an hour of bed delayed sleep onset; 3 h is a margin that also covers the heart rate
    /// staying up after hard sessions.
    public static let lateWorkoutHours: Double = 3
    /// Caffeine less than this long before the usual bedtime counts as late. Drake et al. 2013: 400 mg
    /// taken even 6 h before bed cut total sleep by more than an hour; with a half-life of about 5 h,
    /// 8 h keeps the margin.
    public static let lateCaffeineHours: Double = 8

    /// Ended a workout less than 3 h before `bedtime` (minutes after midnight, the evening of this day),
    /// or the diary says "Hard workout in the evening".
    public func lateWorkout(bedtime: Int, clock: DayClock) -> Bool {
        if tags.contains("late_workout") { return true }
        guard let end = lastWorkoutEnd, let bed = bedtimeDate(bedtime, clock: clock) else { return false }
        return end >= bed.addingTimeInterval(-Self.lateWorkoutHours * 3600)
    }

    /// Caffeine less than 8 h before `bedtime`, or the diary says "Caffeine after 2 pm".
    public func lateCaffeine(bedtime: Int, clock: DayClock) -> Bool {
        if tags.contains("caffeine_late") { return true }
        guard let last = lastCaffeineAt, (value(.caffeineMg) ?? 1) > 0, let bed = bedtimeDate(bedtime, clock: clock) else {
            return false
        }
        return last >= bed.addingTimeInterval(-Self.lateCaffeineHours * 3600)
    }

    /// At least one drink logged, or the "Alcohol" tag.
    public var hadAlcohol: Bool { (value(.alcoholDrinks) ?? 0) >= 1 || tags.contains("alcohol") }

    /// A daytime nap of at least 10 minutes, or the "Napped during the day" tag.
    public var napped: Bool { (value(.napMinutes) ?? 0) >= 10 || tags.contains("nap") }

    /// Some mindful minutes, or the "Meditated / breathing" tag.
    public var meditated: Bool { (value(.mindfulMinutes) ?? 0) >= 1 || tags.contains("meditated") }

    /// Any workout or exercise minutes today.
    public var workedOut: Bool { lastWorkoutEnd != nil || (value(.exerciseMinutes) ?? 0) >= 10 }

    /// The value of a measured quantity (nil = unknown; NaN, infinite and negative amounts count as unknown).
    public func value(_ quantity: FactorQuantity) -> Double? {
        let raw: Double? = switch quantity {
        case .caffeineMg: caffeineMg
        case .alcoholDrinks: alcoholDrinks
        case .exerciseMinutes: exerciseMinutes
        case .activeEnergyKcal: activeEnergyKcal
        case .steps: steps
        case .daylightMinutes: daylightMinutes
        case .mindfulMinutes: mindfulMinutes
        case .napMinutes: napMinutes
        }
        return raw.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    /// A derived yes/no factor; `bedtime` is the usual bedtime of the night after this day.
    public func flag(_ flag: FactorFlag, bedtime: Int, clock: DayClock) -> Bool {
        switch flag {
        case .lateWorkout: lateWorkout(bedtime: bedtime, clock: clock)
        case .lateCaffeine: lateCaffeine(bedtime: bedtime, clock: clock)
        case .alcohol: hadAlcohol
        case .nap: napped
        case .meditation: meditated
        case .workout: workedOut
        }
    }

    /// Bedtime (minutes after midnight) on the evening of this day – after midnight means the next day.
    func bedtimeDate(_ bedtime: Int, clock: DayClock) -> Date? {
        let plan = NightPlan(wakeDay: clock.day(day, adding: 1), wake: 0, bedtime: bedtime, alarmOn: false, smartWindow: 0)
        return plan.bedtimeDate(clock: clock)
    }

    // MARK: Diary

    /// The wake day of the night these factors act on (D → D+1).
    public static func wakeDay(forFactorDay day: String, clock: DayClock) -> String { clock.day(day, adding: 1) }

    /// The factor day whose context acts on the night of `wakeDay` (D+1 → D).
    public static func factorDay(forWakeDay wakeDay: String, clock: DayClock) -> String { clock.day(wakeDay, adding: -1) }

    /// Fills `tags` from the diary: day D gets the tags of the night that ends on D+1 (copies merged).
    /// Days that only have diary tags get an entry of their own. Result sorted by day. Nights without a
    /// valid wake day are skipped.
    public static func withDiaryTags(_ factors: [DayFactors], nights: [NightLog], clock: DayClock) -> [DayFactors] {
        var byDay = Dictionary(factors.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        for (wakeDay, night) in NightFlow.byWakeDay(nights) where !night.tags.isEmpty && BinisoftExchange.isDay(wakeDay) {
            let day = factorDay(forWakeDay: wakeDay, clock: clock)
            var entry = byDay[day] ?? DayFactors(day: day)
            entry.tags = Array(Set(entry.tags).union(night.tags)).sorted()
            byDay[day] = entry
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    // MARK: Codable (lenient: a missing or broken field stays nil)

    private enum CodingKeys: String, CodingKey {
        case day, caffeineMg, lastCaffeineAt, alcoholDrinks, exerciseMinutes, activeEnergyKcal, lastWorkoutEnd, steps,
             daylightMinutes, mindfulMinutes, napMinutes, tags
    }

    /// An amount written as text: "120.5" and "120,5" (decimal comma); "10,000", "10.000", "10 000" and
    /// "1,234,567" (grouped thousands: digit groups of three after a first group of one to three digits
    /// that isn't "0"); "1,234.5" and "1.234,5" (the last separator is the decimal one); "1.5e1". NaN,
    /// infinite and negative amounts read as unknown.
    static func amount(_ text: String) -> Double? {
        var t = String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
        let isSeparator: (Character) -> Bool = { $0 == "," || $0 == "." }
        let kinds = Set(t.filter(isSeparator))
        if kinds.count == 2, let last = t.lastIndex(where: isSeparator) {
            let decimal = t[last]
            t.removeAll { isSeparator($0) && $0 != decimal }
            t = t.replacingOccurrences(of: String(decimal), with: ".")
        } else if let separator = kinds.first {
            let pieces = t.split(separator: separator, omittingEmptySubsequences: false)
            let digits: (Substring) -> Bool = { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
            let grouped = pieces.allSatisfy(digits) && pieces[0].count <= 3 && pieces[0] != "0"
                && pieces.dropFirst().allSatisfy { $0.count == 3 }
            t = grouped ? pieces.joined() : t.replacingOccurrences(of: String(separator), with: ".")
        }
        guard let value = Double(t), value.isFinite, value >= 0 else { return nil }
        return value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? {
            if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return value.isFinite && value >= 0 ? value : nil }
            if let text = try? c.decodeIfPresent(String.self, forKey: key) { return Self.amount(text) }
            return nil
        }
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
        caffeineMg = number(.caffeineMg)
        lastCaffeineAt = (try? c.decodeIfPresent(Date.self, forKey: .lastCaffeineAt)) ?? nil
        alcoholDrinks = number(.alcoholDrinks)
        exerciseMinutes = number(.exerciseMinutes)
        activeEnergyKcal = number(.activeEnergyKcal)
        lastWorkoutEnd = (try? c.decodeIfPresent(Date.self, forKey: .lastWorkoutEnd)) ?? nil
        steps = number(.steps)
        daylightMinutes = number(.daylightMinutes)
        mindfulMinutes = number(.mindfulMinutes)
        napMinutes = number(.napMinutes)
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
    }
}

/// A measured day quantity that insights can split ("more than 100 mg caffeine").
public enum FactorQuantity: String, Codable, CaseIterable, Sendable, Identifiable {
    case caffeineMg, alcoholDrinks, exerciseMinutes, activeEnergyKcal, steps, daylightMinutes, mindfulMinutes, napMinutes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .caffeineMg: "Caffeine"
        case .alcoholDrinks: "Alcohol"
        case .exerciseMinutes: "Exercise"
        case .activeEnergyKcal: "Active energy"
        case .steps: "Steps"
        case .daylightMinutes: "Time in daylight"
        case .mindfulMinutes: "Mindful minutes"
        case .napMinutes: "Naps"
        }
    }

    /// "120 mg", "10,000 steps", "30 min".
    public func formatted(_ value: Double) -> String {
        switch self {
        case .caffeineMg: "\(InsightText.number(value)) mg"
        case .alcoholDrinks:
            InsightText.number(value, decimals: 1) == "1" ? "1 drink" : "\(InsightText.number(value, decimals: 1)) drinks"
        case .exerciseMinutes, .daylightMinutes, .mindfulMinutes, .napMinutes: "\(InsightText.number(value)) min"
        case .activeEnergyKcal: "\(InsightText.number(value)) kcal"
        case .steps: "\(InsightText.number(value)) steps"
        }
    }

    /// What follows an amount in a sentence: "30 min" + " in daylight".
    var noun: String {
        switch self {
        case .caffeineMg: " of caffeine"
        case .exerciseMinutes: " of exercise"
        case .activeEnergyKcal: " of active energy"
        case .daylightMinutes: " in daylight"
        case .mindfulMinutes: " of mindfulness"
        case .napMinutes: " of naps"
        case .alcoholDrinks, .steps: ""
        }
    }

    /// "52 min in daylight", "11,200 steps".
    func described(_ value: Double) -> String { formatted(value) + noun }
}

/// A derived yes/no factor of a day (measured or from the diary).
public enum FactorFlag: String, Codable, CaseIterable, Sendable, Identifiable {
    case lateWorkout, lateCaffeine, alcohol, nap, meditation, workout

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lateWorkout: "Late workout"
        case .lateCaffeine: "Late caffeine"
        case .alcohol: "Alcohol"
        case .nap: "Nap"
        case .meditation: "Meditation"
        case .workout: "Workout"
        }
    }

    /// Diary tags this flag already covers (insights don't show them twice).
    public var coveredTags: [String] {
        switch self {
        case .lateWorkout: ["late_workout"]
        case .lateCaffeine: ["caffeine_late"]
        case .alcohol: ["alcohol"]
        case .nap: ["nap"]
        case .meditation: ["meditated"]
        case .workout: []
        }
    }
}

/// One night's outcome as plain values (built by the app from the night analysis, vitals, scores and the
/// morning check-in). Counts for its wake day like every night in Serena.
public struct DayOutcome: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    /// Serena's sleep score 0…100.
    public var sleepScore: Double?
    /// Total sleep time (minutes).
    public var asleepMinutes: Double?
    /// Minutes from lights out to sleep.
    public var latencyMinutes: Double?
    /// Asleep / in bed, 0…1.
    public var efficiency: Double?
    /// Deep and REM sleep as a share of staged sleep, 0…1.
    public var deepShare: Double?
    public var remShare: Double?
    /// Nightly HRV (SDNN, ms).
    public var hrv: Double?
    /// Resting heart rate of the wake day (Apple's daily value), bpm.
    public var restingHR: Double?
    /// Mean heart rate while asleep, bpm – reacts to alcohol and late meals more directly than the daily
    /// resting value (Pietilä et al. 2018).
    public var sleepingHR: Double?
    /// Recovery 0…100.
    public var recovery: Double?
    /// Diary rating of the night, 1…5.
    public var quality: Int?
    /// Morning energy, 1…5.
    public var energy: Int?
    /// Sleep onset and final wake-up, minutes after midnight (0…1439; decoding wraps other values).
    public var bedtime: Int?
    public var wakeTime: Int?
    /// The night's diary tags (`NightTag` ids).
    public var tags: [String]
    /// Where the night comes from (`SleepSource.id`, "serena" for diary nights).
    public var source: String?

    public var id: String { wakeDay }

    public init(wakeDay: String, sleepScore: Double? = nil, asleepMinutes: Double? = nil, latencyMinutes: Double? = nil,
                efficiency: Double? = nil, deepShare: Double? = nil, remShare: Double? = nil, hrv: Double? = nil,
                restingHR: Double? = nil, sleepingHR: Double? = nil, recovery: Double? = nil, quality: Int? = nil,
                energy: Int? = nil, bedtime: Int? = nil, wakeTime: Int? = nil, tags: [String] = [],
                source: String? = nil) {
        self.wakeDay = wakeDay
        self.sleepScore = sleepScore
        self.asleepMinutes = asleepMinutes
        self.latencyMinutes = latencyMinutes
        self.efficiency = efficiency
        self.deepShare = deepShare
        self.remShare = remShare
        self.hrv = hrv
        self.restingHR = restingHR
        self.sleepingHR = sleepingHR
        self.recovery = recovery
        self.quality = quality
        self.energy = energy
        self.bedtime = bedtime
        self.wakeTime = wakeTime
        self.tags = tags
        self.source = source
    }

    /// From the analysis: measured figures win, the diary fills what they don't know (a night entered by
    /// hand has only its times, rating and tags).
    public init(wakeDay: String, metrics: NightMetrics?, vitals: NightVitals? = nil, diary: NightLog? = nil,
                sleepScore: Double? = nil, recovery: Double? = nil, source: String? = nil, clock: DayClock) {
        let onset = metrics?.sleepOnset ?? diary?.sleepStart
        let wake = metrics?.finalWake ?? diary?.sleepEnd
        self.init(wakeDay: wakeDay, sleepScore: sleepScore, asleepMinutes: metrics?.asleepMinutes ?? diary?.sleepMinutes,
                  latencyMinutes: metrics?.latencyMinutes, efficiency: metrics?.efficiency,
                  deepShare: metrics?.share(of: .deep), remShare: metrics?.share(of: .rem), hrv: vitals?.hrv,
                  restingHR: vitals?.restingHeartRate, sleepingHR: vitals?.heartRate, recovery: recovery, quality: diary?.qualityValue,
                  energy: diary?.energy.flatMap { $0 > 0 ? min(5, $0) : nil },
                  bedtime: onset.map(clock.minutesAfterMidnight), wakeTime: wake.map(clock.minutesAfterMidnight),
                  tags: diary?.tags ?? [], source: source ?? (metrics == nil && diary != nil ? "serena" : nil))
    }

    /// The value of a metric (nil = unknown).
    public func value(_ metric: OutcomeMetric) -> Double? { metric.value(in: self) }

    private enum CodingKeys: String, CodingKey {
        case wakeDay, sleepScore, asleepMinutes, latencyMinutes, efficiency, deepShare, remShare, hrv, restingHR, sleepingHR,
             recovery, quality, energy, bedtime, wakeTime, tags, source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? {
            guard let value = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil, value.isFinite else { return nil }
            return value
        }
        // Clamped before the conversion: Int(1e300) would trap.
        func whole(_ key: CodingKeys) -> Int? { number(key).map { Int(max(-1e9, min(1e9, $0)).rounded()) } }
        func clock(_ key: CodingKeys) -> Int? { whole(key).map { (($0 % 1440) + 1440) % 1440 } }
        wakeDay = (try? c.decodeIfPresent(String.self, forKey: .wakeDay)) ?? ""
        sleepScore = number(.sleepScore)
        asleepMinutes = number(.asleepMinutes)
        latencyMinutes = number(.latencyMinutes)
        efficiency = number(.efficiency)
        deepShare = number(.deepShare)
        remShare = number(.remShare)
        hrv = number(.hrv)
        restingHR = number(.restingHR)
        sleepingHR = number(.sleepingHR)
        recovery = number(.recovery)
        quality = whole(.quality).flatMap { $0 > 0 ? min(5, $0) : nil }
        energy = whole(.energy).flatMap { $0 > 0 ? min(5, $0) : nil }
        bedtime = clock(.bedtime)
        wakeTime = clock(.wakeTime)
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? nil
    }
}

/// The per-night figures insights and trends work with.
public enum OutcomeMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    case sleepScore, asleepMinutes, latency, efficiency, deepShare, remShare, hrv, restingHR, sleepingHR, recovery, quality,
         energy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sleepScore: "Sleep score"
        case .asleepMinutes: "Time asleep"
        case .latency: "Time to fall asleep"
        case .efficiency: "Sleep efficiency"
        case .deepShare: "Deep sleep"
        case .remShare: "REM sleep"
        case .hrv: "HRV"
        case .restingHR: "Resting heart rate"
        case .sleepingHR: "Sleeping heart rate"
        case .recovery: "Recovery"
        case .quality: "Sleep rating"
        case .energy: "Morning energy"
        }
    }

    /// The title inside a sentence: "sleep score", "HRV", "REM sleep" (abbreviations keep their case).
    public var inlineTitle: String {
        switch self {
        case .hrv, .remShare: title
        default: title.lowercased()
        }
    }

    /// Lower is better for falling asleep and the heart rates; higher for everything else.
    public var higherIsBetter: Bool { self != .latency && self != .restingHR && self != .sleepingHR }

    /// The night's value; nil when unknown or impossible (NaN, infinite, negative; HRV and heart rates
    /// must be above 0; ratings outside 1…5), so one broken sample can't poison a mean or a test.
    public func value(in outcome: DayOutcome) -> Double? {
        let raw: Double? = switch self {
        case .sleepScore: outcome.sleepScore
        case .asleepMinutes: outcome.asleepMinutes
        case .latency: outcome.latencyMinutes
        case .efficiency: outcome.efficiency
        case .deepShare: outcome.deepShare
        case .remShare: outcome.remShare
        case .hrv: outcome.hrv
        case .restingHR: outcome.restingHR
        case .sleepingHR: outcome.sleepingHR
        case .recovery: outcome.recovery
        case .quality: outcome.quality.map(Double.init)
        case .energy: outcome.energy.map(Double.init)
        }
        guard let raw, raw.isFinite, raw >= 0 else { return nil }
        switch self {
        case .hrv, .restingHR, .sleepingHR: return raw > 0 ? raw : nil
        case .quality, .energy: return (1...5).contains(raw) ? raw : nil
        default: return raw
        }
    }

    /// A value for display: "7 h 12 min", "82", "14%", "48 ms", "3.8" ("–" for NaN or infinity).
    public func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        return switch self {
        case .asleepMinutes: InsightText.duration(value)
        case .latency: "\(InsightText.whole(value)) min"
        case .sleepScore, .recovery: "\(InsightText.whole(value))"
        case .efficiency, .deepShare, .remShare: "\(InsightText.whole(value * 100))%"
        case .hrv: "\(InsightText.whole(value)) ms"
        case .restingHR, .sleepingHR: "\(InsightText.whole(value)) bpm"
        case .quality, .energy: InsightText.number(value, decimals: 1)
        }
    }

    /// HRV is log-normal (Plews et al. 2012), so its comparisons run on ln values and read as percentages.
    public var comparesLogs: Bool { self == .hrv }

    /// The smallest difference worth mentioning – below it an effect is noise for the person, however
    /// sure the statistics are. In the metric's unit (minutes, points, 0…1 shares, bpm); HRV relative
    /// (0.05 = 5%), see `comparesLogs`.
    public var minimumDifference: Double {
        switch self {
        case .sleepScore: 3
        case .asleepMinutes: 10
        case .latency: 4
        case .efficiency: 0.02
        case .deepShare, .remShare: 0.015
        case .hrv: 0.05
        case .restingHR, .sleepingHR: 1.5
        case .recovery: 4
        case .quality, .energy: 0.3
        }
    }

    /// How much an effect on this metric counts when insights are ranked: the score and sleep time are
    /// what people act on; stage shares from wrist trackers are the least reliable (de Zambotti et al. 2019).
    var weight: Double {
        switch self {
        case .sleepScore, .asleepMinutes: 1
        case .hrv, .recovery: 0.9
        case .quality, .energy: 0.8
        case .efficiency, .latency, .restingHR, .sleepingHR: 0.7
        case .deepShare, .remShare: 0.5
        }
    }
}
