import Foundation
import Testing
@testable import SerenaCore

/// Reproducible pseudo-random numbers for made-up nights (64-bit LCG, Knuth's MMIX constants).
struct InsightsTestNoise {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func uniform() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(UInt64(1) << 53)
    }

    /// Roughly standard normal (Irwin–Hall: sum of 12 uniforms − 6).
    mutating func normal() -> Double {
        var sum = 0.0
        for _ in 0..<12 { sum += uniform() }
        return sum - 6
    }
}

/// Floating-point comparison with a tolerance (nil never matches).
func insightsClose(_ value: Double?, _ expected: Double, tolerance: Double = 1e-9) -> Bool {
    guard let value else { return false }
    return abs(value - expected) <= tolerance
}

/// Made-up history with known effects.
enum InsightsTestData {
    static let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    static let firstFactorDay = "2026-09-01"

    /// 45 made-up days, each used twice on consecutive days: once with the "reading" tag, 12,000 steps and
    /// 150 mg caffeine, once without – so those three are exact non-effects (identical outcomes on both
    /// sides). Built in, acting on the night after the day: alcohol (every 5th day) costs 40 min of sleep,
    /// 20% HRV, 8 score points and adds 2 bpm (4 bpm while asleep); at least 30 min of daylight (every 3rd
    /// day) adds 6 score points.
    static func history() -> (factors: [DayFactors], outcomes: [DayOutcome]) {
        var noise = InsightsTestNoise(seed: 20_261_122)
        var factors: [DayFactors] = []
        var outcomes: [DayOutcome] = []
        for template in 0..<45 {
            let alcohol = template % 5 == 2
            let daylight = template % 3 == 0
            let z = (0..<10).map { _ in noise.normal() }
            for copy in 0..<2 {
                let index = template * 2 + copy
                let reading = copy == 1
                let day = clock.day(firstFactorDay, adding: index)
                factors.append(DayFactors(day: day, caffeineMg: reading ? 150 : 50, alcoholDrinks: alcohol ? 2 : 0,
                                          exerciseMinutes: 25, steps: reading ? 12_000 : 6_000,
                                          daylightMinutes: daylight ? 60 : 10, mindfulMinutes: 0,
                                          tags: reading ? ["reading"] : []))
                outcomes.append(DayOutcome(
                    wakeDay: clock.day(day, adding: 1), sleepScore: 78 + 4 * z[1] - (alcohol ? 8 : 0) + (daylight ? 6 : 0),
                    asleepMinutes: 450 + 12 * z[0] - (alcohol ? 40 : 0), latencyMinutes: max(1, 12 + 3 * z[2]),
                    efficiency: min(1, 0.9 + 0.02 * z[3]), deepShare: 0.17 + 0.02 * z[4], remShare: 0.22 + 0.02 * z[5],
                    hrv: 50 * exp(0.08 * z[6]) * (alcohol ? 0.8 : 1), restingHR: 55 + 1.5 * z[7] + (alcohol ? 2 : 0),
                    sleepingHR: 58 + 1.5 * z[7] + (alcohol ? 4 : 0), recovery: 70 + 8 * z[8] - (alcohol ? 10 : 0),
                    quality: Int(min(5, max(1, (3.5 + 0.6 * z[9] - (alcohol ? 1 : 0)).rounded()))),
                    bedtime: 23 * 60 + Int((10 * z[2]).rounded()), tags: reading ? ["reading"] : [],
                    source: "com.example.watch"))
            }
        }
        return (factors, outcomes)
    }

    static func pairs() -> [InsightPair] {
        let data = history()
        return Insights.pairs(factors: data.factors, outcomes: data.outcomes, clock: clock)
    }
}

@Suite("Insights: day factors")
struct InsightsDayFactorsTests {
    let clock = InsightsTestData.clock

    func t(_ text: String) -> Date { ExchangeDate.parse(text)! }

    @Test func lateWorkoutAndLateCaffeineUseTheNightsBedtime() {
        let context = InsightContext(clock: clock)
        // Saturday 2026-11-21: the night ends on Sunday, a weekend morning – default target bedtime 23:30.
        #expect(context.bedtime(forFactorDay: "2026-11-21") == 23 * 60 + 30)
        let late = DayFactors(day: "2026-11-21", lastCaffeineAt: t("2026-11-21T16:00:00+01:00"),
                              lastWorkoutEnd: t("2026-11-21T21:00:00+01:00"))
        let early = DayFactors(day: "2026-11-21", lastCaffeineAt: t("2026-11-21T13:00:00+01:00"),
                               lastWorkoutEnd: t("2026-11-21T19:00:00+01:00"))
        #expect(late.lateWorkout(bedtime: 1410, clock: clock))
        #expect(!early.lateWorkout(bedtime: 1410, clock: clock))
        #expect(late.lateCaffeine(bedtime: 1410, clock: clock))
        #expect(!early.lateCaffeine(bedtime: 1410, clock: clock))
        // A bedtime after midnight belongs to the next calendar day.
        let night = DayFactors(day: "2026-11-21", lastWorkoutEnd: t("2026-11-21T22:30:00+01:00"))
        #expect(night.lateWorkout(bedtime: 60, clock: clock))
        #expect(!DayFactors(day: "2026-11-21", lastWorkoutEnd: t("2026-11-21T20:00:00+01:00")).lateWorkout(bedtime: 120, clock: clock))
        // The diary tag counts as well.
        #expect(DayFactors(day: "2026-11-21", tags: ["late_workout"]).lateWorkout(bedtime: 1410, clock: clock))
        #expect(DayFactors(day: "2026-11-21", alcoholDrinks: 1).hadAlcohol)
        #expect(!DayFactors(day: "2026-11-21", alcoholDrinks: 0).hadAlcohol)
    }

    @Test func diaryTagsMoveToTheDayBefore() {
        let nights = [NightLog(wakeDay: "2026-11-22", tags: ["alcohol", "stress"]), NightLog(wakeDay: "2026-11-23")]
        let filled = DayFactors.withDiaryTags([DayFactors(day: "2026-11-21", steps: 8_000)], nights: nights, clock: clock)
        #expect(filled.count == 1)
        #expect(filled.first?.day == "2026-11-21")
        #expect(filled.first?.tags == ["alcohol", "stress"])
        #expect(insightsClose(filled.first?.steps, 8_000))
        #expect(DayFactors.wakeDay(forFactorDay: "2026-11-30", clock: clock) == "2026-12-01")
    }

    @Test func decodingIsLenient() throws {
        let json = #"{"day":"2026-11-21","caffeineMg":"120,5","alcoholDrinks":"two","steps":null,"tags":"oops","later":1}"#
        let factors = try JSONDecoder().decode(DayFactors.self, from: Data(json.utf8))
        #expect(factors.day == "2026-11-21")
        #expect(insightsClose(factors.caffeineMg, 120.5))
        #expect(factors.alcoholDrinks == nil)
        #expect(factors.steps == nil)
        #expect(factors.tags.isEmpty)

        let outcomeJSON = #"{"wakeDay":"2026-11-22","quality":9,"energy":0,"hrv":"high","asleepMinutes":431}"#
        let outcome = try JSONDecoder().decode(DayOutcome.self, from: Data(outcomeJSON.utf8))
        #expect(outcome.quality == 5)
        #expect(outcome.energy == nil)
        #expect(outcome.hrv == nil)
        #expect(insightsClose(outcome.asleepMinutes, 431))

        let original = DayFactors(day: "2026-11-21", caffeineMg: 95, lastWorkoutEnd: t("2026-11-21T18:15:00+01:00"),
                                  steps: 10_400, tags: ["reading"])
        let again = try JSONDecoder().decode(DayFactors.self, from: JSONEncoder().encode(original))
        #expect(again == original)
    }

    @Test func outcomeFromTheAnalysis() throws {
        let segments = [
            StageSegment(start: t("2026-11-21T23:10:00+01:00"), end: t("2026-11-22T01:10:00+01:00"), stage: .core),
            StageSegment(start: t("2026-11-22T01:10:00+01:00"), end: t("2026-11-22T02:10:00+01:00"), stage: .deep),
            StageSegment(start: t("2026-11-22T02:10:00+01:00"), end: t("2026-11-22T06:50:00+01:00"), stage: .rem),
        ]
        let metrics = try #require(NightMetrics(segments: segments, inBedStart: t("2026-11-21T22:55:00+01:00")))
        let diary = NightLog(wakeDay: "2026-11-22", quality: 4, energy: 3, tags: ["reading"])
        let vitals = NightVitals(heartRate: 57, restingHeartRate: 54, hrv: 48)
        let outcome = DayOutcome(wakeDay: "2026-11-22", metrics: metrics, vitals: vitals, diary: diary, sleepScore: 81,
                                 source: "com.example.watch", clock: clock)
        #expect(insightsClose(outcome.asleepMinutes, 460))
        #expect(insightsClose(outcome.latencyMinutes, 15))
        #expect(insightsClose(outcome.deepShare, 60.0 / 460))
        #expect(insightsClose(outcome.hrv, 48))
        #expect(insightsClose(outcome.restingHR, 54))
        #expect(insightsClose(outcome.sleepingHR, 57))
        #expect(outcome.energy == 3)
        #expect(outcome.source == "com.example.watch")
        #expect(outcome.quality == 4)
        #expect(outcome.bedtime == 23 * 60 + 10)
        #expect(outcome.wakeTime == 6 * 60 + 50)
        #expect(outcome.tags == ["reading"])

        let handEntered = NightLog(wakeDay: "2026-11-22", inBedAt: t("2026-11-21T23:00:00+01:00"),
                                   wokeAt: ExchangeDate.parse("2026-11-22T06:50:00+01:00")!)
        let fromDiary = DayOutcome(wakeDay: "2026-11-22", metrics: nil, diary: handEntered, clock: clock)
        #expect(insightsClose(fromDiary.asleepMinutes, 470))
        #expect(fromDiary.bedtime == 23 * 60)
        #expect(fromDiary.source == "serena")
    }

    @Test func usualBedtimeComesFromTheNights() {
        // 23:40, 00:20, 23:50, 00:10, 23:30 – the circular mean is 23:54, not a time around noon.
        let onsets = [23 * 60 + 40, 20, 23 * 60 + 50, 10, 23 * 60 + 30]
        let outcomes = onsets.enumerated().map { DayOutcome(wakeDay: clock.day("2026-11-18", adding: $0.offset), bedtime: $0.element) }
        #expect(InsightContext.usualBedtime(outcomes) == 23 * 60 + 54)
        // Only the latest nights count: 00:10, 23:50 and 23:30.
        #expect(InsightContext.usualBedtime(outcomes, recent: 3) == 23 * 60 + 50)
        #expect(InsightContext.usualBedtime(Array(outcomes.prefix(2))) == nil)
        // A known usual bedtime replaces the schedule's target.
        let context = InsightContext(clock: clock, usualBedtime: 22 * 60)
        #expect(context.bedtime(forFactorDay: "2026-11-21") == 22 * 60)
        let workout = DayFactors(day: "2026-11-21", lastWorkoutEnd: ExchangeDate.parse("2026-11-21T19:30:00+01:00")!)
        #expect(workout.flag(.lateWorkout, bedtime: context.bedtime(forFactorDay: workout.day), clock: clock))
        #expect(!workout.flag(.lateWorkout, bedtime: InsightContext(clock: clock).bedtime(forFactorDay: workout.day), clock: clock))
    }
}

@Suite("Insights: factors and patterns")
struct InsightsTests {
    let clock = InsightsTestData.clock

    @Test func factorsOfADayMeetTheNightThatEndsNextMorning() throws {
        let pairs = Insights.pairs(factors: [DayFactors(day: "2026-11-21", alcoholDrinks: 2)],
                                   outcomes: [DayOutcome(wakeDay: "2026-11-22"), DayOutcome(wakeDay: "2026-11-21")],
                                   clock: clock)
        #expect(pairs.map(\.outcome.wakeDay) == ["2026-11-21", "2026-11-22"])
        let night = try #require(pairs.last)
        #expect(night.factors.day == "2026-11-21")
        #expect(night.factors.hadAlcohol)
        #expect(pairs.first?.factors.day == "2026-11-20")
        #expect(pairs.first?.factors.hadAlcohol == false)

        let all = InsightsTestData.pairs()
        #expect(all.count == 90)
        #expect(all.allSatisfy { clock.daysBetween($0.factors.day, $0.outcome.wakeDay) == 1 })
    }

    @Test func builtInEffectsAreFoundAndRanked() throws {
        let insights = Insights.factorInsights(InsightsTestData.pairs(), context: InsightContext(clock: clock))
        let ids = insights.map(\.factor.id)
        #expect(ids.first == "flag.alcohol")
        #expect(ids.contains("quantity.daylightMinutes.atLeast.30"))
        // Exact non-effects never show up.
        #expect(!ids.contains("tag.reading"))
        #expect(!ids.contains("quantity.steps.above.10000"))
        #expect(!ids.contains("quantity.caffeineMg.above.100"))

        let alcohol = try #require(insights.first)
        #expect(!alcohol.isHelpful)
        #expect(alcohol.withCount == 18)
        #expect(alcohol.withoutCount == 72)
        let asleep = try #require(alcohol.effects.first { $0.metric == .asleepMinutes })
        #expect(abs(asleep.difference + 40) < 8)
        #expect(asleep.confidence == .high)
        #expect(asleep.effectSize < -1)
        let hrv = try #require(alcohol.effects.first { $0.metric == .hrv })
        #expect(abs((hrv.relativeDifference ?? 0) + 0.2) < 0.05)
        #expect(alcohol.sentence.contains(
            #/^On days with alcohol you sleep (3[3-9]|4[0-7]) min less and your HRV is (1[6-9]|2[0-4])% lower \(18 vs 72 nights\)\.$/#))

        #expect(alcohol.effects.contains { $0.metric == .sleepingHR && $0.difference > 0 && !$0.isImprovement })

        let daylight = try #require(insights.first { $0.factor.id == "quantity.daylightMinutes.atLeast.30" })
        #expect(daylight.isHelpful)
        #expect(daylight.lead?.metric == .sleepScore)
        #expect(abs((daylight.lead?.difference ?? 0) - 6) < 2.5)
        #expect(daylight.sentence.hasPrefix("On days with at least 30 min in daylight your sleep score is "))
        #expect(insights.allSatisfy { $0.effects.allSatisfy { ($0.confidence ?? .low) >= .low && $0.qValue <= 0.25 } })
    }

    @Test func oneFactorAgainstOneMetric() throws {
        let context = InsightContext(clock: clock)
        let effect = try #require(Insights.compare(InsightsTestData.pairs(), factor: .atLeast(.daylightMinutes, 30),
                                                   metric: .sleepScore, context: context))
        #expect(effect.withCount == 30)
        #expect(effect.withoutCount == 60)
        #expect(effect.isImprovement)
        #expect(effect.effectSize > 0.8)
        #expect(effect.pValue < 0.001)
        #expect(insightsClose(effect.qValue, effect.pValue))
        #expect(effect.confidence == nil)
        #expect(effect.phrase.hasPrefix("your sleep score is "))
        #expect(effect.phrase.hasSuffix(" points higher"))
    }

    @Test func factorWordingAndUnknownDays() {
        #expect(InsightFactor.above(.caffeineMg, 100).title == "More than 100 mg of caffeine")
        #expect(InsightFactor.above(.steps, 10_000).phrase == "On days with more than 10,000 steps")
        #expect(InsightFactor.atLeast(.daylightMinutes, 30).label == "at least 30 min in daylight")
        #expect(InsightFactor.tag("stress").phrase == "When you tag “Stressed”")
        #expect(InsightFactor.tag("custom:Sauna").label == "“Sauna”")

        // Nothing measured: quantities are unknown (left out), flags fall back to the night's tags.
        let pair = InsightPair(factors: DayFactors(day: "2026-11-21"),
                               outcome: DayOutcome(wakeDay: "2026-11-22", tags: ["alcohol", "stress"]))
        let context = InsightContext(clock: clock)
        #expect(InsightFactor.above(.steps, 10_000).applies(to: pair, context: context) == nil)
        #expect(InsightFactor.flag(.alcohol).applies(to: pair, context: context) == true)
        #expect(InsightFactor.flag(.lateWorkout).applies(to: pair, context: context) == false)
        #expect(InsightFactor.tag("stress").applies(to: pair, context: context) == true)

        // Tags a flag already covers aren't offered twice.
        let ids = Insights.candidateFactors([pair]).map(\.id)
        #expect(ids.contains("tag.stress"))
        #expect(!ids.contains("tag.alcohol"))
        #expect(ids.contains("flag.alcohol"))
    }

    @Test func tooFewNightsShowNothing() {
        var data = InsightsTestData.history()
        // Keep alcohol on four nights only (two made-up days, each used twice).
        data.factors = data.factors.enumerated().map { index, day in
            var copy = day
            if index >= 24 { copy.alcoholDrinks = 0 }
            return copy
        }
        let pairs = Insights.pairs(factors: data.factors, outcomes: data.outcomes, clock: clock)
        let context = InsightContext(clock: clock)
        #expect(pairs.filter { $0.factors.hadAlcohol }.count == 4)
        #expect(Insights.compare(pairs, factor: .flag(.alcohol), metric: .asleepMinutes, context: context) == nil)
        #expect(!Insights.factorInsights(pairs, context: context).contains { $0.factor.id == "flag.alcohol" })
    }

    @Test func noiseAloneShowsNothing() {
        var noise = InsightsTestNoise(seed: 7)
        let days = (0..<60).map { clock.day("2026-09-01", adding: $0) }
        let factors = days.map { DayFactors(day: $0, steps: 4_000 + 10_000 * noise.uniform(), tags: noise.uniform() < 0.3 ? ["stress"] : []) }
        let outcomes = days.map { DayOutcome(wakeDay: clock.day($0, adding: 1), sleepScore: 75 + 5 * noise.normal(),
                                             asleepMinutes: 440 + 25 * noise.normal()) }
        let pairs = Insights.pairs(factors: factors, outcomes: outcomes, clock: clock)
        #expect(Insights.factorInsights(pairs, context: InsightContext(clock: clock)).isEmpty)
    }

    @Test func weekdayPatternNamesTheShortestNights() throws {
        var noise = InsightsTestNoise(seed: 11)
        // 2026-09-07 is a Monday. Monday mornings (Sunday nights) 50 min short, Saturday mornings 40 min long.
        let outcomes = (0..<56).map { offset -> DayOutcome in
            let day = clock.day("2026-09-07", adding: offset)
            let weekday = clock.weekday(day)
            let asleep = 450 + (weekday == 1 ? -50 : 0) + (weekday == 6 ? 40 : 0) + 5 * noise.normal()
            return DayOutcome(wakeDay: day, asleepMinutes: asleep)
        }
        let pattern = try #require(Insights.weekdayPattern(outcomes, clock: clock))
        #expect(pattern.lowest == 1)
        #expect(pattern.highest == 6)
        #expect(pattern.counts[1] == 8)
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 1) == "Sunday night")
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 7) == "Saturday night")
        #expect(pattern.sentence.contains(
            #/^Your shortest nights are Sunday nights \(6 h [34]\d min, (4[5-9]|5[0-5]) min below your average\); your longest are Friday nights \(8 h \d+ min\)\.$/#))
        #expect(Insights.weekdayPattern(Array(outcomes.prefix(5)), clock: clock) == nil)
    }

    @Test func weekdayPatternOfHRVReadsInPercent() throws {
        // HRV 50 ms, Saturday mornings 60 ms (+20 %): Friday nights are the highest.
        let outcomes = (0..<28).map { offset -> DayOutcome in
            let day = clock.day("2026-09-07", adding: offset)
            return DayOutcome(wakeDay: day, hrv: clock.weekday(day) == 6 ? 60 : 50)
        }
        let pattern = try #require(Insights.weekdayPattern(outcomes, metric: .hrv, clock: clock))
        #expect(pattern.highest == 6)
        #expect(pattern.isNoticeable)
        #expect(pattern.sentence == "Your HRV is lowest on Sunday nights (50 ms, 3% below your average) and highest on "
            + "Friday nights (60 ms).")

        // 50.0 … 51.2 ms: 2.4 % apart, below the 5 % that matter.
        let flat = (0..<28).map { DayOutcome(wakeDay: clock.day("2026-09-07", adding: $0), hrv: 50 + Double($0 % 7) * 0.2) }
        let calm = try #require(Insights.weekdayPattern(flat, metric: .hrv, clock: clock))
        #expect(!calm.isNoticeable)
        #expect(calm.sentence == "Your HRV hardly changes with the day of the week.")
    }

    @Test func bestAndWorstNightsWithTheirTags() throws {
        let scores: [Double] = [80, 92, 55, 70, 88, 60, 75, 66]
        let outcomes = scores.enumerated().map { index, score in
            DayOutcome(wakeDay: clock.day("2026-11-10", adding: index), sleepScore: score,
                       tags: score == 55 ? ["stress", "noise"] : [])
        }
        let factors = [DayFactors(day: "2026-11-11", alcoholDrinks: 3), DayFactors(day: "2026-11-10", steps: 12_500)]
        let pairs = Insights.pairs(factors: factors, outcomes: outcomes, clock: clock)
        let extremes = Insights.bestAndWorst(pairs, count: 2, context: InsightContext(clock: clock))
        #expect(extremes.metric == .sleepScore)
        #expect(extremes.best.map(\.outcome.wakeDay) == ["2026-11-11", "2026-11-14"])
        #expect(extremes.worst.map(\.outcome.wakeDay) == ["2026-11-12", "2026-11-15"])
        let worst = try #require(extremes.worst.first)
        #expect(worst.tags == ["noise", "stress"])
        #expect(worst.highlights == ["Alcohol"])
        #expect(extremes.best.first?.highlights == ["More than 10,000 steps"])
        #expect(Insights.rankingMetric([DayOutcome(wakeDay: "2026-11-10", asleepMinutes: 400)]) == .asleepMinutes)
        #expect(Insights.rankingMetric([DayOutcome(wakeDay: "2026-11-10", quality: 4)]) == .quality)
    }

    @Test func streaksOfNightsMeetingTheGoal() {
        // 1–3 met, 4 missed, 5–8 met (477 min still counts for an 8 h goal), 9 missing, 10 met.
        let asleep: [Int: Double] = [1: 490, 2: 485, 3: 500, 4: 420, 5: 480, 6: 477, 7: 495, 8: 510, 10: 482]
        let outcomes = asleep.map { DayOutcome(wakeDay: String(format: "2026-11-%02d", $0.key), asleepMinutes: $0.value) }
        let goal = InsightGoal.sleepGoal(SerenaSettings())
        let streaks = Insights.streaks(outcomes, goal: goal, today: "2026-11-11", clock: clock)
        #expect(streaks.longest == InsightStreak(start: "2026-11-05", end: "2026-11-08", length: 4))
        #expect(streaks.current == InsightStreak(start: "2026-11-10", end: "2026-11-10", length: 1))
        #expect(streaks.metNights == 8)
        #expect(streaks.nights == 9)
        #expect(streaks.sentence == "You reached your goal last night.")

        let old = Insights.streaks(outcomes, goal: goal, today: "2026-11-14", clock: clock)
        #expect(old.current == nil)
        #expect(old.sentence == "Your longest streak so far: 4 nights in a row.")

        let running = Insights.streaks(outcomes.filter { $0.wakeDay <= "2026-11-08" }, goal: goal, clock: clock)
        #expect(running.current?.length == 4)
        #expect(running.sentence == "You reached your goal 4 nights in a row.")
    }

    @Test func whatTheBestNightsHaveInCommon() throws {
        let profile = try #require(Insights.bestNightsInCommon(InsightsTestData.pairs(), context: InsightContext(clock: clock)))
        #expect(profile.metric == .sleepScore)
        #expect(profile.nights.count == 22)
        #expect(profile.common.map(\.factor.id).contains("quantity.daylightMinutes.atLeast.30"))
        #expect(profile.rare.map(\.factor.id).contains("flag.alcohol"))
        #expect(!profile.common.contains { $0.factor.id == "tag.reading" || $0.factor.id == "quantity.steps.above.10000" })
        let daylight = try #require(profile.quantities.first { $0.quantity == .daylightMinutes })
        #expect(daylight.best > daylight.rest)
        #expect(profile.sentences.contains { $0.hasPrefix("Your best nights often came after days with at least 30 min in daylight (") })
        #expect(profile.sentences.contains { $0.hasPrefix("Your best nights rarely came after days with alcohol (") })
        #expect(Insights.bestNightsInCommon(Array(InsightsTestData.pairs().prefix(6)), context: InsightContext(clock: clock)) == nil)
    }

    @Test func wholeReportInOneCall() throws {
        let data = InsightsTestData.history()
        let context = InsightContext(clock: clock)
        let report = Insights.report(factors: data.factors, outcomes: data.outcomes, context: context)
        #expect(report.nights == 90)
        #expect(report.nightsNeeded == 0)
        #expect(report.factors.first?.factor.id == "flag.alcohol")
        #expect(report.weekday?.metric == .asleepMinutes)
        #expect(report.extremes.best.count == 3)
        #expect(report.bestNights?.nights.count == 22)
        // Made-up bedtimes scatter around 23:00, so that is the usual bedtime used.
        let bedtime = try #require(report.bedtime)
        #expect(abs(ClockMinutes.signedDifference(bedtime, 23 * 60)) <= 5)
        #expect(report.streaks.nights == 90)

        let early = Insights.report(factors: Array(data.factors.prefix(10)), outcomes: Array(data.outcomes.prefix(10)),
                                    context: context)
        #expect(early.nights == 10)
        #expect(early.nightsNeeded == 4)
        #expect(early.factors.isEmpty)
        #expect(early.bestNights == nil)
    }

    @Test func statistics() {
        #expect(abs(InsightMath.twoSidedP(t: 2, df: 10) - 0.0734) < 0.0005)
        #expect(abs(InsightMath.twoSidedP(t: -2.228, df: 10) - 0.05) < 0.0005)
        #expect(abs(InsightMath.twoSidedP(t: 1.96, df: 100_000) - 0.05) < 0.0005)
        #expect(insightsClose(InsightMath.twoSidedP(t: 0, df: 12), 1))
        let q = InsightMath.benjaminiHochberg([0.01, 0.04, 0.03, 0.005])
        #expect(zip(q, [0.02, 0.04, 0.04, 0.02]).allSatisfy { abs($0 - $1) < 1e-12 })
        #expect(abs(InsightMath.simes([0.04, 0.01, 0.5]) - 0.03) < 1e-12)
        #expect(abs(InsightMath.hedgesG([1, 2, 3, 4, 5], [3, 4, 5, 6, 7]) + 1.1425) < 0.0005)
        #expect(InsightText.number(10_000) == "10,000")
        #expect(InsightText.number(1_234_567.24, decimals: 1) == "1,234,567.2")
        #expect(InsightText.number(-1_500) == "-1,500")
        #expect(InsightText.number(3.0, decimals: 1) == "3")
        #expect(InsightText.duration(432) == "7 h 12 min")
        #expect(InsightText.duration(60) == "1 h")
        #expect(InsightText.duration(34.4) == "34 min")
    }
}

@Suite("Insights: trends")
struct InsightsTrendsTests {
    let clock = InsightsTestData.clock

    func night(_ day: String, score: Double? = nil, asleep: Double? = nil, hrv: Double? = nil, bedtime: Int? = nil,
               tags: [String] = [], source: String? = "com.example.watch") -> DayOutcome {
        DayOutcome(wakeDay: day, sleepScore: score, asleepMinutes: asleep, hrv: hrv, bedtime: bedtime, tags: tags, source: source)
    }

    @Test func filters() {
        let nights = [
            night("2026-11-20", score: 82, tags: ["alcohol"]),
            night("2026-11-21", score: 64, tags: ["stress", "noise"]),
            night("2026-11-22", score: 90, tags: ["reading"], source: "serena"),
            night("2026-11-23"),
        ]
        func days(_ filter: TrendFilter) -> [String] { filter.apply(nights, clock: clock).map(\.wakeDay) }
        #expect(days(.all) == nights.map(\.wakeDay))
        #expect(days(TrendFilter(from: "2026-11-21", to: "2026-11-22")) == ["2026-11-21", "2026-11-22"])
        #expect(days(TrendFilter(weekdays: [6, 7])) == ["2026-11-21", "2026-11-22"])
        #expect(days(TrendFilter(includedTags: ["alcohol", "reading"])) == ["2026-11-20", "2026-11-22"])
        #expect(days(TrendFilter(includedTags: ["stress", "noise"], requireAllTags: true)) == ["2026-11-21"])
        #expect(days(TrendFilter(excludedTags: ["stress"])) == ["2026-11-20", "2026-11-22", "2026-11-23"])
        #expect(days(TrendFilter(minimumScore: 80)) == ["2026-11-20", "2026-11-22"])
        #expect(days(TrendFilter(sources: ["serena"])) == ["2026-11-22"])
        #expect(days(.lastDays(2, endingOn: "2026-11-23", clock: clock)) == ["2026-11-22", "2026-11-23"])
        #expect(TrendFilter.all.isEmpty)
    }

    @Test func isoWeeks() {
        #expect(TrendWeek(day: "2026-11-22", clock: clock).key == "2026-W47")
        #expect(TrendWeek(day: "2026-01-01", clock: clock).key == "2026-W01")
        #expect(TrendWeek(day: "2025-12-29", clock: clock).key == "2026-W01")
        #expect(TrendWeek(day: "2027-01-01", clock: clock).key == "2026-W53")
        #expect(TrendWeek(day: "2027-01-03", clock: clock).key == "2026-W53")
        #expect(TrendWeek(day: "2027-01-04", clock: clock).key == "2027-W01")
        #expect(TrendWeek(year: 2026, week: 47).monday(clock: clock) == "2026-11-16")
        #expect(TrendWeek(year: 2026, week: 1).monday(clock: clock) == "2025-12-29")
    }

    @Test func groupsByWeekMonthAndWeekday() throws {
        let nights = [
            night("2026-11-16", score: 70, asleep: 420, bedtime: 23 * 60 + 30),
            night("2026-11-18", score: 80, asleep: 450, bedtime: 30),
            night("2026-11-23", score: 90, asleep: 480, hrv: 50),
            night("2026-11-30", score: 60),
            night("2026-12-01", score: 74, asleep: 400),
        ]
        let weeks = Trends.grouped(nights, by: .week, clock: clock)
        #expect(weeks.map(\.id) == ["2026-W49", "2026-W48", "2026-W47"])
        let w47 = try #require(weeks.last)
        #expect(w47.title == "Week 47, 2026")
        #expect(w47.start == "2026-11-16")
        #expect(w47.end == "2026-11-22")
        #expect(w47.nights == 2)
        #expect(insightsClose(w47.average(.sleepScore), 75))
        #expect(insightsClose(w47.average(.asleepMinutes), 435))
        #expect(w47.average(.hrv) == nil)
        #expect(w47.averageBedtime == 0)
        #expect(w47.outcomes.map(\.wakeDay) == ["2026-11-18", "2026-11-16"])
        #expect(Trends.grouped(nights, by: .week, sort: .oldest, clock: clock).first?.id == "2026-W47")

        let months = Trends.grouped(nights, by: .month, sort: .bestScore, clock: clock)
        #expect(months.map(\.title) == ["December 2026", "November 2026"])
        #expect(months.first?.end == "2026-12-31")
        #expect(months.last?.end == "2026-11-30")
        #expect(months.last?.outcomes.map(\.wakeDay) == ["2026-11-23", "2026-11-18", "2026-11-16", "2026-11-30"])
        #expect(months.last?.counts[.sleepScore] == 4)

        let weekdays = Trends.grouped(nights, by: .weekday, clock: clock)
        #expect(weekdays.map(\.title) == ["Monday", "Tuesday", "Wednesday"])
        #expect(weekdays.first?.nights == 3)

        let all = Trends.overall(nights, sort: .oldest)
        #expect(all.nights == 5)
        #expect(all.start == "2026-11-16")
        #expect(all.end == "2026-12-01")
        #expect(insightsClose(all.average(.sleepScore), 74.8))
        #expect(all.counts[.asleepMinutes] == 4)
        #expect(all.outcomes.first?.wakeDay == "2026-11-16")
    }

    @Test func filterAndSortCanBeStored() throws {
        let filter = TrendFilter(from: "2026-11-01", weekdays: [6, 7], includedTags: ["reading", "alcohol"],
                                 excludedTags: ["sick"], minimumScore: 70, sources: ["serena"])
        let data = try JSONEncoder().encode(filter)
        let again = try JSONDecoder().decode(TrendFilter.self, from: data)
        #expect(again == filter)

        let broken = #"{"from":"yesterday","weekdays":[0,6,9],"includedTags":"x","minimumScore":"high","requireAllTags":true}"#
        let lenient = try JSONDecoder().decode(TrendFilter.self, from: Data(broken.utf8))
        #expect(lenient.from == nil)
        #expect(lenient.weekdays == [6])
        #expect(lenient.includedTags.isEmpty)
        #expect(lenient.minimumScore == nil)
        #expect(lenient.requireAllTags)
        let empty = try JSONDecoder().decode(TrendFilter.self, from: Data("{}".utf8))
        #expect(empty.isEmpty)

        for sort in TrendSort.presets + [.metric(.hrv, ascending: true), .metric(.latency, ascending: false)] {
            #expect(TrendSort(id: sort.id) == sort)
        }
        #expect(TrendSort.bestScore.id == "metric.sleepScore.desc")
        #expect(TrendSort(id: "metric.snoring.desc") == nil)
        let sorts = try JSONDecoder().decode([TrendSort].self, from: Data(#"["date.asc","metric.unknown.asc",7]"#.utf8))
        #expect(sorts == [.oldest, .newest, .newest])
        let encoded = try JSONEncoder().encode([TrendSort.shortest])
        #expect(String(decoding: encoded, as: UTF8.self) == #"["metric.asleepMinutes.asc"]"#)
    }

    @Test func rollingSevenDayAverage() throws {
        // Nights on 1–10 November except the 4th, asleep 400 + 10 × day.
        let nights = (1...10).filter { $0 != 4 }.map { night(String(format: "2026-11-%02d", $0), asleep: 400 + 10 * Double($0)) }
        let line = Trends.rollingAverage(nights, metric: .asleepMinutes, clock: clock)
        #expect(line.count == 10)
        #expect(line[0].average == nil)
        #expect(insightsClose(line[2].average, 420))
        #expect(line[3].value == nil)
        #expect(insightsClose(line[3].average, 420))
        let seventh = try #require(line.first { $0.day == "2026-11-07" })
        #expect(seventh.count == 6)
        #expect(insightsClose(seventh.average, (410.0 + 420 + 430 + 450 + 460 + 470) / 6))
        let tenth = try #require(line.last)
        #expect(tenth.count == 6)
        #expect(insightsClose(tenth.average, 475))
    }

    @Test func periodOverPeriod() {
        // 60 nights up to 2026-12-17; the last 30 sleep 30 min longer.
        let nights = (0..<60).map { offset -> DayOutcome in
            let day = clock.day("2026-12-17", adding: -offset)
            return night(day, score: 75, asleep: offset < 30 ? 480 : 450, hrv: offset < 30 ? 55 : 50)
        }
        let change = Trends.change(nights, metric: .asleepMinutes, period: .last30Days, today: "2026-12-17", clock: clock)
        #expect(change.current.from == "2026-11-18")
        #expect(change.previous.to == "2026-11-17")
        #expect(change.previous.from == "2026-10-19")
        #expect(insightsClose(change.difference, 30))
        #expect(change.isImprovement == true)
        #expect(change.sentence == "Time asleep the last 30 days: 8 h on average, 30 min more than the 30 days before.")

        let hrv = Trends.change(nights, metric: .hrv, period: .last30Days, today: "2026-12-17", clock: clock)
        #expect(hrv.sentence == "HRV the last 30 days: 55 ms on average, 10% higher than the 30 days before.")
        let score = Trends.change(nights, metric: .sleepScore, period: .last7Days, today: "2026-12-17", clock: clock)
        #expect(score.isImprovement == nil)
        #expect(score.sentence == "Sleep score the last 7 days: 75 on average, about the same as the 7 days before.")
        #expect(Trends.changes(nights, period: .thisWeekVsLastWeek, today: "2026-12-17", clock: clock).map(\.metric)
            == [.sleepScore, .asleepMinutes, .hrv])

        let week = TrendPeriod.thisWeekVsLastWeek.ranges(today: "2026-11-22", clock: clock)
        #expect(week.current.from == "2026-11-16")
        #expect(week.previous.from == "2026-11-09")
        #expect(week.previous.to == "2026-11-15")
        let month = TrendPeriod.thisMonthVsLastMonth.ranges(today: "2026-12-17", clock: clock)
        #expect(month.current.from == "2026-12-01")
        #expect(month.previous.from == "2026-11-01")
        #expect(month.previous.to == "2026-11-30")
    }

    @Test func personalRecords() {
        let nights = [
            night("2026-11-01", score: 80, asleep: 470, hrv: 45),
            night("2026-11-02", score: 91, asleep: 510, hrv: 52),
            night("2026-11-03", score: 91, asleep: 430, hrv: 61),
            night("2026-11-04", score: 70, asleep: 540),
        ]
        let records = Dictionary(uniqueKeysWithValues: Trends.personalRecords(nights).map { ($0.kind, $0) })
        #expect(records[.longestSleep]?.wakeDay == "2026-11-04")
        #expect(insightsClose(records[.longestSleep]?.previous, 510))
        #expect(records[.longestSleep]?.text == "Longest sleep: 9 h")
        #expect(records[.bestScore]?.wakeDay == "2026-11-02")
        #expect(insightsClose(records[.highestHRV]?.value, 61))
        #expect(records[.bestRecovery] == nil)

        #expect(Trends.newRecords(nights, on: "2026-11-04", minimumHistory: 3).map(\.kind) == [.longestSleep])
        #expect(Trends.newRecords(nights, on: "2026-11-04").isEmpty)
    }

    @Test func sorting() {
        let nights = [night("2026-11-01", score: 80, asleep: 470), night("2026-11-02", asleep: 500),
                      night("2026-11-03", score: 91, asleep: 430), night("2026-11-04", score: 80)]
        #expect(Trends.sorted(nights, by: .newest).map(\.wakeDay) == ["2026-11-04", "2026-11-03", "2026-11-02", "2026-11-01"])
        #expect(Trends.sorted(nights, by: .bestScore).map(\.wakeDay) == ["2026-11-03", "2026-11-04", "2026-11-01", "2026-11-02"])
        #expect(Trends.sorted(nights, by: .worstScore).map(\.wakeDay) == ["2026-11-04", "2026-11-01", "2026-11-03", "2026-11-02"])
        #expect(Trends.sorted(nights, by: .longest).map(\.wakeDay) == ["2026-11-02", "2026-11-01", "2026-11-03", "2026-11-04"])
        #expect(TrendSort.presets.map(\.title) == ["Newest first", "Oldest first", "Highest score", "Lowest score",
                                                   "Longest sleep", "Shortest sleep"])
    }
}
