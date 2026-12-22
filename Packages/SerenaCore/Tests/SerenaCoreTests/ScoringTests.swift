import Foundation
import Testing
@testable import SerenaCore

/// Shared made-up data for the scoring tests.
enum ScoringFixture {
    static let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    static let wakeDay = "2026-11-22"
    static let morning = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!

    /// A moment `minutes` from 06:50 on the wake day (negative = the evening before).
    static func at(_ minutes: Double) -> Date { morning.addingTimeInterval(minutes * 60) }

    /// Segments from (stage, minutes) pieces starting at `start`.
    static func segments(from start: Date, _ pieces: [(SleepStage, Double)]) -> [StageSegment] {
        var cursor = start
        return pieces.map { stage, minutes in
            let end = cursor.addingTimeInterval(minutes * 60)
            defer { cursor = end }
            return StageSegment(start: cursor, end: end, stage: stage)
        }
    }

    /// Asleep 23:05 → 06:50 with one 5-minute wake-up; in bed from 22:50. Deep 80, REM 110, core 270 min.
    static func stagedPieces() -> [(SleepStage, Double)] {
        [(.core, 90), (.deep, 60), (.core, 60), (.rem, 40), (.awake, 5), (.core, 90), (.deep, 20), (.rem, 50),
         (.core, 20), (.rem, 20), (.core, 10)]
    }

    static func stagedNight() -> NightMetrics? {
        NightMetrics(segments: segments(from: at(-465), stagedPieces()), inBedStart: at(-480))
    }

    /// The same night without stages (a phone or an app that only knows "asleep").
    static func unstagedNight() -> NightMetrics? {
        let pieces = stagedPieces().map { ($0.0 == .awake ? SleepStage.awake : .asleep, $0.1) }
        return NightMetrics(segments: segments(from: at(-465), pieces), inBedStart: at(-480))
    }

    /// Plain asleep night of `minutes` ending at 06:50, no in-bed data (latency unknown).
    static func plainNight(minutes: Double) -> NightMetrics? {
        NightMetrics(segments: segments(from: at(-minutes), [(.asleep, minutes)]))
    }

    static func day(_ offset: Int) -> String { clock.day(wakeDay, adding: offset) }
}

@Suite("Personal baselines")
struct ScoringBaselineTests {
    @Test func windowExcludesTodayAndOldDays() throws {
        var values: [String: Double] = [:]
        for k in 1...6 { values[ScoringFixture.day(-k)] = Double(50 + k) }  // 51…56
        values[ScoringFixture.wakeDay] = 500  // today: never part of its own baseline
        values[ScoringFixture.day(-40)] = 500  // outside the 30-day window
        let b = try #require(Baseline.compute(values, before: ScoringFixture.wakeDay))
        #expect(b.count == 6)
        #expect(abs(b.mean - 53.5) < 1e-9)
        #expect(abs(b.standardDeviation - 1.8708286933869707) < 1e-9)
        #expect(b.isCalibrated)
        #expect(!b.isFullyCalibrated)
        let z = try #require(b.zScore(57.2416573867739413))
        #expect(abs(z - 2) < 1e-6)
        let range = b.normalRange(.oneSD)
        #expect(abs(range.lowerBound - 51.629171306613) < 1e-6)
        #expect(b.position(of: 53.5) == .within)
        #expect(b.position(of: 55, range: .smallestWorthwhileChange) == .above)
        #expect(b.position(of: 55, range: .oneSD) == .within)
        #expect(b.position(of: 50) == .below)
    }

    @Test func sameDayValuesAreAveragedAndJunkSkipped() throws {
        let samples = [
            BaselineSample(day: ScoringFixture.day(-1), value: 40),
            BaselineSample(day: ScoringFixture.day(-1), value: 60),
            BaselineSample(day: ScoringFixture.day(-2), value: 50),
            BaselineSample(day: "yesterday", value: 999),
            BaselineSample(day: ScoringFixture.day(-3), value: .nan),
        ]
        let b = try #require(Baseline.compute(samples, before: ScoringFixture.wakeDay))
        #expect(b.count == 2)
        #expect(b.mean == 50)
        #expect(b.standardDeviation == 0)
        #expect(b.zScore(55) == nil)
        #expect(b.zScore(55, minimumSD: 5) == 1)
        #expect(Baseline.compute([BaselineSample](), before: ScoringFixture.wakeDay) == nil)
    }

    @Test func logTransformForHRV() throws {
        let values = [30.0, 45, 60, 40, 50, 35, 55]
        let samples = values.enumerated().map { BaselineSample(day: ScoringFixture.day(-($0.offset + 1)), value: $0.element) }
            + [BaselineSample(day: ScoringFixture.day(-9), value: 0)]  // can't take ln: skipped
        let b = try #require(Baseline.compute(samples, before: ScoringFixture.wakeDay, transform: .log))
        #expect(b.count == 7)
        let geometric = exp(values.map { log($0) }.reduce(0, +) / Double(values.count))
        #expect(abs(b.typical - geometric) < 1e-9)
        #expect(b.typical < values.reduce(0, +) / Double(values.count))
        let cv = try #require(b.coefficientOfVariation)
        #expect(cv > 0.15 && cv < 0.35)
        let range = b.normalRange()
        #expect(range.lowerBound < b.typical && b.typical < range.upperBound)
        // Asymmetric on the original scale, symmetric on the log scale.
        #expect(abs(log(range.upperBound) + log(range.lowerBound) - 2 * b.mean) < 1e-9)
        let high = try #require(b.zScore(70))
        let low = try #require(b.zScore(30))
        #expect(high > 0 && low < 0)
    }

    @Test func confidenceRampsFromFiveToFourteenDays() {
        func baseline(_ n: Int) -> Baseline { Baseline(count: n, mean: 50, standardDeviation: 5) }
        #expect(baseline(4).confidence == 0)
        #expect(baseline(5).confidence == 0.5)
        #expect(baseline(14).confidence == 1)
        #expect(baseline(30).confidence == 1)
        #expect(baseline(9).confidence > 0.5 && baseline(9).confidence < 1)
        #expect(baseline(10).coefficientOfVariation == 0.1)
        #expect(baseline(1).coefficientOfVariation == nil)
    }
}

@Suite("Sleep Score")
struct ScoringSleepScoreTests {
    let clock = ScoringFixture.clock

    @Test func goodStagedNightIsExcellentWithFiveContributors() throws {
        let m = try #require(ScoringFixture.stagedNight())
        #expect(m.asleepMinutes == 460)
        #expect(m.latencyMinutes == 15)
        #expect(SleepScore.midpointMinutes(m, clock: clock) == 177)

        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: 180, targetBedtime: 22 * 60 + 45,
                                       clock: clock)
        #expect(score.contributors.map(\.id) == ["duration", "continuity", "timing", "depth", "latency"])
        #expect(abs(score.contributors.map(\.weight).reduce(0, +) - 1) < 1e-9)
        #expect(score.contributor(.duration)?.weight == 0.4)
        #expect(score.contributor(.duration)?.score == 94)
        #expect(score.contributor(.continuity)?.score == 100)
        #expect(score.contributor(.depth)?.score == 100)
        #expect(score.contributor(.latency)?.score == 100)
        #expect(score.score >= 95)
        #expect(score.label == .excellent)
        #expect(score.hasStages)
        #expect(score.contributor(.duration)?.valueText == "7 h 40 min von 8 h")
        #expect(score.contributor(.duration)?.title == "Schlafdauer")
        #expect(score.contributor(.depth)?.valueText == "Tiefschlaf 17 % · REM-Schlaf 24 %")
        #expect(score.contributor(.timing)?.valueText == "Schlafmitte 02:57 · sonst 03:00 · Ins Bett 22:50 · Ziel 22:45")
        #expect(score.contributor(.continuity)?.valueText == "96 % Schlafeffizienz · 1 Wachphase · 5 min wach")
        #expect(score.contributor(.latency)?.explanation
            == "Du bist in 15 min eingeschlafen, genau im idealen Bereich von 5 bis 20 Minuten.")
        #expect(score.contributor(.depth)?.explanation == "Tiefschlaf und REM-Schlaf lagen beide im gesunden Bereich.")
        #expect(score.weakest?.id == "duration")
        #expect(score.summary == "Ausgezeichnet: 7 h 40 min geschlafen.")

        // Fifty minutes past a 22:00 target: the bedtime part explains the timing.
        let late = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: 180, targetBedtime: 22 * 60,
                                      clock: clock)
        #expect(late.contributor(.timing)?.explanation == "Du bist 50 min nach deiner Ziel-Schlafenszeit ins Bett gegangen.")
        #expect(try #require(late.contributor(.timing)?.score) < 100)
        for c in score.contributors {
            #expect(!c.explanation.isEmpty)
            #expect(!c.valueText.isEmpty)
        }
    }

    @Test func withoutStagesDepthIsLeftOutAndReweighted() throws {
        let m = try #require(ScoringFixture.unstagedNight())
        #expect(!m.hasStages)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: 180, clock: clock)
        #expect(score.contributor(.depth) == nil)
        #expect(score.contributors.count == 4)
        let weight = try #require(score.contributor(.duration)?.weight)
        #expect(abs(weight - 40.0 / 90) < 1e-9)
        #expect(abs(score.contributors.map(\.weight).reduce(0, +) - 1) < 1e-9)
        #expect(!score.hasStages)
    }

    @Test func unknownBedtimeAndNoHistoryLeaveOutLatencyAndTiming() throws {
        let m = try #require(ScoringFixture.plainNight(minutes: 420))
        #expect(m.latencyMinutes == nil)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: nil, clock: clock)
        #expect(score.contributors.map(\.id) == ["duration", "continuity"])
        let expected = (40 * SleepScore.durationScore(asleep: 420, need: 480) + 25 * 100) / 65
        #expect(score.score == Int(expected.rounded()))
    }

    @Test func moreSleepScoresHigherUpToTheNeed() throws {
        let minutes: [Double] = [240, 300, 360, 420, 470]
        let durations = minutes.map { SleepScore.durationScore(asleep: $0, need: 480) }
        for (a, b) in zip(durations, durations.dropFirst()) { #expect(a < b) }
        #expect(SleepScore.durationScore(asleep: 480, need: 480) == 100)
        #expect(SleepScore.durationScore(asleep: 600, need: 480) == 100)
        #expect(SleepScore.durationScore(asleep: 720, need: 480) == 80)
        #expect(SleepScore.durationScore(asleep: 900, need: 480) == 70)
        #expect(SleepScore.durationScore(asleep: 360, need: 480) == 62.5)

        let scores = try minutes.map { m -> Int in
            let night = try #require(ScoringFixture.plainNight(minutes: m))
            return SleepScore.compute(metrics: night, needMinutes: 480, regularMidpoint: nil, clock: clock).score
        }
        for (a, b) in zip(scores, scores.dropFirst()) { #expect(a < b) }
    }

    @Test func shortBrokenLateNightIsPoor() throws {
        // In bed 01:00, asleep 01:40 → 06:50 with four long wake-ups.
        let start = ScoringFixture.at(-310)
        let pieces: [(SleepStage, Double)] = [(.asleep, 50), (.awake, 15), (.asleep, 50), (.awake, 20), (.asleep, 40),
                                              (.awake, 15), (.asleep, 60), (.awake, 10), (.asleep, 50)]
        let m = try #require(NightMetrics(segments: ScoringFixture.segments(from: start, pieces),
                                          inBedStart: ScoringFixture.at(-350)))
        #expect(m.awakenings == 4)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: 0, targetBedtime: 23 * 60,
                                       clock: clock)
        #expect(score.label == .poor)
        #expect(score.contributor(.latency)?.score == 63)
        #expect(try #require(score.contributor(.timing)?.score) < 50)
        #expect(score.contributor(.timing)?.explanation.contains("4 h 15 min später als sonst") == true)
        #expect(score.contributor(.continuity)?.explanation.isEmpty == false)
        #expect(score.contributor(.continuity)?.valueText.contains("4 Wachphasen") == true)
        #expect(score.contributor(.latency)?.explanation
            == "Du hast 40 min zum Einschlafen gebraucht; eine Abendroutine und eine feste Schlafenszeit helfen.")
        #expect(score.summary == "Schwach: 4 h 10 min geschlafen; die meisten Punkte hat die Schlafdauer gekostet.")
    }

    @Test func subScoreCurves() {
        #expect(SleepScore.latencyScore(0) == 70)
        #expect(SleepScore.latencyScore(2) < 100)
        #expect(SleepScore.latencyScore(5) == 100)
        #expect(SleepScore.latencyScore(20) == 100)
        #expect(SleepScore.latencyScore(30) == 80)
        #expect(SleepScore.latencyScore(120) == 0)

        #expect(SleepScore.timingScore(midpointDeviation: 0, minutesLateForBed: nil) == 100)
        let hour = SleepScore.timingScore(midpointDeviation: -60, minutesLateForBed: nil) ?? 0
        #expect(abs(hour - 100 * exp(-0.5)) < 1e-9)
        #expect(SleepScore.timingScore(midpointDeviation: nil, minutesLateForBed: -90) == 100)
        #expect(SleepScore.timingScore(midpointDeviation: nil, minutesLateForBed: 15) == 100)
        #expect(SleepScore.timingScore(midpointDeviation: nil, minutesLateForBed: nil) == nil)

        #expect(SleepScore.continuityScore(efficiency: 0.96, wasoMinutes: 5, awakenings: 1) == 100)
        let worse = SleepScore.continuityScore(efficiency: 0.80, wasoMinutes: 40, awakenings: 3)
        let worst = SleepScore.continuityScore(efficiency: 0.70, wasoMinutes: 80, awakenings: 6)
        #expect(worse < 100 && worst < worse)

        #expect(SleepScore.shareScore(0.18, range: 0.13...0.23) == 100)
        #expect(abs(SleepScore.shareScore(0.065, range: 0.13...0.23) - 50) < 1e-9)
        #expect(abs(SleepScore.shareScore(0.28, range: 0.13...0.23) - 90) < 1e-9)
        #expect(SleepScore.shareScore(0.60, range: 0.13...0.23) == 70)
        #expect(SleepScore.healthyRanges(age: 70).deep == 0.05...0.15)
        #expect(SleepScore.healthyRanges(age: nil).rem == 0.20...0.25)
    }

    @Test func labels() {
        #expect(ScoreLabel(score: 100) == .excellent)
        #expect(ScoreLabel(score: 85) == .excellent)
        #expect(ScoreLabel(score: 84) == .good)
        #expect(ScoreLabel(score: 70) == .good)
        #expect(ScoreLabel(score: 69) == .fair)
        #expect(ScoreLabel(score: 55) == .fair)
        #expect(ScoreLabel(score: 54) == .poor)
        #expect(ScoreLabel.allCases.map(\.title) == ["Ausgezeichnet", "Gut", "Mittel", "Schwach"])
        #expect(SleepScore.Factor.allCases.map(\.title)
            == ["Schlafdauer", "Durchschlafen", "Schlafzeitpunkt", "Tief- & REM-Schlaf", "Einschlafzeit"])
        #expect(SleepScore.Factor.allCases.map(\.weight).reduce(0, +) == 100)
    }

    @Test func regularMidpointIsCircularAndExcludesTonight() {
        let midpoints = [
            ScoringFixture.day(-1): 23 * 60 + 50,
            ScoringFixture.day(-2): 10,
            ScoringFixture.day(-3): 0,
            ScoringFixture.wakeDay: 6 * 60,  // tonight itself
            ScoringFixture.day(-20): 6 * 60,  // too old
        ]
        #expect(SleepScore.regularMidpoint(midpoints: midpoints, before: ScoringFixture.wakeDay) == 0)
        #expect(SleepScore.regularMidpoint(midpoints: midpoints, before: ScoringFixture.day(-1)) == nil)
        #expect(SleepScore.regularMidpoint(midpoints: midpoints, before: ScoringFixture.day(-1), minimumNights: 2) == 5)
    }

    @Test func diaryNightsBecomeMetrics() throws {
        let log = NightLog(wakeDay: ScoringFixture.wakeDay, inBedAt: ScoringFixture.at(-500),
                           asleepAt: ScoringFixture.at(-480), wokeAt: ScoringFixture.at(0),
                           outOfBedAt: ScoringFixture.at(10), awakeMinutes: 20, origin: .tapped)
        let m = try #require(SleepScore.metrics(from: log))
        #expect(abs(m.asleepMinutes - 460) < 1e-6)
        #expect(abs(m.wasoMinutes - 20) < 1e-6)
        #expect(m.latencyMinutes == 20)
        #expect(m.inBedMinutes == 510)
        #expect(m.awakenings == 1)

        // Only "went to bed" known: latency stays unknown instead of looking like 0 minutes.
        let tapped = NightLog(wakeDay: ScoringFixture.wakeDay, inBedAt: ScoringFixture.at(-450), wokeAt: ScoringFixture.at(0))
        let t = try #require(SleepScore.metrics(from: tapped))
        #expect(t.latencyMinutes == nil)
        #expect(t.asleepMinutes == 450)

        // Two parts: the gap between them is awake time.
        let parts = NightLog(wakeDay: ScoringFixture.wakeDay, wokeAt: ScoringFixture.at(0), parts: [
            NightPart(start: ScoringFixture.at(-480), end: ScoringFixture.at(-240)),
            NightPart(start: ScoringFixture.at(-210), end: ScoringFixture.at(0)),
        ])
        let p = try #require(SleepScore.metrics(from: parts))
        #expect(p.asleepMinutes == 450)
        #expect(p.wasoMinutes == 30)
        #expect(SleepScore.metrics(from: NightLog(wakeDay: ScoringFixture.wakeDay)) == nil)
    }
}

@Suite("Sleep debt")
struct ScoringDebtTests {
    func totals(_ minutes: [Int: Double]) -> [SleepTotal] {
        minutes.map { SleepTotal(wakeDay: ScoringFixture.day(-$0.key), asleepMinutes: $0.value) }
    }

    @Test func weightsRunFromOneToAQuarter() {
        #expect(SleepDebt.weight(age: 0) == 1)
        #expect(SleepDebt.weight(age: 13) == 0.25)
        #expect(SleepDebt.weight(age: 14) == 0)
        #expect(SleepDebt.weight(age: 5) > SleepDebt.weight(age: 6))
    }

    @Test func steadyHourShortBuildsHighDebt() {
        let history = totals(Dictionary(uniqueKeysWithValues: (0..<14).map { ($0, 420.0) }))
        let debt = SleepDebt.compute(history, needMinutes: 480, through: ScoringFixture.wakeDay)
        // 60 min × Σ weights (14 − 0.75 · 91 / 13 = 8.75)
        #expect(abs(debt.minutes - 525) < 1e-9)
        #expect(debt.level == .high)
        #expect(debt.nightsCounted == 14)
        #expect(debt.nights.first?.wakeDay == ScoringFixture.day(-13))
        #expect(debt.text.hasPrefix("Höhere Schlafschuld (8 h 45 min):"))
        #expect(debt.text.hasSuffix("Etwas frühere Abende in den nächsten Tagen gleichen das nach und nach aus."))
    }

    @Test func enoughSleepMeansNoDebt() {
        let history = totals(Dictionary(uniqueKeysWithValues: (0..<10).map { ($0, 490.0) }))
        let debt = SleepDebt.compute(history, needMinutes: 480, through: ScoringFixture.wakeDay)
        #expect(debt.minutes == 0)
        #expect(debt.level == .low)
        #expect(debt.text.hasPrefix("Keine Schlafschuld:"))
    }

    @Test func surplusRepaysButCannotBeBankedAhead() {
        // A week of 10 h nights, then a week of 7 h nights: the old surplus doesn't cancel the recent deficit.
        var minutes: [Int: Double] = [:]
        for age in 7..<14 { minutes[age] = 600 }
        for age in 0..<7 { minutes[age] = 420 }
        let debt = SleepDebt.compute(totals(minutes), needMinutes: 480, through: ScoringFixture.wakeDay)
        let expected = (0..<7).map { 60 * SleepDebt.weight(age: $0) }.reduce(0, +)
        #expect(abs(debt.minutes - expected) < 1e-9)

        // A short night, then a long one: repaid, at most 2 h of credit, never below zero.
        let repaid = SleepDebt.compute(totals([1: 300, 0: 900]), needMinutes: 480, through: ScoringFixture.wakeDay)
        #expect(abs(repaid.minutes - (180 * SleepDebt.weight(age: 1) - 120)) < 1e-9)
        let cleared = SleepDebt.compute(totals([1: 450, 0: 900]), needMinutes: 480, through: ScoringFixture.wakeDay)
        #expect(cleared.minutes == 0)
        #expect(cleared.nights.last?.balanceMinutes == 420)
    }

    @Test func nightsWithoutDataAreSkipped() {
        let debt = SleepDebt.compute(totals([0: 400, 3: 400, 9: 400, 20: 100]), needMinutes: 480,
                                     through: ScoringFixture.wakeDay)
        #expect(debt.nightsCounted == 3)
        let expected = 80 * (SleepDebt.weight(age: 0) + SleepDebt.weight(age: 3) + SleepDebt.weight(age: 9))
        #expect(abs(debt.minutes - expected) < 1e-9)
        #expect(debt.level == .moderate)

        let empty = SleepDebt.compute([], needMinutes: 480, through: ScoringFixture.wakeDay)
        #expect(!empty.hasData)
        #expect(empty.minutes == 0)
        #expect(empty.text.hasPrefix("Noch keine Nächte:"))
    }

    @Test func napsCountWithTheFollowingNight() {
        var settings = SerenaSettings()
        settings.workdays = [1, 2, 3, 4, 5]
        let naps = [Nap(day: ScoringFixture.day(-1), start: ScoringFixture.at(-17 * 60), end: ScoringFixture.at(-16.5 * 60),
                        asleepMinutes: 30, source: "watch")]
        let list = SleepTotal.totals(asleepMinutes: [ScoringFixture.wakeDay: 420, ScoringFixture.day(-1): 430],
                                     naps: naps, settings: settings, clock: ScoringFixture.clock)
        #expect(list.map(\.wakeDay) == [ScoringFixture.day(-1), ScoringFixture.wakeDay])
        #expect(list.last?.napMinutes == 30)
        #expect(list.last?.totalMinutes == 450)
        // 2026-11-22 is a Sunday: free, no alarm by default → unrestricted; Saturday too, Friday not.
        #expect(list.last?.unrestricted == true)
        #expect(SleepTotal.isUnrestricted(wakeDay: ScoringFixture.day(-2), settings: settings, clock: ScoringFixture.clock) == false)
    }

    @Test func levels() {
        #expect(SleepDebt.Level(minutes: 119) == .low)
        #expect(SleepDebt.Level(minutes: 120) == .moderate)
        #expect(SleepDebt.Level(minutes: 300) == .moderate)
        #expect(SleepDebt.Level(minutes: 301) == .high)
        #expect(SleepDebt.Level.allCases.map(\.title) == ["Gering", "Mittel", "Hoch"])
        let moderate = SleepDebt(minutes: 200, level: .moderate, needMinutes: 480, nights: [
            SleepDebt.Night(wakeDay: ScoringFixture.wakeDay, sleptMinutes: 280, balanceMinutes: -200, weight: 1,
                            debtAfterMinutes: 200),
        ])
        #expect(moderate.text == "Mittlere Schlafschuld (3 h 20 min): Ein paar etwas frühere Abende gleichen das nach und nach aus.")
        var low = moderate
        low.minutes = 45
        low.level = .low
        #expect(low.text == "Etwas Schlafschuld (45 min): Ein etwas früherer Abend gleicht das aus.")
        // Calm wording: nothing to pay back or work off, no "must".
        for text in [moderate.text, low.text] {
            #expect(!text.contains("abbau") && !text.contains("zurück") && !text.contains("musst"))
        }
    }
}

@Suite("Sleep need")
struct ScoringNeedTests {
    let settings = SerenaSettings()

    @Test func withoutHistoryTheGoalIsTheNeed() {
        let need = SleepNeed.compute(wakeDay: ScoringFixture.wakeDay, settings: settings, history: [])
        #expect(need.totalMinutes == 480)
        #expect(need.parts.map(\.kind) == [.base])
        #expect(need.summary == "8 h Grundbedarf")
        #expect(!need.base.isPersonal)
        #expect(need.base.explanation == "Dein Schlafziel. Nach zwei Wochen mit Daten beginnt Serena, es an dich anzupassen.")
    }

    @Test func partsAddUpAndExplainThemselves() {
        let strain = (1...28).map { DayStrain(day: ScoringFixture.day(-1 - $0), exerciseMinutes: 30) }
            + [DayStrain(day: ScoringFixture.day(-1), exerciseMinutes: 90)]
        let need = SleepNeed.compute(wakeDay: ScoringFixture.wakeDay, settings: settings, history: [], strain: strain,
                                     debtMinutes: 175, napMinutes: 20)
        #expect(need.strainMinutes == 20)
        #expect(need.debtPaybackMinutes == 25)
        #expect(need.napMinutes == 20)
        #expect(need.totalMinutes == 505)
        #expect(need.parts.map(\.minutes) == [480, 20, 25, -20])
        #expect(need.parts.map(\.minutes).reduce(0, +) == need.totalMinutes)
        #expect(need.summary
            == "8 h Grundbedarf + 20 min für dein Training heute + 25 min zum Ausgleich der Schlafschuld − 20 min Nickerchen = 8 h 25 min")
    }

    @Test func strainIsCappedAndCanComeFromEnergy() {
        let big = [DayStrain(day: ScoringFixture.day(-1), exerciseMinutes: 300)]
        #expect(SleepNeed.strainAdjustment(for: ScoringFixture.day(-1), strain: big).minutes == 45)
        // Usual day without a baseline: 30 minutes.
        let normal = [DayStrain(day: ScoringFixture.day(-1), exerciseMinutes: 25)]
        #expect(SleepNeed.strainAdjustment(for: ScoringFixture.day(-1), strain: normal).minutes == 0)

        let energy = (2...15).map { DayStrain(day: ScoringFixture.day(-$0), activeEnergy: 500) }
            + [DayStrain(day: ScoringFixture.day(-1), activeEnergy: 750)]
        let load = SleepNeed.strainAdjustment(for: ScoringFixture.day(-1), strain: energy)
        #expect(load.minutes == 30)
        #expect(!load.fromExercise)
        let need = SleepNeed.compute(wakeDay: ScoringFixture.wakeDay, settings: settings, history: [], strain: energy)
        #expect(need.parts.last?.text == "30 min für einen aktiven Tag")
    }

    @Test func paybackAndNapLimits() {
        #expect(SleepNeed.payback(debtMinutes: 20) == 0)
        #expect(SleepNeed.payback(debtMinutes: 175) == 25)
        #expect(SleepNeed.payback(debtMinutes: 900) == 60)
        let need = SleepNeed.compute(wakeDay: ScoringFixture.wakeDay, settings: settings, history: [], napMinutes: 200)
        #expect(need.napMinutes == 90)
        #expect(need.totalMinutes == 390)
    }

    /// Four weeks: 7 h on workdays with an alarm, 9 h on free weekend mornings.
    func fourWeeks(freeMinutes: Double = 540) -> [SleepTotal] {
        (1...28).map { age in
            let day = ScoringFixture.day(-age)
            let free = SleepTotal.isUnrestricted(wakeDay: day, settings: settings, clock: ScoringFixture.clock)
            return SleepTotal(wakeDay: day, asleepMinutes: free ? freeMinutes : 420, unrestricted: free)
        }
    }

    @Test func freeNightsPersonaliseTheBase() {
        let base = SleepNeed.base(goalMinutes: 480, history: fourWeeks(), before: ScoringFixture.wakeDay)
        #expect(base.freeNights == 8)
        #expect(base.nightsOfData == 28)
        #expect(base.personalMinutes == 540)
        #expect(abs(base.personalWeight - 0.4) < 1e-9)
        #expect(base.minutes == 505)  // 480 · 0.6 + 540 · 0.4 = 504 → 505
        #expect(base.isPersonal)
        #expect(base.explanation
            == "Dein Schlafziel von 8 h, kombiniert mit dem, was du an 8 freien Tagen ohne Wecker schläfst (9 h).")

        // A very long free-night median is clamped to 10 h.
        let long = SleepNeed.base(goalMinutes: 480, history: fourWeeks(freeMinutes: 690), before: ScoringFixture.wakeDay)
        #expect(long.personalMinutes == 600)

        // Under two weeks of data: the goal alone.
        let short = SleepNeed.base(goalMinutes: 450, history: Array(fourWeeks().prefix(10)), before: ScoringFixture.wakeDay)
        #expect(short.minutes == 450)
        #expect(!short.isPersonal)
    }

    @Test func needAndDebtTogether() {
        // Monday night after four weeks of 7 h workdays: debt against the personal base, a seventh repaid.
        let tomorrow = ScoringFixture.day(1)
        let result = SleepNeed.forNight(tomorrow, settings: settings, history: fourWeeks())
        #expect(result.need.base.minutes == 505)
        #expect(result.debt.needMinutes == 505)
        #expect(result.debt.nights.last?.wakeDay == ScoringFixture.day(-1))
        #expect(result.debt.level == .high)
        #expect(result.need.debtPaybackMinutes == SleepNeed.payback(debtMinutes: result.debt.minutes))
        #expect(result.need.totalMinutes == 505 + result.need.debtPaybackMinutes)
    }

    @Test func reboundNightsAfterShortNightsDontCount() {
        // Workday nights of 5 h: every Saturday is a rebound; Sundays still count (Saturday wasn't short).
        let history = fourWeeks().map { night -> SleepTotal in
            var n = night
            if !n.unrestricted { n.asleepMinutes = 300 }
            return n
        }
        let base = SleepNeed.base(goalMinutes: 480, history: history, before: ScoringFixture.wakeDay)
        #expect(base.freeNights == 4)
        #expect(base.personalMinutes == 540)
    }
}

@Suite("Recovery")
struct ScoringRecoveryTests {
    /// Thirty nights of steady made-up vitals before the wake day.
    func history(days: Int = 30) -> [String: NightVitals] {
        var result: [String: NightVitals] = [:]
        let hrv: [Double] = [36, 45, 54, 40, 50, 42, 48]
        let hr: [Double] = [50, 58, 54, 60, 52, 56, 55]
        for age in 1...days {
            let i = age % 7
            result[ScoringFixture.day(-age)] = NightVitals(heartRate: hr[i], restingHeartRate: hr[i] + 4, hrv: hrv[i],
                                                           respiratoryRate: 14.5 + Double(i % 3) * 0.2,
                                                           wristTemperature: 34.9 + Double(i % 2) * 0.2)
        }
        return result
    }

    func tonight(hrv: Double = 45, hr: Double = 55, rr: Double = 14.7, temp: Double = 35.0) -> NightVitals {
        NightVitals(heartRate: hr, restingHeartRate: hr + 4, hrv: hrv, respiratoryRate: rr, wristTemperature: temp)
    }

    func recovery(_ vitals: NightVitals?, history: [String: NightVitals]? = nil, sleep: Int? = 82,
                  debt: Double? = 40) -> Recovery? {
        Recovery.compute(wakeDay: ScoringFixture.wakeDay, vitals: vitals, history: history ?? self.history(),
                         sleepScore: sleep, debtMinutes: debt)
    }

    @Test func fullDataGivesSixContributors() throws {
        let r = try #require(recovery(tonight()))
        #expect(r.contributors.map(\.id) == ["hrv", "heartRate", "sleep", "debt", "respiratoryRate", "temperature"])
        #expect(abs(r.contributors.map(\.weight).reduce(0, +) - 1) < 1e-9)
        #expect(r.contributor(.hrv)?.weight == 0.35)
        #expect(r.usesVitals)
        #expect(!r.isCalibrating)
        #expect(r.daysOfData == 30)
        #expect(r.calibrationText == nil)
        #expect(r.warning == nil)
        #expect(r.score >= 75 && r.score <= 90)
        #expect(r.contributor(.heartRate)?.title == "Schlafpuls")
        #expect(r.contributor(.respiratoryRate)?.valueText.contains("Atemzüge/min · sonst 14,") == true)
        #expect(r.contributor(.temperature)?.valueText.hasSuffix(" °C zum Normalwert") == true)
        #expect(r.contributor(.sleep)?.valueText == "82 · Gut")
        #expect(r.contributor(.respiratoryRate)?.score == 100)
        #expect(r.contributor(.temperature)?.score == 100)
        #expect(r.guidance == r.level.guidance)
        for c in r.contributors {
            #expect(!c.explanation.isEmpty)
            #expect(!c.valueText.isEmpty)
        }
    }

    @Test func higherHRVMeansBetterRecovery() throws {
        let scores = try [30.0, 36, 40, 45, 50].map { try #require(recovery(tonight(hrv: $0))).score }
        for (a, b) in zip(scores, scores.dropFirst()) { #expect(a < b) }
        let high = try #require(recovery(tonight(hrv: 60)))
        let low = try #require(recovery(tonight(hrv: 30)))
        #expect(high.contributor(.hrv)?.explanation.contains("über deinem Normalbereich") == true)
        #expect(low.contributor(.hrv)?.explanation.contains("unter deinem Normalbereich") == true)
        #expect(Recovery.hrvScore(z: 0) == 75)
        #expect(Recovery.hrvScore(z: 2) == 100)
        #expect(Recovery.hrvScore(z: -3) == 0)
    }

    @Test func lowerHeartRateMeansBetterRecovery() throws {
        let scores = try [50.0, 55, 60, 65].map { try #require(recovery(tonight(hr: $0))).score }
        for (a, b) in zip(scores, scores.dropFirst()) { #expect(a > b) }
        let raised = try #require(recovery(tonight(hr: 62)))
        #expect(raised.contributor(.heartRate)?.explanation.hasPrefix("Dein Schlafpuls lag 7 S/min über deinem Normalwert;") == true)
    }

    @Test func sleepOnlyWithoutVitals() throws {
        let r = try #require(recovery(nil, history: [:], sleep: 82, debt: 40))
        #expect(r.contributors.map(\.id) == ["sleep", "debt"])
        #expect(!r.usesVitals)
        #expect(!r.isCalibrating)
        #expect(r.score == Int(((25 * 82 + 10 * 100) / 35.0).rounded()))
        #expect(r.level == .ready)

        let tired = try #require(recovery(NightVitals(), history: [:], sleep: 48, debt: 420))
        #expect(tired.level == .rest)
        #expect(tired.contributor(.debt)?.explanation == "Du hast 7 h Schlafschuld; damit kann sich dein Körper nicht ganz erholen.")
        #expect(r.contributor(.debt)?.explanation == "Deine Schlafschuld ist gering (40 min).")

        #expect(recovery(nil, history: [:], sleep: nil, debt: nil) == nil)
    }

    @Test func shortHistoryIsCalibrating() throws {
        let few = try #require(recovery(tonight(), history: history(days: 3)))
        #expect(few.isCalibrating)
        #expect(few.daysOfData == 3)
        #expect(!few.usesVitals)
        #expect(few.contributors.map(\.id) == ["sleep", "debt"])
        #expect(few.calibrationText == "Serena lernt noch deine Normalwerte (3 von 14 Nächten). Herzwerte zählen ab "
            + "5 Nächten; bis dahin beruht der Erholungswert auf deinem Schlaf.")

        let some = try #require(recovery(tonight(), history: history(days: 8)))
        #expect(some.isCalibrating)
        #expect(some.usesVitals)
        // HRV counts with the baseline's confidence (8 nights: 0.5 + 0.5 · 3/9).
        let hrvWeight = try #require(some.contributor(.hrv)?.weight)
        let full = try #require(recovery(tonight()))
        #expect(hrvWeight < (full.contributor(.hrv)?.weight ?? 0))
        #expect(some.calibrationText
            == "Serena lernt noch deine Normalwerte (8 von 14 Nächten), deshalb zählen Herzwerte vorerst etwas weniger.")
    }

    @Test func feverLikeTemperatureCapsReadiness() throws {
        let fever = try #require(recovery(tonight(hrv: 50, temp: 36.2), sleep: 90, debt: 0))
        #expect(fever.score <= 49)
        #expect(fever.level == .rest)
        #expect(fever.warning?.hasPrefix("Deine Temperatur liegt deutlich über deinem Normalwert;") == true)
        #expect(fever.guidance == fever.warning)
        #expect(try #require(fever.contributor(.temperature)?.score) < 50)

        let mild = try #require(recovery(tonight(hrv: 50, rr: 16.2, temp: 35.7), sleep: 90, debt: 0))
        #expect(mild.score <= 64)
        #expect(mild.warning?.hasPrefix("Deine Temperatur und Atemfrequenz liegen deutlich über deinen Normalwerten;") == true)

        #expect(Recovery.respiratoryScore(deviation: 0.8) == 100)
        #expect(Recovery.respiratoryScore(deviation: -2) == 60)
        #expect(Recovery.temperatureScore(deviation: 0.4) == 100)
        #expect(Recovery.temperatureScore(deviation: 1.0) == 60)
        #expect(Recovery.debtScore(minutes: 30) == 100)
        #expect(Recovery.debtScore(minutes: 600) == 0)
    }

    @Test func levelsAndOtherHeartMeasures() throws {
        #expect(RecoveryLevel(score: 80) == .ready)
        #expect(RecoveryLevel(score: 79) == .good)
        #expect(RecoveryLevel(score: 65) == .good)
        #expect(RecoveryLevel(score: 64) == .easy)
        #expect(RecoveryLevel(score: 50) == .easy)
        #expect(RecoveryLevel(score: 49) == .rest)
        #expect(RecoveryLevel.allCases.map(\.title) == ["Bereit für mehr", "Startklar", "Lass es ruhig angehen", "Gönn dir Ruhe"])
        #expect(Recovery.Factor.allCases.map(\.weight).reduce(0, +) == 100)

        // Only Apple's resting heart rate tonight: it is compared with its own baseline.
        let r = try #require(recovery(NightVitals(restingHeartRate: 59), sleep: nil, debt: nil))
        #expect(r.contributors.map(\.id) == ["heartRate"])
        #expect(r.contributor(.heartRate)?.title == "Ruhepuls")
        #expect(Recovery.Factor.allCases.map(\.title) == ["Herzfrequenzvariabilität", "Ruhepuls", "Letzte Nacht",
                                                          "Schlafschuld", "Atemfrequenz", "Handgelenkstemperatur"])
    }

    @Test func germanNumberFormats() {
        #expect(ScoringFormat.percent(0.917) == "92 %")
        #expect(ScoringFormat.decimal(14.66) == "14,7")
        #expect(ScoringFormat.signed(0.34) == "+0,3")
        #expect(ScoringFormat.signed(-1.25) == "−1,3")
        #expect(ScoringFormat.signed(0.01) == "0,0")
        #expect(ScoringFormat.duration(440) == "7 h 20 min")
        #expect(ScoringFormat.plural(1, "Wachphase", "Wachphasen") == "1 Wachphase")
        #expect(ScoringFormat.plural(0, "Wachphase", "Wachphasen") == "0 Wachphasen")
        #expect(ScoringFormat.times(1) == "einmal")
        #expect(ScoringFormat.times(3) == "3-mal")
    }
}
