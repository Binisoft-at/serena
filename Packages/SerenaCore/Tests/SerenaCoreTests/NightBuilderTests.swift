import Foundation
import Testing
@testable import SerenaCore

@Suite("Nights from samples")
struct NightBuilderTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    let watch = SleepSource(id: "com.apple.health.watch", name: "Sample Watch", kind: .appleWatch)
    let phone = SleepSource(id: "com.apple.health.phone", name: "Sample iPhone", kind: .iPhone)
    let app = SleepSource(id: "com.example.sleepapp", name: "Some Sleep App", kind: .app)

    func t(_ text: String) -> Date { ExchangeDate.parse(text)! }

    func s(_ from: String, _ to: String, _ stage: SleepStage, _ source: SleepSource) -> SleepSample {
        SleepSample(start: t(from), end: t(to), stage: stage, source: source.id)
    }

    /// A staged watch night 23:10 → 06:40 with two awakenings, an iPhone in-bed span and an app that also slept.
    func sampleNight() -> [SleepSample] {
        [
            s("2026-11-21T22:50:00+01:00", "2026-11-22T06:55:00+01:00", .inBed, phone),
            s("2026-11-21T23:10:00+01:00", "2026-11-22T00:40:00+01:00", .core, watch),
            s("2026-11-22T00:40:00+01:00", "2026-11-22T01:30:00+01:00", .deep, watch),
            s("2026-11-22T01:30:00+01:00", "2026-11-22T01:31:00+01:00", .awake, watch),
            s("2026-11-22T01:31:00+01:00", "2026-11-22T03:00:00+01:00", .rem, watch),
            s("2026-11-22T03:00:00+01:00", "2026-11-22T03:10:00+01:00", .awake, watch),
            s("2026-11-22T03:10:00+01:00", "2026-11-22T05:30:00+01:00", .core, watch),
            s("2026-11-22T05:30:00+01:00", "2026-11-22T06:40:00+01:00", .rem, watch),
            s("2026-11-21T23:00:00+01:00", "2026-11-22T07:00:00+01:00", .asleep, app),
        ]
    }

    @Test func overlappingSamplesBecomeOneTimeline() {
        let line = Hypnogram.timeline([
            s("2026-11-22T00:00:00+01:00", "2026-11-22T02:00:00+01:00", .inBed, watch),
            s("2026-11-22T00:30:00+01:00", "2026-11-22T01:30:00+01:00", .asleep, watch),
            s("2026-11-22T01:00:00+01:00", "2026-11-22T01:20:00+01:00", .deep, watch),
        ])
        #expect(line.map(\.stage) == [.inBed, .asleep, .deep, .asleep, .inBed])
        #expect(line.map(\.minutes) == [30, 30, 20, 10, 30])
    }

    @Test func watchIsPrimaryAndPhoneGivesBedtime() throws {
        let result = NightBuilder.build(sampleNight(), sources: [watch, phone, app], clock: clock)
        #expect(result.naps.isEmpty)
        let night = try #require(result.nights.first)
        #expect(night.wakeDay == "2026-11-22")
        #expect(night.source.id == watch.id)
        #expect(Set(night.otherSources.map(\.id)) == [phone.id, app.id])
        #expect(night.inBedStart == t("2026-11-21T22:50:00+01:00"))
        // The app only wrote "asleep", so the iPhone's in-bed is the night's window.
        #expect(night.inBedOrigin == .device)
        #expect(result.inBedOnly.isEmpty)

        let m = NightMetrics(night: night)
        #expect(m.asleepMinutes == 7 * 60 + 30 - 11)
        #expect(m.latencyMinutes == 20)
        #expect(m.wasoMinutes == 11)
        #expect(m.awakenings == 1)
        #expect(m.deepMinutes == 50)
        #expect(m.remMinutes == 89 + 70)
        #expect(m.remLatencyMinutes == 141)
        #expect(m.hasStages)
        #expect(abs(m.efficiency - m.asleepMinutes / (8 * 60 + 5)) < 1e-9)
    }

    @Test func priorityListWins() throws {
        let result = NightBuilder.build(sampleNight(), sources: [watch, phone, app], priority: [app.id], clock: clock)
        let night = try #require(result.nights.first)
        #expect(night.source.id == app.id)
        #expect(!night.hasStages)
        #expect(NightMetrics(night: night).asleepMinutes == 480)
    }

    @Test func ignoredSourceIsLeftOut() throws {
        let result = NightBuilder.build(sampleNight(), sources: [watch, phone, app], ignored: [watch.id], clock: clock)
        #expect(try #require(result.nights.first).source.id == app.id)
    }

    @Test func napsAndSplitNights() {
        let samples = [
            // Night in two parts with a 2-hour gap: one night.
            s("2026-11-21T22:30:00+01:00", "2026-11-22T01:30:00+01:00", .asleep, watch),
            s("2026-11-22T03:30:00+01:00", "2026-11-22T07:00:00+01:00", .asleep, watch),
            // Afternoon nap.
            s("2026-11-22T14:00:00+01:00", "2026-11-22T14:25:00+01:00", .asleep, watch),
            // Late riser: 03:00 → 12:30 is still the night of the 23rd.
            s("2026-11-23T03:00:00+01:00", "2026-11-23T12:30:00+01:00", .asleep, watch),
        ]
        let result = NightBuilder.build(samples, sources: [watch], clock: clock)
        #expect(result.nights.map(\.wakeDay) == ["2026-11-22", "2026-11-23"])
        #expect(abs((result.nights.first?.asleepMinutes ?? 0) - 390) < 0.001, "\(String(describing: result.nights.first?.asleepMinutes))")
        #expect(result.naps.count == 1)
        #expect(result.naps.first?.asleepMinutes == 25)
    }

    @Test func clockHelpers() {
        #expect(ClockMinutes.mean([23 * 60 + 30, 30]) == 0)
        #expect(ClockMinutes.text(1400) == "23:20")
        #expect(ClockMinutes.parse("6:50") == 410)
        #expect(ClockMinutes.signedDifference(10, 1430) == 20)
        #expect(clock.weekday("2026-11-22") == 7)
        #expect(clock.weekday("2026-11-23") == 1)
        #expect(clock.date(day: "2026-11-22", minutes: -40) == t("2026-11-21T23:20:00+01:00"))
        // Summer time: still the local clock.
        #expect(clock.minutesAfterMidnight(t("2026-07-01T06:50:00+02:00")) == 410)
    }

    @Test func germanDisplayTexts() {
        #expect(SleepStage.allCases.map(\.title) == ["Wach", "REM-Schlaf", "Kernschlaf", "Tiefschlaf", "Schlaf", "Im Bett"])
        #expect(ScheduleDay(weekday: 1, wake: 400, bedtime: 1350, alarmOn: true).name == "Montag")
        #expect(ScheduleDay(weekday: 7, wake: 480, bedtime: 1410, alarmOn: false).shortName == "So")
        #expect(ScheduleDay.shortNames == ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
        #expect(NightOrigin.alarm.title == "Serena-Wecker")
        #expect(AlarmDevices.watchWithPhoneBackup.title == "Watch, iPhone als Reserve")
        #expect(SourceKind.band.title == "Armband")
        // Tags: the stored id stays English, the title is German; imports find a tag by id, German or old English title.
        #expect(NightTag.title(of: "caffeine_late") == "Koffein nach 14 Uhr")
        #expect(NightTag.title(of: "custom:Sauna") == "Sauna")
        #expect(NightTag.normalized("Gedankenkreisen") == "worry")
        #expect(NightTag.normalized("alcohol") == "alcohol")
        #expect(NightTag.normalized("Racing thoughts") == "worry")
        #expect(NightTag.normalized("Sauna am Abend") == "custom:Sauna am Abend")
        #expect(Set(NightTag.all.map(\.group)) == ["Konsum", "Körper", "Kopf", "Umgebung", "Nacht"])
        // Habits: German titles on screen, the exchange titles unchanged.
        let windDown = HabitCatalog.builtIn(HabitCatalog.windDown)
        #expect(windDown?.title == "Abendroutine")
        #expect(windDown?.germanTitle == "Abendroutine erledigt")
        #expect(CustomRoutine(title: "Lesen").definition.why == "Deine eigene Routine.")
    }
}
