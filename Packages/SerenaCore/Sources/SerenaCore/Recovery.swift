import Foundation

/// What a recovery score means for the day.
public enum RecoveryLevel: String, Codable, CaseIterable, Sendable {
    /// ≥ 80
    case ready
    /// 65–79
    case good
    /// 50–64
    case easy
    /// < 50
    case rest

    public init(score: Int) {
        switch score {
        case 80...: self = .ready
        case 65..<80: self = .good
        case 50..<65: self = .easy
        default: self = .rest
        }
    }

    public var minimum: Int {
        switch self {
        case .ready: 80
        case .good: 65
        case .easy: 50
        case .rest: 0
        }
    }

    public var title: String {
        switch self {
        case .ready: "Ready to push"
        case .good: "Good to go"
        case .easy: "Take it easy"
        case .rest: "Rest and recover"
        }
    }

    public var guidance: String {
        switch self {
        case .ready: "Your body has recovered well: a good day for hard training or demanding work."
        case .good: "Recovered enough for a normal day; train as planned and listen to your body."
        case .easy: "Recovery is a bit behind: keep training light today and protect tonight's sleep."
        case .rest: "Your body is under strain: rest, drink enough and go to bed early tonight."
        }
    }
}

/// Readiness (0–100) for the wake-up day: how recovered the body is, from the night's vitals against your
/// own baselines, last night's sleep and your sleep debt.
///
/// Weights (of 100, when everything is known):
/// - **HRV 35** – ln SDNN of the night against your 30-day ln baseline (z-score; Apple Watch records SDNN).
///   A drop in vagally mediated HRV is the most sensitive everyday marker of incomplete recovery, and
///   HRV-guided training beats fixed plans (Kiviniemi et al. 2007; Plews et al. 2012, 2013).
/// - **Heart rate 20** – mean sleeping heart rate (else Apple's resting heart rate, else the night's lowest)
///   against its baseline; lower is better. Raised after hard training, alcohol, illness (Buchheit 2014).
/// - **Sleep 25** – last night's Sleep Score: recovery happens during sleep.
/// - **Sleep debt 10** – accumulated short nights impair function even when one night looks fine
///   (Van Dongen et al. 2003).
/// - **Breathing rate 5** and **wrist temperature 5** – stable in health, so only deviations count: over
///   ~1 breath/min or ~0.5 °C off your normal. Both rise early in infections (Miller et al. 2020; Mason et
///   al. 2022). Strong rises also cap the score (see `warning`).
///
/// WHOOP's recovery likewise rests mostly on HRV, then resting heart rate, breathing rate and sleep; Oura's
/// readiness adds temperature, sleep balance and activity. Serena publishes its weights.
///
/// Missing inputs are re-weighted over the known ones. A vital needs `Baseline.minimumCount` (5) nights
/// before it counts and gets full weight at 14 nights (its weight is multiplied by the baseline's
/// confidence). With no vitals at all the score rests on sleep and debt alone.
public struct Recovery: Codable, Equatable, Sendable {
    public enum Factor: String, Codable, CaseIterable, Sendable {
        case hrv
        case heartRate
        case sleep
        case debt
        case respiratoryRate
        case temperature

        public var title: String {
            switch self {
            case .hrv: "Heart rate variability"
            case .heartRate: "Resting heart rate"
            case .sleep: "Last night's sleep"
            case .debt: "Sleep debt"
            case .respiratoryRate: "Breathing rate"
            case .temperature: "Wrist temperature"
            }
        }

        /// Nominal weight (points out of 100 when every input is known).
        public var weight: Double {
            switch self {
            case .hrv: 35
            case .heartRate: 20
            case .sleep: 25
            case .debt: 10
            case .respiratoryRate: 5
            case .temperature: 5
            }
        }
    }

    /// Days of baseline (before the wake day).
    public static let baselineDays = 30
    /// SD floors so a very steady history doesn't make tiny changes look dramatic: ln HRV 0.05 (≈ 5 %),
    /// heart rate 1.5 bpm.
    public static let hrvMinimumSD = 0.05
    public static let heartRateMinimumSD = 1.5
    /// "Off your normal" lines.
    public static let respiratoryTolerance = 1.0
    public static let temperatureTolerance = 0.5

    public var wakeDay: String
    public var score: Int
    public var level: RecoveryLevel
    /// In `Factor` order, only the inputs that counted.
    public var contributors: [ScoreContributor]
    /// At least one vital counted (else the score is from sleep and debt only).
    public var usesVitals: Bool
    /// The night has vitals but Serena has fewer than 14 nights of them to compare with.
    public var isCalibrating: Bool
    /// Nights with heart data in the baseline window.
    public var daysOfData: Int
    /// Raised temperature or breathing rate: shown prominently, and the score is capped.
    public var warning: String?

    public init(wakeDay: String, score: Int, level: RecoveryLevel, contributors: [ScoreContributor], usesVitals: Bool,
                isCalibrating: Bool, daysOfData: Int, warning: String? = nil) {
        self.wakeDay = wakeDay
        self.score = score
        self.level = level
        self.contributors = contributors
        self.usesVitals = usesVitals
        self.isCalibrating = isCalibrating
        self.daysOfData = daysOfData
        self.warning = warning
    }

    public func contributor(_ factor: Factor) -> ScoreContributor? {
        contributors.first { $0.id == factor.rawValue }
    }

    /// What to do with the day: the warning when there is one, else the level's advice.
    public var guidance: String { warning ?? level.guidance }

    /// "Serena is learning your normal values (9 of 14 nights) …" while calibrating.
    public var calibrationText: String? {
        guard isCalibrating else { return nil }
        let progress = "\(daysOfData) of \(Baseline.fullConfidenceCount) nights"
        if daysOfData < Baseline.minimumCount {
            return "Serena is learning your normal values (\(progress)). Heart values count from "
                + "\(Baseline.minimumCount) nights on; until then recovery rests on your sleep."
        }
        return "Serena is still learning your normal values (\(progress)), so heart values count a little less for now."
    }

    // MARK: Sub-scores

    /// HRV: 75 at your baseline, +25 per SD above (100 from +1 SD), −25 per SD below (0 at −3 SD).
    public static func hrvScore(z: Double) -> Double { ScoringFormat.clamp(75 + 25 * z) }

    /// Heart rate: the mirror image of HRV – lower than usual is better.
    public static func heartRateScore(z: Double) -> Double { ScoringFormat.clamp(75 - 25 * z) }

    /// Breathing rate: 100 within ±1 breath/min of your normal, 20 at 3 off, 0 at 4 off.
    public static func respiratoryScore(deviation: Double) -> Double {
        ScoringFormat.curve(abs(deviation), [(respiratoryTolerance, 100), (3, 20), (4, 0)])
    }

    /// Wrist temperature: 100 within ±0.5 °C, 20 at 1.5 °C off, 0 at 2 °C off.
    public static func temperatureScore(deviation: Double) -> Double {
        ScoringFormat.curve(abs(deviation), [(temperatureTolerance, 100), (1.5, 20), (2, 0)])
    }

    /// Debt: 100 up to 1 h, 85 at 2 h (the "low" line), 45 at 5 h ("high"), 0 at 8 h.
    public static func debtScore(minutes: Double) -> Double {
        ScoringFormat.curve(minutes, [(60, 100), (120, 85), (300, 45), (480, 0)])
    }

    // MARK: Computing

    /// Readiness for `wakeDay`.
    /// - Parameters:
    ///   - vitals: the night's vitals (nil or empty without a watch).
    ///   - history: vitals of earlier nights by wake day (the baselines are taken from the 30 days before).
    ///   - sleepScore: last night's `SleepScore.score`.
    ///   - debtMinutes: `SleepDebt.minutes`, nil when there are no nights to measure it.
    /// - Returns: nil when there is nothing at all to judge.
    public static func compute(wakeDay: String, vitals: NightVitals?, history: [String: NightVitals],
                               sleepScore: Int?, debtMinutes: Double?) -> Recovery? {
        let night = vitals ?? NightVitals()
        func baseline(_ key: KeyPath<NightVitals, Double?>, _ transform: BaselineTransform = .none) -> Baseline? {
            let samples = history.compactMap { day, v in v[keyPath: key].map { BaselineSample(day: day, value: $0) } }
            return Baseline.compute(samples, before: wakeDay, windowDays: baselineDays, transform: transform)
        }
        var parts: [Part] = []
        var deviations = (temperature: 0.0, respiratory: 0.0)

        if let hrv = night.hrv, hrv > 0, let b = baseline(\.hrv, .log), b.isCalibrated,
           let z = b.zScore(hrv, minimumSD: hrvMinimumSD) {
            parts.append(hrvPart(hrv, baseline: b, z: z))
        }
        if let part = heartRatePart(night, baseline: baseline) { parts.append(part) }
        if let sleepScore { parts.append(sleepPart(sleepScore)) }
        if let debtMinutes { parts.append(debtPart(debtMinutes)) }
        if let rr = night.respiratoryRate, let b = baseline(\.respiratoryRate), b.isCalibrated {
            deviations.respiratory = b.deviation(rr)
            parts.append(respiratoryPart(rr, baseline: b))
        }
        if let temp = night.wristTemperature, let b = baseline(\.wristTemperature), b.isCalibrated {
            deviations.temperature = b.deviation(temp)
            parts.append(temperaturePart(temp, baseline: b))
        }

        let totalWeight = parts.map(\.weight).reduce(0, +)
        guard totalWeight > 0 else { return nil }
        let contributors = parts.map { part in
            ScoreContributor(id: part.factor.rawValue, title: part.title,
                             score: Int(ScoringFormat.clamp(part.score).rounded()), weight: part.weight / totalWeight,
                             valueText: part.value, explanation: part.text)
        }
        var score = Int((parts.map { $0.weight * ScoringFormat.clamp($0.score) }.reduce(0, +) / totalWeight).rounded())
        let warning = illnessWarning(temperature: deviations.temperature, respiratory: deviations.respiratory)
        if let cap = warning?.cap { score = min(score, cap) }

        let heartDays = Set(history.compactMap { day, v -> String? in
            guard let today = BinisoftExchange.civilDays(wakeDay), let ordinal = BinisoftExchange.civilDays(day),
                  (1...baselineDays).contains(today - ordinal),
                  v.hrv != nil || v.heartRate != nil || v.restingHeartRate != nil || v.heartRateMin != nil
            else { return nil }
            return day
        }).count
        let hasVitals = night.hrv != nil || night.heartRate != nil || night.restingHeartRate != nil
            || night.heartRateMin != nil || night.respiratoryRate != nil || night.wristTemperature != nil
        let vitalFactors: Set<Factor> = [.hrv, .heartRate, .respiratoryRate, .temperature]
        return Recovery(wakeDay: wakeDay, score: score, level: RecoveryLevel(score: score), contributors: contributors,
                        usesVitals: parts.contains { vitalFactors.contains($0.factor) },
                        isCalibrating: hasVitals && heartDays < Baseline.fullConfidenceCount,
                        daysOfData: heartDays, warning: warning?.text)
    }

    struct Part {
        var factor: Factor
        var weight: Double
        var score: Double
        var title: String
        var value: String
        var text: String
    }

    static func hrvPart(_ hrv: Double, baseline b: Baseline, z: Double) -> Part {
        let text: String
        switch b.position(of: hrv, range: .smallestWorthwhileChange, minimumSD: hrvMinimumSD) {
        case .above: text = "Your HRV is above your normal range: your nervous system has recovered well."
        case .within: text = "Your HRV is in your normal range."
        case .below: text = "Your HRV is below your normal range, a common sign of stress, a hard day, alcohol or a coming cold."
        }
        return Part(factor: .hrv, weight: Factor.hrv.weight * b.confidence, score: hrvScore(z: z),
                    title: Factor.hrv.title, value: "\(Int(hrv.rounded())) ms · usual \(Int(b.typical.rounded())) ms",
                    text: text)
    }

    /// The first heart measure that the night has and that has a calibrated baseline.
    static func heartRatePart(_ night: NightVitals,
                              baseline: (KeyPath<NightVitals, Double?>, BaselineTransform) -> Baseline?) -> Part? {
        let measures: [(KeyPath<NightVitals, Double?>, String, String)] = [
            (\.heartRate, "Sleeping heart rate", "sleeping heart rate"),
            (\.restingHeartRate, "Resting heart rate", "resting heart rate"),
            (\.heartRateMin, "Lowest heart rate", "lowest heart rate"),
        ]
        for (key, title, name) in measures {
            guard let value = night[keyPath: key], value > 0, let b = baseline(key, .none), b.isCalibrated,
                  let z = b.zScore(value, minimumSD: heartRateMinimumSD) else { continue }
            let diff = Int(b.deviation(value).rounded())
            let text: String
            switch b.position(of: value, range: .smallestWorthwhileChange, minimumSD: heartRateMinimumSD) {
            case .above:
                text = "Your \(name) was \(abs(diff)) bpm above your normal; your body is still working something off, like training, alcohol, illness or a late meal."
            case .below:
                text = "Your \(name) was \(abs(diff)) bpm below your normal, a sign of good recovery."
            case .within:
                text = "Your \(name) was at your normal level."
            }
            return Part(factor: .heartRate, weight: Factor.heartRate.weight * b.confidence, score: heartRateScore(z: z),
                        title: title, value: "\(Int(value.rounded())) bpm · usual \(Int(b.typical.rounded())) bpm",
                        text: text)
        }
        return nil
    }

    static func sleepPart(_ sleepScore: Int) -> Part {
        let s = max(0, min(100, sleepScore))
        let text: String
        switch ScoreLabel(score: s) {
        case .excellent: text = "Last night's sleep scored \(s): a strong base for today."
        case .good: text = "Last night's sleep scored \(s): a solid base for today."
        case .fair: text = "Last night's sleep scored only \(s), so recovery had less time to work."
        case .poor: text = "Last night's sleep scored \(s); a poor night slows recovery more than anything else."
        }
        return Part(factor: .sleep, weight: Factor.sleep.weight, score: Double(s), title: Factor.sleep.title,
                    value: "\(s) · \(ScoreLabel(score: s).title)", text: text)
    }

    static func debtPart(_ minutes: Double) -> Part {
        let debt = max(0, minutes)
        let amount = ScoringFormat.duration(debt)
        let text: String
        switch SleepDebt.Level(minutes: debt) {
        case .low: text = debt < 15 ? "You have no sleep debt." : "Your sleep debt is low (\(amount))."
        case .moderate: text = "You carry \(amount) of sleep debt; it drags on recovery until you repay it."
        case .high: text = "You carry \(amount) of sleep debt, which keeps your body from fully recovering."
        }
        return Part(factor: .debt, weight: Factor.debt.weight, score: debtScore(minutes: debt), title: Factor.debt.title,
                    value: debt < 1 ? "None" : amount, text: text)
    }

    static func respiratoryPart(_ rate: Double, baseline b: Baseline) -> Part {
        let d = b.deviation(rate)
        let off = String(format: "%.1f", abs(d))
        let text: String
        if d > respiratoryTolerance {
            text = "Your breathing rate was \(off) breaths/min above your normal; that often comes with illness, strain or a warm room."
        } else if d < -respiratoryTolerance {
            text = "Your breathing rate was \(off) breaths/min below your normal."
        } else {
            text = "Your breathing rate was in your usual range."
        }
        return Part(factor: .respiratoryRate, weight: Factor.respiratoryRate.weight * b.confidence,
                    score: respiratoryScore(deviation: d), title: Factor.respiratoryRate.title,
                    value: String(format: "%.1f br/min · usual %.1f", rate, b.typical), text: text)
    }

    static func temperaturePart(_ temperature: Double, baseline b: Baseline) -> Part {
        let d = b.deviation(temperature)
        let off = String(format: "%.1f", abs(d))
        let text: String
        if d > temperatureTolerance {
            text = "Your wrist temperature was \(off) °C above your normal; illness, alcohol, a warm bedroom or the menstrual cycle can raise it."
        } else if d < -temperatureTolerance {
            text = "Your wrist temperature was \(off) °C below your normal, often a cold room or a loose band."
        } else {
            text = "Your wrist temperature was in your usual range."
        }
        return Part(factor: .temperature, weight: Factor.temperature.weight * b.confidence,
                    score: temperatureScore(deviation: d), title: Factor.temperature.title,
                    value: "\(ScoringFormat.signed(d)) °C vs usual", text: text)
    }

    /// Raised temperature or breathing rate together, or one of them strongly, often comes before you feel
    /// ill (Mason et al. 2022; Miller et al. 2020). Then readiness is capped: at 49 for a strong rise
    /// (≥ +1 °C or ≥ +2.5 breaths/min), at 64 when both are mildly up.
    static func illnessWarning(temperature: Double, respiratory: Double) -> (text: String, cap: Int)? {
        let strong = temperature >= 1.0 || respiratory >= 2.5
        let both = temperature > temperatureTolerance && respiratory > respiratoryTolerance
        guard strong || both else { return nil }
        let what: String
        if temperature > temperatureTolerance && respiratory > respiratoryTolerance {
            what = "Your temperature and breathing rate are"
        } else if temperature >= 1.0 {
            what = "Your temperature is"
        } else {
            what = "Your breathing rate is"
        }
        return ("\(what) well above your normal; your body may be fighting something. Take it easy today and see how you feel.",
                strong ? 49 : 64)
    }
}
