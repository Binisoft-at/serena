import Foundation
import Testing
@testable import SerenaCore

/// Score version 2: continuity counts only what was measured. Neutral, invented example nights.
private let smApp = SleepSource(id: "app.example.sleep", name: "Schlaf-App", kind: .app)

/// A Health night from an app that wrote one "asleep" block `minutes` long ending at 06:50 and nothing else.
private func smBlockNight(minutes: Double = 450, inBedBefore: Double? = nil) -> HealthNight {
    let start = ScoringFixture.at(-minutes)
    return HealthNight(wakeDay: ScoringFixture.wakeDay, source: smApp,
                       segments: [StageSegment(start: start, end: ScoringFixture.morning, stage: .asleep)],
                       inBedStart: inBedBefore.map { start.addingTimeInterval(-$0 * 60) })
}

/// A diary night 22:50 → 06:50 ("Ins Bett", "Ich bin wach") with `awake` minutes typed in as a total.
private func smTypedNight(awake: Double? = 30) -> NightLog {
    NightLog(wakeDay: ScoringFixture.wakeDay, inBedAt: ScoringFixture.at(-480), wokeAt: ScoringFixture.morning,
             awakeMinutes: awake, origin: .manual)
}

@Suite("Sleep Score: only what was measured")
struct ScoreMeasuredTests {
    let clock = ScoringFixture.clock

    // MARK: One asleep block with nothing around it

    @Test func oneBlockWithoutTimeInBedHasNoContinuity() throws {
        let m = NightMetrics(night: smBlockNight())
        #expect(m.inBedMinutes == m.asleepMinutes)
        #expect(m.efficiency == 1)
        #expect(!m.efficiencyMeasured)
        #expect(!m.interruptionsMeasured)
        #expect(!m.awakeningsMeasured)
        #expect(SleepScore.continuityScore(m) == nil)

        // Left out and re-weighted exactly like a missing depth or latency: duration 40 and timing 25 of 65.
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: 3 * 60 + 20, clock: clock)
        #expect(score.contributors.map(\.id) == ["duration", "timing"])
        #expect(score.contributor(.continuity) == nil)
        #expect(abs((score.contributor(.duration)?.weight ?? 0) - 40.0 / 65) < 1e-9)
        #expect(abs((score.contributor(.timing)?.weight ?? 0) - 25.0 / 65) < 1e-9)
        let duration = SleepScore.durationScore(asleep: 450, need: 480)
        let midpoint = SleepScore.midpointMinutes(m, clock: clock)
        let timing = try #require(SleepScore.timingScore(midpointDeviation: midpoint - (3 * 60 + 20), minutesLateForBed: nil))
        #expect(score.score == Int(((40 * duration + 25 * timing) / 65).rounded()))
        // Before version 2 the same night got continuity 100 for an efficiency of 100 % by construction.
        let old = Int(((40 * duration + 25 * 100 + 25 * timing) / 90).rounded())
        #expect(score.score < old)
    }

    @Test func anInBedWindowKeepsEfficiencyOnlyContinuity() throws {
        // Sleep Cycle and the like write "in bed" around the asleep block: the efficiency is measured, the
        // wake-ups aren't – continuity is the efficiency part alone, as before.
        let m = NightMetrics(night: smBlockNight(minutes: 450, inBedBefore: 30))
        #expect(m.efficiencyMeasured)
        #expect(!m.interruptionsMeasured)
        let continuity = try #require(SleepScore.continuityScore(m))
        #expect(continuity == SleepScore.continuityParts(efficiency: 450.0 / 480, wasoMinutes: 0, awakenings: 0).efficiency)
        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: nil, clock: clock)
        #expect(score.contributors.map(\.id) == ["duration", "continuity", "latency"])
        #expect(score.contributor(.continuity)?.valueText == "94 % Schlafeffizienz · Wachphasen nicht gemessen")

        // The diary's lights-out gives a Health block its window too.
        let block = smBlockNight(minutes: 450)
        let log = NightLog(wakeDay: ScoringFixture.wakeDay, inBedAt: ScoringFixture.at(-470), origin: .tapped)
        let withDiary = try #require(DayAnalysis.metrics(for: block, log: log))
        #expect(withDiary.usesDiary)
        #expect(withDiary.metrics.efficiencyMeasured)
        #expect(try #require(DayAnalysis.metrics(for: block, log: nil)).metrics.efficiencyMeasured == false)
        // So does getting up later in the diary: in bed reaches beyond the block.
        var up = smTypedNight(awake: nil)
        #expect(try #require(SleepScore.metrics(from: up)).efficiencyMeasured == false)
        up.outOfBedAt = ScoringFixture.at(10)
        #expect(try #require(SleepScore.metrics(from: up)).efficiencyMeasured)
    }

    @Test func ratingsSayNotMeasuredForOneBlock() throws {
        let block = NightMetrics(night: smBlockNight())
        let staged = try #require(ScoringFixture.stagedNight())
        // Six measured earlier nights (96 %) and six single blocks (100 % by construction).
        var history: [NightAnalysis] = (1...6).map { NightAnalysis(wakeDay: ScoringFixture.day(-$0), metrics: staged) }
        history += (7...12).map { NightAnalysis(wakeDay: ScoringFixture.day(-$0), night: smBlockNight(), metrics: block) }

        let tonight = NightAnalysis(wakeDay: ScoringFixture.wakeDay, night: smBlockNight(), metrics: block)
        let ratings = NightRatings.rate(tonight, history: history)
        let efficiency = try #require(ratings.first { $0.factor == .efficiency })
        #expect(!efficiency.isMeasured)
        #expect(efficiency.valueText == "Nicht gemessen")
        #expect(efficiency.typicalText == nil)
        #expect(efficiency.explanation
            == "Die Quelle dieser Nacht hat nur den Schlafblock geschrieben, ohne Zeit im Bett davor oder danach und ohne Wachphasen. Wie viel deiner Zeit im Bett du geschlafen hast, lässt sich darum nicht sagen.")
        let continuity = try #require(ratings.first { $0.factor == .continuity })
        #expect(!continuity.isMeasured)
        #expect(continuity.valueText == "Nicht gemessen")
        #expect(continuity.typicalText == nil)
        #expect(continuity.explanation
            == "Die Quelle dieser Nacht hat nur den Schlafblock geschrieben, ohne Zeit im Bett davor oder danach und ohne Wachphasen. Ob du durchgeschlafen hast, lässt sich darum nicht sagen; dein Schlafwert rechnet ohne diesen Teil.")
        for rated in [efficiency, continuity] {
            #expect(!rated.valueText.contains("100 %"))
            #expect(!rated.explanation.contains("100 %"))
        }

        // A diary night says where it stands.
        let diary = try #require(SleepScore.metrics(from: smTypedNight(awake: nil)))
        let diaryRow = try #require(NightRatings.rate(NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: diary),
                                                      history: []).first { $0.factor == .efficiency })
        #expect(!diaryRow.isMeasured)
        #expect(diaryRow.explanation.hasPrefix("Im Schlaftagebuch stehen für diese Nacht nur Beginn und Ende des Schlafs"))

        // A measured night's typical efficiency leaves the single blocks out (else "Sonst 96–100 %").
        let measured = NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: staged)
        let measuredRow = try #require(NightRatings.rate(measured, history: history).first { $0.factor == .efficiency })
        #expect(measuredRow.isMeasured)
        #expect(measuredRow.valueText == "96 %")
        #expect(measuredRow.typicalText == "Sonst 96–96 %")
    }

    @Test func oneBlockShowsNoEfficiencyInTrendsRecordsOrCoaching() throws {
        // One asleep block: its 100 % is by construction, so the trend card, the records and insights
        // (DayOutcome) and the coach's average leave it out.
        let block = NightAnalysis(wakeDay: ScoringFixture.wakeDay, night: smBlockNight(),
                                  metrics: NightMetrics(night: smBlockNight()))
        #expect(TrendMetric.efficiency.value(block, clock: clock) == nil)
        let blockOutcome = DayOutcome(wakeDay: block.wakeDay, metrics: block.metrics, clock: clock)
        #expect(blockOutcome.efficiency == nil)
        #expect(blockOutcome.value(.efficiency) == nil)
        #expect(blockOutcome.asleepMinutes == 450)

        // The same block with time in bed before it is measured: 450 of 480 minutes.
        let window = NightAnalysis(wakeDay: ScoringFixture.wakeDay, night: smBlockNight(inBedBefore: 30),
                                   metrics: NightMetrics(night: smBlockNight(inBedBefore: 30)))
        let trend = try #require(TrendMetric.efficiency.value(window, clock: clock))
        #expect(abs(trend - 100 * 450.0 / 480) < 1e-9)
        let windowOutcome = DayOutcome(wakeDay: window.wakeDay, metrics: window.metrics, clock: clock)
        #expect(abs(try #require(windowOutcome.efficiency) - 450.0 / 480) < 1e-9)

        // "Beste Schlafeffizienz" can't go to the single block.
        let records = Trends.personalRecords([blockOutcome, DayOutcome(wakeDay: ScoringFixture.day(-1),
                                                                        metrics: window.metrics, clock: clock)])
        let best = records.first { $0.kind == .bestEfficiency }
        #expect(best?.wakeDay == ScoringFixture.day(-1))

        // The coach averages measured nights only (and 1 without any).
        #expect(ScoreCoach.averageEfficiency([block]) == 1)
        #expect(abs(ScoreCoach.averageEfficiency([block, window]) - 450.0 / 480) < 1e-9)
    }

    @Test func aTappedDiaryNightReachesHeraWithoutContinuity() throws {
        // "Ins Bett" 23:40, "Ich bin wach" 06:55: one block, nothing measured around it.
        let log = NightLog(wakeDay: "2026-11-22", inBedAt: ExchangeDate.parse("2026-11-21T23:40:00+01:00")!,
                           wokeAt: ExchangeDate.parse("2026-11-22T06:55:00+01:00")!, origin: .tapped)
        let now = ExchangeDate.parse("2026-11-22T09:00:00+01:00")!
        let analysis = DayAnalysis.run(AnalysisInput(logs: [log], clock: clock, now: now))
        let night = try #require(analysis.nights["2026-11-22"])
        let score = try #require(night.score)
        #expect(score.contributor(.continuity) == nil)
        // Timing from the default target bedtime; no latency (only "Ins Bett"), no stages.
        #expect(score.contributors.map(\.id) == ["duration", "timing"])
        let file = HeraFeed.file(nights: Array(analysis.nights.values), tonight: analysis.tonight, today: "2026-11-22",
                                 now: now, clock: clock, appVersion: "1.0.0")
        let entry = try #require(file.night("2026-11-22"))
        #expect(entry.components.continuity == nil)
        #expect(entry.components.duration == score.contributor(.duration)?.score)
        #expect(entry.score == score.score)
        #expect(file.scoreVersion == 2)
    }

    // MARK: Time awake typed in as a total

    @Test func typedAwakeTimeIsATotalNotOneWakeUp() throws {
        let m = try #require(SleepScore.metrics(from: smTypedNight()))
        #expect(m.asleepMinutes == 450)
        #expect(m.wasoMinutes == 30)
        #expect(m.efficiency == 450.0 / 480)
        #expect(m.efficiencyMeasured)
        #expect(m.interruptionsMeasured)
        #expect(!m.awakeningsMeasured)
        #expect(m.awakenings == 0)

        // Efficiency 40 and time awake 35, re-weighted to 1; no awakenings part.
        let parts = SleepScore.continuityParts(efficiency: m.efficiency, wasoMinutes: 30, awakenings: 0)
        let expected = (0.4 * parts.efficiency + 0.35 * parts.waso) / 0.75
        let continuity = try #require(SleepScore.continuityScore(m))
        #expect(abs(continuity - expected) < 1e-9)
        #expect(Int(continuity.rounded()) == 85)
        // Before version 2 the typed total counted as exactly one wake-up (awakenings part 100): 89.
        #expect(Int(SleepScore.continuityScore(efficiency: m.efficiency, wasoMinutes: 30, awakenings: 1).rounded()) == 89)

        let score = SleepScore.compute(metrics: m, needMinutes: 480, regularMidpoint: nil, clock: clock)
        #expect(score.contributors.map(\.id) == ["duration", "continuity"])
        let row = try #require(score.contributor(.continuity))
        #expect(row.score == 85)
        #expect(row.valueText == "94 % Schlafeffizienz · 30 min wach")
        #expect(!row.valueText.contains("Wachphase"))
        #expect(row.explanation
            == "Nach dem Einschlafen warst du insgesamt 30 min wach; mehr als 20 Minuten machen die Nacht weniger erholsam. Die Wachzeit ist als Summe eingetragen, darum zählen hier Schlafeffizienz und Wachzeit, nicht die Zahl der Wachphasen.")

        let rated = try #require(NightRatings.rate(NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: m, score: score),
                                                   history: []).first { $0.factor == .continuity })
        #expect(rated.isMeasured)
        #expect(rated.score == 85)
        #expect(rated.valueText == "30 min wach")
        #expect(rated.explanation
            == "Nach dem Einschlafen warst du insgesamt 30 min wach – das hat die Nacht unterbrochen. Wie oft du aufgewacht bist, ist offen: Die Wachzeit ist als Summe eingetragen.")
        let efficiency = try #require(NightRatings.rate(NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: m),
                                                        history: []).first { $0.factor == .efficiency })
        #expect(efficiency.isMeasured)
        #expect(efficiency.valueText == "94 %")

        // A short typed total reads calmly, still without a count.
        let short = try #require(SleepScore.metrics(from: smTypedNight(awake: 10)))
        let shortRow = try #require(SleepScore.compute(metrics: short, needMinutes: 480, regularMidpoint: nil, clock: clock)
            .contributor(.continuity))
        #expect(shortRow.valueText == "98 % Schlafeffizienz · 10 min wach")
        #expect(shortRow.explanation.hasPrefix("Nach dem Einschlafen warst du insgesamt nur 10 min wach."))
    }

    @Test func partsCountTheirBreaksAndATypedTotalLeavesTheCountOpen() throws {
        let parts = [NightPart(start: ScoringFixture.at(-480), end: ScoringFixture.at(-240)),
                     NightPart(start: ScoringFixture.at(-210), end: ScoringFixture.morning)]
        // Two parts: the break is a real wake-up, counted as before.
        let split = NightLog(wakeDay: ScoringFixture.wakeDay, wokeAt: ScoringFixture.morning, parts: parts)
        let s = try #require(SleepScore.metrics(from: split))
        #expect(s.awakeningsMeasured)
        #expect(s.awakenings == 1)
        #expect(s.wasoMinutes == 30)
        #expect(SleepScore.continuityScore(s)
            == SleepScore.continuityScore(efficiency: s.efficiency, wasoMinutes: 30, awakenings: 1))

        // Two parts and 20 min typed in: the break counts as seen, how many more there were is open.
        var typed = split
        typed.awakeMinutes = 20
        let t = try #require(SleepScore.metrics(from: typed))
        #expect(!t.awakeningsMeasured)
        #expect(t.awakenings == 1)
        #expect(abs(t.wasoMinutes - 50) < 1e-9)
        let p = SleepScore.continuityParts(efficiency: t.efficiency, wasoMinutes: t.wasoMinutes, awakenings: 0)
        let continuity = try #require(SleepScore.continuityScore(t))
        #expect(abs(continuity - (0.4 * p.efficiency + 0.35 * p.waso) / 0.75) < 1e-9)
        let value = try #require(SleepScore.compute(metrics: t, needMinutes: 480, regularMidpoint: nil, clock: clock)
            .contributor(.continuity)?.valueText)
        #expect(value == "\(SerenaFormat.percent(t.efficiency)) Schlafeffizienz · 50 min wach")

        // Thalia's awake_min is unchanged: the breaks plus the typed total, in whole minutes.
        #expect(ThaliaFeed.awakeMinutes(typed) == 50)
        #expect(ThaliaFeed.awakeMinutes(smTypedNight()) == 30)
        #expect(ThaliaFeed.awakeMinutes(split) == 30)
    }

    @Test func storyNamesTheTimeAwakeButNoCount() throws {
        let log = smTypedNight(awake: 50)
        let analysis = DayAnalysis.run(AnalysisInput(logs: [log], clock: clock, now: ScoringFixture.at(120)))
        let night = try #require(analysis.nights[ScoringFixture.wakeDay])
        #expect(night.metrics?.awakeningsMeasured == false)
        let story = NightStory.write(for: night, history: Array(analysis.nights.values),
                                     context: NightStory.Context(log: log), clock: clock)
        #expect(story.body.contains("Du warst nach dem Einschlafen insgesamt 50 min wach"))
        #expect(!story.body.contains("aufgewacht"))
        #expect(!story.body.contains("Wachphase"))
    }

    // MARK: Cached metrics

    @Test func olderCachedMetricsStillDecode() throws {
        func withoutFlags(_ m: NightMetrics, _ keys: [String]) throws -> NightMetrics {
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as? [String: Any])
            for key in keys { object.removeValue(forKey: key) }
            return try JSONDecoder().decode(NightMetrics.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let typed = try #require(SleepScore.metrics(from: smTypedNight()))
        let block = NightMetrics(night: smBlockNight())
        let staged = try #require(ScoringFixture.stagedNight())
        // Round trip keeps everything.
        for m in [typed, block, staged] {
            #expect(try JSONDecoder().decode(NightMetrics.self, from: JSONEncoder().encode(m)) == m)
        }
        let newKeys = ["efficiencyMeasured", "awakeningsMeasured"]
        // Without the new flags: efficiency follows from the minutes, the count counts as it did before.
        let oldBlock = try withoutFlags(block, newKeys)
        #expect(!oldBlock.efficiencyMeasured)
        #expect(!oldBlock.awakeningsMeasured)
        let oldTyped = try withoutFlags(typed, newKeys)
        #expect(oldTyped.efficiencyMeasured)
        #expect(oldTyped.awakeningsMeasured)
        #expect(try withoutFlags(staged, newKeys) == staged)
        let oldest = try withoutFlags(staged, newKeys + ["interruptionsMeasured"])
        #expect(oldest.interruptionsMeasured && oldest.efficiencyMeasured && oldest.awakeningsMeasured)
        // A cached night keeps its metrics.
        var object = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(NightAnalysis(wakeDay: ScoringFixture.wakeDay, metrics: block))) as? [String: Any])
        var metrics = try #require(object["metrics"] as? [String: Any])
        for key in newKeys { metrics.removeValue(forKey: key) }
        object["metrics"] = metrics
        let night = try JSONDecoder().decode(NightAnalysis.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(night.metrics == block)
    }
}
