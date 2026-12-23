import Foundation

/// What the insight analysis needs besides the data: the clock, the settings (schedule, sleep goal) and
/// the thresholds that keep chance findings off the screen.
public struct InsightContext: Sendable {
    public var clock: DayClock
    public var settings: SerenaSettings
    /// Usual bedtime (minutes after midnight) for "late workout" and "late caffeine"; nil = the schedule's
    /// target bedtime of each night.
    public var usualBedtime: Int?
    /// Fewest nights in each group (with and without a factor). Five per group is the usual floor for
    /// self-tracking comparisons; below it one odd night decides the result.
    public var minimumNights: Int
    /// Smallest standardized effect shown (Hedges' g). 0.3 sits between Cohen's "small" (0.2) and
    /// "medium" (0.5): noticeable in daily life, not just in the numbers.
    public var minimumEffectSize: Double
    /// Largest false-discovery rate (Benjamini & Hochberg 1995 q-value) shown. Many factors × many
    /// metrics means many tests; 0.25 is the usual cut-off for exploratory screens (the weakest of these
    /// show as "Erster Hinweis").
    public var maximumFalseDiscovery: Double

    public init(clock: DayClock, settings: SerenaSettings = SerenaSettings(), usualBedtime: Int? = nil,
                minimumNights: Int = 5, minimumEffectSize: Double = 0.3, maximumFalseDiscovery: Double = 0.25) {
        self.clock = clock
        self.settings = settings
        self.usualBedtime = usualBedtime
        self.minimumNights = minimumNights
        self.minimumEffectSize = minimumEffectSize
        self.maximumFalseDiscovery = maximumFalseDiscovery
    }

    /// The bedtime of the night after `day` (usual bedtime, else the schedule's target for that night).
    public func bedtime(forFactorDay day: String) -> Int {
        usualBedtime ?? settings.plan(wakeDay: clock.day(day, adding: 1), clock: clock).bedtime
    }

    /// The usual bedtime from the person's own nights: circular mean (`ClockMinutes.mean`) of the sleep
    /// onsets of the latest `recent` nights that have one; nil with fewer than 3. "Late" is about when this
    /// person really goes to sleep – a schedule target nobody keeps would make every evening run "late".
    public static func usualBedtime(_ outcomes: [DayOutcome], recent: Int = 28) -> Int? {
        let onsets = outcomes.filter { $0.bedtime != nil }.sorted { $0.wakeDay > $1.wakeDay }
            .prefix(max(1, recent)).compactMap(\.bedtime)
        guard onsets.count >= 3 else { return nil }
        return ClockMinutes.mean(Array(onsets))
    }
}

/// A day's factors next to the night they act on: factors of day D, outcome of wake day D+1.
public struct InsightPair: Equatable, Sendable, Identifiable {
    public var factors: DayFactors
    public var outcome: DayOutcome
    /// Diary tags from either side (they are the same night's tags).
    public var tags: Set<String>

    public var id: String { outcome.wakeDay }

    public init(factors: DayFactors, outcome: DayOutcome) {
        self.factors = factors
        self.outcome = outcome
        tags = Set(factors.tags).union(outcome.tags)
    }
}

/// Something about a day that may change the night after it, and how to tell whether a day had it.
public struct InsightFactor: Hashable, Sendable, Identifiable {
    public enum Rule: Hashable, Sendable {
        /// The night carries this diary tag.
        case tag(String)
        /// A derived yes/no factor (`DayFactors.flag`).
        case flag(FactorFlag)
        /// value ≥ threshold
        case atLeast(FactorQuantity, Double)
        /// value > threshold
        case above(FactorQuantity, Double)
    }

    public var id: String
    /// "Alkohol", "Mehr als 10.000 Schritte", "Gestresst".
    public var title: String
    /// Opens an insight sentence; the verb follows directly, without a comma (German word order: "An Tagen
    /// mit Alkohol schläfst du …"): "An Tagen mit Alkohol", "Nach spätem Training", "In Nächten mit „Gestresst“".
    public var phrase: String
    /// Inside a sentence, in the dative after "mit": "Alkohol", "spätem Training", "mehr als 10.000 Schritten",
    /// "„Gestresst“" (tags in German quotes).
    public var label: String
    public var rule: Rule

    public init(id: String, title: String, phrase: String, label: String, rule: Rule) {
        self.id = id
        self.title = title
        self.phrase = phrase
        self.label = label
        self.rule = rule
    }

    public static func tag(_ id: String) -> InsightFactor {
        let title = NightTag.title(of: id)
        let quoted = "„\(title)“"
        return InsightFactor(id: "tag." + id, title: title, phrase: "In Nächten mit \(quoted)", label: quoted,
                             rule: .tag(id))
    }

    public static func flag(_ flag: FactorFlag) -> InsightFactor {
        let (title, phrase, label): (String, String, String) = switch flag {
        case .lateWorkout: ("Spätes Training", "Nach spätem Training", "spätem Training")
        case .lateCaffeine: ("Koffein am Nachmittag", "An Tagen mit Koffein am Nachmittag", "Koffein am Nachmittag")
        case .alcohol: ("Alkohol", "An Tagen mit Alkohol", "Alkohol")
        case .nap: ("Nickerchen am Tag", "An Tagen mit Nickerchen", "Nickerchen")
        case .meditation: ("Meditation", "An Tagen mit Meditation", "Meditation")
        case .workout: ("Training", "An Tagen mit Training", "Training")
        }
        return InsightFactor(id: "flag." + flag.rawValue, title: title, phrase: phrase, label: label, rule: .flag(flag))
    }

    /// A numeric split: days with at least `threshold` against the rest.
    public static func atLeast(_ quantity: FactorQuantity, _ threshold: Double) -> InsightFactor {
        split(quantity, threshold, strict: false)
    }

    /// A numeric split: days with more than `threshold` against the rest.
    public static func above(_ quantity: FactorQuantity, _ threshold: Double) -> InsightFactor {
        split(quantity, threshold, strict: true)
    }

    /// Title "Mehr als 10.000 Schritte", phrase "An Tagen mit mehr als 10.000 Schritten", label "mehr als
    /// 10.000 Schritten". The id keeps the plain number ("quantity.steps.above.10000"): it is stored.
    private static func split(_ quantity: FactorQuantity, _ threshold: Double, strict: Bool) -> InsightFactor {
        let bound = strict ? "mehr als " : "mindestens "
        let label = bound + quantity.described(threshold, dative: true)
        let title = InsightText.capitalized(bound + quantity.described(threshold))
        let id = "quantity.\(quantity.rawValue).\(strict ? "above" : "atLeast").\(InsightText.plainNumber(threshold, decimals: 1))"
        return InsightFactor(id: id, title: title, phrase: "An Tagen mit " + label,
                             label: label, rule: strict ? .above(quantity, threshold) : .atLeast(quantity, threshold))
    }

    /// The factors Serena always looks at: intake, movement, light, calm, naps. Tags come on top
    /// (`Insights.candidateFactors`). Thresholds: caffeine above 100 mg (about one strong coffee; Drake et
    /// al. 2013 saw dose-dependent losses), more than 10,000 steps and at least 30 min of exercise (the
    /// usual daily activity targets; Kredlow et al. 2015 found exercise lengthens sleep a little), at least
    /// 30 min of daylight (Wams et al. 2017: daytime light advances and consolidates sleep).
    public static let standard: [InsightFactor] = [
        .flag(.alcohol),
        .above(.caffeineMg, 100),
        .flag(.lateCaffeine),
        .atLeast(.exerciseMinutes, 30),
        .flag(.lateWorkout),
        .above(.steps, 10_000),
        .atLeast(.daylightMinutes, 30),
        .flag(.meditation),
        .flag(.nap),
    ]

    /// Whether the day of `pair` had this factor; nil when unknown (a quantity nobody measured).
    public func applies(to pair: InsightPair, context: InsightContext) -> Bool? {
        switch rule {
        case .tag(let id): pair.tags.contains(id)
        case .flag(let flag):
            pair.factors.flag(flag, bedtime: context.bedtime(forFactorDay: pair.factors.day), clock: context.clock)
                || flag.coveredTags.contains { pair.tags.contains($0) }
        case .atLeast(let quantity, let threshold): pair.factors.value(quantity).map { $0 >= threshold }
        case .above(let quantity, let threshold): pair.factors.value(quantity).map { $0 > threshold }
        }
    }

    public var isTag: Bool {
        if case .tag = rule { return true }
        return false
    }
}

/// How sure Serena is that a difference is real.
public enum InsightConfidence: Int, Codable, Comparable, CaseIterable, Sendable {
    /// Worth watching; could still be chance.
    case low = 1
    case moderate
    /// Consistent over many nights.
    case high

    public var title: String {
        switch self {
        case .low: "Erster Hinweis"
        case .moderate: "Wahrscheinlich"
        case .high: "Klares Muster"
        }
    }

    public static func < (a: InsightConfidence, b: InsightConfidence) -> Bool { a.rawValue < b.rawValue }
}

/// One metric compared between nights after days with and without a factor.
public struct InsightEffect: Equatable, Sendable, Identifiable {
    public var metric: OutcomeMetric
    /// Means of both groups (HRV: geometric means, as it is compared on a log scale).
    public var withMean: Double
    public var withoutMean: Double
    public var withCount: Int
    public var withoutCount: Int
    /// with − without, in the metric's unit (minutes, points, 0…1 shares, bpm).
    public var difference: Double
    /// with / without − 1 (0.12 = 12 % higher); nil when "without" is 0.
    public var relativeDifference: Double?
    /// Hedges' g: Cohen's d with the small-sample correction (Hedges 1981), same sign as `difference`.
    public var effectSize: Double
    /// Two-sided Welch t-test (Welch 1947): robust to unequal group sizes and spreads.
    public var pValue: Double
    /// The p-value adjusted for testing many factors and metrics (`factorInsights`); `compare` leaves it at
    /// `pValue`.
    public var qValue: Double
    /// nil when the effect is too small or too uncertain to show.
    public var confidence: InsightConfidence?
    /// The nights with the factor are better on this metric.
    public var isImprovement: Bool
    /// Ranking weight: effect size × metric weight × a sample-size discount × confidence.
    public var importance: Double
    /// 95% confidence interval of `difference` (Welch), in the metric's unit – for an error bar or "± 12 min".
    /// HRV: worked out on ln values and mapped back (`withoutMean` × (e^bound − 1)), so dividing the
    /// bounds by `withoutMean` gives the interval of `relativeDifference`. Not corrected for the many
    /// tests (`qValue` is); nil when unknown.
    public var differenceInterval: ClosedRange<Double>?

    public var id: String { metric.rawValue }

    public init(metric: OutcomeMetric, withMean: Double, withoutMean: Double, withCount: Int, withoutCount: Int,
                difference: Double, relativeDifference: Double?, effectSize: Double, pValue: Double, qValue: Double,
                confidence: InsightConfidence?, isImprovement: Bool, importance: Double,
                differenceInterval: ClosedRange<Double>? = nil) {
        self.metric = metric
        self.withMean = withMean
        self.withoutMean = withoutMean
        self.withCount = withCount
        self.withoutCount = withoutCount
        self.difference = difference
        self.relativeDifference = relativeDifference
        self.effectSize = effectSize
        self.pValue = pValue
        self.qValue = qValue
        self.confidence = confidence
        self.isImprovement = isImprovement
        self.importance = importance
        self.differenceInterval = differenceInterval
    }

    /// The effect in the word order that follows `InsightFactor.phrase` directly (verb first): "schläfst du
    /// 34 min kürzer", "ist deine HRV 12 % niedriger", "schläfst du 9 min schneller ein" – so
    /// "\(factor.phrase) \(effect.phrase)" reads "An Tagen mit Alkohol schläfst du 34 min kürzer".
    public var phrase: String { InsightText.effectClause(self).inverted }
}

/// A factor with the differences worth showing, most important first.
public struct FactorInsight: Equatable, Sendable, Identifiable {
    public var factor: InsightFactor
    public var effects: [InsightEffect]
    public var importance: Double

    public var id: String { factor.id }

    public init(factor: InsightFactor, effects: [InsightEffect], importance: Double) {
        self.factor = factor
        self.effects = effects
        self.importance = importance
    }

    public var lead: InsightEffect? { effects.first }
    /// The shown effect on one metric ("impact on the sleep score": `effect(on: .sleepScore)?.relativeDifference`).
    public func effect(on metric: OutcomeMetric) -> InsightEffect? { effects.first { $0.metric == metric } }
    public var confidence: InsightConfidence { lead?.confidence ?? .low }
    /// The leading difference is an improvement ("An Tagen mit Tageslicht schläfst du besser").
    public var isHelpful: Bool { lead?.isImprovement ?? false }
    public var withCount: Int { lead?.withCount ?? 0 }
    public var withoutCount: Int { lead?.withoutCount ?? 0 }

    /// "An Tagen mit Alkohol schläfst du 34 min kürzer und deine HRV ist 12 % niedriger (8 gegen 21 Nächte)."
    /// The first effect follows the factor's phrase (verb first), the second is a clause of its own after
    /// "und" – or, with the same subject, just its verb: "… schläfst du 34 min kürzer und brauchst 9 min
    /// länger zum Einschlafen …".
    public var sentence: String {
        let clauses = effects.prefix(2).map(InsightText.effectClause)
        guard let first = clauses.first else { return "" }
        var text = "\(factor.phrase) \(first.inverted)"
        if clauses.count > 1 {
            let second = clauses[1]
            text += " und " + (second.subject == first.subject ? second.continued : second.normal)
        }
        return text + " (\(withCount) gegen \(InsightText.plural(withoutCount, "Nacht", "Nächte")))."
    }
}

/// How far a factor is from being compared: nights after days with and without it so far – the
/// "locked" rows of the Insights screen ("✕ 6 · ✓ 3").
public struct InsightFactorProgress: Equatable, Sendable, Identifiable {
    public var factor: InsightFactor
    /// Nights after days with / without the factor (days where it is unknown don't count).
    public var withCount: Int
    public var withoutCount: Int
    /// Nights needed on each side.
    public var minimumNights: Int

    public var id: String { factor.id }

    public init(factor: InsightFactor, withCount: Int, withoutCount: Int, minimumNights: Int) {
        self.factor = factor
        self.withCount = withCount
        self.withoutCount = withoutCount
        self.minimumNights = minimumNights
    }

    public var isUnlocked: Bool { missingWith == 0 && missingWithout == 0 }
    public var missingWith: Int { Self.missing(withCount, of: minimumNights) }
    public var missingWithout: Int { Self.missing(withoutCount, of: minimumNights) }

    /// Share of the way to unlocking, 0…1 (for a progress ring).
    public var fraction: Double {
        guard minimumNights > 0 else { return 1 }
        let need = Double(minimumNights)
        let have = min(Double(max(0, withCount)), need) + min(Double(max(0, withoutCount)), need)
        return have / (2 * need)
    }

    private static func missing(_ count: Int, of needed: Int) -> Int {
        count >= needed ? 0 : needed - max(0, count)
    }

    /// "Braucht noch 2 Nächte mit und 1 ohne.", "Braucht noch 1 Nacht mit.", "Bereit zum Vergleich."
    public var text: String {
        func nights(_ n: Int) -> String { InsightText.plural(n, "Nacht", "Nächte") }
        switch (missingWith, missingWithout) {
        case (0, 0): return "Bereit zum Vergleich."
        case (let a, 0): return "Braucht noch \(nights(a)) mit."
        case (0, let b): return "Braucht noch \(nights(b)) ohne."
        case (let a, let b): return "Braucht noch \(nights(a)) mit und \(b) ohne."
        }
    }
}

/// Looks for what goes with better and worse nights in a person's own data. Associations only – the
/// texts never claim a cause.
///
/// Alignment: the factors of day D act on the night that ends on D+1. Caffeine, alcohol, workouts and
/// daylight happen during the day and evening before a night; the night is stored under the morning it
/// ends (`DayClock`). `pairs` puts each night next to the day before it.
public enum Insights {
    /// Each night (outcome of wake day D+1) next to the factors of day D. Nights without factors get an
    /// empty day (their tags still count). One pair per wake day, by wake day.
    public static func pairs(factors: [DayFactors], outcomes: [DayOutcome], clock: DayClock) -> [InsightPair] {
        let byDay = Dictionary(factors.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return outcomes.sorted { $0.wakeDay < $1.wakeDay }.compactMap { outcome in
            guard BinisoftExchange.isDay(outcome.wakeDay), seen.insert(outcome.wakeDay).inserted else { return nil }
            let day = DayFactors.factorDay(forWakeDay: outcome.wakeDay, clock: clock)
            return InsightPair(factors: byDay[day] ?? DayFactors(day: day), outcome: outcome)
        }
    }

    /// The standard factors plus every diary tag that occurs (tags a flag already covers, and blank ones,
    /// left out).
    public static func candidateFactors(_ pairs: [InsightPair]) -> [InsightFactor] {
        let covered = Set(FactorFlag.allCases.flatMap(\.coveredTags))
        let tags = Set(pairs.flatMap(\.tags)).subtracting(covered)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.sorted()
        return InsightFactor.standard + tags.map(InsightFactor.tag)
    }

    /// Nights with and without each factor (default: `candidateFactors`), in the factors' order – whether
    /// a factor can be compared yet. Counts every night, whichever metrics it has.
    public static func progress(_ pairs: [InsightPair], factors: [InsightFactor]? = nil,
                                context: InsightContext) -> [InsightFactorProgress] {
        (factors ?? candidateFactors(pairs)).map { factor in
            var with = 0
            var without = 0
            for pair in pairs {
                switch factor.applies(to: pair, context: context) {
                case true?: with += 1
                case false?: without += 1
                case nil: break
                }
            }
            return InsightFactorProgress(factor: factor, withCount: with, withoutCount: without,
                                         minimumNights: max(2, context.minimumNights))
        }
    }

    /// One factor against one metric, without the multiple-testing filter (`qValue` = `pValue`, no
    /// confidence) – for a factor's detail screen. nil below `minimumNights` in either group.
    public static func compare(_ pairs: [InsightPair], factor: InsightFactor, metric: OutcomeMetric,
                               context: InsightContext) -> InsightEffect? {
        compare(pairs, split: pairs.map { factor.applies(to: $0, context: context) }, metric: metric, context: context)
    }

    /// `compare` with the factor already worked out per pair (`split[i]` belongs to `pairs[i]`).
    static func compare(_ pairs: [InsightPair], split: [Bool?], metric: OutcomeMetric,
                        context: InsightContext) -> InsightEffect? {
        var with: [Double] = []
        var without: [Double] = []
        for (pair, applies) in zip(pairs, split) {
            guard let applies, let value = metric.value(in: pair.outcome) else { continue }
            if applies { with.append(value) } else { without.append(value) }
        }
        return effect(metric: metric, with: with, without: without, minimumNights: context.minimumNights)
    }

    /// Every factor that goes with a noticeable, statistically supported difference, most important first.
    ///
    /// Per factor and metric: mean difference, Hedges' g and a Welch t-test. Trying ~15 factors on ~10
    /// metrics would produce chance "findings", so the tests are filtered in two levels (Benjamini &
    /// Bogomolov 2014): each factor gets one combined p-value (Simes 1986), Benjamini–Hochberg picks the
    /// factors across all factors, and within a picked factor its metrics are adjusted again at the level
    /// scaled by picked/tested. An effect is shown when its adjusted q ≤ `maximumFalseDiscovery`,
    /// |g| ≥ `minimumEffectSize` and the difference is practically relevant (`minimumDifference`).
    public static func factorInsights(_ pairs: [InsightPair], factors: [InsightFactor]? = nil,
                                      metrics: [OutcomeMetric] = OutcomeMetric.allCases,
                                      context: InsightContext) -> [FactorInsight] {
        var families: [(factor: InsightFactor, effects: [InsightEffect])] = []
        let needed = max(2, context.minimumNights)
        for factor in factors ?? candidateFactors(pairs) {
            // Worked out once per factor (late workout and late caffeine need calendar math), not per metric.
            let split = pairs.map { factor.applies(to: $0, context: context) }
            guard split.filter({ $0 == true }).count >= needed, split.filter({ $0 == false }).count >= needed else { continue }
            let effects = metrics.compactMap { compare(pairs, split: split, metric: $0, context: context) }
            if !effects.isEmpty { families.append((factor, effects)) }
        }
        let familyQ = InsightMath.benjaminiHochberg(families.map { InsightMath.simes($0.effects.map(\.pValue)) })
        let picked = familyQ.filter { $0 <= context.maximumFalseDiscovery }.count
        guard picked > 0 else { return [] }
        let scale = Double(families.count) / Double(picked)

        var insights: [FactorInsight] = []
        for (index, family) in families.enumerated() where familyQ[index] <= context.maximumFalseDiscovery {
            let within = InsightMath.benjaminiHochberg(family.effects.map(\.pValue))
            var shown: [InsightEffect] = []
            for (position, tested) in family.effects.enumerated() {
                var effect = tested
                effect.qValue = min(1, within[position] * scale)
                guard let confidence = confidence(effect, context: context) else { continue }
                effect.confidence = confidence
                effect.importance = importance(effect)
                shown.append(effect)
            }
            guard !shown.isEmpty else { continue }
            shown.sort { ($0.importance, $1.metric.rawValue) > ($1.importance, $0.metric.rawValue) }
            let score = shown[0].importance + 0.5 * (shown.dropFirst().first?.importance ?? 0)
            insights.append(FactorInsight(factor: family.factor, effects: shown, importance: score))
        }
        return insights.sorted { ($0.importance, $1.factor.id) > ($1.importance, $0.factor.id) }
    }

    // MARK: Internals

    static func effect(metric: OutcomeMetric, with: [Double], without: [Double], minimumNights: Int) -> InsightEffect? {
        guard with.count >= max(2, minimumNights), without.count >= max(2, minimumNights) else { return nil }
        let a = metric.comparesLogs ? with.map(log) : with
        let b = metric.comparesLogs ? without.map(log) : without
        guard let test = InsightMath.welch(a, b) else { return nil }
        let meanA = InsightMath.mean(a)
        let meanB = InsightMath.mean(b)
        let withMean = metric.comparesLogs ? exp(meanA) : meanA
        let withoutMean = metric.comparesLogs ? exp(meanB) : meanB
        let difference = withMean - withoutMean
        let margin = InsightMath.tQuantile(0.975, df: test.df) * test.se
        let scale: (Double) -> Double = { metric.comparesLogs ? withoutMean * (exp($0) - 1) : $0 }
        let low = scale(meanA - meanB - margin)
        let high = scale(meanA - meanB + margin)
        let interval: ClosedRange<Double>? = low.isFinite && high.isFinite ? min(low, high)...max(low, high) : nil
        return InsightEffect(
            metric: metric, withMean: withMean, withoutMean: withoutMean, withCount: with.count,
            withoutCount: without.count, difference: difference,
            relativeDifference: withoutMean != 0 ? withMean / withoutMean - 1 : nil,
            effectSize: InsightMath.hedgesG(a, b), pValue: test.p, qValue: test.p, confidence: nil,
            isImprovement: metric.higherIsBetter ? difference > 0 : difference < 0, importance: 0,
            differenceInterval: interval)
    }

    /// The confidence of an effect after the multiple-testing correction, or nil when it isn't shown.
    static func confidence(_ effect: InsightEffect, context: InsightContext) -> InsightConfidence? {
        guard abs(effect.effectSize) >= context.minimumEffectSize else { return nil }
        let practical = effect.metric.comparesLogs ? abs(effect.relativeDifference ?? 0) : abs(effect.difference)
        guard practical + 1e-9 >= effect.metric.minimumDifference, effect.qValue <= context.maximumFalseDiscovery
        else { return nil }
        if effect.qValue <= 0.05 && min(effect.withCount, effect.withoutCount) >= 10 { return .high }
        if effect.qValue <= 0.10 { return .moderate }
        return .low
    }

    /// |g| × metric weight × n/(n + 5) (n = the groups' harmonic mean size, so that 5 vs 50 nights
    /// counts like ~9, not 50) × a confidence factor.
    static func importance(_ effect: InsightEffect) -> Double {
        let n = 2 / (1 / Double(effect.withCount) + 1 / Double(effect.withoutCount))
        let sure: Double = switch effect.confidence {
        case .high: 1
        case .moderate: 0.85
        case .low, nil: 0.7
        }
        return abs(effect.effectSize) * effect.metric.weight * n / (n + 5) * sure
    }
}

/// The few statistics the insights need, with no dependencies.
enum InsightMath {
    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    /// Sample variance (n − 1).
    static func variance(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let m = mean(values)
        return values.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(values.count - 1)
    }

    static func standardDeviation(_ values: [Double]) -> Double { variance(values).squareRoot() }

    /// Cohen's d with the pooled standard deviation, times Hedges' correction J = 1 − 3 / (4(n₁+n₂) − 9).
    static func hedgesG(_ a: [Double], _ b: [Double]) -> Double {
        let n1 = Double(a.count), n2 = Double(b.count)
        guard n1 >= 2, n2 >= 2 else { return 0 }
        let pooled = (((n1 - 1) * variance(a) + (n2 - 1) * variance(b)) / (n1 + n2 - 2)).squareRoot()
        let difference = mean(a) - mean(b)
        guard pooled > 1e-12 else { return difference == 0 ? 0 : (difference > 0 ? 10 : -10) }
        return difference / pooled * (1 - 3 / (4 * (n1 + n2) - 9))
    }

    /// Welch's t-test: t, Welch–Satterthwaite degrees of freedom, the two-sided p-value and the standard
    /// error of the difference. nil with fewer than 2 values on a side or non-finite input.
    static func welch(_ a: [Double], _ b: [Double]) -> (t: Double, df: Double, p: Double, se: Double)? {
        let n1 = Double(a.count), n2 = Double(b.count)
        guard n1 >= 2, n2 >= 2, a.allSatisfy(\.isFinite), b.allSatisfy(\.isFinite) else { return nil }
        let v1 = variance(a) / n1
        let v2 = variance(b) / n2
        let difference = mean(a) - mean(b)
        let se = (v1 + v2).squareRoot()
        guard se > 1e-12 else {
            let t: Double = difference == 0 ? 0 : (difference > 0 ? .infinity : -.infinity)
            return (t, n1 + n2 - 2, difference == 0 ? 1 : 0, 0)
        }
        let t = difference / se
        let df = (v1 + v2) * (v1 + v2) / (v1 * v1 / (n1 - 1) + v2 * v2 / (n2 - 1))
        return (t, df, twoSidedP(t: t, df: df), se)
    }

    /// P(|T| ≥ |t|) for Student's t with `df` degrees of freedom: I_{df/(df+t²)}(df/2, 1/2). NaN reads as
    /// "no evidence" (1), never as 0.
    static func twoSidedP(t: Double, df: Double) -> Double {
        guard !t.isNaN, !df.isNaN, df > 0 else { return 1 }
        guard t.isFinite else { return 0 }
        guard df.isFinite else { return twoSidedP(t: t, df: 1e7) }
        let p = incompleteBeta(df / 2, 0.5, df / (df + t * t))
        return p.isFinite ? min(1, max(0, p)) : 1
    }

    /// The t value with P(T ≤ t) = `probability` (0.5…1) for Student's t with `df` degrees of freedom
    /// (bisection on `twoSidedP`; 0.975 → 2.228 at df 10, 1.960 for large df).
    static func tQuantile(_ probability: Double, df: Double) -> Double {
        guard probability.isFinite, probability > 0.5, probability < 1, df > 0, !df.isNaN else {
            return probability >= 1 ? .infinity : 0
        }
        let target = 2 * (1 - probability)
        var low = 0.0
        var high = 1.0
        while twoSidedP(t: high, df: df) > target && high < 1e8 { high *= 2 }
        for _ in 0..<200 {
            let middle = (low + high) / 2
            if twoSidedP(t: middle, df: df) > target { low = middle } else { high = middle }
            if high - low < 1e-10 { break }
        }
        return (low + high) / 2
    }

    /// One-way ANOVA (Fisher's F-test): the p-value that all group means are equal. nil with fewer than
    /// two non-empty groups or no degrees of freedom within them.
    static func anova(_ groups: [[Double]]) -> Double? {
        let groups = groups.filter { !$0.isEmpty }
        let n = groups.reduce(0) { $0 + $1.count }
        guard groups.count >= 2, n > groups.count, groups.allSatisfy({ $0.allSatisfy(\.isFinite) }) else { return nil }
        let grand = mean(groups.flatMap { $0 })
        var between = 0.0
        var within = 0.0
        for group in groups {
            let m = mean(group)
            between += Double(group.count) * (m - grand) * (m - grand)
            within += group.reduce(0) { $0 + ($1 - m) * ($1 - m) }
        }
        let total = between + within
        guard total > 0 else { return 1 }
        guard within > 1e-12 * total else { return 0 }
        let df1 = Double(groups.count - 1)
        let df2 = Double(n - groups.count)
        return fUpperTail((between / df1) / (within / df2), df1, df2)
    }

    /// P(F ≥ f) for Fisher's F with (d1, d2) degrees of freedom: I_{d2/(d2+d1·f)}(d2/2, d1/2).
    static func fUpperTail(_ f: Double, _ d1: Double, _ d2: Double) -> Double {
        guard !f.isNaN, d1 > 0, d2 > 0 else { return 1 }
        guard f.isFinite else { return 0 }
        guard f > 0 else { return 1 }
        let p = incompleteBeta(d2 / 2, d1 / 2, d2 / (d2 + d1 * f))
        return p.isFinite ? min(1, max(0, p)) : 1
    }

    /// Regularized incomplete beta function I_x(a, b) (continued fraction, Numerical Recipes §6.4).
    static func incompleteBeta(_ a: Double, _ b: Double, _ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // front = x^a · (1 − x)^b / B(a, b), in logs. Named steps (the one-line form is slow for the type
        // checker); summed left to right in the same order as before, so the result is the same to the bit.
        let lnGammas: Double = lgamma(a + b) - lgamma(a) - lgamma(b)
        let lnXPower: Double = a * log(x)
        let lnRestPower: Double = b * log(1 - x)
        let lnFront: Double = lnGammas + lnXPower + lnRestPower
        let front: Double = exp(lnFront)
        if x < (a + 1) / (a + b + 2) { return front * betaFraction(a, b, x) / a }
        return 1 - front * betaFraction(b, a, 1 - x) / b
    }

    /// Lentz's method for the incomplete beta continued fraction.
    private static func betaFraction(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let tiny = 1e-300
        var c = 1.0
        var d = 1 - (a + b) * x / (a + 1)
        if abs(d) < tiny { d = tiny }
        d = 1 / d
        var h = d
        for m in 1...300 {
            let m = Double(m)
            let even = m * (b - m) * x / ((a + 2 * m - 1) * (a + 2 * m))
            d = 1 + even * d
            if abs(d) < tiny { d = tiny }
            c = 1 + even / c
            if abs(c) < tiny { c = tiny }
            d = 1 / d
            h *= d * c
            let odd = -(a + m) * (a + b + m) * x / ((a + 2 * m) * (a + 2 * m + 1))
            d = 1 + odd * d
            if abs(d) < tiny { d = tiny }
            c = 1 + odd / c
            if abs(c) < tiny { c = tiny }
            d = 1 / d
            let step = d * c
            h *= step
            if abs(step - 1) < 1e-12 { break }
        }
        return h
    }

    /// Simes' (1986) combined p-value of a family: min over i of k · p₍ᵢ₎ / i (valid for positively
    /// dependent tests, which metrics of the same night are).
    static func simes(_ p: [Double]) -> Double {
        let sorted = p.sorted()
        let k = Double(sorted.count)
        return min(1, sorted.enumerated().map { k * $0.element / Double($0.offset + 1) }.min() ?? 1)
    }

    /// Benjamini–Hochberg (1995) adjusted p-values, in the input order.
    static func benjaminiHochberg(_ p: [Double]) -> [Double] {
        let m = Double(p.count)
        let order = p.indices.sorted { p[$0] > p[$1] }
        var q = [Double](repeating: 1, count: p.count)
        var running = 1.0
        for (position, index) in order.enumerated() {
            let rank = m - Double(position)
            running = min(running, p[index] * m / rank)
            q[index] = min(1, running)
        }
        return q
    }
}
