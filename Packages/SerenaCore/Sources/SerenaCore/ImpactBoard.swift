import Foundation

/// One behaviour on the „Was deinen Schlaf beeinflusst“ board: how your sleep score differs after days with it.
public struct ImpactRow: Equatable, Sendable, Identifiable {
    public var factor: InsightFactor
    /// Relative difference of the sleep score with vs without, in percent (+4 = 4 % higher with it).
    public var impactPercent: Double
    public var withCount: Int
    public var withoutCount: Int
    /// Set when the difference passed Serena's statistics (see `Insights.factorInsights`); nil = an early,
    /// unconfirmed hint.
    public var confidence: InsightConfidence?

    public var id: String { factor.id }
    public var isPositive: Bool { impactPercent > 0 }

    /// "+4 %", "−6 %".
    public var impactText: String {
        let rounded = Int(impactPercent.rounded())
        if rounded > 0 { return "+\(rounded) %" }
        if rounded < 0 { return "−\(-rounded) %" }
        return "0 %"
    }

    public init(factor: InsightFactor, impactPercent: Double, withCount: Int, withoutCount: Int,
                confidence: InsightConfidence?) {
        self.factor = factor
        self.impactPercent = impactPercent
        self.withCount = withCount
        self.withoutCount = withoutCount
        self.confidence = confidence
    }
}

/// The Insights screen's impact board: confirmed effects on the sleep score, early hints, and behaviours
/// that need more nights before Serena compares them (locked).
public struct ImpactBoard: Equatable, Sendable {
    public var confirmed: [ImpactRow]
    public var hints: [ImpactRow]
    public var locked: [InsightFactorProgress]
    /// Nights paired with the day before them.
    public var nights: Int

    public init(confirmed: [ImpactRow], hints: [ImpactRow], locked: [InsightFactorProgress], nights: Int) {
        self.confirmed = confirmed
        self.hints = hints
        self.locked = locked
        self.nights = nights
    }

    public var isEmpty: Bool { confirmed.isEmpty && hints.isEmpty && locked.isEmpty }
}

/// Builds the insights from Serena's analysis: each night (outcome) next to the day before it (factors
/// from Apple Health plus diary tags).
public enum SleepInsights {
    /// Hints smaller than this (in percent of the sleep score) are left out.
    public static let minimumHintPercent = 1.0

    /// The outcome of every analysed night.
    public static func outcomes(_ analysis: SleepAnalysis, logs: [NightLog], clock: DayClock) -> [DayOutcome] {
        let diary = NightFlow.byWakeDay(logs)
        return analysis.nights.values.sorted { $0.wakeDay < $1.wakeDay }.map { night in
            DayOutcome(wakeDay: night.wakeDay, metrics: night.metrics, vitals: night.vitals, diary: diary[night.wakeDay],
                       sleepScore: night.score.map { Double($0.score) },
                       recovery: night.recovery.flatMap { $0.isCalibrating ? nil : Double($0.score) },
                       source: night.isDiaryOnly ? "serena" : night.sourceName, clock: clock)
        }
    }

    /// The day factors: Health's (from the cache records) with the diary's tags added.
    public static func factors(_ records: [HealthDayRecord], logs: [NightLog], clock: DayClock) -> [DayFactors] {
        let fromHealth = records.compactMap(\.factors)
        return DayFactors.withDiaryTags(fromHealth, nights: logs, clock: clock)
    }

    public static func context(settings: SerenaSettings, clock: DayClock) -> InsightContext {
        InsightContext(clock: clock, settings: settings)
    }

    /// The full insights report (patterns, streaks, best nights, factor effects, locked factors).
    public static func report(_ analysis: SleepAnalysis, records: [HealthDayRecord], logs: [NightLog],
                              settings: SerenaSettings, clock: DayClock, today: String? = nil) -> InsightReport {
        Insights.report(factors: factors(records, logs: logs, clock: clock),
                        outcomes: outcomes(analysis, logs: logs, clock: clock), today: today,
                        context: context(settings: settings, clock: clock))
    }

    /// The impact board on the sleep score.
    public static func board(_ analysis: SleepAnalysis, records: [HealthDayRecord], logs: [NightLog],
                             settings: SerenaSettings, clock: DayClock) -> ImpactBoard {
        let context = context(settings: settings, clock: clock)
        let pairs = Insights.pairs(factors: factors(records, logs: logs, clock: clock),
                                   outcomes: outcomes(analysis, logs: logs, clock: clock), clock: clock)
        let confirmedInsights = pairs.count >= Insights.minimumHistory
            ? Insights.factorInsights(pairs, metrics: [.sleepScore], context: context) : []
        var confirmed: [ImpactRow] = []
        var confirmedIDs = Set<String>()
        for insight in confirmedInsights {
            guard let effect = insight.effect(on: .sleepScore), let relative = effect.relativeDifference else { continue }
            confirmed.append(ImpactRow(factor: insight.factor, impactPercent: relative * 100, withCount: effect.withCount,
                                       withoutCount: effect.withoutCount, confidence: effect.confidence ?? .low))
            confirmedIDs.insert(insight.factor.id)
        }
        let progress = Insights.progress(pairs, context: context)
        var hints: [ImpactRow] = []
        for item in progress where item.isUnlocked && !confirmedIDs.contains(item.factor.id) {
            guard let effect = Insights.compare(pairs, factor: item.factor, metric: .sleepScore, context: context),
                  let relative = effect.relativeDifference, abs(relative * 100) >= minimumHintPercent else { continue }
            hints.append(ImpactRow(factor: item.factor, impactPercent: relative * 100, withCount: effect.withCount,
                                   withoutCount: effect.withoutCount, confidence: nil))
        }
        let locked = progress.filter { $0.withCount > 0 && !$0.isUnlocked }
            .sorted { ($0.fraction, $1.factor.id) > ($1.fraction, $0.factor.id) }
        func ordered(_ rows: [ImpactRow]) -> [ImpactRow] {
            rows.sorted { abs($0.impactPercent) == abs($1.impactPercent) ? $0.factor.id < $1.factor.id
                : abs($0.impactPercent) > abs($1.impactPercent) }
        }
        return ImpactBoard(confirmed: ordered(confirmed), hints: ordered(hints), locked: locked, nights: pairs.count)
    }
}
