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

    /// This record with the overnight values of `cached` filled in where this read has none, when both hold
    /// the same night (their sleep overlaps): a vitals query that failed, or heart rate the watch hadn't
    /// synced yet, never wipes values an earlier read of that night had. A value this read has always wins.
    public func keepingVitals(of cached: HealthDayRecord?) -> HealthDayRecord {
        guard let cached, cached.vitals != nil || cached.series != nil,
              let span = night?.asleepSpan, let cachedSpan = cached.night?.asleepSpan,
              span.lowerBound < cachedSpan.upperBound, cachedSpan.lowerBound < span.upperBound
        else { return self }
        var kept = self
        if let old = cached.vitals {
            kept.vitals = vitals.map { $0.filling(from: old) } ?? old
        }
        if kept.series == nil { kept.series = cached.series }
        return kept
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

/// A small summary of where you stand – sent to the watch and, slimmed with `forWidgets()`, written to the App
/// Group for the widgets and complications. Holds no raw Health samples, only the numbers the glanceable
/// surfaces show, plus (iPhone → watch only) what the watch needs to score its own night (`scoreBasis`) and the
/// Buddy's question and week (`buddy`).
///
/// The fields added later (`basis`, `device`, `sourceName`, `contributors`, `scoreBasis`, `healthIsUsual`,
/// `buddy`) are optional and decode leniently: a brief from an older build still decodes, and an unknown value
/// from a newer one reads as nil instead of failing the whole brief.
public struct SerenaBrief: Codable, Equatable, Sendable {
    /// Where a night's figures came from.
    public enum Basis: String, Codable, Sendable {
        /// A night from Apple Health (with the diary's lights-out where it fits).
        case health
        /// Serena's diary only.
        case diary
    }

    /// The device that computed a night's score.
    public enum Device: String, Codable, Sendable {
        case phone
        case watch
    }

    public struct LastNight: Codable, Equatable, Sendable {
        public var wakeDay: String
        public var score: Int?
        public var label: String?
        public var asleepMinutes: Double
        public var headline: String?
        public var bedtime: Date?
        public var wakeTime: Date?
        /// Apple Health or the diary; nil from an older build.
        public var basis: Basis?
        /// Who computed it; nil from an older build (always the iPhone then).
        public var device: Device?
        /// "Apple Watch", "Sleep Cycle", "Schlaftagebuch" (`NightAnalysis.sourceName`).
        public var sourceName: String?
        /// The score's weighted parts (`SleepScore.contributors`), for the watch's night detail. Never in the
        /// App Group file (`forWidgets()`).
        public var contributors: [ScoreContributor]?
        /// True when the watch scored it with a basis made for an earlier night (`ScoreBasis.isExact` false): close
        /// to the iPhone's number, not exactly it; the night detail says so. nil when exact, on the iPhone and from
        /// an older build. Never in the App Group file.
        public var isApproximate: Bool?

        public init(wakeDay: String, score: Int? = nil, label: String? = nil, asleepMinutes: Double,
                    headline: String? = nil, bedtime: Date? = nil, wakeTime: Date? = nil, basis: Basis? = nil,
                    device: Device? = nil, sourceName: String? = nil, contributors: [ScoreContributor]? = nil,
                    isApproximate: Bool? = nil) {
            self.wakeDay = wakeDay
            self.score = score
            self.label = label
            self.asleepMinutes = asleepMinutes
            self.headline = headline
            self.bedtime = bedtime
            self.wakeTime = wakeTime
            self.basis = basis
            self.device = device
            self.sourceName = sourceName
            self.contributors = contributors
            self.isApproximate = isApproximate
        }

        /// An analysed night as the brief shows it; nil without metrics. The one mapping for the iPhone's brief
        /// (`make`) and the watch's own score (`WatchScore`), so both fill every field alike.
        public init?(_ night: NightAnalysis, headline: String?, device: Device) {
            guard let metrics = night.metrics else { return nil }
            self.init(wakeDay: night.wakeDay, score: night.score?.score, label: night.score?.label.title,
                      asleepMinutes: metrics.asleepMinutes, headline: headline, bedtime: metrics.inBedStart,
                      wakeTime: metrics.finalWake, basis: night.night != nil ? .health : .diary, device: device,
                      sourceName: night.sourceName, contributors: night.score?.contributors)
        }

        private enum CodingKeys: String, CodingKey {
            case wakeDay, score, label, asleepMinutes, headline, bedtime, wakeTime, basis, device, sourceName, contributors,
                 isApproximate
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            wakeDay = try c.decode(String.self, forKey: .wakeDay)
            score = try? c.decodeIfPresent(Int.self, forKey: .score)
            label = try? c.decodeIfPresent(String.self, forKey: .label)
            asleepMinutes = try c.decode(Double.self, forKey: .asleepMinutes)
            headline = try? c.decodeIfPresent(String.self, forKey: .headline)
            bedtime = try? c.decodeIfPresent(Date.self, forKey: .bedtime)
            wakeTime = try? c.decodeIfPresent(Date.self, forKey: .wakeTime)
            basis = try? c.decodeIfPresent(Basis.self, forKey: .basis)
            device = try? c.decodeIfPresent(Device.self, forKey: .device)
            sourceName = try? c.decodeIfPresent(String.self, forKey: .sourceName)
            contributors = try? c.decodeIfPresent([ScoreContributor].self, forKey: .contributors)
            isApproximate = try? c.decodeIfPresent(Bool.self, forKey: .isApproximate)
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
    /// What the watch needs to score tonight's night itself (`WatchScore`): iPhone → watch only, never in the
    /// App Group file (`forWidgets()`).
    public var scoreBasis: ScoreBasis?
    /// Apple Health is the usual source (`NightMessagePlan.healthIsUsual`): then a diary-only night of this
    /// morning waits for Health until 12:00 (`BriefFace`), so the number doesn't jump when the watch's night
    /// lands. nil from an older build (no waiting).
    public var healthIsUsual: Bool?
    /// The Buddy's open morning question and the week at a glance, as German text built on the iPhone
    /// (`BuddyQuestions`, `TrendReports`). iPhone → watch only: set on the copy that goes over WatchConnectivity,
    /// kept by `merged` from the iPhone's side, never in the App Group file (`forWidgets()`). nil when there is
    /// nothing to ask or show, from the watch's own brief and from an older build.
    public var buddy: BuddyBrief?

    public init(generatedAt: Date = Date(), lastNight: LastNight? = nil, debtMinutes: Double? = nil,
                tonight: Tonight? = nil, inBedSince: Date? = nil, scoreBasis: ScoreBasis? = nil,
                healthIsUsual: Bool? = nil, buddy: BuddyBrief? = nil) {
        self.generatedAt = generatedAt
        self.lastNight = lastNight
        self.debtMinutes = debtMinutes
        self.tonight = tonight
        self.inBedSince = inBedSince
        self.scoreBasis = scoreBasis
        self.healthIsUsual = healthIsUsual
        self.buddy = buddy
    }

    private enum CodingKeys: String, CodingKey {
        case generatedAt, lastNight, debtMinutes, tonight, inBedSince, scoreBasis, healthIsUsual, buddy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try c.decode(Date.self, forKey: .generatedAt)
        lastNight = try c.decodeIfPresent(LastNight.self, forKey: .lastNight)
        debtMinutes = try c.decodeIfPresent(Double.self, forKey: .debtMinutes)
        tonight = try c.decodeIfPresent(Tonight.self, forKey: .tonight)
        inBedSince = try c.decodeIfPresent(Date.self, forKey: .inBedSince)
        scoreBasis = try? c.decodeIfPresent(ScoreBasis.self, forKey: .scoreBasis)
        healthIsUsual = try? c.decodeIfPresent(Bool.self, forKey: .healthIsUsual)
        // A Buddy part with nothing readable in it reads as none.
        buddy = (try? c.decodeIfPresent(BuddyBrief.self, forKey: .buddy)).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Equal apart from the time it was made (`generatedAt`, `scoreBasis.madeAt`) – no need to send it again,
    /// rewrite the file or reload widgets. Every other field counts, the Buddy's part too: a new question or week
    /// goes to the watch again.
    public func hasSameContent(as other: SerenaBrief?) -> Bool {
        guard var other else { return false }
        other.generatedAt = generatedAt
        if let madeAt = scoreBasis?.madeAt { other.scoreBasis?.madeAt = madeAt }
        return other == self
    }

    /// The brief for the App Group file (`brief.json`) that the widgets and complications read: only the fields
    /// they show or `BriefFace` reads, listed one by one below. The group is shared with the sibling apps, so the
    /// score's parts, the source, the device, the watch's score basis, the sleep debt, tonight's need, the
    /// bedtime, the Buddy's question and week – and any field a later version adds – stay out unless they are
    /// added here on purpose. The union of both devices' surfaces; `WidgetBridge` writes `forWidgets(on:)`, the
    /// part one device's surfaces show.
    public func forWidgets() -> SerenaBrief {
        let night = lastNight.map { night in
            LastNight(wakeDay: night.wakeDay, score: night.score, label: night.label, asleepMinutes: night.asleepMinutes,
                      headline: night.headline, wakeTime: night.wakeTime,
                      // `BriefFace` needs it: a diary-only night of this morning waits for Health.
                      basis: night.basis)
        }
        var plan = tonight
        plan?.needMinutes = nil
        return SerenaBrief(generatedAt: generatedAt, lastNight: night, tonight: plan, inBedSince: inBedSince,
                           healthIsUsual: healthIsUsual)
    }

    /// `forWidgets()` cut to what one device's surfaces show. The watch's complications follow `BriefFace` (the wake
    /// time, the basis and `healthIsUsual`) and show no story headline; the iPhone's widgets show the headline and
    /// don't follow `BriefFace`.
    public func forWidgets(on device: Device) -> SerenaBrief {
        var slim = forWidgets()
        switch device {
        case .watch:
            slim.lastNight?.headline = nil
        case .phone:
            slim.lastNight?.wakeTime = nil
            slim.lastNight?.basis = nil
            slim.healthIsUsual = nil
        }
        return slim
    }

    /// The brief the watch shows and publishes: the iPhone's brief (it has tonight's bedtime recommendation, the
    /// score basis and everything only the iPhone knows) with the better of the two last nights – the iPhone's
    /// and the one the watch scored itself (`WatchScore`).
    ///
    /// A night whose wake day is after `today` is ignored; a newer wake day wins; for the same wake day, in
    /// order: the iPhone's Health value (it sees every source and the full history; it is the number on Nächte),
    /// the watch's Health value, the iPhone's diary value (or one from an older build without a basis), the
    /// watch's diary value. `debtMinutes` comes from the same side as the night; `tonight` and `inBedSince`
    /// from the iPhone when it has them (`WatchBriefPatch` patches both on the watch anyway); the Buddy's part
    /// only from the iPhone, whichever night wins (its questions and texts are made there).
    public static func merged(phone: SerenaBrief?, watch: SerenaBrief?, today: String) -> SerenaBrief? {
        guard var result = phone ?? watch else { return nil }
        result.generatedAt = max(phone?.generatedAt ?? .distantPast, watch?.generatedAt ?? .distantPast)
        result.tonight = phone?.tonight ?? watch?.tonight
        result.inBedSince = phone?.inBedSince ?? watch?.inBedSince
        result.buddy = phone?.buddy
        let sides = [phone.map { (brief: $0, isPhone: true) }, watch.map { (brief: $0, isPhone: false) }]
            .compactMap { $0 }
            .compactMap { side -> (brief: SerenaBrief, night: LastNight, rank: Int)? in
                guard let night = side.brief.lastNight, night.wakeDay <= today else { return nil }
                let health = night.basis == .health
                let rank = side.isPhone ? (health ? 3 : 1) : (health ? 2 : 0)
                return (side.brief, night, rank)
            }
        let best = sides.max { ($0.night.wakeDay, $0.rank) < ($1.night.wakeDay, $1.rank) }
        result.lastNight = best?.night
        result.debtMinutes = best?.brief.debtMinutes
        return result
    }

    /// The brief from an analysis, tonight's plan and the open diary night (on the iPhone). Without the Buddy's
    /// part: the iPhone adds it to the watch's copy only.
    public static func make(analysis: SleepAnalysis?, story: NightStory?, settings: SerenaSettings,
                            openNight: NightLog?, clock: DayClock, now: Date = Date()) -> SerenaBrief {
        var brief = SerenaBrief(generatedAt: now)
        if let latest = analysis?.latest, let night = LastNight(latest, headline: story?.headline, device: .phone) {
            brief.lastNight = night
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
        if let analysis {
            let basis = ScoreBasis.make(analysis: analysis, clock: clock, now: now)
            brief.scoreBasis = basis
            brief.healthIsUsual = NightMessagePlan.healthIsUsual(analysis.nights, day: basis.wakeDay, clock: clock)
        }
        return brief
    }
}
