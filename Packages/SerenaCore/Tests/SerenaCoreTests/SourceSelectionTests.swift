import Foundation
import Testing
@testable import SerenaCore

/// Nights from several Health sources: Apple Watch, the iPhone and a third-party app (Sleep Cycle's public
/// bundle id and name; no personal data).
@Suite("Sleep sources: classification, primary source, in-bed window")
struct SourceSelectionTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)
    let phone = SleepSource(id: "com.apple.health.phone", name: "iPhone", kind: .iPhone)
    let sleepCycle = SleepSource.health(bundleID: "com.lexwarelabs.goodmorning", name: "Sleep Cycle",
                                        productType: "iPhone16,2")

    func t(_ text: String) -> Date { ExchangeDate.parse(text)! }

    func s(_ from: String, _ to: String, _ stage: SleepStage, _ source: SleepSource) -> SleepSample {
        SleepSample(start: t("2026-11-" + from + ":00+01:00"), end: t("2026-11-" + to + ":00+01:00"), stage: stage,
                    source: source.id)
    }

    /// A staged watch night with one 10-minute wake-up.
    func watchNight(_ from: String, _ to: String) -> [SleepSample] {
        let start = t("2026-11-" + from + ":00+01:00")
        let end = t("2026-11-" + to + ":00+01:00")
        let half = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
        return [
            SleepSample(start: start, end: half, stage: .core, source: watch.id),
            SleepSample(start: half, end: half.addingTimeInterval(600), stage: .awake, source: watch.id),
            SleepSample(start: half.addingTimeInterval(600), end: end, stage: .rem, source: watch.id),
        ]
    }

    func build(_ samples: [SleepSample], priority: [String] = []) -> NightBuilder.Result {
        NightBuilder.build(samples, sources: [watch, phone, sleepCycle], priority: priority, clock: clock)
    }

    // MARK: B1 – classification

    @Test func thirdPartyAppsKeepTheirKindAndName() {
        #expect(SourceKind.guess(bundleID: "com.lexwarelabs.goodmorning", name: "Sleep Cycle", productType: "iPhone16,2") == .app)
        #expect(sleepCycle == SleepSource(id: "com.lexwarelabs.goodmorning", name: "Sleep Cycle", kind: .app))
        #expect(sleepCycle.displayName == "Sleep Cycle")
        // Apple's own devices: the product type decides, and the owner's device name is never shown.
        let ownWatch = SleepSource.health(bundleID: "com.apple.health.81C9A2", name: "Device of Someone", productType: "Watch7,3")
        #expect(ownWatch.kind == .appleWatch)
        #expect(ownWatch.name == "Apple Watch")
        #expect(SourceKind.guess(bundleID: "com.apple.health.81C9A2", name: "Device", productType: "iPhone16,2") == .iPhone)
        #expect(SourceKind.guess(bundleID: "com.apple.health.81C9A2", name: "Some Watch") == .appleWatch)
        #expect(SleepSource(id: "com.apple.health.x", name: "Device of Someone", kind: .iPhone).displayName == "iPhone")
        // Rings by known names only: "Morning" or "Monitoring" contain "ring" but are apps.
        #expect(SourceKind.guess(bundleID: "com.example.morning", name: "Good Morning") == .app)
        #expect(SourceKind.guess(bundleID: "com.example.monitor", name: "Sleep Monitoring") == .app)
        #expect(SourceKind.guess(bundleID: "com.ouraring.oura", name: "Oura", productType: "iPhone16,2") == .ring)
        #expect(SourceKind.guess(bundleID: "com.ultrahuman.app", name: "Ultrahuman") == .ring)
        #expect(SourceKind.guess(bundleID: "com.example.rc", name: "RingConn") == .ring)
        #expect(SourceKind.guess(bundleID: "com.whoop.app", name: "WHOOP", productType: "iPhone16,2") == .band)
        #expect(SourceKind.guess(bundleID: "at.binisoft.serena", name: "Serena") == .serena)
    }

    // MARK: B3 – one in-bed window

    @Test func sleepCycleAloneGivesLatencyButNoWakeUps() throws {
        let result = build([
            s("21T22:50", "22T07:05", .inBed, sleepCycle),
            s("21T23:10", "22T06:55", .asleep, sleepCycle),
        ])
        let night = try #require(result.nights.first)
        #expect(night.source.name == "Sleep Cycle")
        #expect(night.inBedOrigin == .primary)
        #expect(night.inBedStart == t("2026-11-21T22:50:00+01:00"))
        let m = NightMetrics(night: night)
        #expect(m.latencyMinutes == 20)
        #expect(m.asleepMinutes == 465)
        #expect(!m.interruptionsMeasured)
    }

    @Test func watchStaysPrimaryAndSleepCycleGivesTheBedtime() throws {
        let samples = watchNight("21T23:05", "22T06:50") + [
            s("21T22:50", "22T07:05", .inBed, sleepCycle),
            s("21T23:10", "22T06:55", .asleep, sleepCycle),
        ]
        let night = try #require(build(samples).nights.first)
        #expect(night.source.id == watch.id)
        #expect(night.otherSources.map(\.id) == [sleepCycle.id])
        #expect(night.asleepMinutes == 465 - 10)
        #expect(night.hasStages)
        #expect(night.inBedOrigin == .tracker)
        #expect(night.inBedStart == t("2026-11-21T22:50:00+01:00"))
        #expect(night.inBedEnd == t("2026-11-22T07:05:00+01:00"))
        #expect(NightMetrics(night: night).interruptionsMeasured)
    }

    @Test func aTrackingAppsBedtimeBeatsTheScheduledOne() throws {
        let samples = watchNight("21T23:20", "22T06:50") + [
            s("21T21:30", "22T07:00", .inBed, phone),
            s("21T23:00", "22T07:00", .inBed, sleepCycle),
        ]
        let night = try #require(build(samples).nights.first)
        #expect(night.source.id == watch.id)
        #expect(night.inBedStart == t("2026-11-21T23:00:00+01:00"))
        #expect(night.inBedOrigin == .tracker)
        #expect(NightMetrics(night: night).latencyMinutes == 20)
    }

    @Test func anInBedFarBeforeSleepIsIgnored() throws {
        // The iPhone's in-bed from 19:00 is more than 3 h before the first minute asleep.
        let samples = watchNight("21T23:20", "22T06:50") + [s("21T19:00", "22T07:00", .inBed, phone)]
        let night = try #require(build(samples).nights.first)
        #expect(night.inBedStart == nil)
        #expect(night.inBedOrigin == nil)
        #expect(NightMetrics(night: night).latencyMinutes == nil)
        // Within 3 h it is the device's window.
        let near = watchNight("21T23:20", "22T06:50") + [s("21T22:40", "22T07:00", .inBed, phone)]
        let nearNight = try #require(build(near).nights.first)
        #expect(nearNight.inBedOrigin == .device)
        #expect(nearNight.inBedStart == t("2026-11-21T22:40:00+01:00"))
    }

    @Test func theDiaryBeatsTheIPhoneButNotATrackingApp() throws {
        let firstAsleep = t("2026-11-21T23:20:00+01:00")
        let diary = NightLog(wakeDay: "2026-11-22", inBedAt: t("2026-11-21T22:55:00+01:00"),
                             wokeAt: t("2026-11-22T06:50:00+01:00"), origin: .tapped)
        // iPhone in bed 21:30: the diary's 22:55 wins (one window, not the earliest of all).
        let withPhone = try #require(build(watchNight("21T23:20", "22T06:50") + [s("21T21:30", "22T07:00", .inBed, phone)])
            .nights.first)
        let phoneResult = try #require(DayAnalysis.metrics(for: withPhone, log: diary))
        #expect(phoneResult.usesDiary)
        #expect(phoneResult.metrics.inBedStart == t("2026-11-21T22:55:00+01:00"))
        #expect(phoneResult.metrics.latencyMinutes.map { abs($0 - 25) < 0.01 } == true)
        // Sleep Cycle in bed 23:00: its measured window wins over the diary.
        let withApp = try #require(build(watchNight("21T23:20", "22T06:50") + [s("21T23:00", "22T07:00", .inBed, sleepCycle)])
            .nights.first)
        let appResult = try #require(DayAnalysis.metrics(for: withApp, log: diary))
        #expect(!appResult.usesDiary)
        #expect(appResult.metrics.inBedStart == t("2026-11-21T23:00:00+01:00"))
        #expect(appResult.metrics.inBedEnd == t("2026-11-22T07:00:00+01:00"))
        #expect(firstAsleep.timeIntervalSince(appResult.metrics.inBedStart) == 20 * 60)
    }

    // MARK: B4 – coverage

    @Test func aPartialWatchNightNoLongerHidesAFullOne() throws {
        let samples = watchNight("21T23:00", "22T02:30") + [s("21T23:10", "22T06:55", .asleep, sleepCycle)]
        let night = try #require(build(samples).nights.first)
        #expect(night.source.id == sleepCycle.id)
        #expect(night.asleepMinutes == 465)
        #expect(night.lastAsleep == t("2026-11-22T06:55:00+01:00"))
        // The user's priority applies among sources that recorded most of the night, not before.
        let prioritised = try #require(build(samples, priority: [watch.id]).nights.first)
        #expect(prioritised.source.id == sleepCycle.id)
    }

    @Test func coverageAndOrderAmongCandidates() {
        let ring = SleepSource(id: "com.ouraring.oura", name: "Oura", kind: .ring)
        func minutes(_ id: String, _ count: Double, staged: Bool = false) -> SleepSample {
            let start = t("2026-11-21T23:00:00+01:00")
            return SleepSample(start: start, end: start.addingTimeInterval(count * 60), stage: staged ? .core : .asleep,
                               source: id)
        }
        let sources = [watch, ring, sleepCycle]
        // Exactly 70 % qualifies; rank (watch first) comes before real stages.
        #expect(Hypnogram.primarySource([minutes(watch.id, 336), minutes(ring.id, 480, staged: true)],
                                        sources: sources, priority: []) == watch.id)
        #expect(Hypnogram.primarySource([minutes(watch.id, 330), minutes(ring.id, 480, staged: true)],
                                        sources: sources, priority: []) == ring.id)
        // Among equal kinds, stages, then minutes.
        let other = SleepSource(id: "com.example.other", name: "Other", kind: .app)
        #expect(Hypnogram.primarySource([minutes(sleepCycle.id, 470), minutes(other.id, 450, staged: true)],
                                        sources: sources + [other], priority: []) == other.id)
        #expect(Hypnogram.primarySource([minutes(sleepCycle.id, 470), minutes(other.id, 450)],
                                        sources: sources + [other], priority: []) == sleepCycle.id)
        #expect(Hypnogram.primarySource([minutes(sleepCycle.id, 470), minutes(other.id, 450)],
                                        sources: sources + [other], priority: [other.id]) == other.id)
    }

    @Test func eachEpisodeHasItsOwnPrimary() throws {
        // Watch until 01:30, then (after a 2-hour gap) only Sleep Cycle: both parts count, the gap is awake.
        let samples = watchNight("21T22:30", "22T01:30") + [s("22T03:30", "22T07:00", .asleep, sleepCycle)]
        let night = try #require(build(samples).nights.first)
        #expect(night.asleepMinutes == 180 - 10 + 210)
        #expect(night.source.id == sleepCycle.id)
        #expect(night.otherSources.map(\.id) == [watch.id])
        let m = NightMetrics(night: night)
        #expect(m.sleepOnset == t("2026-11-21T22:30:00+01:00"))
        #expect(m.finalWake == t("2026-11-22T07:00:00+01:00"))
        #expect(m.awakenings == 2)
    }

    // MARK: B2 – in bed only

    @Test func inBedOnlyNightsSurviveTheDeviceCache() throws {
        let only = try #require(build([s("21T22:50", "22T07:05", .inBed, sleepCycle)]).inBedOnly.first)
        let record = HealthDayRecord(wakeDay: only.wakeDay, inBedOnly: only, updatedAt: t("2026-11-22T09:00:00+01:00"))
        let copy = try #require(HealthDayRecord.decoded(record.encoded()))
        #expect(copy == record)
        #expect(copy.inBedOnly?.source.displayName == "Sleep Cycle")
        // A cache written before the field decodes without it; a broken value doesn't lose the record.
        #expect(HealthDayRecord.decoded(Data(#"{"wakeDay":"2026-11-22","naps":[],"updatedAt":0}"#.utf8))?.inBedOnly == nil)
        let broken = try #require(HealthDayRecord.decoded(Data(#"{"wakeDay":"2026-11-22","inBedOnly":{"wakeDay":3}}"#.utf8)))
        #expect(broken.inBedOnly == nil)
        #expect(broken.wakeDay == "2026-11-22")

        // The analysis input carries it; the analysis shows it as the newest, incomplete night – never scored.
        let watchRecord = HealthDayRecord(wakeDay: "2026-11-21", night: build(watchNight("20T23:05", "21T06:50")).nights.first)
        let input = HealthDayRecord.input([copy, watchRecord], logs: [], settings: SerenaSettings(), clock: clock,
                                          now: t("2026-11-22T09:00:00+01:00"))
        #expect(input.inBedOnly == [only])
        let analysis = DayAnalysis.run(input)
        #expect(analysis.nights["2026-11-22"] == nil)
        #expect(analysis.latest?.wakeDay == "2026-11-21")
        #expect(analysis.inBedOnly["2026-11-22"] == only)
        #expect(analysis.latestInBedOnly == only)
        #expect(only.message
            == "Für diese Nacht liegt nur die Zeit im Bett vor (Sleep Cycle) – ohne Schlafzeit gibt es keinen Schlafwert.")
        // Older than the latest analysed night: history, not "last night".
        let later = HealthDayRecord(wakeDay: "2026-11-23", night: build(watchNight("22T23:05", "23T06:50")).nights.first)
        let afterwards = DayAnalysis.run(HealthDayRecord.input([copy, watchRecord, later], logs: [], settings: SerenaSettings(),
                                                               clock: clock, now: t("2026-11-23T09:00:00+01:00")))
        #expect(afterwards.inBedOnly["2026-11-22"] == only)
        #expect(afterwards.latestInBedOnly == nil)
    }

    @Test func analysedNightsNameTheirSourceByItsDisplayName() {
        let owned = SleepSource(id: "com.apple.health.x", name: "Device of Someone", kind: .appleWatch)
        #expect(NightAnalysis(wakeDay: "2026-11-22", night: HealthNight(wakeDay: "2026-11-22", source: owned, segments: []))
            .sourceName == "Apple Watch")
        #expect(NightAnalysis(wakeDay: "2026-11-22", night: HealthNight(wakeDay: "2026-11-22", source: sleepCycle, segments: []))
            .sourceName == "Sleep Cycle")
        #expect(NightAnalysis(wakeDay: "2026-11-22").sourceName == "Schlaftagebuch")
    }

    @Test func inBedOnlyNightsAreReportedNotScored() throws {
        let result = build([s("21T22:50", "22T07:05", .inBed, sleepCycle)])
        #expect(result.nights.isEmpty)
        let only = try #require(result.inBedOnly.first)
        #expect(result.inBedOnly.count == 1)
        #expect(only.wakeDay == "2026-11-22")
        #expect(only.source.name == "Sleep Cycle")
        #expect(only.minutes == 495)
        // A night from another source wins; an in-bed-only stretch in the afternoon is no night.
        let withWatch = build([s("21T19:00", "21T19:40", .inBed, sleepCycle)] + watchNight("21T23:05", "22T06:50"))
        #expect(withWatch.nights.count == 1)
        #expect(withWatch.inBedOnly.isEmpty)
        #expect(build([s("22T14:00", "22T15:00", .inBed, sleepCycle)]).inBedOnly.isEmpty)

        // The analysis keeps it only for days without a night, and never scores it.
        let now = t("2026-11-22T09:00:00+01:00")
        let analysis = DayAnalysis.run(AnalysisInput(nights: result.nights, clock: clock, now: now, inBedOnly: result.inBedOnly))
        #expect(analysis.nights.isEmpty)
        #expect(analysis.inBedOnly["2026-11-22"]?.source.name == "Sleep Cycle")
        let diary = NightLog(wakeDay: "2026-11-22", inBedAt: t("2026-11-21T22:50:00+01:00"),
                             wokeAt: t("2026-11-22T07:00:00+01:00"), origin: .tapped)
        let withDiary = DayAnalysis.run(AnalysisInput(logs: [diary], clock: clock, now: now, inBedOnly: result.inBedOnly))
        #expect(withDiary.nights["2026-11-22"]?.score != nil)
        #expect(withDiary.inBedOnly.isEmpty)
    }

    @Test func oldCachedNightsStillDecode() throws {
        let night = try #require(build(watchNight("21T23:05", "22T06:50") + [s("21T22:50", "22T07:05", .inBed, sleepCycle)])
            .nights.first)
        let data = try JSONEncoder().encode(night)
        #expect(try JSONDecoder().decode(HealthNight.self, from: data) == night)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "inBedOrigin")
        let old = try JSONDecoder().decode(HealthNight.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.inBedOrigin == nil)
        #expect(old.inBedStart == night.inBedStart)
        object["inBedOrigin"] = "somethingNew"
        let future = try JSONDecoder().decode(HealthNight.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(future.inBedOrigin == .device)
    }
}
