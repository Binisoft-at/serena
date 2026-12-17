import Foundation

/// One part of a score, shown as a row: what it is, how it did (0–100), how much it counts, the measured
/// value and one plain sentence on why. Sleep Score and Recovery share it so the UI draws both alike.
public struct ScoreContributor: Codable, Equatable, Sendable, Identifiable {
    /// Stable id ("duration", "hrv", …).
    public var id: String
    public var title: String
    /// 0…100.
    public var score: Int
    /// Share of the total after re-weighting (0…1); the contributors of one score add up to 1.
    public var weight: Double
    /// The measured value, short ("7 h 20 min of 8 h", "48 ms · usual 42 ms").
    public var valueText: String
    /// One sentence in plain English.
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
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        }
    }
}

/// Serena's Sleep Score (0–100) for one night: five transparent contributors, each 0–100, weighted.
///
/// Weights (of 100, when everything is known):
/// - **Duration 40** – sleep against tonight's need. Restricted sleep degrades next-day function
///   dose-dependently (Van Dongen et al. 2003), so it is the largest part, as in every commercial score.
/// - **Continuity 25** – efficiency (≥ 85 % good), wake after sleep onset (≤ 20 min good) and awakenings
///   (≤ 1 good), the NSF sleep-quality indicators (Ohayon et al. 2017). Fragmented sleep leaves people
///   sleepier at the same total (Bonnet 1986; Stepanski 2002).
/// - **Timing 20** – the night's midpoint against your regular midpoint (circular mean of recent nights),
///   plus the target bedtime when one is set. Irregular sleep timing is linked to worse health even at
///   equal duration (Phillips et al. 2017; Windred et al. 2024).
/// - **Depth 10** – deep and REM shares against healthy ranges (deep ≈ 13–23 %, REM ≈ 20–25 % in adults;
///   Carskadon & Dement; Ohayon et al. 2004). Small on purpose: wearable staging only moderately agrees with
///   polysomnography (Chinoy et al. 2021). Without stages its weight goes to the others.
/// - **Latency 5** – 5–20 min to fall asleep is ideal; under 5 min suggests high sleep pressure (Oura's
///   guidance), over 30 min is the usual insomnia line. Left out when Serena doesn't know the bedtime.
///
/// Compared with Apple's Sleep Score (watchOS 26: duration 50, bedtime consistency 30, interruptions 20,
/// no stages) Serena splits interruptions into continuity and latency and adds a small depth part; the
/// overall balance (duration first, then regularity and continuity) is the same, so the numbers feel alike.
/// Oura uses seven contributors (total sleep, efficiency, restfulness, REM, deep, latency, timing) with
/// unpublished weights; Serena's are published here and in the app.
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
            case .duration: "Duration"
            case .continuity: "Continuity"
            case .timing: "Timing"
            case .depth: "Deep & REM"
            case .latency: "Falling asleep"
            }
        }

        /// Nominal weight (points out of 100 when every factor is known).
        public var weight: Double {
            switch self {
            case .duration: 40
            case .continuity: 25
            case .timing: 20
            case .depth: 10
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

    /// "Good night: 7 h 20 min asleep; timing held it back."
    public var summary: String {
        let base = "\(label.title) night: \(ScoringFormat.duration(asleepMinutes)) asleep"
        if let weak = weakest, weak.score < 70 {
            return base + "; \(weak.title.lowercased()) held it back."
        }
        return base + "."
    }

    // MARK: Computing

    /// The score of one night.
    /// - Parameters:
    ///   - needMinutes: the night's sleep need (`SleepNeed.totalMinutes`, or the goal).
    ///   - regularMidpoint: your usual sleep midpoint, minutes after midnight (`regularMidpoint(…)`); nil in
    ///     the first nights.
    ///   - targetBedtime: lights-out target, minutes after midnight (`NightPlan.bedtime`), when one is set.
    ///   - age: for age-adjusted deep/REM ranges; nil uses adult ranges.
    public static func compute(metrics m: NightMetrics, needMinutes: Double, regularMidpoint: Int?,
                               targetBedtime: Int? = nil, age: Int? = nil, clock: DayClock) -> SleepScore {
        let need = needMinutes > 0 ? needMinutes : 480
        var parts: [(Factor, Double, String, String)] = []
        parts.append(duration(asleep: m.asleepMinutes, need: need))
        parts.append(continuity(m))
        if let timing = timing(m, regularMidpoint: regularMidpoint, targetBedtime: targetBedtime, clock: clock) {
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

    /// Duration: 100 from the need up to 2 h beyond it; each 10 % short of the need costs 15 points (6 of 8 h
    /// → 63); beyond +2 h a gentle 10 points per hour down to 70, since very long sleep is more often a
    /// sign (catch-up, illness) than a goal.
    public static func durationScore(asleep: Double, need: Double) -> Double {
        let need = max(60, need)
        let surplus = asleep - need
        if surplus >= 0 {
            let over = surplus - 120
            return over <= 0 ? 100 : max(70, 100 - over / 60 * 10)
        }
        return ScoringFormat.clamp(100 - 150 * (1 - asleep / need))
    }

    static func duration(asleep: Double, need: Double) -> (Factor, Double, String, String) {
        let score = durationScore(asleep: asleep, need: need)
        let diff = asleep - need
        let value = "\(ScoringFormat.duration(asleep)) of \(ScoringFormat.duration(need))"
        let text: String
        if diff < -10 {
            text = "You slept \(ScoringFormat.duration(-diff)) less than the \(ScoringFormat.duration(need)) you needed; short nights add to your sleep debt."
        } else if diff > 120 {
            text = "You slept \(ScoringFormat.duration(diff)) more than you needed; very long nights often mean catching up or coming down with something."
        } else {
            text = "You slept about as much as you needed (\(ScoringFormat.duration(need)))."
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

    static func continuity(_ m: NightMetrics) -> (Factor, Double, String, String) {
        let parts = continuityParts(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes, awakenings: m.awakenings)
        let score = continuityScore(efficiency: m.efficiency, wasoMinutes: m.wasoMinutes, awakenings: m.awakenings)
        let wakeWord = m.awakenings == 1 ? "wake-up" : "wake-ups"
        let value = "\(ScoringFormat.percent(m.efficiency)) efficiency · \(m.awakenings) \(wakeWord) · "
            + "\(ScoringFormat.duration(m.wasoMinutes)) awake"
        let text: String
        if min(parts.efficiency, parts.waso, parts.awakenings) >= 85 {
            text = "You slept soundly, with few and short wake-ups."
        } else if parts.efficiency <= parts.waso && parts.efficiency <= parts.awakenings {
            text = "Only \(ScoringFormat.percent(m.efficiency)) of your time in bed was sleep; below 85% a night usually feels restless."
        } else if parts.waso <= parts.awakenings {
            text = "You were awake for \(ScoringFormat.duration(m.wasoMinutes)) after first falling asleep; more than 20 minutes breaks up recovery."
        } else {
            text = "You woke up \(m.awakenings) times; every wake-up interrupts a sleep cycle."
        }
        return (.continuity, score, value, text)
    }

    /// Timing: Gaussian on the midpoint's distance from your regular midpoint (σ = 60 min: 30 min → 88,
    /// 1 h → 61, 2 h → 14), the shape fitted to Apple's bedtime-consistency points. With a target bedtime,
    /// going to bed more than 15 min late also counts (40 %); being early is never penalised.
    public static func timingScore(midpointDeviation: Int?, minutesLateForBed: Int?) -> Double? {
        let mid = midpointDeviation.map { 100 * exp(-0.5 * pow(Double($0) / 60, 2)) }
        let bed = minutesLateForBed.map { late -> Double in
            late <= 15 ? 100 : 100 * exp(-0.5 * pow(Double(late - 15) / 60, 2))
        }
        switch (mid, bed) {
        case let (m?, b?): return 0.6 * m + 0.4 * b
        case let (m?, nil): return m
        case let (nil, b?): return b
        default: return nil
        }
    }

    static func timing(_ m: NightMetrics, regularMidpoint: Int?, targetBedtime: Int?,
                       clock: DayClock) -> (Factor, Double, String, String)? {
        let midpoint = midpointMinutes(m, clock: clock)
        let bed = clock.minutesAfterMidnight(m.inBedStart)
        let deviation = regularMidpoint.map { ClockMinutes.signedDifference(midpoint, $0) }
        let late = targetBedtime.map { ClockMinutes.signedDifference(bed, $0) }
        guard let score = timingScore(midpointDeviation: deviation, minutesLateForBed: late) else { return nil }

        var values: [String] = []
        if let regularMidpoint {
            values.append("Midpoint \(ClockMinutes.text(midpoint)) · usual \(ClockMinutes.text(regularMidpoint))")
        }
        if let targetBedtime {
            values.append("Bed \(ClockMinutes.text(bed)) · target \(ClockMinutes.text(targetBedtime))")
        }
        let midScore = deviation.map { 100 * exp(-0.5 * pow(Double($0) / 60, 2)) } ?? 100
        let bedScore = late.map { $0 <= 15 ? 100 : 100 * exp(-0.5 * pow(Double($0 - 15) / 60, 2)) } ?? 100
        let text: String
        if let late, late > 15, bedScore < midScore {
            text = "You went to bed \(ScoringFormat.duration(Double(late))) after your target bedtime."
        } else if let deviation, deviation > 20 {
            text = "Your sleep was centred \(ScoringFormat.duration(Double(deviation))) later than usual; shifting sleep works like a small jet lag."
        } else if let deviation, deviation < -20 {
            text = "Your sleep was centred \(ScoringFormat.duration(Double(-deviation))) earlier than usual; shifting sleep works like a small jet lag."
        } else if deviation != nil {
            text = "You slept at your usual time; a steady rhythm keeps your body clock in sync."
        } else {
            text = "You went to bed on time."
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

    /// A share against its range: 100 inside; below in proportion (half the lower bound → 50); above
    /// −2 points per percentage point, at least 70 (a surplus is mostly rebound, not harm).
    public static func shareScore(_ share: Double, range: ClosedRange<Double>) -> Double {
        if share < range.lowerBound { return ScoringFormat.clamp(100 * share / range.lowerBound) }
        if share > range.upperBound { return max(70, 100 - (share - range.upperBound) * 200) }
        return 100
    }

    static func depth(_ m: NightMetrics, age: Int?) -> (Factor, Double, String, String)? {
        guard m.hasStages, let deep = m.share(of: .deep), let rem = m.share(of: .rem) else { return nil }
        let ranges = healthyRanges(age: age)
        let deepScore = shareScore(deep, range: ranges.deep)
        let remScore = shareScore(rem, range: ranges.rem)
        let value = "Deep \(ScoringFormat.percent(deep)) · REM \(ScoringFormat.percent(rem))"
        func span(_ r: ClosedRange<Double>) -> String {
            "\(Int((r.lowerBound * 100).rounded()))–\(Int((r.upperBound * 100).rounded()))%"
        }
        let text: String
        if deepScore >= 100 && remScore >= 100 {
            text = "Deep and REM sleep were both in the healthy range."
        } else if deepScore <= remScore {
            text = deep < ranges.deep.lowerBound
                ? "Deep sleep was \(ScoringFormat.percent(deep)), below the healthy \(span(ranges.deep)); alcohol, a late meal or a warm room can cut it."
                : "Deep sleep was \(ScoringFormat.percent(deep)), above the usual \(span(ranges.deep)); common when your body catches up after short nights."
        } else {
            text = rem < ranges.rem.lowerBound
                ? "REM sleep was \(ScoringFormat.percent(rem)), below the healthy \(span(ranges.rem)); REM comes mostly late in the night, so short or broken mornings cut it first."
                : "REM sleep was \(ScoringFormat.percent(rem)), above the usual \(span(ranges.rem)); REM rebounds after short nights or stress."
        }
        return (.depth, 0.5 * deepScore + 0.5 * remScore, value, text)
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
            text = "You fell asleep in under 5 minutes; that fast usually means you were short on sleep."
        } else if minutes <= 20 {
            text = "You fell asleep in \(ScoringFormat.duration(minutes)), right in the ideal 5 to 20 minutes."
        } else {
            text = "It took you \(ScoringFormat.duration(minutes)) to fall asleep; a wind-down routine and a steady bedtime help."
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
        guard let today = BinisoftExchange.civilDays(wakeDay) else { return nil }
        let recent = midpoints.compactMap { day, minutes -> Int? in
            guard let ordinal = BinisoftExchange.civilDays(day) else { return nil }
            let age = today - ordinal
            return age >= 1 && age <= days ? minutes : nil
        }
        guard recent.count >= max(1, minimumNights) else { return nil }
        return ClockMinutes.mean(recent)
    }

    /// Metrics for a night from Serena's own diary (taps, alarm, typed in), so it can be scored like a
    /// Health night. Only "went to bed" known → the night starts asleep there and latency stays unknown.
    /// Known awake minutes are placed as one wake-up in the middle of the longest asleep stretch: total and
    /// WASO are right, the exact moment isn't known (at most half of that stretch is taken).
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
        // Known awake minutes become one wake-up in the middle of the longest asleep stretch.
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
        }
        let inBedStart = log.asleepAt != nil ? log.inBedAt : nil
        let inBedEnd = log.outOfBedAt.flatMap { out in segments.last.map { out > $0.end ? out : $0.end } }
        return NightMetrics(segments: segments, inBedStart: inBedStart, inBedEnd: inBedEnd)
    }
}
