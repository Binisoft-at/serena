import Foundation

// Patterns beyond single factors: the weekday rhythm, best and worst nights, goal streaks and what the
// best nights have in common. Split from Insights.swift to keep both files readable.

/// How a metric runs over the week – "Sunday nights are your shortest".
public struct InsightWeekdayPattern: Equatable, Sendable {
    public var metric: OutcomeMetric
    /// Mean per ISO weekday of the **wake** day (1 = Monday morning … 7 = Sunday morning).
    public var averages: [Int: Double]
    public var counts: [Int: Int]
    /// Mean over all nights.
    public var overall: Double
    /// Wake weekdays with the lowest and highest mean.
    public var lowest: Int
    public var highest: Int
    /// One-way ANOVA across the weekdays (HRV on ln values): how likely differences this large are by
    /// chance. nil = not tested (then only the size of the spread counts).
    public var pValue: Double?

    /// Largest `pValue` that still counts as a weekday pattern.
    public static let maximumPValue = 0.05

    public init(metric: OutcomeMetric, averages: [Int: Double], counts: [Int: Int], overall: Double, lowest: Int,
                highest: Int, pValue: Double? = nil) {
        self.metric = metric
        self.averages = averages
        self.counts = counts
        self.overall = overall
        self.lowest = lowest
        self.highest = highest
        self.pValue = pValue
    }

    /// People name a night after its evening: the night that ends on Monday is "Sunday night" (any Int is
    /// taken modulo 7, so 0 is Sunday morning too).
    public static func nightName(wakeWeekday: Int) -> String {
        let weekday = ((wakeWeekday % 7) + 7) % 7
        return ScheduleDay.weekdayNames[(weekday + 5) % 7] + " night"
    }

    /// Highest − lowest weekday mean.
    public var spread: Double { (averages[highest] ?? 0) - (averages[lowest] ?? 0) }

    /// The weekdays differ by at least the metric's smallest meaningful difference (HRV: relative to the
    /// lowest day, as HRV differences are read in percent).
    public var isLargeEnough: Bool {
        if metric.comparesLogs {
            guard let low = averages[lowest], low > 0 else { return false }
            return spread / low + 1e-9 >= metric.minimumDifference
        }
        return spread + 1e-9 >= metric.minimumDifference
    }

    /// A real weekday pattern: large enough and unlikely to be chance. With two or three nights per
    /// weekday, the shortest of seven weekday means is far below the average by chance alone.
    public var isNoticeable: Bool { isLargeEnough && (pValue ?? 0) <= Self.maximumPValue }

    /// "Your shortest nights are Sunday nights (6 h 10 min, 48 min below your average); your longest are
    /// Friday nights (8 h 5 min)."
    public var sentence: String {
        guard let low = averages[lowest], let high = averages[highest] else { return "" }
        let lowName = Self.nightName(wakeWeekday: lowest) + "s"
        let highName = Self.nightName(wakeWeekday: highest) + "s"
        if !isLargeEnough {
            return metric == .asleepMinutes ? "Your nights are about equally long on every day of the week."
                : "Your \(metric.inlineTitle) hardly changes with the day of the week."
        }
        if !isNoticeable {
            return metric == .asleepMinutes ? "No clear weekday pattern in your sleep yet."
                : "No clear weekday pattern in your \(metric.inlineTitle) yet."
        }
        let below = metric.comparesLogs && overall > 0 ? InsightText.percent((overall - low) / overall)
            : InsightText.amount(metric, overall - low)
        if metric == .asleepMinutes {
            return "Your shortest nights are \(lowName) (\(metric.formatted(low)), \(below) below your average); "
                + "your longest are \(highName) (\(metric.formatted(high)))."
        }
        return "Your \(metric.inlineTitle) is lowest on \(lowName) (\(metric.formatted(low)), \(below) below your "
            + "average) and highest on \(highName) (\(metric.formatted(high)))."
    }
}

/// A night in a best/worst list, with what was going on.
public struct InsightNight: Equatable, Sendable, Identifiable {
    public var outcome: DayOutcome
    /// The ranking metric's value.
    public var value: Double
    /// Diary tags of the night.
    public var tags: [String]
    /// Titles of the standard factors the day before had ("Alcohol", "More than 10,000 steps").
    public var highlights: [String]

    public var id: String { outcome.wakeDay }

    public init(outcome: DayOutcome, value: Double, tags: [String], highlights: [String]) {
        self.outcome = outcome
        self.value = value
        self.tags = tags
        self.highlights = highlights
    }
}

public struct InsightExtremes: Equatable, Sendable {
    public var metric: OutcomeMetric
    /// Best first.
    public var best: [InsightNight]
    /// Worst first.
    public var worst: [InsightNight]

    public init(metric: OutcomeMetric, best: [InsightNight], worst: [InsightNight]) {
        self.metric = metric
        self.best = best
        self.worst = worst
    }
}

/// What a streak counts.
public enum InsightGoal: Equatable, Sendable {
    /// Asleep at least this long (minutes). Exactly the rule of the "Sleep goal reached" habit: sleep and
    /// goal are both rounded to tenths of an hour, so 7 h 57 min meets an 8 h goal and a 7 h 45 min goal
    /// (7.8 h) needs 7 h 45 min.
    case sleepMinutes(Double)
    /// Sleep score at least this high.
    case sleepScore(Double)

    public static func sleepGoal(_ settings: SerenaSettings) -> InsightGoal {
        .sleepMinutes(Double(settings.sleepGoalMinutes))
    }

    /// Minutes as hours rounded to one decimal, like `NightLog.sleepHours` and the habit's goal.
    static func tenthsOfHour(_ minutes: Double) -> Double { (minutes / 60 * 10).rounded() / 10 }

    public func isMet(by outcome: DayOutcome) -> Bool {
        switch self {
        case .sleepMinutes(let goal):
            guard let asleep = OutcomeMetric.asleepMinutes.value(in: outcome), goal.isFinite else { return false }
            return Self.tenthsOfHour(asleep) + 1e-9 >= Self.tenthsOfHour(goal)
        case .sleepScore(let goal):
            guard let score = OutcomeMetric.sleepScore.value(in: outcome) else { return false }
            return score + 1e-9 >= goal
        }
    }
}

/// Nights in a row (consecutive wake days) that met a goal.
public struct InsightStreak: Equatable, Sendable {
    public var start: String
    public var end: String
    public var length: Int

    public init(start: String, end: String, length: Int) {
        self.start = start
        self.end = end
        self.length = length
    }
}

public struct InsightStreaks: Equatable, Sendable {
    /// The streak that runs up to the latest night (nil when that night missed the goal or is old).
    public var current: InsightStreak?
    public var longest: InsightStreak?
    public var metNights: Int
    public var nights: Int

    public init(current: InsightStreak?, longest: InsightStreak?, metNights: Int, nights: Int) {
        self.current = current
        self.longest = longest
        self.metNights = metNights
        self.nights = nights
    }

    /// "You reached your goal 5 nights in a row."
    public var sentence: String {
        if let current, current.length >= 2 {
            var text = "You reached your goal \(current.length) nights in a row."
            if let longest, longest.length > current.length { text += " Your record is \(longest.length)." }
            return text
        }
        if let current, current.length == 1 { return "You reached your goal last night." }
        if let longest, longest.length >= 2 { return "Your longest streak so far: \(longest.length) nights in a row." }
        return ""
    }
}

/// How often a factor came with the best nights compared with all other nights.
public struct InsightFactorShare: Equatable, Sendable, Identifiable {
    public var factor: InsightFactor
    /// Share of the best nights (where the factor is known) that had it, 0…1.
    public var bestShare: Double
    public var restShare: Double
    public var bestCount: Int
    public var restCount: Int

    public var id: String { factor.id }

    public init(factor: InsightFactor, bestShare: Double, restShare: Double, bestCount: Int, restCount: Int) {
        self.factor = factor
        self.bestShare = bestShare
        self.restShare = restShare
        self.bestCount = bestCount
        self.restCount = restCount
    }
}

/// A day quantity on the days before the best nights against the other days.
public struct InsightQuantityContrast: Equatable, Sendable, Identifiable {
    public var quantity: FactorQuantity
    public var best: Double
    public var rest: Double

    public var id: String { quantity.rawValue }

    public init(quantity: FactorQuantity, best: Double, rest: Double) {
        self.quantity = quantity
        self.best = best
        self.rest = rest
    }
}

/// "What your best nights have in common."
public struct InsightBestNights: Equatable, Sendable {
    public var metric: OutcomeMetric
    /// Wake days of the best nights (best first).
    public var nights: [String]
    /// Factors clearly more frequent before the best nights / clearly rarer.
    public var common: [InsightFactorShare]
    public var rare: [InsightFactorShare]
    public var quantities: [InsightQuantityContrast]
    /// Mean sleep onset (minutes after midnight) of the best nights and of the others, when they differ.
    public var bedtime: Int?
    public var restBedtime: Int?
    public var sentences: [String]

    public init(metric: OutcomeMetric, nights: [String], common: [InsightFactorShare], rare: [InsightFactorShare],
                quantities: [InsightQuantityContrast], bedtime: Int?, restBedtime: Int?, sentences: [String]) {
        self.metric = metric
        self.nights = nights
        self.common = common
        self.rare = rare
        self.quantities = quantities
        self.bedtime = bedtime
        self.restBedtime = restBedtime
        self.sentences = sentences
    }
}

/// Everything the Insights screen shows, from one call (`Insights.report`).
public struct InsightReport: Equatable, Sendable {
    /// Nights with an outcome (each paired with the day before it).
    public var nights: Int
    /// Factors that go with better or worse nights, most important first.
    public var factors: [FactorInsight]
    /// The weekday rhythm of time asleep.
    public var weekday: InsightWeekdayPattern?
    public var extremes: InsightExtremes
    /// Streaks of nights meeting the sleep goal (`InsightGoal.sleepGoal`).
    public var streaks: InsightStreaks
    public var bestNights: InsightBestNights?
    /// The bedtime "late workout" and "late caffeine" were measured against.
    public var bedtime: Int?
    /// Factors seen at least once that don't have `minimumNights` nights with and without them yet
    /// ("Log at least 5 of each to unlock"), most nights first.
    public var locked: [InsightFactorProgress]

    public init(nights: Int, factors: [FactorInsight], weekday: InsightWeekdayPattern?, extremes: InsightExtremes,
                streaks: InsightStreaks, bestNights: InsightBestNights?, bedtime: Int?, locked: [InsightFactorProgress] = []) {
        self.nights = nights
        self.factors = factors
        self.weekday = weekday
        self.extremes = extremes
        self.streaks = streaks
        self.bestNights = bestNights
        self.bedtime = bedtime
        self.locked = locked
    }

    /// Nights still missing before factor insights can appear (0 = enough).
    public var nightsNeeded: Int { max(0, Insights.minimumHistory - nights) }
}

extension Insights {
    /// Nights of history before factor insights are worth computing: with fewer than two weeks hardly any
    /// factor reaches five nights on both sides, and the screen asks to keep logging instead.
    public static let minimumHistory = 14

    /// The whole Insights screen. Factors of day D meet the night that ends on D+1 (`pairs`). When the
    /// context has no usual bedtime, the person's own recent bedtime (`InsightContext.usualBedtime`) is
    /// used, so "late workout" means late for them; without bedtimes the schedule's target stays.
    public static func report(factors: [DayFactors], outcomes: [DayOutcome], today: String? = nil,
                              context: InsightContext) -> InsightReport {
        var context = context
        if context.usualBedtime == nil { context.usualBedtime = InsightContext.usualBedtime(outcomes) }
        let paired = Insights.pairs(factors: factors, outcomes: outcomes, clock: context.clock)
        let found = paired.count >= minimumHistory ? factorInsights(paired, context: context) : []
        let nights = paired.map(\.outcome)
        let locked = progress(paired, context: context).filter { $0.withCount > 0 && !$0.isUnlocked }
            .sorted { ($0.withCount, $1.factor.id) > ($1.withCount, $0.factor.id) }
        return InsightReport(
            nights: paired.count, factors: found, weekday: weekdayPattern(nights, clock: context.clock),
            extremes: bestAndWorst(paired, context: context),
            streaks: streaks(nights, goal: .sleepGoal(context.settings), today: today, clock: context.clock),
            bestNights: bestNightsInCommon(paired, context: context), bedtime: context.usualBedtime, locked: locked)
    }
}

extension Insights {
    /// Which weekday nights are shortest (or lowest on `metric`). Needs `minimumNights` nights on at least
    /// four weekdays.
    public static func weekdayPattern(_ outcomes: [DayOutcome], metric: OutcomeMetric = .asleepMinutes,
                                      minimumNights: Int = 2, clock: DayClock) -> InsightWeekdayPattern? {
        var values: [Int: [Double]] = [:]
        for outcome in outcomes {
            guard BinisoftExchange.isDay(outcome.wakeDay), let value = metric.value(in: outcome) else { continue }
            values[clock.weekday(outcome.wakeDay), default: []].append(value)
        }
        let kept = values.filter { $0.value.count >= max(1, minimumNights) }
        guard kept.count >= 4 else { return nil }
        let averages = kept.mapValues(InsightMath.mean)
        let ordered = averages.sorted { ($0.value, $0.key) < ($1.value, $1.key) }
        guard let lowest = ordered.first?.key,
              let highest = averages.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).first?.key else { return nil }
        let groups = kept.keys.sorted().compactMap { kept[$0] }.map { metric.comparesLogs ? $0.map(log) : $0 }
        return InsightWeekdayPattern(metric: metric, averages: averages, counts: kept.mapValues(\.count),
                                     overall: InsightMath.mean(kept.values.flatMap { $0 }), lowest: lowest, highest: highest,
                                     pValue: InsightMath.anova(groups))
    }

    /// The metric best and worst nights are ranked by: the sleep score when most nights have one, else the
    /// diary rating, else time asleep.
    public static func rankingMetric(_ outcomes: [DayOutcome]) -> OutcomeMetric {
        guard !outcomes.isEmpty else { return .asleepMinutes }
        for metric in [OutcomeMetric.sleepScore, .quality] {
            let known = outcomes.filter { metric.value(in: $0) != nil }.count
            if 2 * known >= outcomes.count { return metric }
        }
        return .asleepMinutes
    }

    /// The best and worst nights with their tags and the day's notable factors.
    public static func bestAndWorst(_ pairs: [InsightPair], metric: OutcomeMetric? = nil, count: Int = 3,
                                    context: InsightContext) -> InsightExtremes {
        let metric = metric ?? rankingMetric(pairs.map(\.outcome))
        let ranked = ranked(pairs, metric: metric)
        let n = min(max(0, count), ranked.count / 2)
        func night(_ item: (pair: InsightPair, value: Double)) -> InsightNight {
            let highlights = InsightFactor.standard.filter { $0.applies(to: item.pair, context: context) == true }.map(\.title)
            return InsightNight(outcome: item.pair.outcome, value: item.value, tags: item.pair.tags.sorted(),
                                highlights: highlights)
        }
        return InsightExtremes(metric: metric, best: ranked.prefix(n).map(night), worst: ranked.suffix(n).reversed().map(night))
    }

    /// Streaks of consecutive nights meeting `goal`. A night without data breaks a streak. The current
    /// streak must reach the latest night, and that night must be `today` or yesterday (default: the
    /// latest night itself).
    public static func streaks(_ outcomes: [DayOutcome], goal: InsightGoal, today: String? = nil,
                               clock: DayClock) -> InsightStreaks {
        let days = Set(outcomes.map(\.wakeDay).filter(BinisoftExchange.isDay)).sorted()
        let met = Set(outcomes.filter { goal.isMet(by: $0) }.map(\.wakeDay)).filter(BinisoftExchange.isDay).sorted()
        var runs: [InsightStreak] = []
        for day in met {
            if var last = runs.last, clock.daysBetween(last.end, day) == 1 {
                last.end = day
                last.length += 1
                runs[runs.count - 1] = last
            } else {
                runs.append(InsightStreak(start: day, end: day, length: 1))
            }
        }
        let longest = runs.reduce(nil as InsightStreak?) { best, run in
            guard let best else { return run }
            return run.length >= best.length ? run : best
        }
        var current: InsightStreak?
        if let latest = days.last, let run = runs.last, run.end == latest,
           clock.daysBetween(latest, today ?? latest) <= 1 {
            current = run
        }
        return InsightStreaks(current: current, longest: longest, metNights: met.count, nights: days.count)
    }

    /// What the best quarter of nights (at least 3) have in common compared with the rest: factors that are
    /// clearly more or less frequent, day quantities that differ by at least half a standard deviation
    /// (and 10%), and the bedtime when it differs by 20 minutes or more. Needs `minimumNights` ranked
    /// nights. Descriptive only – no test, so the app shows it as "what stands out", not as a finding.
    /// Ties at the edge of the quarter are kept together (`bestGroupSize`).
    public static func bestNightsInCommon(_ pairs: [InsightPair], metric: OutcomeMetric? = nil, minimumNights: Int = 12,
                                          context: InsightContext) -> InsightBestNights? {
        let metric = metric ?? rankingMetric(pairs.map(\.outcome))
        let scored = ranked(pairs, metric: metric)
        guard scored.count >= max(8, minimumNights) else { return nil }
        let size = bestGroupSize(scored.map(\.value))
        let best = scored.prefix(size).map(\.pair)
        let rest = scored.dropFirst(size).map(\.pair)

        var common: [InsightFactorShare] = []
        var rare: [InsightFactorShare] = []
        for factor in candidateFactors(pairs) {
            let inBest = best.compactMap { factor.applies(to: $0, context: context) }
            let inRest = rest.compactMap { factor.applies(to: $0, context: context) }
            guard inBest.count >= 3, inRest.count >= 3 else { continue }
            let share = InsightFactorShare(
                factor: factor, bestShare: Double(inBest.filter { $0 }.count) / Double(inBest.count),
                restShare: Double(inRest.filter { $0 }.count) / Double(inRest.count), bestCount: inBest.count,
                restCount: inRest.count)
            // Common: on at least half of the best nights and 25 points more often than otherwise. Rare: on
            // at least a fifth of the other nights but at most a third as often before the best ones.
            if share.bestShare >= 0.5 && share.bestShare - share.restShare >= 0.25 { common.append(share) }
            if share.restShare >= 0.2 && share.bestShare <= share.restShare / 3 { rare.append(share) }
        }
        common.sort { ($0.bestShare - $0.restShare, $1.factor.id) > ($1.bestShare - $1.restShare, $0.factor.id) }
        rare.sort { ($0.restShare - $0.bestShare, $1.factor.id) > ($1.restShare - $1.bestShare, $0.factor.id) }

        var quantities: [InsightQuantityContrast] = []
        for quantity in FactorQuantity.allCases {
            let a = best.compactMap { $0.factors.value(quantity) }
            let b = rest.compactMap { $0.factors.value(quantity) }
            guard a.count >= 3, b.count >= 3 else { continue }
            let contrast = InsightQuantityContrast(quantity: quantity, best: InsightMath.mean(a), rest: InsightMath.mean(b))
            let relative = abs(contrast.best - contrast.rest) / max(abs(contrast.rest), 1)
            if abs(InsightMath.hedgesG(a, b)) >= 0.5 && relative >= 0.1 { quantities.append(contrast) }
        }

        var bedtime: Int?
        var restBedtime: Int?
        let bestOnsets = best.compactMap(\.outcome.bedtime)
        let restOnsets = rest.compactMap(\.outcome.bedtime)
        if bestOnsets.count >= 3, restOnsets.count >= 3, let a = ClockMinutes.mean(bestOnsets),
           let b = ClockMinutes.mean(restOnsets), abs(ClockMinutes.signedDifference(a, b)) >= 20 {
            bedtime = a
            restBedtime = b
        }

        var sentences: [String] = []
        for share in common {
            let numbers = "(\(InsightText.percent(share.bestShare)) vs \(InsightText.percent(share.restShare)) of other nights)"
            sentences.append(share.factor.isTag ? "Your best nights were often tagged \(share.factor.label) \(numbers)."
                : "Your best nights often came after days with \(share.factor.label) \(numbers).")
        }
        for share in rare {
            let numbers = "(\(InsightText.percent(share.bestShare)) vs \(InsightText.percent(share.restShare)) of other nights)"
            sentences.append(share.factor.isTag ? "Your best nights were rarely tagged \(share.factor.label) \(numbers)."
                : "Your best nights rarely came after days with \(share.factor.label) \(numbers).")
        }
        if !quantities.isEmpty {
            let best = InsightText.list(quantities.map { $0.quantity.described($0.best) })
            let other = InsightText.list(quantities.map { $0.quantity.described($0.rest) })
            sentences.append("Before your best nights you averaged \(best) (other nights: \(other)).")
        }
        if let bedtime, let restBedtime {
            sentences.append("On your best nights you fell asleep around \(ClockMinutes.text(bedtime)) "
                + "(other nights: \(ClockMinutes.text(restBedtime))).")
        }
        return InsightBestNights(metric: metric, nights: best.map(\.outcome.wakeDay), common: common, rare: rare,
                                 quantities: quantities, bedtime: bedtime, restBedtime: restBedtime, sentences: sentences)
    }

    /// How many of `values` (best first) make the best quarter: a quarter, at least 3. Nights tied with the
    /// last one in go in with it; when that would take more than half of all nights (a 1–5 rating where
    /// most nights are a 4), the tied nights stay out instead, so which nights count never depends on the
    /// order of ties. Only when that leaves fewer than 3 does the plain quarter (newest of the ties) stay.
    static func bestGroupSize(_ values: [Double]) -> Int {
        let target = max(3, values.count / 4)
        guard values.count > target else { return values.count }
        let cutoff = values[target - 1]
        let tied: (Double) -> Bool = { abs($0 - cutoff) <= 1e-9 }
        let strict = values.prefix { !tied($0) }.count
        let inclusive = strict + values.dropFirst(strict).prefix(while: tied).count
        if inclusive <= values.count / 2 { return inclusive }
        return strict >= 3 ? strict : target
    }

    /// Pairs with a value for `metric`, best first (ties: the newer night first).
    static func ranked(_ pairs: [InsightPair], metric: OutcomeMetric) -> [(pair: InsightPair, value: Double)] {
        pairs.compactMap { pair in metric.value(in: pair.outcome).map { (pair, $0) } }
            .sorted { a, b in
                let ga = metric.higherIsBetter ? a.value : -a.value
                let gb = metric.higherIsBetter ? b.value : -b.value
                return (ga, a.pair.outcome.wakeDay) > (gb, b.pair.outcome.wakeDay)
            }
    }
}

/// Numbers and phrases for insight texts – fixed English formats (no locale), like the rest of SerenaCore.
enum InsightText {
    /// 10000 → "10,000"; 0.55 with one decimal → "0.6"; trailing ".0" dropped.
    static func number(_ value: Double, decimals: Int = 0, grouped: Bool = true) -> String {
        guard value.isFinite else { return "–" }
        var text = String(format: "%.\(max(0, decimals))f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        if text == "-0" { text = "0" }
        guard grouped else { return text }
        let negative = text.hasPrefix("-")
        if negative { text.removeFirst() }
        let parts = text.split(separator: ".", maxSplits: 1).map(String.init)
        var whole = parts.first ?? "0"
        var groups: [String] = []
        while whole.count > 3 {
            groups.insert(String(whole.suffix(3)), at: 0)
            whole.removeLast(3)
        }
        groups.insert(whole, at: 0)
        let joined = groups.joined(separator: ",") + (parts.count > 1 ? "." + parts[1] : "")
        return negative ? "-" + joined : joined
    }

    /// Rounded to a whole number for display; never traps (NaN → 0, beyond ±1e12 clamped).
    static func whole(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(max(-1e12, min(1e12, value)).rounded())
    }

    /// 432 → "7 h 12 min", 45 → "45 min", 60 → "1 h".
    static func duration(_ minutes: Double) -> String {
        let total = whole(abs(minutes))
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    /// 0.142 → "14%".
    static func percent(_ share: Double) -> String { "\(whole(share * 100))%" }

    /// "1 point", "6 points", "0.6 points".
    static func points(_ value: Double, decimals: Int = 0) -> String {
        let text = number(abs(value), decimals: decimals)
        return text == "1" ? "1 point" : "\(text) points"
    }

    /// "a, b and c".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    /// A difference of `magnitude` in a metric's unit: "48 min", "6 points", "4 points" (shares as
    /// percentage points), "5 ms", "2 bpm".
    static func amount(_ metric: OutcomeMetric, _ magnitude: Double) -> String {
        let m = abs(magnitude)
        return switch metric {
        case .asleepMinutes: duration(m)
        case .latency: "\(whole(m)) min"
        case .sleepScore, .recovery: points(m)
        case .efficiency, .deepShare, .remShare: points(m * 100)
        case .hrv: "\(whole(m)) ms"
        case .restingHR, .sleepingHR: "\(number(m, decimals: m < 2 ? 1 : 0)) bpm"
        case .quality, .energy: points(m, decimals: 1)
        }
    }

    /// "you sleep 34 min less", "your HRV is 12% lower", "you fall asleep 9 min faster".
    static func effectPhrase(_ effect: InsightEffect) -> String {
        let up = effect.difference > 0
        let higher = up ? "higher" : "lower"
        let m = abs(effect.difference)
        return switch effect.metric {
        case .asleepMinutes: "you sleep \(duration(m)) \(up ? "more" : "less")"
        case .sleepScore: "your sleep score is \(points(m)) \(higher)"
        case .latency: up ? "you take \(whole(m)) min longer to fall asleep"
            : "you fall asleep \(whole(m)) min faster"
        case .efficiency: "your sleep efficiency is \(points(m * 100)) \(higher)"
        case .deepShare: "you get \(up ? "more" : "less") deep sleep (\(percent(effect.withMean)) vs \(percent(effect.withoutMean)))"
        case .remShare: "you get \(up ? "more" : "less") REM sleep (\(percent(effect.withMean)) vs \(percent(effect.withoutMean)))"
        case .hrv: "your HRV is \(percent(abs(effect.relativeDifference ?? 0))) \(higher)"
        case .restingHR: "your resting heart rate is \(amount(.restingHR, m)) \(higher)"
        case .sleepingHR: "your heart rate during sleep is \(amount(.sleepingHR, m)) \(higher)"
        case .recovery: "your recovery is \(points(m)) \(higher)"
        case .quality: "you rate your sleep \(points(m, decimals: 1)) \(higher)"
        case .energy: "your morning energy is \(points(m, decimals: 1)) \(higher)"
        }
    }
}
