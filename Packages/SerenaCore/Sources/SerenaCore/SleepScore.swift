import Foundation

/// One part of a score, shown as a row: what it is, how it did (0–100), how much it counts, the measured
/// value and one plain sentence on why. The Sleep Score's contributors; the UI draws each one alike.
public struct ScoreContributor: Codable, Equatable, Sendable, Identifiable {
    /// Stable id ("duration", "timing", …).
    public var id: String
    public var title: String
    /// 0…100.
    public var score: Int
    /// Share of the total after re-weighting (0…1); the contributors of one score add up to 1.
    public var weight: Double
    /// The measured value, short ("7 h 20 min von 8 h", "94 % Schlafeffizienz").
    public var valueText: String
    /// One plain sentence (German, informal "du").
    public var explanation: String

    public init(id: String, title: String, score: Int, weight: Double, valueText: String, explanation: String) {
        self.id = id
        self.title = title
        self.score = score
        self.weight = weight
        self.valueText = valueText
        self.explanation = explanation
    }

    /// Points it adds to the total (score × weight).
    public var points: Double { Double(score) * weight }
}

/// The word next to a 0–100 score. Cut-offs follow Oura (≥ 85 "optimal", 70–84 "good") and Bevel
/// (> 85 excellent, < 70 poor), with "fair" splitting the wide band below 70.
public enum ScoreLabel: String, Codable, CaseIterable, Sendable {
    case excellent
    case good
    case fair
    case poor

    public init(score: Int) {
        switch score {
        case 85...: self = .excellent
        case 70..<85: self = .good
        case 55..<70: self = .fair
        default: self = .poor
        }
    }

    /// Lowest score with this label.
    public var minimum: Int {
        switch self {
        case .excellent: 85
        case .good: 70
        case .fair: 55
        case .poor: 0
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
}

/// Serena's Sleep Score (0–100) for one night: five transparent contributors, each 0–100, weighted.
/// docs/SCORE.md describes the whole method.
///
/// Weights (of 100, when everything is known; score version 3, the stricter balance the owner chose after
/// comparing Serena with Bevel – duration and sleep depth count more, regular timing less):
/// - **Duration 40** – sleep against tonight's need, each 10 % short costing 20 points. Restricted sleep
///   degrades next-day function dose-dependently (Van Dongen et al. 2003), so it is the largest part, as in
///   every commercial score.
/// - **Continuity 20** – efficiency (≥ 85 % good), wake after sleep onset (≤ 20 min good) and awakenings
///   (≤ 1 good), the NSF sleep-quality indicators (Ohayon et al. 2017). Fragmented sleep leaves people
///   sleepier at the same total (Bonnet 1986; Stepanski 2002). Only what was measured counts: without a
///   known number of wake-ups (time awake typed in as a total, `NightMetrics.awakeningsMeasured`)
///   efficiency and time awake; when the source can't show wake-ups (`NightMetrics.interruptionsMeasured`)
///   efficiency alone; for one asleep block with no time in bed around it
///   (`NightMetrics.efficiencyMeasured`) nothing – then continuity is left out like depth or latency.
/// - **Timing 10** – the night's midpoint against your regular midpoint, the final wake-up against your
///   regular wake-up (circular means of recent nights), and the target bedtime when one is set. Irregular
///   sleep timing is linked to worse health even at equal duration (Phillips et al. 2017; Windred et al.
///   2024). Going to bed earlier never costs points. Small since version 3: a night at your usual time
///   but short or shallow is not a good night.
/// - **Depth 25** – deep (60 %) and REM (40 %) shares against healthy ranges (deep ≈ 13–23 %, REM ≈ 20–25 %
///   in adults; Carskadon & Dement; Ohayon et al. 2004); below a range the score falls with the square of the
///   share (three quarters of the lower bound → 56, half → 25). Deep sleep carries the body's recovery and
///   REM the mind's, which is why Bevel and Oura weigh them heavily. Wearable staging only moderately agrees
///   with polysomnography (Chinoy et al. 2021): a single night's stages are an estimate, the trend is
///   reliable. Without stages its weight goes to the others.
/// - **Latency 5** – 5–20 min to fall asleep is ideal; under 5 min suggests high sleep pressure (Oura's
///   guidance), over 30 min is the usual insomnia line. Left out when Serena doesn't know the bedtime.
///
/// Compared with Apple's Sleep Score (watchOS 26: duration 50, bedtime consistency 30, interruptions 20,
/// no stages) Serena is stricter: it counts deep and REM sleep and weighs regularity less. Bevel (time
/// asleep, heart-rate dip, REM, deep, efficiency, continuity) and Oura (total sleep, efficiency,
/// restfulness, REM, deep, latency, timing) don't publish their weights; Serena's are published here and in
/// the app. The heart-rate dip is not part of Serena's score: recovery is Hera's.
///
/// Missing contributors are re-weighted: `score = Σ wᵢ·sᵢ / Σ wᵢ` over the known ones.
public struct SleepScore: Codable, Equatable, Sendable {
    public enum Factor: String, Codable, CaseIterable, Sendable {
        case duration
        case continuity
        case timing
        case depth
        case latency

        public var title: String {
            switch self {
            case .duration: "Schlafdauer"
            case .continuity: "Durchschlafen"
            case .timing: "Schlafzeitpunkt"
            case .depth: "Tief- & REM-Schlaf"
            case .latency: "Einschlafzeit"
            }
        }

        /// The title with its article, as the subject of a sentence ("der Schlafzeitpunkt").
        var subject: String {
            switch self {
            case .duration: "die Schlafdauer"
            case .continuity: "das Durchschlafen"
            case .timing: "der Schlafzeitpunkt"
            case .depth: "der Tief- & REM-Schlaf"
            case .latency: "die Einschlafzeit"
            }
        }

        /// Nominal weight (points out of 100 when every factor is known).
        public var weight: Double {
            switch self {
            case .duration: 40
            case .continuity: 20
            case .timing: 10
            case .depth: 25
            case .latency: 5
            }
        }
    }

    public var score: Int
    public var label: ScoreLabel
    /// In `Factor` order, only the ones that could be judged.
    public var contributors: [ScoreContributor]
    public var asleepMinutes: Double
    public var needMinutes: Double
    public var hasStages: Bool

    public init(score: Int, label: ScoreLabel, contributors: [ScoreContributor], asleepMinutes: Double,
                needMinutes: Double, hasStages: Bool) {
        self.score = score
        self.label = label
        self.contributors = contributors
        self.asleepMinutes = asleepMinutes
        self.needMinutes = needMinutes
        self.hasStages = hasStages
    }

    public func contributor(_ factor: Factor) -> ScoreContributor? {
        contributors.first { $0.id == factor.rawValue }
    }

    /// The contributor that cost the most points (nil when all are at 100).
    public var weakest: ScoreContributor? {
        contributors.filter { $0.score < 100 }
            .max { (100 - Double($0.score)) * $0.weight < (100 - Double($1.score)) * $1.weight }
    }

    /// "Gut: 7 h 20 min geschlafen; die meisten Punkte hat der Schlafzeitpunkt gekostet."
    public var summary: String {
        let base = "\(label.title): \(ScoringFormat.duration(asleepMinutes)) geschlafen"
        if let weak = weakest, weak.score < 70 {
            let subject = Factor(rawValue: weak.id)?.subject ?? "„\(weak.title)“"
            return base + "; die meisten Punkte hat \(subject) gekostet."
        }
        return base + "."
    }

    // MARK: Computing

    /// The score of one night.
    /// - Parameters:
    ///   - needMinutes: the night's sleep need (`SleepNeed.totalMinutes`, or the goal).
    ///   - regularMidpoint: your usual sleep midpoint, minutes after midnight (`regularMidpoint(…)`); nil in
    ///     the first nights.
    ///   - regularWake: your usual final wake-up, minutes after midnight (`regularClockTime(…)` of recent
    ///     wake-ups); nil in the first nights.
    ///   - targetBedtime: lights-out target, minutes after midnight (`NightPlan.bedtime`), when one is set.
    ///   - age: for age-adjusted deep/REM ranges; nil uses adult ranges.
    public static func compute(metrics m: NightMetrics, needMinutes: Double, regularMidpoint: Int?,
                               regularWake: Int? = nil, targetBedtime: Int? = nil, age: Int? = nil,
                               clock: DayClock) -> SleepScore {
        let need = needMinutes > 0 ? needMinutes : 480
        var parts: [(Factor, Double, String, String)] = []
        parts.append(duration(asleep: m.asleepMinutes, need: need))
        if let continuity = continuity(m) { parts.append(continuity) }
        if let timing = timing(m, regularMidpoint: regularMidpoint, regularWake: regularWake,
                               targetBedtime: targetBedtime, clock: clock) {
            parts.append(timing)
        }
        if let depth = depth(m, age: age) { parts.append(depth) }
        if let latency = latency(m.latencyMinutes) { parts.append(latency) }

        let totalWeight = parts.map { $0.0.weight }.reduce(0, +)
        let contributors = parts.map { factor, score, value, text in
            ScoreContributor(id: factor.rawValue, title: factor.title, score: Int(ScoringFormat.clamp(score).rounded()),
                             weight: factor.weight / totalWeight, valueText: value, explanation: text)
        }
        let raw = parts.map { $0.0.weight * ScoringFormat.clamp($0.1) }.reduce(0, +) / totalWeight
        let score = Int(raw.rounded())
        return SleepScore(score: score, label: ScoreLabel(score: score), contributors: contributors,
                          asleepMinutes: m.asleepMinutes, needMinutes: need, hasStages: m.hasStages)
    }

    /// Duration: 100 from the need up to 2 h beyond it; each 10 % short of the need costs 20 points (7 of 8 h
    /// → 75, 6 of 8 h → 50); beyond +2 h a gentle 10 points per hour down to 70, since very long sleep is more often a
    /// sign (catch-up, illness) than a goal.
    public static func durationScore(asleep: Double, need: Double) -> Double {
        let need = max(60, need)
        let surplus = asleep - need
        if surplus >= 0 {
            let over = surplus - 120
            return over <= 0 ? 100 : max(70, 100 - over / 60 * 10)
        }
        return ScoringFormat.clamp(100 - 200 * (1 - asleep / need))
    }

    static func duration(asleep: Double, need: Double) -> (Factor, Double, String, String) {
        let score = durationScore(asleep: asleep, need: need)
        let diff = asleep - need
        let value = "\(ScoringFormat.duration(asleep)) von \(ScoringFormat.duration(need))"
        let text: String
        if diff < -10 {
            text = "Zu deinem Schlafbedarf von \(ScoringFormat.duration(need)) haben dir \(ScoringFormat.duration(-diff)) gefehlt; kurze Nächte erhöhen deine Schlafschuld."
        } else if diff > 120 {
            text = "Du hast \(ScoringFormat.duration(diff)) länger geschlafen als nötig; sehr lange Nächte bedeuten oft, dass du Schlaf nachholst oder krank wirst."
        } else {
            text = "Du hast ungefähr so viel geschlafen, wie du brauchst (\(ScoringFormat.duration(need)))."
        }
        return (.duration, score, value, text)
    }

    /// Continuity: 40 % efficiency (95 % → 100, 85 % → 80, 75 % → 45, 65 % → 0), 35 % wake after sleep onset
    /// (10 min → 100, 20 → 85, 50 → 40, 90 → 0), 25 % awakenings (≤ 1 → 100, 3 → 70, 5 → 40, 8 → 0).
    /// Anchors are the NSF "good quality" lines (Ohayon et al. 2017).
    public static func continuityScore(efficiency: Double, wasoMinutes: Double, awakenings: Int) -> Double {
        let parts = continuityParts(efficiency: efficiency, wasoMinutes: wasoMinutes, awakenings: awakenings)
        return 0.4 * parts.efficiency + 0.35 * parts.waso + 0.25 * parts.awakenings
    }

    static func continuityParts(efficiency: Double, wasoMinutes: Double, awakenings: Int)
        -> (efficiency: Double, waso: Double, awakenings: Double) {
        (ScoringFormat.curve(efficiency, [(0.65, 0), (0.75, 45), (0.85, 80), (0.95, 100)]),
         ScoringFormat.curve(wasoMinutes, [(10, 100), (20, 85), (50, 40), (90, 0)]),
         ScoringFormat.curve(Double(awakenings), [(1, 100), (2, 85), (3, 70), (5, 40), (8, 0)]))
    }

    /// Continuity of a night from what was measured (score version 2):
    /// - everything known: efficiency 40 %, wake after sleep onset 35 %, awakenings 25 %;
    /// - the number of wake-ups unknown (time awake typed in as a total, `awakeningsMeasured` false):
    ///   efficiency and wake after sleep onset, re-weighted to 0.4 / 0.75 and 0.35 / 0.75;
    /// - wake-ups not measured (one unbroken asleep block in an in-bed window): efficiency alone;
    /// - one asleep block with no time in bed around it (`efficiencyMeasured` false): nil, nothing was
    ///   measured – the score leaves continuity out and re-weights the rest.
    public static func continuityScore(_ m: NightMetrics) -> Double? {
        guard m.efficiencyMeasured else { return nil }
        let parts = continuityParts(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes, awakenings: m.awakenings)
        guard m.interruptionsMeasured else { return parts.efficiency }
        guard m.awakeningsMeasured else { return (0.4 * parts.efficiency + 0.35 * parts.waso) / 0.75 }
        return continuityScore(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes, awakenings: m.awakenings)
    }

    static func continuity(_ m: NightMetrics) -> (Factor, Double, String, String)? {
        guard let score = continuityScore(m) else { return nil }
        let parts = continuityParts(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes, awakenings: m.awakenings)
        guard m.interruptionsMeasured else {
            let efficiency = ScoringFormat.percent(m.efficiency)
            let value = "\(efficiency) Schlafeffizienz · Wachphasen nicht gemessen"
            let measured = "Wachphasen hat die Quelle dieser Nacht nicht aufgezeichnet, darum zählt hier nur die Schlafeffizienz."
            let text = parts.efficiency >= 85
                ? "Du hast \(efficiency) deiner Zeit im Bett geschlafen. " + measured
                : "Nur \(efficiency) deiner Zeit im Bett hast du geschlafen; unter 85 % fühlt sich eine Nacht meist unruhig an. " + measured
            return (.continuity, score, value, text)
        }
        guard m.awakeningsMeasured else {
            let awake = ScoringFormat.duration(m.wasoMinutes)
            let value = "\(ScoringFormat.percent(m.efficiency)) Schlafeffizienz · \(awake) wach"
            let measured = "Die Wachzeit ist als Summe eingetragen, darum zählen hier Schlafeffizienz und Wachzeit, nicht die Zahl der Wachphasen."
            let text: String
            if min(parts.efficiency, parts.waso) >= 85 {
                text = "Nach dem Einschlafen warst du insgesamt nur \(awake) wach. " + measured
            } else if parts.efficiency <= parts.waso {
                text = "Nur \(ScoringFormat.percent(m.efficiency)) deiner Zeit im Bett hast du geschlafen; unter 85 % fühlt sich eine Nacht meist unruhig an. " + measured
            } else {
                text = "Nach dem Einschlafen warst du insgesamt \(awake) wach; mehr als 20 Minuten machen die Nacht weniger erholsam. " + measured
            }
            return (.continuity, score, value, text)
        }
        let value = "\(ScoringFormat.percent(m.efficiency)) Schlafeffizienz · "
            + "\(ScoringFormat.plural(m.awakenings, "Wachphase", "Wachphasen")) · \(ScoringFormat.duration(m.wasoMinutes)) wach"
        let text: String
        if min(parts.efficiency, parts.waso, parts.awakenings) >= 85 {
            text = "Du hast ruhig durchgeschlafen, mit wenigen und kurzen Wachphasen."
        } else if parts.efficiency <= parts.waso && parts.efficiency <= parts.awakenings {
            text = "Nur \(ScoringFormat.percent(m.efficiency)) deiner Zeit im Bett hast du geschlafen; unter 85 % fühlt sich eine Nacht meist unruhig an."
        } else if parts.waso <= parts.awakenings {
            text = "Nach dem Einschlafen warst du insgesamt \(ScoringFormat.duration(m.wasoMinutes)) wach; mehr als 20 Minuten machen die Nacht weniger erholsam."
        } else {
            text = "Du bist \(ScoringFormat.times(m.awakenings)) aufgewacht; jedes Aufwachen unterbricht einen Schlafzyklus."
        }
        return (.continuity, score, value, text)
    }

    /// Timing, from up to three parts, each 100 at "as usual":
    /// - **mid**: Gaussian on the midpoint's distance from your regular midpoint (σ = 60 min: 30 min → 88,
    ///   1 h → 61, 2 h → 14), the shape fitted to Apple's bedtime-consistency points;
    /// - **wake**: Gaussian on the final wake-up's distance from your regular wake-up beyond 15 min
    ///   (σ = 60 min: 30 min → 97, 1 h → 75, 75 min → 61, 2 h → 22);
    /// - **bed**: with a target bedtime, going to bed more than 15 min late (same curve); early is never
    ///   penalised.
    ///
    /// Mix: mid 40 % · wake 30 % · bed 30 %; without a target bedtime mid 55 % · wake 45 %; re-weighted
    /// over the parts that are known. Going to bed earlier never costs points: an earlier midpoint counts as
    /// on time when the wake-up stayed within 15 min of the usual one.
    public static func timingScore(midpointDeviation: Int?, wakeDeviation: Int? = nil,
                                   minutesLateForBed: Int?) -> Double? {
        let parts = timingParts(midpointDeviation: midpointDeviation, wakeDeviation: wakeDeviation,
                                minutesLateForBed: minutesLateForBed)
        let weighted: [(Double, Double)] = minutesLateForBed == nil
            ? [(0.55, parts.mid), (0.45, parts.wake)].compactMap { w, v in v.map { (w, $0) } }
            : [(0.40, parts.mid), (0.30, parts.wake), (0.30, parts.bed)].compactMap { w, v in v.map { (w, $0) } }
        let total = weighted.map(\.0).reduce(0, +)
        guard total > 0 else { return nil }
        return weighted.map { $0.0 * $0.1 }.reduce(0, +) / total
    }

    /// The three timing parts (nil = unknown), with the early-bed rule applied to the midpoint.
    static func timingParts(midpointDeviation: Int?, wakeDeviation: Int?, minutesLateForBed: Int?)
        -> (mid: Double?, wake: Double?, bed: Double?) {
        func gauss(_ minutes: Int) -> Double { 100 * exp(-0.5 * pow(Double(minutes) / 60, 2)) }
        let mid = effectiveMidpointDeviation(midpointDeviation, wakeDeviation: wakeDeviation).map(gauss)
        let wake = wakeDeviation.map { gauss(max(0, abs($0) - 15)) }
        let bed = minutesLateForBed.map { $0 <= 15 ? 100 : gauss($0 - 15) }
        return (mid, wake, bed)
    }

    /// "Earlier to bed never costs points": an earlier midpoint with the usual wake-up (± 15 min) is on time.
    static func effectiveMidpointDeviation(_ deviation: Int?, wakeDeviation: Int?) -> Int? {
        guard let deviation else { return nil }
        if deviation < 0, let wakeDeviation, abs(wakeDeviation) <= 15 { return 0 }
        return deviation
    }

    static func timing(_ m: NightMetrics, regularMidpoint: Int?, regularWake: Int?, targetBedtime: Int?,
                       clock: DayClock) -> (Factor, Double, String, String)? {
        let midpoint = midpointMinutes(m, clock: clock)
        let wake = clock.minutesAfterMidnight(m.finalWake)
        let bed = clock.minutesAfterMidnight(m.inBedStart)
        let deviation = regularMidpoint.map { ClockMinutes.signedDifference(midpoint, $0) }
        let wakeDeviation = regularWake.map { ClockMinutes.signedDifference(wake, $0) }
        let late = targetBedtime.map { ClockMinutes.signedDifference(bed, $0) }
        guard let score = timingScore(midpointDeviation: deviation, wakeDeviation: wakeDeviation,
                                      minutesLateForBed: late) else { return nil }

        var values: [String] = []
        if let regularMidpoint {
            values.append("Schlafmitte \(ClockMinutes.text(midpoint)) · sonst \(ClockMinutes.text(regularMidpoint))")
        }
        if let regularWake {
            values.append("Aufwachen \(ClockMinutes.text(wake)) · sonst \(ClockMinutes.text(regularWake))")
        }
        if let targetBedtime {
            values.append("Ins Bett \(ClockMinutes.text(bed)) · Ziel \(ClockMinutes.text(targetBedtime))")
        }
        let parts = timingParts(midpointDeviation: deviation, wakeDeviation: wakeDeviation, minutesLateForBed: late)
        let midScore = parts.mid ?? 100
        let wakeScore = parts.wake ?? 100
        let bedScore = parts.bed ?? 100
        let earlyBed = deviation.map { $0 < -20 } == true
            && effectiveMidpointDeviation(deviation, wakeDeviation: wakeDeviation) == 0
        let text: String
        if let late, late > 15, bedScore < midScore, bedScore <= wakeScore {
            text = "Du bist \(ScoringFormat.duration(Double(late))) nach deiner Ziel-Schlafenszeit ins Bett gegangen."
        } else if let wakeDeviation, abs(wakeDeviation) > 20, wakeScore <= midScore {
            let direction = wakeDeviation > 0 ? "später" : "früher"
            text = "Du bist \(ScoringFormat.duration(Double(abs(wakeDeviation)))) \(direction) aufgewacht als sonst; eine feste Aufwachzeit stabilisiert deinen Rhythmus."
        } else if earlyBed {
            text = "Du bist früher eingeschlafen als sonst und zur gewohnten Zeit aufgewacht; früher schlafen kostet keine Punkte."
        } else if let deviation, deviation > 20 {
            text = "Die Mitte deines Schlafs lag \(ScoringFormat.duration(Double(deviation))) später als sonst; verschobener Schlaf wirkt wie ein kleiner Jetlag."
        } else if let deviation, deviation < -20 {
            text = "Die Mitte deines Schlafs lag \(ScoringFormat.duration(Double(-deviation))) früher als sonst; verschobener Schlaf wirkt wie ein kleiner Jetlag."
        } else if deviation != nil || wakeDeviation != nil {
            text = "Du hast zu deiner gewohnten Zeit geschlafen; ein fester Rhythmus hält deine innere Uhr im Takt."
        } else {
            text = "Du warst rechtzeitig im Bett."
        }
        return (.timing, score, values.joined(separator: " · "), text)
    }

    /// Healthy deep and REM shares (of staged sleep) by age. Adult default 13–23 % deep, 20–25 % REM
    /// (Carskadon & Dement; Oura's ranges); deep sleep falls about 2 % per decade (Ohayon et al. 2004),
    /// REM barely changes (Boulos et al. 2019).
    public static func healthyRanges(age: Int?) -> (deep: ClosedRange<Double>, rem: ClosedRange<Double>) {
        guard let age else { return (0.13...0.23, 0.20...0.25) }
        switch age {
        case ..<30: return (0.15...0.25, 0.20...0.25)
        case 30..<50: return (0.13...0.23, 0.19...0.24)
        case 50..<65: return (0.10...0.20, 0.18...0.23)
        default: return (0.05...0.15, 0.17...0.22)
        }
    }

    /// A share against its range: 100 inside; below with the square of the share (three quarters of the lower
    /// bound → 56, half → 25), so a clear shortfall counts as one; above −2 points per percentage point, at
    /// least 70 (a surplus is mostly rebound, not harm).
    public static func shareScore(_ share: Double, range: ClosedRange<Double>) -> Double {
        if share < range.lowerBound {
            let part = max(0, share) / range.lowerBound
            return ScoringFormat.clamp(100 * part * part)
        }
        if share > range.upperBound { return max(70, 100 - (share - range.upperBound) * 200) }
        return 100
    }

    static func depth(_ m: NightMetrics, age: Int?) -> (Factor, Double, String, String)? {
        guard m.hasStages, let deep = m.share(of: .deep), let rem = m.share(of: .rem) else { return nil }
        let ranges = healthyRanges(age: age)
        let deepScore = shareScore(deep, range: ranges.deep)
        let remScore = shareScore(rem, range: ranges.rem)
        let value = "Tiefschlaf \(ScoringFormat.percent(deep)) · REM-Schlaf \(ScoringFormat.percent(rem))"
        func span(_ r: ClosedRange<Double>) -> String {
            "\(Int((r.lowerBound * 100).rounded()))–\(Int((r.upperBound * 100).rounded())) %"
        }
        // The sentence shows rounded percentages: a share that rounds into the range counts as in range here.
        func shown(_ x: Double) -> Int { Int((x * 100).rounded()) }
        func inSpan(_ x: Double, _ r: ClosedRange<Double>) -> Bool {
            shown(x) >= shown(r.lowerBound) && shown(x) <= shown(r.upperBound)
        }
        let deepOK = deepScore >= 100 || inSpan(deep, ranges.deep)
        let remOK = remScore >= 100 || inSpan(rem, ranges.rem)
        let text: String
        if deepOK && remOK {
            text = "Tiefschlaf und REM-Schlaf lagen beide im gesunden Bereich."
        } else if !deepOK && (remOK || deepScore <= remScore) {
            text = deep < ranges.deep.lowerBound
                ? "Dein Tiefschlaf lag bei \(ScoringFormat.percent(deep)), unter den gesunden \(span(ranges.deep)); Alkohol, ein spätes Essen oder ein warmes Zimmer können ihn verringern."
                : "Dein Tiefschlaf lag bei \(ScoringFormat.percent(deep)), über den üblichen \(span(ranges.deep)); das ist häufig, wenn dein Körper nach kurzen Nächten Schlaf nachholt."
        } else {
            text = rem < ranges.rem.lowerBound
                ? "Dein REM-Schlaf lag bei \(ScoringFormat.percent(rem)), unter den gesunden \(span(ranges.rem)); REM-Schlaf kommt vor allem gegen Morgen, deshalb fehlt er zuerst, wenn die Nacht kurz oder der Morgen unruhig ist."
                : "Dein REM-Schlaf lag bei \(ScoringFormat.percent(rem)), über den üblichen \(span(ranges.rem)); nach kurzen Nächten oder Stress holt der Körper REM-Schlaf nach."
        }
        return (.depth, 0.6 * deepScore + 0.4 * remScore, value, text)
    }

    /// Latency: 5–20 min → 100; under 5 min down to 70 at 0 (falling asleep instantly signals sleep
    /// pressure); 30 min → 80, 60 min → 30, 90 min → 0.
    public static func latencyScore(_ minutes: Double) -> Double {
        ScoringFormat.curve(minutes, [(0, 70), (5, 100), (20, 100), (30, 80), (60, 30), (90, 0)])
    }

    static func latency(_ minutes: Double?) -> (Factor, Double, String, String)? {
        guard let minutes else { return nil }
        let text: String
        if minutes < 5 {
            text = "Du bist in weniger als 5 Minuten eingeschlafen; so schnell geht das meist nur, wenn dir Schlaf fehlt."
        } else if minutes <= 20 {
            text = "Du bist in \(ScoringFormat.duration(minutes)) eingeschlafen, genau im idealen Bereich von 5 bis 20 Minuten."
        } else {
            text = "Du hast \(ScoringFormat.duration(minutes)) zum Einschlafen gebraucht; eine Abendroutine und eine feste Schlafenszeit helfen."
        }
        return (.latency, latencyScore(minutes), ScoringFormat.duration(minutes), text)
    }

    // MARK: Helpers for the inputs

    /// The night's midpoint (halfway between falling asleep and the final wake-up), minutes after midnight.
    public static func midpointMinutes(_ metrics: NightMetrics, clock: DayClock) -> Int {
        clock.minutesAfterMidnight(metrics.midpoint)
    }

    /// Your regular midpoint before `wakeDay`: the circular mean (`ClockMinutes.mean`) of the midpoints of
    /// the nights in the `days` before it. 14 days like Apple's bedtime consistency (the last 13 nights plus
    /// this one). nil with fewer than `minimumNights`.
    public static func regularMidpoint(midpoints: [String: Int], before wakeDay: String, days: Int = 14,
                                       minimumNights: Int = 3) -> Int? {
        regularClockTime(midpoints, before: wakeDay, days: days, minimumNights: minimumNights)
    }

    /// Your regular clock time of something (midpoint, wake-up; minutes after midnight by wake day) before
    /// `wakeDay`: the circular mean of the nights in the `days` before it; nil with fewer than `minimumNights`.
    public static func regularClockTime(_ times: [String: Int], before wakeDay: String, days: Int = 14,
                                        minimumNights: Int = 3) -> Int? {
        guard let today = BinisoftExchange.civilDays(wakeDay) else { return nil }
        let recent = times.compactMap { day, minutes -> Int? in
            guard let ordinal = BinisoftExchange.civilDays(day) else { return nil }
            let age = today - ordinal
            return age >= 1 && age <= days ? minutes : nil
        }
        guard recent.count >= max(1, minimumNights) else { return nil }
        return ClockMinutes.mean(recent)
    }

    /// Metrics for a night from Serena's own diary (taps, alarm, typed in), so it can be scored like a
    /// Health night. Only "went to bed" known → the night starts asleep there and latency stays unknown.
    /// Known awake minutes are placed as one gap in the middle of the longest asleep stretch: total and
    /// WASO are right, the exact moment isn't known (at most half of that stretch is taken). How often you
    /// woke up isn't known either: `awakeningsMeasured` is false and `awakenings` counts only the breaks
    /// between the parts of the night (a night in parts without typed awake minutes counts its breaks as
    /// usual). With only its sleep times – no lights-out before falling asleep, no getting up after the
    /// wake-up, no parts, no awake minutes – the night is one asleep block with nothing around it, so
    /// continuity isn't measured (`efficiencyMeasured` false).
    public static func metrics(from log: NightLog) -> NightMetrics? {
        var segments: [StageSegment]
        if !log.parts.isEmpty {
            let parts = log.parts.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
            segments = []
            for part in parts {
                if let last = segments.last, part.start > last.end {
                    segments.append(StageSegment(start: last.end, end: part.start, stage: .awake))
                }
                segments.append(StageSegment(start: part.start, end: part.end, stage: .asleep))
            }
        } else if let start = log.asleepAt ?? log.inBedAt, let end = log.wokeAt, end > start {
            segments = [StageSegment(start: start, end: end, stage: .asleep)]
        } else {
            return nil
        }
        // Known awake minutes become one gap in the middle of the longest asleep stretch; the wake-ups Serena
        // saw for sure are only the breaks between the parts.
        let seenAwakenings = NightMetrics(segments: segments)?.awakenings ?? 0
        var typedAwake = false
        if let awake = log.awakeMinutes, awake >= 1,
           let index = segments.indices.filter({ segments[$0].stage.isAsleep })
               .max(by: { segments[$0].minutes < segments[$1].minutes }) {
            let seg = segments[index]
            let gap = min(awake * 60, seg.end.timeIntervalSince(seg.start) * 0.5)
            let gapStart = seg.start.addingTimeInterval(seg.end.timeIntervalSince(seg.start) / 2 - gap / 2)
            let gapEnd = gapStart.addingTimeInterval(gap)
            segments.replaceSubrange(index...index, with: [
                StageSegment(start: seg.start, end: gapStart, stage: seg.stage),
                StageSegment(start: gapStart, end: gapEnd, stage: .awake),
                StageSegment(start: gapEnd, end: seg.end, stage: seg.stage),
            ])
            typedAwake = true
        }
        let inBedStart = log.asleepAt != nil ? log.inBedAt : nil
        let inBedEnd = log.outOfBedAt.flatMap { out in segments.last.map { out > $0.end ? out : $0.end } }
        guard var metrics = NightMetrics(segments: segments, inBedStart: inBedStart, inBedEnd: inBedEnd) else {
            return nil
        }
        if typedAwake {
            metrics.awakeningsMeasured = false
            metrics.awakenings = seenAwakenings
        }
        return metrics
    }
}
