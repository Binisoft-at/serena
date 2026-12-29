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
        case .excellent: "Ausgezeichnet"
        case .good: "Gut"
        case .fair: "Mittel"
        case .poor: "Schwach"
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
        case .timeAsleep: "Schlafdauer"
        case .heartRateDip: "Herzfrequenz-Absenkung"
        case .rem: "REM-Schlaf"
        case .deep: "Tiefschlaf"
        case .efficiency: "Schlafeffizienz"
        case .continuity: "Durchschlafen"
        case .latency: "Einschlafzeit"
        case .timing: "Schlafzeitpunkt"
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
        case .timeAsleep: "Genug Schlaf für deinen Bedarf – die meisten Erwachsenen brauchen 7–9 h."
        case .heartRateDip: "Herzfrequenz im Schlaf 10–25 % unter deinem Tageswert."
        case .rem: "REM-Schlaf etwa 20–25 % deines Schlafs."
        case .deep: "Tiefschlaf etwa 13–23 % deines Schlafs (mit dem Alter weniger)."
        case .efficiency: "Mindestens 85 % deiner Zeit im Bett geschlafen."
        case .continuity: "Wenige Wachphasen und unter 20 min wach nach dem Einschlafen."
        case .latency: "Einschlafen innerhalb von 5–20 min."
        case .timing: "Zur gewohnten Zeit einschlafen und aufwachen, spätestens zur Ziel-Schlafenszeit im Bett – früher ins Bett kostet nie Punkte."
        }
    }

    /// What helps, in one sentence.
    public var advice: String {
        switch self {
        case .timeAsleep: "Schütze dein Schlaffenster: eine feste Aufwachzeit und früh genug Licht aus, damit dein Bedarf gedeckt ist."
        case .heartRateDip: "Abendessen, Alkohol und hartes Training spätestens 3 h vor dem Schlafengehen – so kommt dein Herz zur Ruhe."
        case .rem: "REM-Schlaf kommt vor allem gegen Morgen – nutze dein ganzes Schlaffenster und lass Alkohol weg."
        case .deep: "Bewegung am Tag, ein kühles, dunkles Zimmer und kein Alkohol vertiefen den Schlaf in der ersten Nachthälfte."
        case .efficiency: "Geh erst ins Bett, wenn du müde bist, und steh auf, wenn du länger als etwa 20 Minuten wach liegst."
        case .continuity: "Halte das Schlafzimmer dunkel, ruhig und kühl und trink abends wenig – vor allem wenig Alkohol."
        case .latency: "Eine Abendroutine und gedämpftes Licht in der letzten Stunde helfen dir beim Einschlafen."
        case .timing: "Geh jeden Tag zur gleichen Zeit ins Bett und steh zur gleichen Zeit auf – auch am Wochenende."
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
    /// Your typical range for it, when there is enough history ("Sonst 7 h 5 min – 7 h 50 min").
    public var typicalText: String?
    /// One sentence about this night.
    public var explanation: String
    /// False when the night's source couldn't measure this aspect (wake-ups in one unbroken asleep block;
    /// efficiency and continuity of one asleep block with no time in bed around it): the value reads
    /// "nicht gemessen" and the rating only reflects what was measured – when nothing of the aspect was
    /// measured, `score` is 0 and `rating` .poor, placeholders the app never shows.
    public var isMeasured: Bool

    public var id: String { factor.rawValue }

    public init(factor: NightFactor, rating: Rating, score: Int, valueText: String, typicalText: String? = nil,
                explanation: String, isMeasured: Bool = true) {
        self.factor = factor
        self.rating = rating
        self.score = score
        self.valueText = valueText
        self.typicalText = typicalText
        self.explanation = explanation
        self.isMeasured = isMeasured
    }

    private enum CodingKeys: String, CodingKey {
        case factor, rating, score, valueText, typicalText, explanation, isMeasured
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        factor = try c.decode(NightFactor.self, forKey: .factor)
        rating = try c.decode(Rating.self, forKey: .rating)
        score = try c.decode(Int.self, forKey: .score)
        valueText = try c.decode(String.self, forKey: .valueText)
        typicalText = try c.decodeIfPresent(String.self, forKey: .typicalText)
        explanation = try c.decode(String.self, forKey: .explanation)
        isMeasured = (try? c.decodeIfPresent(Bool.self, forKey: .isMeasured)) ?? true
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
            typicalText: typical(earlier.compactMap { $0.metrics?.asleepMinutes }, value: m.asleepMinutes,
                                 format: SerenaFormat.duration),
            explanation: gap >= -10
                ? "Du hast \(SerenaFormat.duration(m.asleepMinutes)) geschlafen und deinen Schlafbedarf von \(SerenaFormat.duration(need)) gedeckt."
                : "Du hast \(SerenaFormat.duration(m.asleepMinutes)) geschlafen, \(SerenaFormat.duration(-gap)) weniger als dein Schlafbedarf von \(SerenaFormat.duration(need))."))

        // Heart rate dip.
        if let dip = night.vitals?.heartRateDip {
            let score = dipScore(dip)
            result.append(RatedFactor(
                factor: .heartRateDip, rating: Rating(score: score), score: Int(score.rounded()),
                valueText: SerenaFormat.percent(dip),
                typicalText: typicalPercent(earlier.compactMap { $0.vitals?.heartRateDip }, value: dip),
                explanation: dip >= 0.10
                    ? "Deine Herzfrequenz lag im Schlaf \(SerenaFormat.percent(dip)) unter deinem Tageswert – dein Körper ist gut zur Ruhe gekommen."
                    : "Deine Herzfrequenz ist im Schlaf nur um \(SerenaFormat.percent(max(0, dip))) gesunken; spätes Essen, Alkohol, spätes Training oder eine Erkältung können sie hochhalten."))
        }

        // Stages.
        if m.hasStages {
            let ranges = SleepScore.healthyRanges(age: age)
            if let rem = m.share(of: .rem) {
                let score = SleepScore.shareScore(rem, range: ranges.rem)
                result.append(RatedFactor(
                    factor: .rem, rating: Rating(score: score), score: Int(score.rounded()),
                    valueText: "\(SerenaFormat.duration(m.remMinutes)) · \(SerenaFormat.percent(rem))",
                    typicalText: typical(earlier.compactMap { $0.metrics?.remMinutes }, value: m.remMinutes,
                                         format: SerenaFormat.duration),
                    explanation: stageText("Dein REM-Schlaf", share: rem, range: ranges.rem)))
            }
            if let deep = m.share(of: .deep) {
                let score = SleepScore.shareScore(deep, range: ranges.deep)
                result.append(RatedFactor(
                    factor: .deep, rating: Rating(score: score), score: Int(score.rounded()),
                    valueText: "\(SerenaFormat.duration(m.deepMinutes)) · \(SerenaFormat.percent(deep))",
                    typicalText: typical(earlier.compactMap { $0.metrics?.deepMinutes }, value: m.deepMinutes,
                                         format: SerenaFormat.duration),
                    explanation: stageText("Dein Tiefschlaf", share: deep, range: ranges.deep)))
            }
        }

        // Efficiency (asleep ÷ in bed). One asleep block with no time in bed around it says nothing about it
        // (it would read 100 %): "Nicht gemessen", and such nights stay out of the typical range.
        let measuredNights = earlier.compactMap(\.metrics)
        if m.efficiencyMeasured {
            let efficiencyScore = ScoringCurves.efficiency(m.efficiency)
            result.append(RatedFactor(
                factor: .efficiency, rating: Rating(score: efficiencyScore), score: Int(efficiencyScore.rounded()),
                valueText: SerenaFormat.percent(m.efficiency),
                typicalText: typicalPercent(measuredNights.filter(\.efficiencyMeasured).map(\.efficiency),
                                            value: m.efficiency),
                explanation: m.efficiency >= 0.85
                    ? "Du hast \(SerenaFormat.percent(m.efficiency)) deiner Zeit im Bett geschlafen."
                    : "Du hast \(SerenaFormat.percent(m.efficiency)) deiner Zeit im Bett geschlafen; gesund sind 85 % oder mehr."))
        } else {
            result.append(RatedFactor(
                factor: .efficiency, rating: .poor, score: 0, valueText: "Nicht gemessen",
                explanation: onlyTheSleepBlock(night) + " Wie viel deiner Zeit im Bett du geschlafen hast, lässt sich darum nicht sagen.",
                isMeasured: false))
        }

        // Continuity, rated from what was measured, like the score (`SleepScore.continuityScore`): without a
        // known number of wake-ups (awake time typed in as a total) no count is named; without measured
        // wake-ups (one unbroken asleep block) only efficiency is rated, and such nights stay out of the
        // typical range; with nothing around the asleep block nothing is rated.
        let wakeUps = SerenaFormat.plural(m.awakenings, "Wachphase", "Wachphasen")
        let awake = SerenaFormat.duration(m.wasoMinutes)
        let measuredWaso = measuredNights.filter(\.interruptionsMeasured).map(\.wasoMinutes)
        if let continuityScore = SleepScore.continuityScore(m) {
            let rating = Rating(score: continuityScore)
            let score = Int(continuityScore.rounded())
            if !m.interruptionsMeasured {
                result.append(RatedFactor(
                    factor: .continuity, rating: rating, score: score, valueText: "Wachphasen nicht gemessen",
                    explanation: "Wachphasen hat die Quelle dieser Nacht nicht aufgezeichnet. Bewertet ist darum nur, wie viel deiner Zeit im Bett du geschlafen hast (\(SerenaFormat.percent(m.efficiency))).",
                    isMeasured: false))
            } else if !m.awakeningsMeasured {
                result.append(RatedFactor(
                    factor: .continuity, rating: rating, score: score, valueText: "\(awake) wach",
                    typicalText: typical(measuredWaso, value: m.wasoMinutes, unit: " wach", format: SerenaFormat.duration),
                    explanation: (m.wasoMinutes <= 20
                        ? "Nach dem Einschlafen warst du insgesamt nur \(awake) wach."
                        : "Nach dem Einschlafen warst du insgesamt \(awake) wach – das hat die Nacht unterbrochen.")
                        + " Wie oft du aufgewacht bist, ist offen: Die Wachzeit ist als Summe eingetragen."))
            } else {
                result.append(RatedFactor(
                    factor: .continuity, rating: rating, score: score,
                    valueText: "\(wakeUps) · \(awake) wach",
                    typicalText: typical(measuredWaso, value: m.wasoMinutes, unit: " wach", format: SerenaFormat.duration),
                    explanation: m.awakenings <= 1 && m.wasoMinutes <= 20
                        ? "Gut durchgeschlafen: \(m.awakenings == 0 ? "keine Wachphase" : wakeUps), \(awake) wach."
                        : (m.awakenings == 0 ? "Du warst insgesamt \(awake) wach" : "Du warst \(SerenaFormat.times(m.awakenings)) wach, insgesamt \(awake)")
                            + " – das hat die Nacht unterbrochen."))
            }
        } else {
            result.append(RatedFactor(
                factor: .continuity, rating: .poor, score: 0, valueText: "Nicht gemessen",
                explanation: onlyTheSleepBlock(night) + " Ob du durchgeschlafen hast, lässt sich darum nicht sagen; dein Schlafwert rechnet ohne diesen Teil.",
                isMeasured: false))
        }

        // Falling asleep.
        if let latency = m.latencyMinutes {
            let score = SleepScore.latencyScore(latency)
            result.append(RatedFactor(
                factor: .latency, rating: Rating(score: score), score: Int(score.rounded()),
                valueText: SerenaFormat.duration(latency),
                typicalText: typical(earlier.compactMap { $0.metrics?.latencyMinutes }, value: latency,
                                     format: SerenaFormat.duration),
                explanation: latency < 5
                    ? "Du bist in weniger als 5 Minuten eingeschlafen; so schnell geht das meist nur, wenn dir Schlaf fehlt."
                    : latency <= 20 ? "Du bist in \(SerenaFormat.duration(latency)) eingeschlafen, genau im idealen Bereich von 5 bis 20 Minuten."
                    : "Du hast \(SerenaFormat.duration(latency)) zum Einschlafen gebraucht."))
        }

        // Timing (from the score, which knows your usual midpoint and the target bedtime).
        if let timing = night.score?.contributor(.timing) {
            result.append(RatedFactor(factor: .timing, rating: Rating(score: Double(timing.score)), score: timing.score,
                                      valueText: timing.valueText, explanation: timing.explanation))
        }
        return result
    }

    /// Why efficiency and continuity of a night weren't measured: one asleep block with no time in bed
    /// around it and no wake-ups.
    static func onlyTheSleepBlock(_ night: NightAnalysis) -> String {
        night.isDiaryOnly
            ? "Im Schlaftagebuch stehen für diese Nacht nur Beginn und Ende des Schlafs – keine Zeit bis zum Einschlafen, kein späteres Aufstehen und keine Wachzeit."
            : "Die Quelle dieser Nacht hat nur den Schlafblock geschrieben, ohne Zeit im Bett davor oder danach und ohne Wachphasen."
    }

    /// Heart-rate dip: ≥ 18 % → 100, 12 % → 80, 7 % → 55, 0 % → 20.
    public static func dipScore(_ dip: Double) -> Double {
        ScoringCurves.curve(dip * 100, [(0, 20), (7, 55), (12, 80), (18, 100)])
    }

    /// "Sonst 7 h 5 min – 7 h 50 min" (usually …): the middle half of earlier nights. With the night's own
    /// `value` outside that range it adds " · heute weniger" or " · heute mehr", so a rating against the healthy
    /// range („Ausgezeichnet“) never reads as if the night were as usual – the trend cards say the same
    /// („Unter normal“). `unit` goes after the range ("wach").
    static func typical(_ values: [Double], value: Double? = nil, unit: String = "",
                        format: (Double) -> String) -> String? {
        guard let range = TypicalRange.of(values, minimum: typicalMinimum) else { return nil }
        return "Sonst \(format(range.lowerBound)) – \(format(range.upperBound))\(unit)" + comparison(value, range)
    }

    /// "Sonst 91–94 %" for fractions, with the same comparison as `typical`.
    static func typicalPercent(_ values: [Double], value: Double? = nil) -> String? {
        guard let range = TypicalRange.of(values, minimum: typicalMinimum) else { return nil }
        let low = SerenaFormat.percent(range.lowerBound).replacingOccurrences(of: " %", with: "")
        return "Sonst \(low)–\(SerenaFormat.percent(range.upperBound))" + comparison(value, range)
    }

    /// " · heute weniger" / " · heute mehr" when `value` lies outside `range` by more than a tenth of its
    /// width (the trend cards' margin), else "".
    static func comparison(_ value: Double?, _ range: ClosedRange<Double>) -> String {
        guard let value else { return "" }
        let margin = (range.upperBound - range.lowerBound) * 0.1
        if value < range.lowerBound - margin { return " · heute weniger" }
        if value > range.upperBound + margin { return " · heute mehr" }
        return ""
    }

    /// `name` is the stage with its possessive, as the subject ("Dein Tiefschlaf").
    private static func stageText(_ name: String, share: Double, range: ClosedRange<Double>) -> String {
        let span = "\(Int((range.lowerBound * 100).rounded()))–\(Int((range.upperBound * 100).rounded())) %"
        let part = "\(name) machte \(SerenaFormat.percent(share)) deines Schlafs aus"
        // Compare the rounded percentages the sentence shows, so "23 %" is never "über … 13–23 %".
        let shown = Int((share * 100).rounded())
        if shown < Int((range.lowerBound * 100).rounded()) { return "\(part), unter den gesunden \(span)." }
        if shown > Int((range.upperBound * 100).rounded()) { return "\(part), über den üblichen \(span) – oft ein Nachholeffekt nach kurzen Nächten." }
        return "\(part), im gesunden Bereich von \(span)."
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
