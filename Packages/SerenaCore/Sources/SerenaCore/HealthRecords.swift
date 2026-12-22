import Foundation

/// Overnight readings for the night-detail charts, thinned out to keep the device-only cache small.
public struct NightSeries: Codable, Equatable, Sendable {
    public var heartRate: [TimedValue]
    public var hrv: [TimedValue]
    public var respiratoryRate: [TimedValue]
    public var oxygen: [TimedValue]

    public init(heartRate: [TimedValue] = [], hrv: [TimedValue] = [], respiratoryRate: [TimedValue] = [],
                oxygen: [TimedValue] = []) {
        self.heartRate = heartRate
        self.hrv = hrv
        self.respiratoryRate = respiratoryRate
        self.oxygen = oxygen
    }

    public var isEmpty: Bool { heartRate.isEmpty && hrv.isEmpty && respiratoryRate.isEmpty && oxygen.isEmpty }

    /// Keeps at most `limit` readings per series, averaging neighbours in equal time buckets.
    public static func thinned(_ values: [TimedValue], limit: Int = 120) -> [TimedValue] {
        let sorted = values.sorted { $0.start < $1.start }
        guard sorted.count > limit, limit > 0, let first = sorted.first, let last = sorted.last else { return sorted }
        let span = max(1, last.start.timeIntervalSince(first.start))
        let width = span / Double(limit)
        var buckets: [Int: [TimedValue]] = [:]
        for value in sorted {
            let index = min(limit - 1, Int(value.start.timeIntervalSince(first.start) / width))
            buckets[index, default: []].append(value)
        }
        return buckets.keys.sorted().compactMap { key in
            guard let group = buckets[key], let head = group.first, let tail = group.last else { return nil }
            let mean = group.map(\.value).reduce(0, +) / Double(group.count)
            return TimedValue(start: head.start, end: tail.end, value: mean)
        }
    }

    /// The readings that fall within the night (with a margin), thinned.
    public static func make(heartRate: [TimedValue], hrv: [TimedValue], respiratoryRate: [TimedValue],
                            oxygen: [TimedValue], from start: Date, to end: Date) -> NightSeries {
        let from = start.addingTimeInterval(-15 * 60)
        let to = end.addingTimeInterval(15 * 60)
        func inside(_ values: [TimedValue]) -> [TimedValue] { values.filter { $0.start >= from && $0.start <= to } }
        let oxygenValues = inside(oxygen).map { reading -> TimedValue in
            var value = reading
            if value.value > 1.5 { value.value /= 100 }
            return value
        }
        return NightSeries(heartRate: thinned(inside(heartRate)), hrv: thinned(inside(hrv)),
                           respiratoryRate: thinned(inside(respiratoryRate)), oxygen: thinned(oxygenValues))
    }
}

/// What Serena read from Apple Health for one wake-up day, cached on this device only (never synced –
/// App Store guideline 5.1.3(ii)). The analysis is recomputed from these records and the diary.
public struct HealthDayRecord: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    /// The main night that ended on this day (several sources merged into one).
    public var night: HealthNight?
    /// Naps of the day before (they count toward this night's total sleep).
    public var naps: [Nap]
    public var vitals: NightVitals?
    /// Training load of the day before (minutes of exercise, active energy).
    public var strain: DayStrain?
    /// Overnight readings for the charts.
    public var series: NightSeries?
    /// Exercise minutes of the day before, for the night story.
    public var exerciseMinutes: Double?
    /// What Health knows about the day before (caffeine, alcohol, training, steps, daylight, mindful
    /// minutes) – the "with / without" side of the insights.
    public var factors: DayFactors?
    /// A night for which a source wrote only "in bed" and no sleep (`NightBuilder.Result.inBedOnly`); only on
    /// days without `night`. Never scored, never copied into the diary.
    public var inBedOnly: InBedOnlyNight?
    public var updatedAt: Date

    public var id: String { wakeDay }

    public init(wakeDay: String, night: HealthNight? = nil, naps: [Nap] = [], vitals: NightVitals? = nil,
                strain: DayStrain? = nil, series: NightSeries? = nil, exerciseMinutes: Double? = nil,
                factors: DayFactors? = nil, inBedOnly: InBedOnlyNight? = nil, updatedAt: Date = Date()) {
        self.wakeDay = wakeDay
        self.night = night
        self.naps = naps
        self.vitals = vitals
        self.strain = strain
        self.series = series
        self.exerciseMinutes = exerciseMinutes
        self.factors = factors
        self.inBedOnly = inBedOnly
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case wakeDay, night, naps, vitals, strain, series, exerciseMinutes, factors, inBedOnly, updatedAt
    }

    /// Lenient: a cache written by another version decodes with what it has.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wakeDay = try c.decode(String.self, forKey: .wakeDay)
        night = try? c.decodeIfPresent(HealthNight.self, forKey: .night)
        naps = (try? c.decodeIfPresent([Nap].self, forKey: .naps)) ?? []
        vitals = try? c.decodeIfPresent(NightVitals.self, forKey: .vitals)
        strain = try? c.decodeIfPresent(DayStrain.self, forKey: .strain)
        series = try? c.decodeIfPresent(NightSeries.self, forKey: .series)
        exerciseMinutes = try? c.decodeIfPresent(Double.self, forKey: .exerciseMinutes)
        factors = try? c.decodeIfPresent(DayFactors.self, forKey: .factors)
        inBedOnly = try? c.decodeIfPresent(InBedOnlyNight.self, forKey: .inBedOnly)
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
    }

    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    public static func decoded(_ data: Data?) -> HealthDayRecord? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(HealthDayRecord.self, from: data)
    }

    /// The analysis input for a set of records plus the diary (in-bed-only nights included; the analysis
    /// keeps them only for days without a night).
    public static func input(_ records: [HealthDayRecord], logs: [NightLog], settings: SerenaSettings,
                             clock: DayClock, now: Date) -> AnalysisInput {
        var vitals: [String: NightVitals] = [:]
        for record in records { if let value = record.vitals { vitals[record.wakeDay] = value } }
        return AnalysisInput(nights: records.compactMap(\.night), naps: records.flatMap(\.naps), vitals: vitals,
                             strain: records.compactMap(\.strain), logs: logs, settings: settings, clock: clock, now: now,
                             inBedOnly: records.compactMap(\.inBedOnly))
    }
}

/// A small summary of where you stand – written to the App Group for the widgets and sent to the watch.
/// Holds no raw Health samples, only the numbers the glanceable surfaces show.
public struct SerenaBrief: Codable, Equatable, Sendable {
    public struct LastNight: Codable, Equatable, Sendable {
        public var wakeDay: String
        public var score: Int?
        public var label: String?
        public var asleepMinutes: Double
        public var headline: String?
        public var bedtime: Date?
        public var wakeTime: Date?

        public init(wakeDay: String, score: Int? = nil, label: String? = nil, asleepMinutes: Double,
                    headline: String? = nil, bedtime: Date? = nil, wakeTime: Date? = nil) {
            self.wakeDay = wakeDay
            self.score = score
            self.label = label
            self.asleepMinutes = asleepMinutes
            self.headline = headline
            self.bedtime = bedtime
            self.wakeTime = wakeTime
        }
    }

    public struct Tonight: Codable, Equatable, Sendable {
        public var wakeDay: String
        public var windDownAt: Date?
        public var lightsOutAt: Date?
        public var wakeAt: Date?
        public var alarmOn: Bool
        public var smartWindowMinutes: Int
        public var needMinutes: Int?

        public init(wakeDay: String, windDownAt: Date? = nil, lightsOutAt: Date? = nil, wakeAt: Date? = nil,
                    alarmOn: Bool, smartWindowMinutes: Int, needMinutes: Int? = nil) {
            self.wakeDay = wakeDay
            self.windDownAt = windDownAt
            self.lightsOutAt = lightsOutAt
            self.wakeAt = wakeAt
            self.alarmOn = alarmOn
            self.smartWindowMinutes = smartWindowMinutes
            self.needMinutes = needMinutes
        }
    }

    public static let fileName = "brief.json"

    public var generatedAt: Date
    public var lastNight: LastNight?
    public var debtMinutes: Double?
    public var tonight: Tonight?
    /// The diary night in progress (Going to bed tapped), if any.
    public var inBedSince: Date?

    public init(generatedAt: Date = Date(), lastNight: LastNight? = nil, debtMinutes: Double? = nil,
                tonight: Tonight? = nil, inBedSince: Date? = nil) {
        self.generatedAt = generatedAt
        self.lastNight = lastNight
        self.debtMinutes = debtMinutes
        self.tonight = tonight
        self.inBedSince = inBedSince
    }

    /// Equal apart from the time it was made – no need to rewrite the file or reload widgets.
    public func hasSameContent(as other: SerenaBrief?) -> Bool {
        guard var other else { return false }
        other.generatedAt = generatedAt
        return other == self
    }

    /// The brief from an analysis, tonight's plan and the open diary night.
    public static func make(analysis: SleepAnalysis?, story: NightStory?, settings: SerenaSettings,
                            openNight: NightLog?, clock: DayClock, now: Date = Date()) -> SerenaBrief {
        var brief = SerenaBrief(generatedAt: now)
        if let latest = analysis?.latest, let metrics = latest.metrics {
            brief.lastNight = LastNight(wakeDay: latest.wakeDay, score: latest.score?.score,
                                        label: latest.score?.label.title, asleepMinutes: metrics.asleepMinutes,
                                        headline: story?.headline, bedtime: metrics.inBedStart, wakeTime: metrics.finalWake)
            brief.debtMinutes = latest.debt?.minutes
        }
        let tonightDay = analysis?.tonight.wakeDay ?? clock.day(clock.day(now), adding: 1)
        let plan = analysis?.tonight.plan ?? settings.plan(wakeDay: tonightDay, clock: clock)
        let recommendation = analysis?.tonight.bedtime
        let lightsOut = recommendation?.lightsOut ?? plan.bedtimeDate(clock: clock)
        let windDown = recommendation?.windDownAt
            ?? lightsOut.map { $0.addingTimeInterval(-Double(settings.windDownMinutes) * 60) }
        brief.tonight = Tonight(wakeDay: plan.wakeDay, windDownAt: windDown,
                                lightsOutAt: lightsOut, wakeAt: plan.wakeDate(clock: clock), alarmOn: plan.alarmOn,
                                smartWindowMinutes: plan.smartWindow,
                                needMinutes: analysis?.tonight.need.totalMinutes)
        if let openNight, openNight.wokeAt == nil, openNight.outOfBedAt == nil {
            brief.inBedSince = openNight.inBedAt ?? openNight.asleepAt
        }
        return brief
    }
}
