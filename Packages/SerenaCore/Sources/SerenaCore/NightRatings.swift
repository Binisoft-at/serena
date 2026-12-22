import Foundation

/// A plain-word rating for one aspect of a night.
public enum Rating: String, Codable, CaseIterable, Sendable {
    case excellent, good, fair, poor

    /// From a 0–100 sub-score: ≥ 85 excellent, ≥ 70 good, ≥ 50 fair.
    public init(score: Double) {
        switch score {
        case 85...: self = .excellent
        case 70..<85: self = .good
        case 50..<70: self = .fair
        default: self = .poor
        }
    }

    public var title: String {
        switch self {
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        }
    }

    /// 0…1 – how full the little bar under the word is.
    public var fill: Double {
        switch self {
        case .excellent: 1
        case .good: 0.75
        case .fair: 0.5
        case .poor: 0.25
        }
    }
}

/// The aspects of a night Serena rates in the night detail (the contributor grid).
public enum NightFactor: String, Codable, CaseIterable, Sendable {
    case timeAsleep, heartRateDip, rem, deep, efficiency, continuity, latency, timing

    public var title: String {
        switch self {
        case .timeAsleep: "Time asleep"
        case .heartRateDip: "Heart rate dip"
        case .rem: "REM sleep"
        case .deep: "Deep sleep"
        case .efficiency: "Efficiency"
        case .continuity: "Continuity"
        case .latency: "Falling asleep"
        case .timing: "Timing"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .timeAsleep: "clock"
        case .heartRateDip: "heart"
        case .rem: "sparkles"
        case .deep: "water.waves"
        case .efficiency: "bed.double"
        case .continuity: "link"
        case .latency: "moon.zzz"
        case .timing: "calendar.badge.clock"
        }
    }

    /// The rule behind the rating, in one line.
    public var rule: String {
        switch self {
        case .timeAsleep: "Enough sleep for your need – most adults need 7–9 h."
        case .heartRateDip: "Your heart rate asleep 10–25 % below your daytime rate."
        case .rem: "REM about 20–25 % of your sleep."
        case .deep: "Deep sleep about 13–23 % of your sleep (less with age)."
        case .efficiency: "At least 85 % of your time in bed asleep."
        case .continuity: "Few awakenings and under 20 min awake after falling asleep."
        case .latency: "Falling asleep within 5–20 min."
        case .timing: "Sleeping at your usual time and going to bed on target."
        }
    }

    /// What helps, in one sentence.
    public var advice: String {
        switch self {
        case .timeAsleep: "Protect your sleep window: a fixed wake time and lights out early enough for your need."
        case .heartRateDip: "Finish dinner, alcohol and hard training 3 h before bed so your heart can settle."
        case .rem: "REM grows late in the night – sleeping in your full window and skipping alcohol keep it."
        case .deep: "Regular daytime activity, a cool dark room and no alcohol deepen sleep early in the night."
        case .efficiency: "Go to bed when sleepy, and get up if you lie awake longer than about 20 minutes."
        case .continuity: "Keep the room dark, quiet and cool; limit fluids and alcohol in the evening."
        case .latency: "A wind-down routine and dim light in the last hour help you drift off."
        case .timing: "Go to bed and get up at the same time every day, weekends included."
        }
    }
}

/// One rated aspect of a night.
public struct RatedFactor: Codable, Equatable, Sendable, Identifiable {
    public var factor: NightFactor
    public var rating: Rating
    /// 0–100.
    public var score: Int
    /// The night's value ("7 h 57 min", "18 %", "92 %").
    public var valueText: String
    /// Your typical range for it, when there is enough history ("usually 7 h 05 min – 7 h 50 min").
    public var typicalText: String?
    /// One sentence about this night.
    public var explanation: String

    public var id: String { factor.rawValue }

    public init(factor: NightFactor, rating: Rating, score: Int, valueText: String, typicalText: String? = nil,
                explanation: String) {
        self.factor = factor
        self.rating = rating
        self.score = score
        self.valueText = valueText
        self.typicalText = typicalText
        self.explanation = explanation
    }
}

/// Rates a night's aspects for the contributor grid. The sleep score weighs a few of them; the grid
/// shows all, so you see which part of a night was strong and which one cost points.
public enum NightRatings {
    /// Minimum earlier nights for a "typical range" line.
    public static let typicalMinimum = 5

    /// Ratings for `night`, using up to 30 earlier nights in `history` for the typical ranges.
    public static func rate(_ night: NightAnalysis, history: [NightAnalysis], age: Int? = nil) -> [RatedFactor] {
        guard let m = night.metrics else { return [] }
        let earlier = history.filter { $0.wakeDay < night.wakeDay }.sorted { $0.wakeDay > $1.wakeDay }.prefix(30)
        var result: [RatedFactor] = []
        let need = night.need.map { Double($0.totalMinutes) } ?? night.score?.needMinutes ?? 480

        // Time asleep.
        let asleepScore = SleepScore.durationScore(asleep: m.asleepMinutes, need: need)
        let gap = m.asleepMinutes - need
        result.append(RatedFactor(
            factor: .timeAsleep, rating: Rating(score: asleepScore), score: Int(asleepScore.rounded()),
            valueText: SerenaFormat.duration(m.asleepMinutes),
            typicalText: typical(earlier.compactMap { $0.metrics?.asleepMinutes }, format: SerenaFormat.duration),
            explanation: gap >= -10
                ? "You slept \(SerenaFormat.duration(m.asleepMinutes)) and covered your need of \(SerenaFormat.duration(need))."
                : "You slept \(SerenaFormat.duration(m.asleepMinutes)), \(SerenaFormat.duration(-gap)) short of your need of \(SerenaFormat.duration(need))."))

        // Heart rate dip.
        if let dip = night.vitals?.heartRateDip {
            let score = dipScore(dip)
            result.append(RatedFactor(
                factor: .heartRateDip, rating: Rating(score: score), score: Int(score.rounded()),
                valueText: SerenaFormat.percent(dip),
                typicalText: typical(earlier.compactMap { $0.vitals?.heartRateDip }, format: SerenaFormat.percent),
                explanation: dip >= 0.10
                    ? "Your heart rate asleep was \(SerenaFormat.percent(dip)) below your daytime rate – a well-settled night."
                    : "Your heart rate only dropped \(SerenaFormat.percent(max(0, dip))) asleep; late meals, alcohol, late training or a cold can keep it up."))
        }

        // Stages.
        if m.hasStages {
            let ranges = SleepScore.healthyRanges(age: age)
            if let rem = m.share(of: .rem) {
                let score = SleepScore.shareScore(rem, range: ranges.rem)
                result.append(RatedFactor(
                    factor: .rem, rating: Rating(score: score), score: Int(score.rounded()),
                    valueText: "\(SerenaFormat.duration(m.remMinutes)) · \(SerenaFormat.percent(rem))",
                    typicalText: typical(earlier.compactMap { $0.metrics?.remMinutes }, format: SerenaFormat.duration),
                    explanation: stageText("REM", share: rem, range: ranges.rem)))
            }
            if let deep = m.share(of: .deep) {
                let score = SleepScore.shareScore(deep, range: ranges.deep)
                result.append(RatedFactor(
                    factor: .deep, rating: Rating(score: score), score: Int(score.rounded()),
                    valueText: "\(SerenaFormat.duration(m.deepMinutes)) · \(SerenaFormat.percent(deep))",
                    typicalText: typical(earlier.compactMap { $0.metrics?.deepMinutes }, format: SerenaFormat.duration),
                    explanation: stageText("Deep sleep", share: deep, range: ranges.deep)))
            }
        }

        // Efficiency (asleep ÷ in bed).
        let efficiencyScore = ScoringCurves.efficiency(m.efficiency)
        result.append(RatedFactor(
            factor: .efficiency, rating: Rating(score: efficiencyScore), score: Int(efficiencyScore.rounded()),
            valueText: SerenaFormat.percent(m.efficiency),
            typicalText: typical(earlier.compactMap { $0.metrics?.efficiency }, format: SerenaFormat.percent),
            explanation: m.efficiency >= 0.85
                ? "You were asleep \(SerenaFormat.percent(m.efficiency)) of your time in bed."
                : "You were asleep \(SerenaFormat.percent(m.efficiency)) of your time in bed; 85 % or more is the healthy mark."))

        // Continuity.
        let continuityScore = SleepScore.continuityScore(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes,
                                                         awakenings: m.awakenings)
        let wakeUps = m.awakenings == 1 ? "1 awakening" : "\(m.awakenings) awakenings"
        result.append(RatedFactor(
            factor: .continuity, rating: Rating(score: continuityScore), score: Int(continuityScore.rounded()),
            valueText: "\(wakeUps) · \(SerenaFormat.duration(m.wasoMinutes)) awake",
            typicalText: typical(earlier.compactMap { $0.metrics?.wasoMinutes }, format: { SerenaFormat.duration($0) + " awake" }),
            explanation: m.awakenings <= 1 && m.wasoMinutes <= 20
                ? "An unbroken night: \(wakeUps), \(SerenaFormat.duration(m.wasoMinutes)) awake."
                : "\(wakeUps.prefix(1).uppercased() + wakeUps.dropFirst()) and \(SerenaFormat.duration(m.wasoMinutes)) awake broke the night up."))

        // Falling asleep.
        if let latency = m.latencyMinutes {
            let score = SleepScore.latencyScore(latency)
            result.append(RatedFactor(
                factor: .latency, rating: Rating(score: score), score: Int(score.rounded()),
                valueText: SerenaFormat.duration(latency),
                typicalText: typical(earlier.compactMap { $0.metrics?.latencyMinutes }, format: SerenaFormat.duration),
                explanation: latency < 5
                    ? "You fell asleep in under 5 minutes – that fast usually means you were short on sleep."
                    : latency <= 20 ? "You fell asleep in \(SerenaFormat.duration(latency)), right in the ideal 5–20 minutes."
                    : "It took you \(SerenaFormat.duration(latency)) to fall asleep."))
        }

        // Timing (from the score, which knows your usual midpoint and the target bedtime).
        if let timing = night.score?.contributor(.timing) {
            result.append(RatedFactor(factor: .timing, rating: Rating(score: Double(timing.score)), score: timing.score,
                                      valueText: timing.valueText, explanation: timing.explanation))
        }
        return result
    }

    /// Heart-rate dip: ≥ 18 % → 100, 12 % → 80, 7 % → 55, 0 % → 20.
    public static func dipScore(_ dip: Double) -> Double {
        ScoringCurves.curve(dip * 100, [(0, 20), (7, 55), (12, 80), (18, 100)])
    }

    /// "usually 7 h 05 min – 7 h 50 min": the middle half of earlier nights.
    static func typical(_ values: [Double], format: (Double) -> String) -> String? {
        guard let range = TypicalRange.of(values, minimum: typicalMinimum) else { return nil }
        return "usually \(format(range.lowerBound)) – \(format(range.upperBound))"
    }

    private static func stageText(_ name: String, share: Double, range: ClosedRange<Double>) -> String {
        let span = "\(Int((range.lowerBound * 100).rounded()))–\(Int((range.upperBound * 100).rounded())) %"
        if share < range.lowerBound { return "\(name) was \(SerenaFormat.percent(share)) of your sleep, below the healthy \(span)." }
        if share > range.upperBound { return "\(name) was \(SerenaFormat.percent(share)) of your sleep, above the usual \(span) – often a rebound after short nights." }
        return "\(name) was \(SerenaFormat.percent(share)) of your sleep, in the healthy \(span)."
    }
}

/// Your typical range of a value: the middle half (25th–75th percentile) of recent nights – robust to a
/// single odd night, and the same idea as the "typical range" bands of the leading sleep apps.
public enum TypicalRange {
    public static func of(_ values: [Double], minimum: Int = 5) -> ClosedRange<Double>? {
        let clean = values.filter { $0.isFinite }.sorted()
        guard clean.count >= minimum else { return nil }
        let low = percentile(clean, 0.25)
        let high = percentile(clean, 0.75)
        return min(low, high)...max(low, high)
    }

    /// Linear-interpolated percentile of sorted values.
    public static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let position = max(0, min(1, p)) * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(sorted.count - 1, lower + 1)
        let fraction = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction
    }
}

/// Small rating curves shared by the ratings and trends.
enum ScoringCurves {
    /// Efficiency: ≥ 95 % → 100, 90 % → 90, 85 % → 75, 75 % → 50, 60 % → 20.
    static func efficiency(_ value: Double) -> Double {
        curve(value * 100, [(60, 20), (75, 50), (85, 75), (90, 90), (95, 100)])
    }

    static func curve(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for index in 1..<points.count where x <= points[index].0 {
            let (x0, y0) = points[index - 1]
            let (x1, y1) = points[index]
            guard x1 > x0 else { return y1 }
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        return last.1
    }
}
