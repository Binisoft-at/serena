import Foundation

/// The metrics shown as trend cards on the Sleep screen.
public enum TrendMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    case sleepScore, timeAsleep, rem, deep, heartRateDip, sleepBank, bedtime, wakeTime, latency, efficiency
    case sleepingHeartRate, hrv, respiratoryRate

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sleepScore: "Schlafwert"
        case .timeAsleep: "Schlafdauer"
        case .rem: "REM-Schlaf"
        case .deep: "Tiefschlaf"
        case .heartRateDip: "Herzfrequenz-Absenkung"
        case .sleepBank: "Schlafkonto"
        case .bedtime: "Schlafenszeit"
        case .wakeTime: "Aufwachzeit"
        case .latency: "Einschlafzeit"
        case .efficiency: "Schlafeffizienz"
        case .sleepingHeartRate: "Schlafpuls"
        case .hrv: "HRV im Schlaf"
        case .respiratoryRate: "Atemfrequenz"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .sleepScore: "moon.stars"
        case .timeAsleep: "clock"
        case .rem: "sparkles"
        case .deep: "water.waves"
        case .heartRateDip: "heart"
        case .sleepBank: "building.columns"
        case .bedtime: "bed.double"
        case .wakeTime: "sunrise"
        case .latency: "moon.zzz"
        case .efficiency: "percent"
        case .sleepingHeartRate: "heart.fill"
        case .hrv: "waveform.path.ecg"
        case .respiratoryRate: "lungs"
        }
    }

    /// The unit shown after the value ("%", "S/min" – beats per minute, "ms", "Atemzüge/min"), empty for
    /// durations, times and the score (points from 0 to 100, written without a unit: "82").
    public var unit: String {
        switch self {
        case .heartRateDip, .efficiency: "%"
        case .sleepingHeartRate: "S/min"
        case .hrv: "ms"
        case .respiratoryRate: "Atemzüge/min"
        default: ""
        }
    }

    /// Whether a higher value is better (nil: neither – times of day, the band says "normal").
    public var higherIsBetter: Bool? {
        switch self {
        case .sleepScore, .timeAsleep, .rem, .deep, .heartRateDip, .sleepBank, .efficiency, .hrv: true
        case .latency, .sleepingHeartRate, .respiratoryRate: false
        case .bedtime, .wakeTime: nil
        }
    }

    var isClockTime: Bool { self == .bedtime || self == .wakeTime }
    var isDuration: Bool { [.timeAsleep, .rem, .deep, .latency, .sleepBank].contains(self) }

    /// The value for one night (clock times as minutes after noon of the evening before, so the band
    /// works across midnight: 22:54 → 654, 07:01 → 1141).
    public func value(_ night: NightAnalysis, clock: DayClock) -> Double? {
        let m = night.metrics
        switch self {
        case .sleepScore: return night.score.map { Double($0.score) }
        case .timeAsleep: return m?.asleepMinutes
        case .rem: return m?.hasStages == true ? m?.remMinutes : nil
        case .deep: return m?.hasStages == true ? m?.deepMinutes : nil
        case .heartRateDip: return night.vitals?.heartRateDip.map { $0 * 100 }
        case .sleepBank: return SleepTrends.bank(night)
        case .bedtime: return m.map { SleepTrends.afterNoon(clock.minutesAfterMidnight($0.inBedStart)) }
        case .wakeTime: return m.map { SleepTrends.afterNoon(clock.minutesAfterMidnight($0.finalWake)) }
        case .latency: return m?.latencyMinutes
        // One asleep block with nothing around it: 100 % by construction, not measured.
        case .efficiency: return m.flatMap { $0.efficiencyMeasured ? $0.efficiency * 100 : nil }
        case .sleepingHeartRate: return night.vitals?.heartRate
        case .hrv: return night.vitals?.hrv
        case .respiratoryRate: return night.vitals?.respiratoryRate
        }
    }

    /// "7 h 57 min", "22:54", "58,1 S/min", "−1 h 6 min", "82" (score).
    public func text(_ value: Double) -> String {
        switch self {
        case .timeAsleep, .rem, .deep, .latency: return SerenaFormat.duration(value)
        case .sleepBank: return SerenaFormat.signedDuration(value)
        case .bedtime, .wakeTime: return SerenaFormat.clock(Int(value.rounded()) + 12 * 60)
        case .sleepScore: return number(value)
        default: return "\(number(value)) \(unit)"
        }
    }

    /// A range of values: "6 h 26 min – 7 h 30 min", "22:52 – 23:43", "74–87" (score), or with the unit
    /// once: "78–88 %", "55,0–57,3 S/min".
    public func rangeText(_ range: ClosedRange<Double>) -> String {
        switch self {
        case .sleepScore: return "\(number(range.lowerBound))–\(number(range.upperBound))"
        default: break
        }
        guard !unit.isEmpty else { return "\(text(range.lowerBound)) – \(text(range.upperBound))" }
        return "\(number(range.lowerBound))–\(number(range.upperBound)) \(unit)"
    }

    /// The bare number of a metric with a unit ("58,1", "92").
    func number(_ value: Double) -> String {
        switch self {
        case .sleepingHeartRate, .respiratoryRate: SerenaFormat.oneDecimal(value)
        default: "\(Int(value.rounded()))"
        }
    }
}

/// Where a night's value sits against your typical range.
public enum TrendStatus: String, Codable, Sendable {
    case aboveNormal, normal, belowNormal, later, earlier, debt, surplus, balanced, calibrating, noData

    public var title: String {
        switch self {
        case .aboveNormal: "Über normal"
        case .normal: "Im Normalbereich"
        case .belowNormal: "Unter normal"
        case .later: "Später als üblich"
        case .earlier: "Früher als üblich"
        case .debt: "Schlafschuld"
        case .surplus: "Guthaben"
        case .balanced: "Ausgeglichen"
        case .calibrating: "Lernt noch"
        case .noData: "Keine Daten"
        }
    }
}

/// How the app colours a status: good news, neutral, or worth a look.
public enum TrendTone: String, Codable, Sendable {
    case good, neutral, attention
}

/// One point of a trend line.
public struct TrendSample: Codable, Equatable, Sendable, Identifiable {
    public var day: String
    public var value: Double
    public var id: String { day }

    public init(day: String, value: Double) {
        self.day = day
        self.value = value
    }
}

/// A trend card: the night's value, its status against your typical range and the recent line.
public struct TrendCard: Codable, Equatable, Sendable, Identifiable {
    public var metric: TrendMetric
    public var day: String
    public var value: Double?
    public var valueText: String
    public var status: TrendStatus
    public var tone: TrendTone
    /// Your typical range (middle half of the earlier nights), in the metric's own value scale.
    public var band: ClosedRange<Double>?
    /// "Typisch: 7 h 5 min – 7 h 50 min", "Typisch: 78–88 %", "Typisch: 74–87".
    public var bandText: String?
    /// The nights with a value among the card's night and the `nights` − 1 wake days before it, oldest first;
    /// the card's night is the last one only when it has a value (`value` non-nil).
    public var samples: [TrendSample]
    /// Nights still needed before the band appears.
    public var nightsToBand: Int

    public var id: String { metric.rawValue }

    public init(metric: TrendMetric, day: String, value: Double?, valueText: String, status: TrendStatus,
                tone: TrendTone, band: ClosedRange<Double>?, bandText: String?, samples: [TrendSample], nightsToBand: Int) {
        self.metric = metric
        self.day = day
        self.value = value
        self.valueText = valueText
        self.status = status
        self.tone = tone
        self.band = band
        self.bandText = bandText
        self.samples = samples
        self.nightsToBand = nightsToBand
    }
}

/// Summary statistics of a metric over a period (trend detail).
public struct TrendSummary: Codable, Equatable, Sendable {
    public var samples: [TrendSample]
    public var average: Double?
    public var best: TrendSample?
    public var worst: TrendSample?
    public var band: ClosedRange<Double>?

    public init(samples: [TrendSample], average: Double?, best: TrendSample?, worst: TrendSample?, band: ClosedRange<Double>?) {
        self.samples = samples
        self.average = average
        self.best = best
        self.worst = worst
        self.band = band
    }
}

/// Trend cards with a typical-range band and status, like the leading sleep apps – computed from Serena's
/// own analysis, so every card has the same rules and explains itself.
public enum SleepTrends {
    /// Earlier nights that form the typical range.
    public static let bandWindow = 30
    /// Nights needed before a band shows.
    public static let bandMinimum = 5
    /// Debt below this counts as balanced.
    public static let balancedMinutes: Double = 15

    /// The cards for the night of `day` (default: the latest), with `nights` recent samples each.
    public static func cards(_ analysis: SleepAnalysis, day: String? = nil, metrics: [TrendMetric] = TrendMetric.allCases,
                             nights: Int = 14, clock: DayClock) -> [TrendCard] {
        guard let target = day ?? analysis.days.first else { return [] }
        return metrics.map { card($0, analysis: analysis, day: target, nights: nights, clock: clock) }
    }

    public static func card(_ metric: TrendMetric, analysis: SleepAnalysis, day: String, nights: Int = 14,
                            clock: DayClock) -> TrendCard {
        let ordered = analysis.nights.values.filter { $0.wakeDay <= day }.sorted { $0.wakeDay < $1.wakeDay }
        let all = ordered.compactMap { night in metric.value(night, clock: clock).map { TrendSample(day: night.wakeDay, value: $0) } }
        let current = all.last { $0.day == day }
        let earlier = all.filter { $0.day < day }.suffix(bandWindow)
        let band = metric == .sleepBank ? nil : TypicalRange.of(earlier.map(\.value), minimum: bandMinimum)
        // The last `nights` wake days, not the last `nights` values: a gap stays a gap, and an old night never
        // stands in for the card's own night ("Die letzten 14 Nächte").
        let firstDay = clock.day(day, adding: -(max(1, nights) - 1))
        let samples = all.filter { $0.day >= firstDay }
        let (status, tone) = classify(metric, value: current?.value, band: band, earlierCount: earlier.count)
        let bandText = band.map { "Typisch: \(metric.rangeText($0))" }
        let valueText: String
        if let value = current?.value {
            valueText = metric == .sleepBank && abs(value) < balancedMinutes ? "0 min" : metric.text(value)
        } else {
            valueText = "Keine Daten"
        }
        return TrendCard(metric: metric, day: day, value: current?.value, valueText: valueText, status: status, tone: tone,
                         band: band, bandText: bandText, samples: samples,
                         nightsToBand: metric == .sleepBank ? 0 : max(0, bandMinimum - earlier.count))
    }

    /// The samples, average, best and worst of `metric` between `from` and `to` (wake days, inclusive).
    public static func summary(_ metric: TrendMetric, analysis: SleepAnalysis, from: String, to: String,
                               clock: DayClock) -> TrendSummary {
        let samples = analysis.nights.values.filter { $0.wakeDay >= from && $0.wakeDay <= to }
            .sorted { $0.wakeDay < $1.wakeDay }
            .compactMap { night in metric.value(night, clock: clock).map { TrendSample(day: night.wakeDay, value: $0) } }
        let values = samples.map(\.value)
        let average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        var best: TrendSample?
        var worst: TrendSample?
        if let higher = metric.higherIsBetter, !samples.isEmpty {
            let high = samples.max { $0.value < $1.value }
            let low = samples.min { $0.value < $1.value }
            best = higher ? high : low
            worst = higher ? low : high
        }
        return TrendSummary(samples: samples, average: average, best: best, worst: worst,
                            band: metric == .sleepBank ? nil : TypicalRange.of(values, minimum: bandMinimum))
    }

    /// The sleep bank after a night in minutes: negative = debt; positive = a small surplus (the average
    /// extra sleep of the last three nights, at most 2 h) when there is no debt.
    public static func bank(_ night: NightAnalysis) -> Double? {
        guard let debt = night.debt, debt.hasData else { return nil }
        if debt.minutes >= balancedMinutes { return -debt.minutes }
        let recent = debt.nights.suffix(3).map(\.balanceMinutes)
        guard !recent.isEmpty else { return 0 }
        let surplus = recent.reduce(0, +) / Double(recent.count)
        return min(SleepDebt.maximumCreditMinutes, max(0, surplus))
    }

    /// Minutes after midnight → minutes after noon (18:00 → 360, 02:00 → 840).
    static func afterNoon(_ minutes: Int) -> Double {
        let m = ((minutes % 1440) + 1440) % 1440
        return Double(m >= 12 * 60 ? m - 12 * 60 : m + 12 * 60)
    }

    static func classify(_ metric: TrendMetric, value: Double?, band: ClosedRange<Double>?,
                         earlierCount: Int) -> (TrendStatus, TrendTone) {
        guard let value else { return (.noData, .neutral) }
        if metric == .sleepBank {
            if value <= -balancedMinutes { return (.debt, value <= -SleepDebt.lowLimitMinutes ? .attention : .neutral) }
            if value >= balancedMinutes { return (.surplus, .good) }
            return (.balanced, .good)
        }
        guard let band else { return (.calibrating, .neutral) }
        // A small margin so a hair outside the band still reads as normal.
        let margin = max((band.upperBound - band.lowerBound) * 0.1, metric.isClockTime ? 10 : 0)
        let above = value > band.upperBound + margin
        let below = value < band.lowerBound - margin
        if metric.isClockTime {
            if above { return (.later, .attention) }
            if below { return (.earlier, .neutral) }
            return (.normal, .good)
        }
        guard above || below else { return (.normal, .good) }
        let status: TrendStatus = above ? .aboveNormal : .belowNormal
        guard let higher = metric.higherIsBetter else { return (status, .neutral) }
        return (status, above == higher ? .good : .attention)
    }
}
