import Foundation

/// The metrics shown as trend cards on the Sleep screen.
public enum TrendMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    case sleepScore, timeAsleep, rem, deep, heartRateDip, sleepBank, bedtime, wakeTime, latency, efficiency
    case sleepingHeartRate, hrv, respiratoryRate, recovery

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sleepScore: "Sleep score"
        case .timeAsleep: "Time asleep"
        case .rem: "REM sleep"
        case .deep: "Deep sleep"
        case .heartRateDip: "Heart rate dip"
        case .sleepBank: "Sleep bank"
        case .bedtime: "Bedtime"
        case .wakeTime: "Wake time"
        case .latency: "Time to fall asleep"
        case .efficiency: "Efficiency"
        case .sleepingHeartRate: "Sleeping heart rate"
        case .hrv: "Sleeping HRV"
        case .respiratoryRate: "Breathing rate"
        case .recovery: "Recovery"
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
        case .recovery: "bolt.heart"
        }
    }

    /// The unit shown after the value ("%", "bpm", "ms", "rpm"), empty for durations and times.
    public var unit: String {
        switch self {
        case .sleepScore, .heartRateDip, .efficiency, .recovery: "%"
        case .sleepingHeartRate: "bpm"
        case .hrv: "ms"
        case .respiratoryRate: "rpm"
        default: ""
        }
    }

    /// Whether a higher value is better (nil: neither – times of day, the band says "normal").
    public var higherIsBetter: Bool? {
        switch self {
        case .sleepScore, .timeAsleep, .rem, .deep, .heartRateDip, .sleepBank, .efficiency, .hrv, .recovery: true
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
        case .efficiency: return m.map { $0.efficiency * 100 }
        case .sleepingHeartRate: return night.vitals?.heartRate
        case .hrv: return night.vitals?.hrv
        case .respiratoryRate: return night.vitals?.respiratoryRate
        case .recovery: return night.recovery.flatMap { $0.isCalibrating ? nil : Double($0.score) }
        }
    }

    /// "7 h 57 min", "22:54", "58.1 bpm", "−1 h 6 min".
    public func text(_ value: Double) -> String {
        switch self {
        case .sleepScore, .heartRateDip, .efficiency, .recovery: return "\(Int(value.rounded())) %"
        case .timeAsleep, .rem, .deep, .latency: return SerenaFormat.duration(value)
        case .sleepBank: return SerenaFormat.signedDuration(value)
        case .bedtime, .wakeTime: return SerenaFormat.clock(Int(value.rounded()) + 12 * 60)
        case .sleepingHeartRate: return "\(SerenaFormat.oneDecimal(value)) bpm"
        case .hrv: return "\(Int(value.rounded())) ms"
        case .respiratoryRate: return "\(SerenaFormat.oneDecimal(value)) rpm"
        }
    }
}

/// Where a night's value sits against your typical range.
public enum TrendStatus: String, Codable, Sendable {
    case aboveNormal, normal, belowNormal, later, earlier, debt, surplus, balanced, calibrating, noData

    public var title: String {
        switch self {
        case .aboveNormal: "Above normal"
        case .normal: "Normal range"
        case .belowNormal: "Below normal"
        case .later: "Later than normal"
        case .earlier: "Earlier than normal"
        case .debt: "Debt"
        case .surplus: "Surplus"
        case .balanced: "Balanced"
        case .calibrating: "Learning your range"
        case .noData: "No data"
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
    /// "Typical 7 h 05 min – 7 h 50 min".
    public var bandText: String?
    /// The recent nights, oldest first, the card's night last.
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
        let samples = Array(all.suffix(nights))
        let (status, tone) = classify(metric, value: current?.value, band: band, earlierCount: earlier.count)
        let bandText = band.map { "Typical \(metric.text($0.lowerBound)) – \(metric.text($0.upperBound))" }
        let valueText: String
        if let value = current?.value {
            valueText = metric == .sleepBank && abs(value) < balancedMinutes ? "0 min" : metric.text(value)
        } else {
            valueText = "No data"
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
