import Foundation
import Testing
@testable import SerenaCore

private let daClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let daWatch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)

/// A staged night ending on `wakeDay` at `wake` (HH:MM), `asleepHours` long, with one 10-minute awakening.
private func daNight(_ wakeDay: String, wake: String = "06:45", asleepHours: Double = 7.5) -> HealthNight {
    let end = daClock.date(day: wakeDay, minutes: ClockMinutes.parse(wake)!)!
    let total = asleepHours * 3600 + 600
    let start = end.addingTimeInterval(-total)
    let firstHalf = (total - 600) / 2
    let segments = [
        StageSegment(start: start, end: start.addingTimeInterval(firstHalf * 0.3), stage: .core),
        StageSegment(start: start.addingTimeInterval(firstHalf * 0.3), end: start.addingTimeInterval(firstHalf * 0.6), stage: .deep),
        StageSegment(start: start.addingTimeInterval(firstHalf * 0.6), end: start.addingTimeInterval(firstHalf), stage: .rem),
        StageSegment(start: start.addingTimeInterval(firstHalf), end: start.addingTimeInterval(firstHalf + 600), stage: .awake),
        StageSegment(start: start.addingTimeInterval(firstHalf + 600), end: start.addingTimeInterval(firstHalf * 1.6 + 600), stage: .core),
        StageSegment(start: start.addingTimeInterval(firstHalf * 1.6 + 600), end: end, stage: .rem),
    ]
    return HealthNight(wakeDay: wakeDay, source: daWatch, segments: segments)
}

private func daDays(from first: String, count: Int) -> [String] {
    (0..<count).map { daClock.day(first, adding: $0) }
}

@Suite("Night vitals and the analysis pipeline")
struct DayAnalysisTests {
    @Test func vitalsCountOnlyReadingsWhileAsleep() throws {
        let night = daNight("2026-11-22")
        let start = try #require(night.firstAsleep)
        // Asleep readings every 10 minutes at 52 bpm, plus an evening reading at 80 bpm before falling asleep.
        var heart = stride(from: 5.0, to: 400, by: 10).map { TimedValue(start: start.addingTimeInterval($0 * 60), value: 52) }
        heart.append(TimedValue(start: start.addingTimeInterval(-40 * 60), value: 80))
        let hrv = [40.0, 55, 60, 300].enumerated().map { TimedValue(start: start.addingTimeInterval(Double($0.offset + 1) * 3600), value: $0.element) }
        let temperature = TimedValue(start: start.addingTimeInterval(-600), end: start.addingTimeInterval(7 * 3600), value: 35.9)
        let resting = TimedValue(start: daClock.date(day: "2026-11-22", minutes: 9 * 60)!, value: 51)
        let vitals = NightVitalsBuilder.vitals(for: night, samples: [
            .heartRate: heart, .hrv: hrv, .wristTemperature: [temperature], .restingHeartRate: [resting],
            .oxygen: [TimedValue(start: start.addingTimeInterval(7200), value: 96)],
        ], clock: daClock)
        #expect(vitals.heartRate == 52)
        #expect(vitals.heartRateMin == 52)
        #expect(vitals.hrv == 57.5)
        #expect(vitals.wristTemperature == 35.9)
        #expect(vitals.restingHeartRate == 51)
        #expect(abs((vitals.oxygen ?? 0) - 0.96) < 0.0001)
    }

    @Test func perNightValuesGoToTheNightTheyOverlap() {
        let first = daNight("2026-11-21")
        let second = daNight("2026-11-22")
        let secondStart = second.firstAsleep!
        let temperature = TimedValue(start: secondStart, end: secondStart.addingTimeInterval(6 * 3600), value: 36.2)
        let all = NightVitalsBuilder.vitals(nights: [first, second], samples: [.wristTemperature: [temperature]], clock: daClock)
        #expect(all["2026-11-22"]?.wristTemperature == 36.2)
        #expect(all["2026-11-21"] == nil)
    }

    @Test func pipelineScoresEveryNightAndPlansTonight() throws {
        let days = daDays(from: "2026-11-01", count: 21)
        let nights = days.enumerated().map { daNight($0.element, asleepHours: $0.offset % 3 == 0 ? 6 : 7.8) }
        var vitals: [String: NightVitals] = [:]
        for (index, day) in days.enumerated() {
            vitals[day] = NightVitals(heartRate: 52 + Double(index % 3), hrv: 50 + Double(index % 5), respiratoryRate: 14)
        }
        let now = daClock.date(day: "2026-11-21", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(AnalysisInput(nights: nights, vitals: vitals, settings: SerenaSettings(),
                                                     clock: daClock, now: now))
        #expect(analysis.days.count == 21)
        #expect(analysis.days.first == "2026-11-21")
        let latest = try #require(analysis.latest)
        #expect(latest.score != nil)
        #expect(latest.recovery != nil)
        #expect(latest.debt?.hasData == true)
        // Short nights score lower than long ones.
        let short = try #require(analysis.nights["2026-11-19"]?.score?.score)
        let long = try #require(analysis.nights["2026-11-20"]?.score?.score)
        #expect(short < long)
        #expect(analysis.tonight.wakeDay == "2026-11-22")
        #expect(analysis.tonight.need.totalMinutes >= 420)
        #expect(analysis.energy != nil)
        #expect(analysis.regularity.dayPairs > 0)
    }

    @Test func diaryLightsOutGivesLatencyAndEfficiency() throws {
        let night = daNight("2026-11-22")
        let firstAsleep = try #require(night.firstAsleep)
        let log = NightLog(wakeDay: "2026-11-22", inBedAt: firstAsleep.addingTimeInterval(-25 * 60),
                           wokeAt: night.lastAsleep, origin: .tapped)
        let result = try #require(DayAnalysis.metrics(for: night, log: log))
        #expect(result.usesDiary)
        #expect(result.metrics.latencyMinutes.map { abs($0 - 25) < 0.01 } == true)
        #expect(result.metrics.efficiency < 1)
        // A diary time far away from the watch's night is ignored.
        let far = NightLog(wakeDay: "2026-11-22", inBedAt: firstAsleep.addingTimeInterval(-5 * 3600), origin: .tapped)
        let ignored = try #require(DayAnalysis.metrics(for: night, log: far))
        #expect(!ignored.usesDiary)
    }

    @Test func diaryOnlyNightsAreAnalysedToo() throws {
        let bed = daClock.date(day: "2026-11-21", minutes: 22 * 60 + 50)!
        let up = daClock.date(day: "2026-11-22", minutes: 6 * 60 + 40)!
        let log = NightLog(wakeDay: "2026-11-22", inBedAt: bed, wokeAt: up, quality: 4, origin: .tapped)
        let now = daClock.date(day: "2026-11-22", minutes: 8 * 60)!
        let analysis = DayAnalysis.run(AnalysisInput(logs: [log], clock: daClock, now: now))
        let night = try #require(analysis.nights["2026-11-22"])
        #expect(night.isDiaryOnly)
        #expect(night.sourceName == "Schlaftagebuch")
        #expect(night.score != nil)
        #expect(analysis.tonight.wakeDay == "2026-11-23")
    }

    @Test func tonightFollowsAnOpenNight() {
        let bed = daClock.date(day: "2026-11-21", minutes: 23 * 60)!
        let open = NightFlow.startNight(at: bed, wakeDay: "2026-11-22")
        let twoAM = daClock.date(day: "2026-11-22", minutes: 120)!
        #expect(DayAnalysis.tonightWakeDay(now: twoAM, logs: [open], clock: daClock) == "2026-11-22")
        let evening = daClock.date(day: "2026-11-22", minutes: 20 * 60)!
        #expect(DayAnalysis.tonightWakeDay(now: evening, logs: [], clock: daClock) == "2026-11-23")
    }

    @Test func analysisRoundTripsThroughJSON() throws {
        let now = daClock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(AnalysisInput(nights: [daNight("2026-11-22")], clock: daClock, now: now))
        let night = try #require(analysis.latest)
        let data = try JSONEncoder().encode(night)
        let decoded = try JSONDecoder().decode(NightAnalysis.self, from: data)
        #expect(decoded == night)
        let lenient = try JSONDecoder().decode(NightAnalysis.self, from: Data(#"{"wakeDay":"2026-11-22"}"#.utf8))
        #expect(lenient.wakeDay == "2026-11-22")
        #expect(lenient.metrics == nil)
    }
}
