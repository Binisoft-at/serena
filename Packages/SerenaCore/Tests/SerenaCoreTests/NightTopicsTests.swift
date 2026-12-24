import Foundation
import Testing
@testable import SerenaCore

@Suite("Heute night topics")
struct NightTopicsTests {
    let clock = HomeFixture.clock
    let today = HomeFixture.today

    func topic(_ kind: NightTopic.Kind, in topics: [NightTopic]) -> NightTopic? { topics.first { $0.kind == kind } }

    @Test func aStagedNight() throws {
        let log = NightLog(wakeDay: today, quality: 4, energy: 3, tags: ["caffeine_late", "stress"])
        let topics = NightTopics.make(HomeFixture.night(debt: HomeFixture.debt(80)), log: log, style: .full, clock: clock)
        #expect(topics.map(\.kind) == [.sleepTimes, .asleep, .wakeUps, .latency, .stages, .debt, .feeling, .tags])

        let times = try #require(topic(.sleepTimes, in: topics))
        #expect(times.title == "Schlafenszeit")
        #expect(times.value == "23:12–06:49")
        #expect(times.detail == "Im Bett 22:58–06:55")
        #expect(times.accessibilityText == "Schlafenszeit: 23:12–06:49, Im Bett 22:58–06:55")

        let asleep = try #require(topic(.asleep, in: topics))
        #expect(asleep.title == "Geschlafen")
        #expect(asleep.value == "7 h 20 min")
        #expect(asleep.detail == "Bedarf 8 h")

        let wakeUps = try #require(topic(.wakeUps, in: topics))
        #expect(wakeUps.title == "Wachphasen")
        #expect(wakeUps.value == "3 · 17 min wach")
        #expect(wakeUps.isMeasured)

        let latency = try #require(topic(.latency, in: topics))
        #expect(latency.title == "Eingeschlafen nach")
        #expect(latency.value == "14 min")

        let stages = try #require(topic(.stages, in: topics))
        #expect(stages.title == "Tief- & REM-Schlaf")
        #expect(stages.value == "1 h 12 min · 1 h 40 min")
        #expect(stages.detail == "16 % · 23 %")

        let debt = try #require(topic(.debt, in: topics))
        #expect(debt.title == "Schlafschuld (14 Nächte)")
        #expect(debt.value == "1 h 20 min")
        #expect(debt.symbol == "calendar")

        #expect(topic(.feeling, in: topics)?.value == "Schlafqualität 4 von 5 · Energie 3 von 5")
        #expect(topic(.feeling, in: topics)?.title == "Dein Gefühl")
        #expect(topic(.tags, in: topics)?.value == "Koffein nach 14 Uhr · Gestresst")
        #expect(topic(.tags, in: topics)?.title == "Notiert")

        #expect(topics.filter(\.kind.isTile).map(\.kind) == [.sleepTimes, .asleep, .wakeUps, .latency, .stages])
        #expect(Set(topics.map(\.id)).count == topics.count)
    }

    @Test func theNeedComesFromTheNightsNeedFirst() throws {
        let base = SleepNeed.Base(minutes: 450, goalMinutes: 450)
        let need = SleepNeed(wakeDay: today, base: base, strainMinutes: 20)
        let topics = NightTopics.make(HomeFixture.night(need: need), log: nil, style: .full, clock: clock)
        #expect(topic(.asleep, in: topics)?.detail == "Bedarf 7 h 50 min")
    }

    @Test func oneUnbrokenBlockIsNotMeasured() throws {
        // One "asleep" block, as some apps write it: no wake-ups, no stages – „nicht gemessen“, never 0.
        let block = [HomeFixture.segment(-48, 409, .asleep)]
        let metrics = try #require(NightMetrics(segments: block, inBedStart: HomeFixture.at(-62), inBedEnd: HomeFixture.at(415)))
        #expect(!metrics.interruptionsMeasured)
        let topics = NightTopics.make(HomeFixture.night(metrics), log: nil, style: .full, clock: clock)
        let wakeUps = try #require(topic(.wakeUps, in: topics))
        #expect(wakeUps.value == "nicht gemessen")
        #expect(!wakeUps.isMeasured)
        let stages = try #require(topic(.stages, in: topics))
        #expect(stages.value == "nicht gemessen")
        #expect(!stages.isMeasured)
        #expect(stages.detail == nil)
        #expect(topic(.asleep, in: topics)?.value == "7 h 37 min")
    }

    @Test func typedAwakeMinutesShowWithoutACount() throws {
        // A diary night with the time awake typed in as a total: the count is unknown.
        let log = NightLog(wakeDay: today, inBedAt: HomeFixture.at(-62), asleepAt: HomeFixture.at(-48),
                           wokeAt: HomeFixture.at(409), awakeMinutes: 25)
        let metrics = try #require(SleepScore.metrics(from: log))
        #expect(!metrics.awakeningsMeasured)
        let night = NightAnalysis(wakeDay: today, metrics: metrics)
        let topics = NightTopics.make(night, log: log, style: .full, clock: clock)
        #expect(topic(.wakeUps, in: topics)?.value == "25 min wach")
        #expect(topic(.wakeUps, in: topics)?.isMeasured == true)
        #expect(topic(.asleep, in: topics)?.detail == nil)
    }

    @Test func noWakeUps() throws {
        let segments = [HomeFixture.segment(-48, 100, .core), HomeFixture.segment(100, 200, .deep),
                        HomeFixture.segment(200, 409, .rem)]
        let metrics = try #require(NightMetrics(segments: segments))
        #expect(metrics.awakenings == 0)
        let topics = NightTopics.make(HomeFixture.night(metrics), log: nil, style: .full, clock: clock)
        #expect(topic(.wakeUps, in: topics)?.value == "Keine")
        #expect(topic(.wakeUps, in: topics)?.detail == nil)
        // No in-bed data and the night starts asleep: Serena doesn't know how long falling asleep took.
        #expect(metrics.latencyMinutes == nil)
        #expect(topic(.latency, in: topics) == nil)
        // Sleep is the whole time in bed: no extra in-bed line.
        #expect(topic(.sleepTimes, in: topics)?.detail == nil)

        // Brief arousals aren't wake-ups, but their time is named.
        let brief = [HomeFixture.segment(-48, 100, .core), HomeFixture.segment(100, 101, .awake),
                     HomeFixture.segment(101, 409, .core)]
        let briefMetrics = try #require(NightMetrics(segments: brief))
        #expect(briefMetrics.awakenings == 0)
        let briefTopic = topic(.wakeUps, in: NightTopics.make(HomeFixture.night(briefMetrics), log: nil, style: .full, clock: clock))
        #expect(briefTopic?.value == "Keine")
        #expect(briefTopic?.detail == "insgesamt 1 min wach")
    }

    @Test func debtOnlyFromFifteenMinutes() {
        for (minutes, shows) in [(0.0, false), (14.0, false), (15.0, true), (300.0, true)] {
            let topics = NightTopics.make(HomeFixture.night(debt: HomeFixture.debt(minutes)), log: nil, style: .full, clock: clock)
            #expect((topic(.debt, in: topics) != nil) == shows, "\(minutes)")
        }
        // A debt without nights is no debt.
        let empty = SleepDebt(minutes: 120, level: .moderate, needMinutes: 480, nights: [])
        #expect(topic(.debt, in: NightTopics.make(HomeFixture.night(debt: empty), log: nil, style: .full, clock: clock)) == nil)
    }

    @Test func hiddenStyleGivesNothing() {
        // The evening and the night: no debt, no topics at all (the score cards don't show).
        let log = NightLog(wakeDay: today, quality: 4, tags: ["alcohol"])
        #expect(NightTopics.make(HomeFixture.night(debt: HomeFixture.debt(200)), log: log, style: .hidden, clock: clock).isEmpty)
    }

    @Test func withoutMetricsOnlyTheDiaryShows() {
        let log = NightLog(wakeDay: today, quality: 2, tags: ["custom:Neues Kissen", "warm_room"])
        let topics = NightTopics.make(HomeFixture.night(nil), log: log, style: .full, clock: clock)
        #expect(topics.map(\.kind) == [.feeling, .tags])
        #expect(topics.first?.value == "Schlafqualität 2 von 5")
        #expect(topics.last?.value == "Neues Kissen · Zimmer zu warm")
        #expect(NightTopics.make(HomeFixture.night(nil), log: nil, style: .full, clock: clock).isEmpty)
    }

    @Test func feelingText() {
        #expect(NightTopics.feelingText(nil) == nil)
        #expect(NightTopics.feelingText(NightLog(wakeDay: today)) == nil)
        #expect(NightTopics.feelingText(NightLog(wakeDay: today, energy: 4)) == "Energie 4 von 5")
        #expect(NightTopics.feelingText(NightLog(wakeDay: today, quality: 9, energy: 7)) == "Schlafqualität 5 von 5 · Energie 5 von 5")
        #expect(NightTopics.feelingText(NightLog(wakeDay: today, quality: 0, energy: 0)) == nil)
    }

    @Test func checkInButtonRule() {
        let rated = NightLog(wakeDay: today, quality: 3)
        let unrated = NightLog(wakeDay: today, tags: ["stress"])
        #expect(NightTopics.offersCheckIn(log: nil, wakeDay: today, today: today, style: .full))
        #expect(NightTopics.offersCheckIn(log: unrated, wakeDay: today, today: today, style: .full))
        #expect(!NightTopics.offersCheckIn(log: rated, wakeDay: today, today: today, style: .full))
        // Only for today's night, and never in the evening or at night.
        #expect(!NightTopics.offersCheckIn(log: nil, wakeDay: "2026-12-23", today: today, style: .full))
        #expect(!NightTopics.offersCheckIn(log: nil, wakeDay: today, today: today, style: .hidden))
        #expect(NightTopics.checkInTitle == "Wie hast du geschlafen?")
    }

    @Test func timesAcrossMidnightAndDaylightSavingTime() throws {
        // 23:50 → 07:05 on the night summer time ends (Sunday 25 Oct 2026, 03:00 → 02:00).
        let day = "2026-10-25"
        let segments = [HomeFixture.segment(-10, 200, .asleep, day: day), HomeFixture.segment(200, 210, .awake, day: day),
                        HomeFixture.segment(210, 425, .asleep, day: day)]
        let metrics = try #require(NightMetrics(segments: segments))
        let night = NightAnalysis(wakeDay: day, metrics: metrics)
        let topics = NightTopics.make(night, log: nil, style: .full, clock: clock)
        #expect(topic(.sleepTimes, in: topics)?.value == "23:50–07:05")
        #expect(topic(.wakeUps, in: topics)?.value == "1 · 10 min wach")
    }

    @Test func demoNightsHaveTheirTopics() throws {
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: clock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: clock)
        let now = clock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: SerenaSettings(), clock: clock,
                                                             now: now))
        let byDay = NightFlow.byWakeDay(logs)
        for night in analysis.nights.values {
            let topics = NightTopics.make(night, log: byDay[night.wakeDay], style: .full, clock: clock)
            #expect(Set(topics.map(\.id)).count == topics.count, "\(night.wakeDay)")
            #expect(topics.allSatisfy { !$0.value.isEmpty && $0.value != "0" }, "\(night.wakeDay)")
            if night.metrics != nil {
                #expect(topics.first?.kind == .sleepTimes, "\(night.wakeDay)")
            }
        }
    }
}
