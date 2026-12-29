import Foundation
import Testing
@testable import SerenaCore

/// A staged night asleep from `onset` until `wake` (minutes from 06:50), in bed 15 min before: core, one
/// 5-minute wake-up, deep, REM.
private func timedNight(onset: Double, wake: Double = 0) -> NightMetrics? {
    let at = ScoringFixture.at
    let span = wake - onset
    return NightMetrics(segments: [
        StageSegment(start: at(onset), end: at(onset + span * 0.4), stage: .core),
        StageSegment(start: at(onset + span * 0.4), end: at(onset + span * 0.4 + 5), stage: .awake),
        StageSegment(start: at(onset + span * 0.4 + 5), end: at(onset + span * 0.6), stage: .deep),
        StageSegment(start: at(onset + span * 0.6), end: at(wake), stage: .rem),
    ], inBedStart: at(onset - 15))
}

@Suite("Sleep Score: timing")
struct ScoreTimingTests {
    let clock = ScoringFixture.clock

    @Test func weightsOfVersionThreePutDurationAndDepthFirst() {
        #expect(SleepScore.Factor.allCases.map(\.weight) == [40, 20, 10, 25, 5])
        #expect(SleepScore.Factor.allCases.map(\.weight).reduce(0, +) == 100)
        #expect(SleepScore.Factor.allCases.map(\.rawValue) == ["duration", "continuity", "timing", "depth", "latency"])
    }

    @Test func wakePartForgivesFifteenMinutes() throws {
        func wake(_ minutes: Int) throws -> Int {
            Int(try #require(SleepScore.timingScore(midpointDeviation: nil, wakeDeviation: minutes,
                                                    minutesLateForBed: nil)).rounded())
        }
        #expect(try wake(0) == 100)
        #expect(try wake(15) == 100)
        #expect(try wake(-15) == 100)
        #expect(try wake(30) == 97)
        #expect(try wake(60) == 75)
        #expect(try wake(-60) == 75)
        #expect(try wake(75) == 61)
        #expect(try wake(120) == 22)
    }

    @Test func partsMixAndReweight() throws {
        func gauss(_ minutes: Double) -> Double { 100 * exp(-0.5 * pow(minutes / 60, 2)) }
        // With a target bedtime: mid 40 %, wake 30 %, bed 30 %.
        let all = try #require(SleepScore.timingScore(midpointDeviation: 60, wakeDeviation: 75, minutesLateForBed: 75))
        #expect(abs(all - (0.4 * gauss(60) + 0.3 * gauss(60) + 0.3 * gauss(60))) < 1e-9)
        // Without a target bedtime: mid 55 %, wake 45 %.
        let noTarget = try #require(SleepScore.timingScore(midpointDeviation: 60, wakeDeviation: 75, minutesLateForBed: nil))
        #expect(abs(noTarget - (0.55 * gauss(60) + 0.45 * gauss(60))) < 1e-9)
        // Only what is known counts: midpoint and bedtime without a regular wake-up.
        let noWake = try #require(SleepScore.timingScore(midpointDeviation: 60, minutesLateForBed: 75))
        #expect(abs(noWake - (0.4 * gauss(60) + 0.3 * gauss(60)) / 0.7) < 1e-9)
    }

    @Test func earlierToBedNeverCostsPoints() throws {
        // An hour earlier to bed, same wake-up: the midpoint is 30 min early, but that is no penalty.
        #expect(SleepScore.timingScore(midpointDeviation: -30, wakeDeviation: 0, minutesLateForBed: -60) == 100)
        #expect(SleepScore.timingScore(midpointDeviation: -30, wakeDeviation: 10, minutesLateForBed: nil) == 100)
        // Earlier because the whole night moved (woke 40 min early too): the shift counts.
        let shifted = try #require(SleepScore.timingScore(midpointDeviation: -30, wakeDeviation: -40, minutesLateForBed: nil))
        #expect(shifted < 100)
        // Later to bed with the same wake-up still costs.
        let later = try #require(SleepScore.timingScore(midpointDeviation: 30, wakeDeviation: 0, minutesLateForBed: nil))
        #expect(later < 100)

        // Through the whole score: usual night 23:05 → 06:50 (midpoint 02:57), tonight asleep an hour earlier.
        let usual = try #require(timedNight(onset: -465))
        let early = try #require(timedNight(onset: -525))
        let regularMid = SleepScore.midpointMinutes(usual, clock: clock)
        let score = SleepScore.compute(metrics: early, needMinutes: 480, regularMidpoint: regularMid,
                                       regularWake: 410, targetBedtime: 22 * 60 + 45, clock: clock)
        let timing = try #require(score.contributor(.timing))
        #expect(timing.score == 100)
        #expect(timing.valueText == "Schlafmitte 02:27 · sonst 02:57 · Aufwachen 06:50 · sonst 06:50 · Ins Bett 21:50 · Ziel 22:45")
        #expect(timing.explanation
            == "Du bist früher eingeschlafen als sonst und zur gewohnten Zeit aufgewacht; früher schlafen kostet keine Punkte.")
    }

    @Test func aLateWakeUpIsExplained() throws {
        // Same onset, woke 1 h later than usual.
        let m = try #require(timedNight(onset: -465, wake: 60))
        let regularMid = SleepScore.midpointMinutes(try #require(timedNight(onset: -465)), clock: clock)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: regularMid, regularWake: 410,
                                       clock: clock)
        let timing = try #require(score.contributor(.timing))
        #expect(timing.valueText == "Schlafmitte 03:27 · sonst 02:57 · Aufwachen 07:50 · sonst 06:50")
        #expect(timing.explanation == "Du bist 1 h später aufgewacht als sonst; eine feste Aufwachzeit stabilisiert deinen Rhythmus.")
        // Midpoint 30 min late (88) counts 55 %, the wake-up 60 min late (75) 45 %.
        let expected = 0.55 * 100 * exp(-0.5 * pow(30.0 / 60, 2)) + 0.45 * 100 * exp(-0.5 * pow(45.0 / 60, 2))
        #expect(timing.score == Int(expected.rounded()))
    }

    @Test func regularClockTimeIsTheCircularMeanOfEarlierDays() {
        let wakes = [ScoringFixture.day(-1): 410, ScoringFixture.day(-2): 400, ScoringFixture.day(-3): 420,
                     ScoringFixture.wakeDay: 600]
        #expect(SleepScore.regularClockTime(wakes, before: ScoringFixture.wakeDay) == 410)
        #expect(SleepScore.regularClockTime(wakes, before: ScoringFixture.day(-1)) == nil)
    }

    @Test func analysisJudgesTheWakeUpAgainstTheUsualOne() throws {
        let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)
        // Asleep from 23:20 every evening; the last night ends two hours later than the others.
        func night(_ day: String, wake: Int) -> HealthNight {
            let start = clock.date(day: day, minutes: -40)!
            let end = clock.date(day: day, minutes: wake)!
            return HealthNight(wakeDay: day, source: watch, segments: [
                StageSegment(start: start, end: start.addingTimeInterval(4 * 3600), stage: .core),
                StageSegment(start: start.addingTimeInterval(4 * 3600), end: start.addingTimeInterval(4 * 3600 + 300), stage: .awake),
                StageSegment(start: start.addingTimeInterval(4 * 3600 + 300), end: end, stage: .rem),
            ])
        }
        let days = (0..<6).map { clock.day("2026-11-16", adding: $0) }
        var nights = days.map { night($0, wake: 6 * 60 + 50) }
        nights.append(night("2026-11-22", wake: 8 * 60 + 50))
        let now = clock.date(day: "2026-11-22", minutes: 10 * 60)!
        let analysis = DayAnalysis.run(AnalysisInput(nights: nights, clock: clock, now: now))
        let timing = try #require(analysis.nights["2026-11-22"]?.score?.contributor(.timing))
        #expect(timing.valueText.contains("Aufwachen 08:50 · sonst 06:50"))
        #expect(timing.explanation.hasPrefix("Du bist 2 h später aufgewacht als sonst"))
    }
}

@Suite("Sleep Score: wake-ups not measured")
struct ScoreUnmeasuredWakeUpsTests {
    let clock = ScoringFixture.clock

    /// One unbroken asleep block 23:10 → 06:55 with in-bed 22:50 → 07:05, as some apps write it.
    func singleBlock() -> NightMetrics? {
        NightMetrics(segments: [StageSegment(start: ScoringFixture.at(-460), end: ScoringFixture.at(5), stage: .asleep)],
                     inBedStart: ScoringFixture.at(-480), inBedEnd: ScoringFixture.at(15))
    }

    @Test func whatCountsAsMeasured() throws {
        #expect(try #require(singleBlock()).interruptionsMeasured == false)
        #expect(try #require(ScoringFixture.plainNight(minutes: 420)).interruptionsMeasured == false)
        #expect(try #require(ScoringFixture.stagedNight()).interruptionsMeasured)
        #expect(try #require(ScoringFixture.unstagedNight()).interruptionsMeasured)
        // Two blocks with a gap, no awake samples: the gap is a measured wake-up.
        let split = try #require(NightMetrics(segments: [
            StageSegment(start: ScoringFixture.at(-400), end: ScoringFixture.at(-200), stage: .asleep),
            StageSegment(start: ScoringFixture.at(-180), end: ScoringFixture.at(0), stage: .asleep),
        ]))
        #expect(split.interruptionsMeasured)
        #expect(split.awakenings == 1)
        // A diary night: without awake minutes not measured, with them measured.
        let bed = ScoringFixture.at(-470)
        let plain = NightLog(wakeDay: ScoringFixture.wakeDay, inBedAt: bed, wokeAt: ScoringFixture.morning, origin: .tapped)
        #expect(try #require(SleepScore.metrics(from: plain)).interruptionsMeasured == false)
        var awake = plain
        awake.awakeMinutes = 20
        #expect(try #require(SleepScore.metrics(from: awake)).interruptionsMeasured)
    }

    @Test func continuityCountsEfficiencyOnly() throws {
        let m = try #require(singleBlock())
        #expect(m.awakenings == 0 && m.wasoMinutes == 0)
        #expect(m.latencyMinutes == 20)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: nil, clock: clock)
        let continuity = try #require(score.contributor(.continuity))
        let efficiencyOnly = SleepScore.continuityParts(efficiency: m.efficiency, wasoMinutes: 0, awakenings: 0).efficiency
        #expect(continuity.score == Int(efficiencyOnly.rounded()))
        #expect(continuity.score < 100)
        #expect(continuity.valueText == "94 % Schlafeffizienz · Wachphasen nicht gemessen")
        #expect(continuity.explanation
            == "Du hast 94 % deiner Zeit im Bett geschlafen. Wachphasen hat die Quelle dieser Nacht nicht aufgezeichnet, darum zählt hier nur die Schlafeffizienz.")
        #expect(SleepScore.continuityScore(m) == efficiencyOnly)
    }

    @Test func ratingSaysNotMeasuredAndKeepsTheTypicalBandClean() throws {
        let m = try #require(singleBlock())
        let staged = try #require(ScoringFixture.stagedNight())
        var history: [NightAnalysis] = (1...6).map { NightAnalysis(wakeDay: ScoringFixture.day(-$0), metrics: staged) }
        // Unmeasured earlier nights (0 min awake) must not pull the typical range down.
        history += (7...12).map { NightAnalysis(wakeDay: ScoringFixture.day(-$0), metrics: m) }
        let tonight = NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: m)
        let row = try #require(NightRatings.rate(tonight, history: history).first { $0.factor == .continuity })
        #expect(!row.isMeasured)
        #expect(row.valueText == "Wachphasen nicht gemessen")
        #expect(row.typicalText == nil)
        #expect(row.explanation
            == "Wachphasen hat die Quelle dieser Nacht nicht aufgezeichnet. Bewertet ist darum nur, wie viel deiner Zeit im Bett du geschlafen hast (94 %).")

        let measured = NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: staged)
        let measuredRow = try #require(NightRatings.rate(measured, history: history).first { $0.factor == .continuity })
        #expect(measuredRow.isMeasured)
        #expect(measuredRow.typicalText == "Sonst 5 min – 5 min wach")

        // Old payloads without the flag decode as measured.
        let data = try JSONEncoder().encode(measuredRow)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "isMeasured")
        let old = try JSONDecoder().decode(RatedFactor.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old == measuredRow)
    }
}
