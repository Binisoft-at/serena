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
            #/^An Tagen mit Alkohol schläfst du (3[3-9]|4[0-7]) min kürzer und deine HRV ist (1[6-9]|2[0-4]) % niedriger \(18 gegen 72 Nächte\)\.$/#))

        #expect(alcohol.effects.contains { $0.metric == .sleepingHR && $0.difference > 0 && !$0.isImprovement })

        let daylight = try #require(insights.first { $0.factor.id == "quantity.daylightMinutes.atLeast.30" })
        #expect(daylight.isHelpful)
        #expect(daylight.lead?.metric == .sleepScore)
        #expect(abs((daylight.lead?.difference ?? 0) - 6) < 2.5)
        #expect(daylight.sentence.hasPrefix("An Tagen mit mindestens 30 min Tageslicht ist dein Schlafwert "))
        #expect(daylight.effect(on: .sleepScore) == daylight.lead)
        #expect(alcohol.effect(on: .asleepMinutes)?.id == "asleepMinutes")
        #expect(alcohol.effect(on: .energy) == nil)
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
        #expect(effect.phrase.hasPrefix("ist dein Schlafwert "))
        #expect(effect.phrase.hasSuffix(" Punkte höher"))
    }

    @Test func factorWordingAndUnknownDays() {
        #expect(InsightFactor.above(.caffeineMg, 100).title == "Mehr als 100 mg Koffein")
        #expect(InsightFactor.above(.steps, 10_000).phrase == "An Tagen mit mehr als 10.000 Schritten")
        #expect(InsightFactor.above(.steps, 10_000).title == "Mehr als 10.000 Schritte")
        #expect(InsightFactor.above(.steps, 10_000).id == "quantity.steps.above.10000")
        #expect(InsightFactor.atLeast(.daylightMinutes, 30).label == "mindestens 30 min Tageslicht")
        #expect(InsightFactor.above(.activeEnergyKcal, 500).label == "mehr als 500 kcal aktiver Energie")
        #expect(InsightFactor.above(.activeEnergyKcal, 500).title == "Mehr als 500 kcal aktive Energie")
        #expect(InsightFactor.above(.alcoholDrinks, 1.5).phrase == "An Tagen mit mehr als 1,5 Getränken")
        #expect(InsightFactor.above(.alcoholDrinks, 1.5).id == "quantity.alcoholDrinks.above.1.5")
        #expect(InsightFactor.atLeast(.alcoholDrinks, 1).title == "Mindestens 1 Getränk")
        #expect(InsightFactor.flag(.lateWorkout).phrase == "Nach spätem Training")
        #expect(InsightFactor.flag(.lateCaffeine).title == "Koffein am Nachmittag")
        #expect(InsightFactor.tag("stress").phrase == "In Nächten mit „\(NightTag.title(of: "stress"))“")
        #expect(InsightFactor.tag("custom:Sauna").label == "„Sauna“")
        #expect(InsightFactor.tag("custom:Sauna").phrase == "In Nächten mit „Sauna“")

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

    @Test func germanSentencesKeepTheirWordOrder() {
        func effect(_ metric: OutcomeMetric, _ difference: Double, relative: Double? = nil, with: Double = 0,
                    without: Double = 0) -> InsightEffect {
            InsightEffect(metric: metric, withMean: with, withoutMean: without, withCount: 8, withoutCount: 21,
                          difference: difference, relativeDifference: relative, effectSize: 1, pValue: 0.01, qValue: 0.01,
                          confidence: .moderate, isImprovement: false, importance: 1)
        }
        func sentence(_ factor: InsightFactor, _ effects: [InsightEffect]) -> String {
            FactorInsight(factor: factor, effects: effects, importance: 1).sentence
        }
        // Same subject twice: the second "du" is left out.
        #expect(sentence(.flag(.alcohol), [effect(.asleepMinutes, -34), effect(.latency, 9)])
            == "An Tagen mit Alkohol schläfst du 34 min kürzer und brauchst 9 min länger zum Einschlafen (8 gegen 21 Nächte).")
        // A new subject after "und" takes normal word order.
        #expect(sentence(.flag(.lateWorkout), [effect(.hrv, -6, relative: -0.12), effect(.asleepMinutes, -65)])
            == "Nach spätem Training ist deine HRV 12 % niedriger und du schläfst 1 h 5 min kürzer (8 gegen 21 Nächte).")
        #expect(sentence(.tag("custom:Sauna"), [effect(.sleepScore, 6), effect(.recovery, 1)])
            == "In Nächten mit „Sauna“ ist dein Schlafwert 6 Punkte höher und dein Erholungswert ist 1 Punkt höher (8 gegen 21 Nächte).")
        #expect(sentence(.above(.steps, 10_000), [effect(.latency, -9)])
            == "An Tagen mit mehr als 10.000 Schritten schläfst du 9 min schneller ein (8 gegen 21 Nächte).")
        #expect(sentence(.flag(.meditation), [effect(.quality, 0.6), effect(.energy, -0.4)])
            == "An Tagen mit Meditation bewertest du deinen Schlaf 0,6 Punkte besser und deine Energie am Morgen ist 0,4 Punkte niedriger (8 gegen 21 Nächte).")
        #expect(sentence(.flag(.nap), [effect(.deepShare, -0.03, with: 0.12, without: 0.15), effect(.remShare, 0.02, with: 0.24, without: 0.22)])
            == "An Tagen mit Nickerchen bekommst du weniger Tiefschlaf (12 % gegen 15 %) und bekommst mehr REM-Schlaf (24 % gegen 22 %) (8 gegen 21 Nächte).")
        #expect(sentence(.flag(.lateCaffeine), [effect(.sleepingHR, 1.5), effect(.efficiency, -0.03)])
            == "An Tagen mit Koffein am Nachmittag ist dein Schlafpuls 1,5 S/min höher und deine Schlafeffizienz ist 3 Prozentpunkte niedriger (8 gegen 21 Nächte).")
        #expect(sentence(.flag(.workout), [effect(.restingHR, -2)])
            == "An Tagen mit Training ist dein Ruhepuls 2 S/min niedriger (8 gegen 21 Nächte).")
        #expect(sentence(.flag(.alcohol), []) == "")
        #expect(effect(.asleepMinutes, 20).phrase == "schläfst du 20 min länger")
        #expect(InsightConfidence.allCases.map(\.title) == ["Erster Hinweis", "Wahrscheinlich", "Klares Muster"])

        // Weekday sentences: a semicolon where the value itself has a decimal comma; latency runs short to long.
        let rating = InsightWeekdayPattern(metric: .quality, averages: [1: 3.2, 2: 3.6, 3: 3.5, 6: 4.1], counts: [:],
                                           overall: 3.6, lowest: 1, highest: 6, pValue: 0.01)
        #expect(rating.sentence == "Deine Schlafbewertung ist in Sonntagnächten am niedrigsten (3,2; 0,4 Punkte unter deinem "
            + "Durchschnitt) und in Freitagnächten am höchsten (4,1).")
        let latency = InsightWeekdayPattern(metric: .latency, averages: [1: 20, 2: 15, 3: 15, 6: 10], counts: [:],
                                            overall: 15, lowest: 6, highest: 1, pValue: 0.01)
        #expect(latency.sentence == "Deine Einschlafzeit ist in Freitagnächten am kürzesten (10 min, 5 min unter deinem "
            + "Durchschnitt) und in Sonntagnächten am längsten (20 min).")
        let flat = InsightWeekdayPattern(metric: .asleepMinutes, averages: [1: 440, 2: 445], counts: [:], overall: 442,
                                         lowest: 1, highest: 2, pValue: 0.5)
        #expect(flat.sentence == "Deine Nächte sind an allen Wochentagen etwa gleich lang.")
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
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 1) == "Sonntagnacht")
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 7) == "Samstagnacht")
        #expect(pattern.sentence.contains(
            #/^Am kürzesten schläfst du in Sonntagnächten \(6 h [34]\d min, (4[5-9]|5[0-5]) min unter deinem Durchschnitt\), am längsten in Freitagnächten \(8 h \d+ min\)\.$/#))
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
        #expect(pattern.sentence == "Deine HRV ist in Sonntagnächten am niedrigsten (50 ms, 3 % unter deinem Durchschnitt) "
            + "und in Freitagnächten am höchsten (60 ms).")

        // 50.0 … 51.2 ms: 2.4 % apart, below the 5 % that matter.
        let flat = (0..<28).map { DayOutcome(wakeDay: clock.day("2026-09-07", adding: $0), hrv: 50 + Double($0 % 7) * 0.2) }
        let calm = try #require(Insights.weekdayPattern(flat, metric: .hrv, clock: clock))
        #expect(!calm.isNoticeable)
        #expect(calm.sentence == "Deine HRV hängt kaum vom Wochentag ab.")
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
        #expect(worst.highlights == ["Alkohol"])
        #expect(extremes.best.first?.highlights == ["Mehr als 10.000 Schritte"])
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
        #expect(streaks.sentence == "Letzte Nacht hast du dein Ziel erreicht.")

        let old = Insights.streaks(outcomes, goal: goal, today: "2026-11-14", clock: clock)
        #expect(old.current == nil)
        #expect(old.sentence == "Deine längste Serie bisher: 4 Nächte in Folge.")

        let running = Insights.streaks(outcomes.filter { $0.wakeDay <= "2026-11-08" }, goal: goal, clock: clock)
        #expect(running.current?.length == 4)
        #expect(running.sentence == "Du hast dein Ziel 4 Nächte in Folge erreicht.")
        let afterRecord = InsightStreaks(current: InsightStreak(start: "2026-11-20", end: "2026-11-21", length: 2),
                                         longest: InsightStreak(start: "2026-11-05", end: "2026-11-08", length: 4),
                                         metNights: 6, nights: 9)
        #expect(afterRecord.sentence == "Du hast dein Ziel 2 Nächte in Folge erreicht. Dein Rekord liegt bei 4 Nächten.")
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
        #expect(profile.sentences.contains { $0.hasPrefix("Deine besten Nächte folgten oft auf Tage mit mindestens 30 min Tageslicht (") })
        #expect(profile.sentences.contains { $0.hasPrefix("Deine besten Nächte folgten selten auf Tage mit Alkohol (") })
        #expect(profile.sentences.contains { $0.contains(#/^Deine besten Nächte folgten selten auf Tage mit Alkohol \(\d+ % gegen \d+ % der anderen Nächte\)\.$/#) })
        #expect(profile.sentences.contains { $0.contains(#/^Vor deinen besten Nächten hattest du im Durchschnitt .*\d+ min Tageslicht.* \(sonst: .*\)\.$/#) })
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
        #expect(InsightText.number(10_000) == "10.000")
        #expect(InsightText.number(1_234_567.24, decimals: 1) == "1.234.567,2")
        #expect(InsightText.number(-1_500) == "−1.500")
        #expect(InsightText.number(3.0, decimals: 1) == "3")
        #expect(InsightText.number(0.55, decimals: 1) == "0,6")
        #expect(InsightText.number(12_345, grouped: false) == "12345")
        #expect(InsightText.plainNumber(12_345.5, decimals: 1) == "12345.5")
        #expect(InsightText.plainNumber(-0.01, decimals: 1) == "0")
        #expect(InsightText.points(1) == "1 Punkt")
        #expect(InsightText.points(0.6, decimals: 1) == "0,6 Punkte")
        #expect(InsightText.amount(.efficiency, 0.01) == "1 Prozentpunkt")
        #expect(InsightText.amount(.deepShare, 0.04) == "4 Prozentpunkte")
        #expect(InsightText.amount(.restingHR, 1.5) == "1,5 S/min")
        #expect(InsightText.list(["a", "b", "c"]) == "a, b und c")
        #expect(InsightText.percent(0.142) == "14 %")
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
        #expect(w47.title == "KW 47, 2026")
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
        #expect(months.map(\.title) == ["Dezember 2026", "November 2026"])
        #expect(Trends.grouped([night("2027-01-04", score: 70)], by: .month, clock: clock).first?.title == "Jänner 2027")
        #expect(months.first?.end == "2026-12-31")
        #expect(months.last?.end == "2026-11-30")
        #expect(months.last?.outcomes.map(\.wakeDay) == ["2026-11-23", "2026-11-18", "2026-11-16", "2026-11-30"])
        #expect(months.last?.counts[.sleepScore] == 4)

        // Nights of the week are named after their evening, Monday night first: the three nights that end
        // on a Monday are "Sonntagnacht", last.
        let weekdays = Trends.grouped(nights, by: .weekday, clock: clock)
        #expect(weekdays.map(\.title) == ["Montagnacht", "Dienstagnacht", "Sonntagnacht"])
        #expect(weekdays.map(\.id) == ["weekday-2", "weekday-3", "weekday-1"])
        #expect(weekdays.last?.nights == 3)

        let all = Trends.overall(nights, sort: .oldest)
        #expect(all.title == "Alle Nächte")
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
        #expect(change.sentence == "Schlafdauer in den letzten 30 Tagen: 8 h im Durchschnitt, 30 min mehr als in den 30 Tagen davor.")

        let hrv = Trends.change(nights, metric: .hrv, period: .last30Days, today: "2026-12-17", clock: clock)
        #expect(hrv.sentence == "HRV in den letzten 30 Tagen: 55 ms im Durchschnitt, 10 % höher als in den 30 Tagen davor.")
        let score = Trends.change(nights, metric: .sleepScore, period: .last7Days, today: "2026-12-17", clock: clock)
        #expect(score.isImprovement == nil)
        #expect(score.sentence == "Schlafwert in den letzten 7 Tagen: 75 im Durchschnitt, ähnlich wie in den 7 Tagen davor.")
        let weekly = Trends.change(nights, metric: .asleepMinutes, period: .thisWeekVsLastWeek, today: "2026-12-17", clock: clock)
        #expect(weekly.sentence == "Schlafdauer in dieser Woche: 8 h im Durchschnitt, ähnlich wie in der Vorwoche.")
        #expect(TrendPeriod.thisMonthVsLastMonth.names == ("in diesem Monat", "im Vormonat"))
        #expect(TrendPeriod.lastDays(1).names == ("heute", "gestern"))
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
        #expect(records[.longestSleep]?.text == "Längster Schlaf: 9 h")
        #expect(records[.highestHRV]?.text == "Höchste HRV: 61 ms")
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
        #expect(TrendSort.presets.map(\.title) == ["Neueste zuerst", "Älteste zuerst", "Höchster Schlafwert",
                                                   "Niedrigster Schlafwert", "Längster Schlaf", "Kürzester Schlaf"])
        #expect(TrendSort.metric(.hrv, ascending: true).title == "HRV: niedrigste zuerst")
    }
}

@Suite("Insights: broken input")
struct InsightsInputTests {
    let clock = InsightsTestData.clock

    @Test func amountsWrittenAsText() throws {
        #expect(insightsClose(DayFactors.amount("120,5"), 120.5))
        #expect(insightsClose(DayFactors.amount("120.5"), 120.5))
        #expect(insightsClose(DayFactors.amount("10,000"), 10_000))
        #expect(insightsClose(DayFactors.amount("10.000"), 10_000))
        #expect(insightsClose(DayFactors.amount("10 000"), 10_000))
        #expect(insightsClose(DayFactors.amount("1,234,567"), 1_234_567))
        #expect(insightsClose(DayFactors.amount("1,234.5"), 1_234.5))
        #expect(insightsClose(DayFactors.amount("1.234,5"), 1_234.5))
        #expect(insightsClose(DayFactors.amount("0,125"), 0.125))
        #expect(insightsClose(DayFactors.amount(" 95 "), 95))
        #expect(insightsClose(DayFactors.amount("1234.567"), 1_234.567))
        #expect(DayFactors.amount("1.2.3") == nil)
        #expect(DayFactors.amount("nan") == nil)
        #expect(DayFactors.amount("inf") == nil)
        #expect(DayFactors.amount("-5") == nil)
        #expect(DayFactors.amount("") == nil)

        let json = #"{"day":"2026-11-21","steps":"10,000","caffeineMg":-40,"alcoholDrinks":"nan","napMinutes":"1.5e1"}"#
        let factors = try JSONDecoder().decode(DayFactors.self, from: Data(json.utf8))
        #expect(insightsClose(factors.steps, 10_000))
        #expect(factors.caffeineMg == nil)
        #expect(factors.alcoholDrinks == nil)
        #expect(insightsClose(factors.napMinutes, 15))
    }

    @Test func impossibleDayValuesCountAsUnknown() {
        let day = DayFactors(day: "2026-11-21", caffeineMg: .nan, alcoholDrinks: -2, exerciseMinutes: .infinity, steps: .nan)
        #expect(day.value(.steps) == nil)
        #expect(day.value(.caffeineMg) == nil)
        #expect(!day.hadAlcohol)
        #expect(!day.workedOut)
        let pair = InsightPair(factors: day, outcome: DayOutcome(wakeDay: "2026-11-22"))
        #expect(InsightFactor.above(.steps, 10_000).applies(to: pair, context: InsightContext(clock: clock)) == nil)
        #expect(FactorQuantity.alcoholDrinks.formatted(1) == "1 Getränk")
        #expect(FactorQuantity.alcoholDrinks.formatted(1.04) == "1 Getränk")
        #expect(FactorQuantity.alcoholDrinks.formatted(1.5) == "1,5 Getränke")
        #expect(FactorQuantity.alcoholDrinks.formatted(2) == "2 Getränke")
        #expect(FactorQuantity.steps.formatted(11_200) == "11.200 Schritte")
        #expect(FactorQuantity.daylightMinutes.described(52) == "52 min Tageslicht")
    }

    @Test func hugeAndOutOfRangeOutcomeNumbersDecodeWithoutTrapping() throws {
        let json = #"{"wakeDay":"2026-11-22","bedtime":1e300,"wakeTime":-30,"quality":1e19,"energy":-1e300,"sleepScore":1e308}"#
        let outcome = try JSONDecoder().decode(DayOutcome.self, from: Data(json.utf8))
        let bedtime = try #require(outcome.bedtime)
        #expect((0..<1440).contains(bedtime))
        #expect(outcome.wakeTime == 1410)
        #expect(outcome.quality == 5)
        #expect(outcome.energy == nil)
        #expect(OutcomeMetric.sleepScore.formatted(outcome.sleepScore ?? 0) == "\(Int(1e12))")
    }

    @Test func impossibleOutcomeValuesCountAsUnknown() {
        let outcome = DayOutcome(wakeDay: "2026-11-22", sleepScore: .nan, asleepMinutes: -20, latencyMinutes: .infinity,
                                 hrv: 0, restingHR: 0, sleepingHR: -3, quality: 7, energy: 0)
        for metric in OutcomeMetric.allCases { #expect(metric.value(in: outcome) == nil) }
        #expect(OutcomeMetric.latency.value(in: DayOutcome(wakeDay: "2026-11-22", latencyMinutes: 0)) == 0)
        #expect(OutcomeMetric.asleepMinutes.formatted(.nan) == "–")
        #expect(OutcomeMetric.efficiency.formatted(.infinity) == "–")
        #expect(OutcomeMetric.asleepMinutes.formatted(1e300) == "\(Int(1e12) / 60) h \(Int(1e12) % 60) min")
        #expect(InsightText.duration(.nan) == "0 min")
        #expect(InsightText.percent(.infinity) == "0 %")
        #expect(OutcomeMetric.efficiency.formatted(0.917) == "92 %")
        #expect(OutcomeMetric.quality.formatted(3.84) == "3,8")
        #expect(InsightText.whole(-1e300) == -Int(1e12))
    }

    @Test func brokenNightsDoNotPoisonTheStatistics() throws {
        var data = InsightsTestData.history()
        for index in stride(from: 0, to: data.outcomes.count, by: 9) {
            data.outcomes[index].asleepMinutes = .nan
            data.outcomes[index].hrv = -1
            data.outcomes[index].sleepScore = .infinity
        }
        let pairs = Insights.pairs(factors: data.factors, outcomes: data.outcomes, clock: clock)
        let insights = Insights.factorInsights(pairs, context: InsightContext(clock: clock))
        let alcohol = try #require(insights.first)
        #expect(alcohol.factor.id == "flag.alcohol")
        #expect(insights.allSatisfy { $0.effects.allSatisfy { $0.difference.isFinite && $0.pValue.isFinite } })
        let asleep = try #require(alcohol.effect(on: .asleepMinutes))
        #expect(asleep.withCount + asleep.withoutCount == 80)
        #expect(Trends.averages(data.outcomes)[.asleepMinutes]?.isFinite == true)
        #expect(Trends.personalRecords(data.outcomes).allSatisfy { $0.value.isFinite })
    }

    @Test func blankTagsAndInvalidDiaryDaysAreSkipped() {
        let pair = InsightPair(factors: DayFactors(day: "2026-11-21", tags: ["", "  "]),
                               outcome: DayOutcome(wakeDay: "2026-11-22", tags: ["stress"]))
        let ids = Insights.candidateFactors([pair]).map(\.id)
        #expect(ids.filter { $0.hasPrefix("tag.") } == ["tag.stress"])

        let nights = [NightLog(wakeDay: "someday", tags: ["stress"]), NightLog(wakeDay: "2026-11-22", tags: ["noise"])]
        let filled = DayFactors.withDiaryTags([], nights: nights, clock: clock)
        #expect(filled.map(\.day) == ["2026-11-21"])
    }
}

@Suite("Insights: statistics and honesty")
struct InsightsHonestyTests {
    let clock = InsightsTestData.clock

    @Test func distributionsAndQuantiles() {
        #expect(abs(InsightMath.tQuantile(0.975, df: 10) - 2.228) < 0.001)
        #expect(abs(InsightMath.tQuantile(0.975, df: 1_000_000) - 1.960) < 0.001)
        #expect(abs(InsightMath.tQuantile(0.975, df: 1) - 12.706) < 0.01)
        #expect(abs(InsightMath.fUpperTail(4.103, 2, 10) - 0.05) < 0.0005)
        #expect(abs(InsightMath.fUpperTail(3.098, 3, 20) - 0.05) < 0.0005)
        #expect(insightsClose(InsightMath.fUpperTail(0, 3, 20), 1))
        #expect(insightsClose(InsightMath.anova([[1, 2, 3], [1, 2, 3]]), 1))
        #expect(insightsClose(InsightMath.anova([[1, 1], [2, 2]]), 0))
        #expect(InsightMath.anova([[1, 2, 3]]) == nil)
        // NaN never reads as "significant".
        #expect(insightsClose(InsightMath.twoSidedP(t: .nan, df: 10), 1))
        #expect(insightsClose(InsightMath.twoSidedP(t: 3, df: .nan), 1))
        #expect(InsightMath.welch([1, .nan, 3], [1, 2, 3]) == nil)
        #expect(insightsClose(InsightMath.twoSidedP(t: 2, df: .infinity), InsightMath.twoSidedP(t: 2, df: 1e7)))
    }

    @Test func effectsCarryAConfidenceInterval() throws {
        let pairs = InsightsTestData.pairs()
        let context = InsightContext(clock: clock)
        let asleep = try #require(Insights.compare(pairs, factor: .flag(.alcohol), metric: .asleepMinutes, context: context))
        let interval = try #require(asleep.differenceInterval)
        #expect(interval.contains(asleep.difference))
        #expect(interval.upperBound < 0)
        #expect(interval.upperBound - interval.lowerBound < 30)

        let hrv = try #require(Insights.compare(pairs, factor: .flag(.alcohol), metric: .hrv, context: context))
        let hrvInterval = try #require(hrv.differenceInterval)
        #expect(hrvInterval.contains(hrv.difference))
        let relative = (hrvInterval.lowerBound / hrv.withoutMean)...(hrvInterval.upperBound / hrv.withoutMean)
        #expect(relative.contains(try #require(hrv.relativeDifference)))

        // An exact non-effect: the interval holds 0.
        let steps = try #require(Insights.compare(pairs, factor: .above(.steps, 10_000), metric: .asleepMinutes, context: context))
        #expect(insightsClose(steps.difference, 0, tolerance: 1e-6))
        #expect(steps.differenceInterval?.contains(0) == true)
    }

    @Test func weekdayPatternNeedsMoreThanChance() throws {
        // Two nights per weekday, the weekday means 40 min apart – but each weekday's two nights are up to
        // 100 min apart themselves, so the "pattern" is noise.
        let asleep: [[Double]] = [[380, 480], [500, 440], [400, 500], [430, 470], [520, 420], [390, 470], [450, 450]]
        let outcomes = (0..<14).map { offset in
            DayOutcome(wakeDay: clock.day("2026-09-07", adding: offset), asleepMinutes: asleep[offset % 7][offset / 7])
        }
        let pattern = try #require(Insights.weekdayPattern(outcomes, clock: clock))
        #expect(pattern.isLargeEnough)
        #expect(try #require(pattern.pValue) > 0.5)
        #expect(!pattern.isNoticeable)
        #expect(pattern.sentence == "Dein Schlaf zeigt noch kein klares Wochenmuster.")
        let hrv = InsightWeekdayPattern(metric: .hrv, averages: [1: 40, 2: 60, 3: 50, 4: 50], counts: [:], overall: 50,
                                        lowest: 1, highest: 2, pValue: 0.3)
        #expect(hrv.sentence == "Deine HRV zeigt noch kein klares Wochenmuster.")
        // Without a test result only the size counts.
        #expect(InsightWeekdayPattern(metric: .hrv, averages: [1: 40, 2: 60], counts: [:], overall: 50, lowest: 1,
                                      highest: 2).isNoticeable)
    }

    @Test func goalStreaksUseExactlyTheHabitRule() {
        let settings = { (goal: Int) -> SerenaSettings in
            var settings = SerenaSettings()
            settings.sleepGoalMinutes = goal
            return settings
        }
        let start = ExchangeDate.parse("2026-11-21T23:00:00+01:00")!
        for goal in [420, 450, 465, 470, 480, 500] {
            let plan = settings(goal).plan(wakeDay: "2026-11-22", clock: clock)
            for asleep in (goal - 8)...(goal + 4) {
                let night = NightLog(wakeDay: "2026-11-22", asleepAt: start, wokeAt: start.addingTimeInterval(Double(asleep) * 60))
                let habit = HabitCatalog.automaticMet(.sleepGoal, night: night, plan: plan, settings: settings(goal),
                                                      clock: clock) != nil
                let insight = InsightGoal.sleepGoal(settings(goal)).isMet(by: DayOutcome(wakeDay: "2026-11-22",
                                                                                         asleepMinutes: Double(asleep)))
                #expect(habit == insight, "goal \(goal) min, asleep \(asleep) min")
            }
        }
        // A 7 h 45 min goal is 7.8 h: 7 h 42 min is not enough (it would be with "goal − 3 min").
        #expect(!InsightGoal.sleepMinutes(465).isMet(by: DayOutcome(wakeDay: "2026-11-22", asleepMinutes: 462)))
        #expect(InsightGoal.sleepMinutes(480).isMet(by: DayOutcome(wakeDay: "2026-11-22", asleepMinutes: 477)))
        #expect(!InsightGoal.sleepMinutes(480).isMet(by: DayOutcome(wakeDay: "2026-11-22", asleepMinutes: .nan)))
    }

    @Test func tiesAtTheEdgeOfTheBestQuarterStayTogether() throws {
        #expect(Insights.bestGroupSize([90, 88, 85, 85, 85, 80, 75, 70, 65, 60, 55, 50]) == 5)
        #expect(Insights.bestGroupSize([5, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 3, 2, 2]) == 3)
        #expect(Insights.bestGroupSize([5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 3, 2, 2]) == 4)
        #expect(Insights.bestGroupSize(Array(stride(from: 100.0, to: 60, by: -2))) == 5)
        #expect(Insights.bestGroupSize([3, 2]) == 2)

        // Rated nights: three 5s, then many 4s. The best nights are the 5s – not the newest 4s.
        let ratings = [4, 5, 4, 4, 3, 4, 5, 4, 2, 4, 4, 5, 4, 3, 4, 2]
        let outcomes = ratings.enumerated().map { DayOutcome(wakeDay: clock.day("2026-10-01", adding: $0.offset), quality: $0.element) }
        let pairs = Insights.pairs(factors: [], outcomes: outcomes, clock: clock)
        let profile = try #require(Insights.bestNightsInCommon(pairs, context: InsightContext(clock: clock)))
        #expect(profile.metric == .quality)
        #expect(Set(profile.nights) == Set(outcomes.filter { $0.quality == 5 }.map(\.wakeDay)))
    }

    @Test func lockedFactorsShowTheirProgress() throws {
        let data = InsightsTestData.history()
        let context = InsightContext(clock: clock)
        let early = Insights.report(factors: Array(data.factors.prefix(10)), outcomes: Array(data.outcomes.prefix(10)),
                                    context: context)
        let alcohol = try #require(early.locked.first { $0.factor.id == "flag.alcohol" })
        #expect(alcohol.withCount == 2)
        #expect(alcohol.withoutCount == 8)
        #expect(!alcohol.isUnlocked)
        #expect(alcohol.text == "Braucht noch 3 Nächte mit.")
        #expect(insightsClose(alcohol.fraction, 0.7))
        // Factors never seen aren't listed; the list runs from most to fewest nights with the factor.
        #expect(!early.locked.contains { $0.factor.id == "flag.lateWorkout" })
        #expect(early.locked.map(\.withCount) == early.locked.map(\.withCount).sorted(by: >))

        let full = Insights.report(factors: data.factors, outcomes: data.outcomes, context: context)
        #expect(full.locked.isEmpty)
        let progress = Insights.progress(InsightsTestData.pairs(), factors: [.flag(.alcohol)], context: context)
        #expect(progress.map(\.withCount) == [18])
        #expect(progress.first?.text == "Bereit zum Vergleich.")

        let stress = InsightFactor.tag("stress")
        #expect(InsightFactorProgress(factor: stress, withCount: 3, withoutCount: 4, minimumNights: 5).text
            == "Braucht noch 2 Nächte mit und 1 ohne.")
        #expect(InsightFactorProgress(factor: stress, withCount: 9, withoutCount: 4, minimumNights: 5).text
            == "Braucht noch 1 Nacht ohne.")
        #expect(InsightFactorProgress(factor: stress, withCount: 4, withoutCount: 9, minimumNights: 5).text
            == "Braucht noch 1 Nacht mit.")
    }
}

@Suite("Insights: trend edge cases")
struct InsightsTrendEdgeTests {
    let clock = InsightsTestData.clock

    @Test func emptySetsAreNoCondition() throws {
        let nights = [DayOutcome(wakeDay: "2026-11-20", source: "serena"), DayOutcome(wakeDay: "2026-11-21")]
        #expect(TrendFilter(weekdays: []).apply(nights, clock: clock).count == 2)
        #expect(TrendFilter(sources: []).apply(nights, clock: clock).count == 2)
        #expect(TrendFilter(weekdays: [], requireAllTags: true, sources: []).isEmpty)
        #expect(!TrendFilter(weekdays: [5]).isEmpty)

        // A saved filter with only broken weekdays shows every night, not none.
        let broken = try JSONDecoder().decode(TrendFilter.self, from: Data(#"{"weekdays":[0,9],"sources":[]}"#.utf8))
        #expect(broken.weekdays == nil)
        #expect(broken.sources == nil)
        #expect(broken.isEmpty)
        #expect(broken.apply(nights, clock: clock).count == 2)

        let groupings = try JSONDecoder().decode([TrendGrouping].self, from: Data(#"["month","fortnight",3]"#.utf8))
        #expect(groupings == [.month, .week, .week])
        #expect(TrendGrouping.allCases.map(\.id) == ["week", "month", "weekday"])
    }

    @Test func hugeDayCountsDoNotOverflow() {
        let ranges = TrendPeriod.lastDays(Int.max).ranges(today: "2026-12-17", clock: clock)
        #expect(ranges.current.from == clock.day("2026-12-17", adding: -(Trends.maximumDays - 1)))
        #expect(ranges.previous.to == clock.day("2026-12-17", adding: -Trends.maximumDays))
        #expect(TrendPeriod.lastDays(-3).ranges(today: "2026-12-17", clock: clock).current.from == "2026-12-17")
        #expect(TrendFilter.lastDays(Int.max, endingOn: "2026-12-17", clock: clock).from
            == clock.day("2026-12-17", adding: -(Trends.maximumDays - 1)))
        let change = Trends.change([DayOutcome(wakeDay: "2026-12-17", asleepMinutes: 420)], metric: .asleepMinutes,
                                   period: .lastDays(Int.max), today: "2026-12-17", minimumCount: 1, clock: clock)
        #expect(change.current.count == 1)
    }

    @Test func rollingAverageGuardsItsRange() {
        let nights = (1...10).map { DayOutcome(wakeDay: String(format: "2026-11-%02d", $0), asleepMinutes: 400 + 10 * Double($0)) }
        // A window longer than the history is the whole history so far.
        let all = Trends.rollingAverage(nights, metric: .asleepMinutes, window: Int.max, minimumCount: 1, clock: clock)
        #expect(all.count == 10)
        #expect(insightsClose(all.last?.average, 455))
        #expect(all.last?.count == 10)
        #expect(Trends.rollingAverage(nights, metric: .asleepMinutes, from: "garbage", clock: clock).isEmpty)
        #expect(Trends.rollingAverage(nights, metric: .asleepMinutes, from: "2026-11-09", to: "2026-11-02", clock: clock).isEmpty)
        #expect(Trends.rollingAverage(nights, metric: .asleepMinutes, from: "1900-01-01", to: "2026-11-02", clock: clock).isEmpty)
        // Nights before `from` still fill the first window.
        let late = Trends.rollingAverage(nights, metric: .asleepMinutes, from: "2026-11-08", clock: clock)
        #expect(late.first?.count == 7)
        #expect(Trends.rollingAverage([], metric: .asleepMinutes, clock: clock).isEmpty)
    }

    @Test func extremeWeekdaysAndWeeksDoNotTrap() {
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: Int.max) == InsightWeekdayPattern.nightName(wakeWeekday: Int.max % 7))
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: Int.min).hasSuffix("nacht"))
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 0) == "Samstagnacht")
        #expect(InsightWeekdayPattern.nightName(wakeWeekday: 8) == "Sonntagnacht")
        #expect(TrendWeek(year: 2026, week: Int.max).monday(clock: clock) == TrendWeek(year: 2026, week: 53).monday(clock: clock))
        #expect(TrendWeek(year: 2026, week: Int.min).monday(clock: clock) == "2025-12-29")
    }

    @Test func changesAreIdentifiable() {
        let nights = (0..<14).map { DayOutcome(wakeDay: clock.day("2026-12-17", adding: -$0), sleepScore: 70, asleepMinutes: 420) }
        let changes = Trends.changes(nights, period: .last7Days, today: "2026-12-17", clock: clock)
        #expect(changes.map(\.id) == ["sleepScore", "asleepMinutes"])
        #expect(OutcomeMetric.hrv.id == "hrv")
        #expect(FactorFlag.alcohol.id == "alcohol")
        #expect(FactorQuantity.steps.id == "steps")
    }
}
