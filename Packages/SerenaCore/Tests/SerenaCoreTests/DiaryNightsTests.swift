import Foundation
import Testing
@testable import SerenaCore

/// Serena's nights (`NightFlow.nights`): one rule for the diary, the analysis and Thalia – naps past noon are
/// no nights, separate sleeps of one wake day are parts of one night, an open second part waits for the
/// wake-up, copies merge alike on every device, and the night keeps the id of the record with its times.
/// Neutral example data only.
@Suite("Diary nights")
struct DiaryNightsTests {
    struct FlowError: Error {
        let message: String
    }

    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func at(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// "2026-11-21T23:20" in Vienna (November: +01:00).
    func t(_ text: String) -> Date { at(text + ":00+01:00") }

    /// A night as "Ins Bett" at `bed` and "Ich bin wach" at `up` record it (the wake day from the flow).
    func tapped(bed: String, up: String, nights: [NightLog] = []) throws -> NightLog {
        guard case .start(let wakeDay) = NightFlow.bedAction(at: t(bed), nights: nights, clock: clock) else {
            throw FlowError(message: "\"Ins Bett\" at \(bed) should start a new night")
        }
        return NightFlow.wakeUp(NightFlow.startNight(at: t(bed), wakeDay: wakeDay), at: t(up), clock: clock)
    }

    func night(_ records: [NightLog], _ day: String = "2026-11-22") -> NightLog? {
        NightFlow.nights(records, clock: clock)[day]
    }

    /// Thalia's facts of the same records (every extra on) – the diary must say the same.
    func facts(_ records: [NightLog], _ day: String = "2026-11-22") -> [ExchangeFact] {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 420
        let input = ThaliaFeed.Input(nights: records, checks: [], routines: [], settings: settings)
        return ThaliaFeed.facts(input, days: [day], clock: clock)[day] ?? []
    }

    /// The night 23:20–06:50 and a nap 11:30–12:30 of the same wake day.
    func nightAndNap() throws -> (night: NightLog, nap: NightLog) {
        let night = try tapped(bed: "2026-11-21T23:20", up: "2026-11-22T06:50")
        let nap = try tapped(bed: "2026-11-22T11:30", up: "2026-11-22T12:30", nights: [night])
        return (night, nap)
    }

    /// Up at 01:00, back in bed only at 04:30 (more than three hours: a second record), up at 07:00.
    func twoBlocks() throws -> (first: NightLog, second: NightLog) {
        let first = try tapped(bed: "2026-11-21T23:00", up: "2026-11-22T01:00")
        let second = try tapped(bed: "2026-11-22T04:30", up: "2026-11-22T07:00", nights: [first])
        return (first, second)
    }

    // 1. A nap that starts before noon shares the night's wake day: it never stands in for the night.
    @Test func aNapPastNoonKeepsTheNight() throws {
        let (night, nap) = try nightAndNap()
        #expect(nap.wakeDay == "2026-11-22")
        for records in [[night, nap], [nap, night]] {
            let diary = try #require(self.night(records))
            #expect(diary.inBedAt == night.inBedAt)
            #expect(diary.wokeAt == night.wokeAt)
            #expect(diary.sleepMinutes == 450)
            #expect(diary.id == night.id)
        }
        // A rating on the nap's record (the check-in after it) is the day's rating.
        var rated = nap
        rated.quality = 3
        #expect(self.night([night, rated])?.qualityValue == 3)
        #expect(self.night([night, rated])?.id == night.id)
    }

    // 2. An afternoon nap belongs to the coming night's wake day and has no times there.
    @Test func anAfternoonNapHasNoTimes() throws {
        let nap = try tapped(bed: "2026-11-22T14:00", up: "2026-11-22T14:40")
        #expect(nap.wakeDay == "2026-11-23")
        let alone = try #require(night([nap], "2026-11-23"))
        #expect(alone.sleepStart == nil && alone.sleepEnd == nil && alone.sleepMinutes == nil)
        let next = try tapped(bed: "2026-11-22T23:10", up: "2026-11-23T06:40")
        let both = try #require(night([nap, next], "2026-11-23"))
        #expect(both.inBedAt == next.inBedAt)
        #expect(both.wokeAt == next.wokeAt)
        #expect(both.id == next.id)
    }

    // 3. Two blocks more than three hours apart: one night of 4 h 30 min asleep, the break awake.
    @Test func twoBlocksAreOneNight() throws {
        let (first, second) = try twoBlocks()
        for records in [[first, second], [second, first]] {
            let diary = try #require(night(records))
            #expect(diary.inBedAt == t("2026-11-21T23:00"))
            #expect(diary.wokeAt == t("2026-11-22T07:00"))
            #expect(diary.parts == [NightPart(start: t("2026-11-21T23:00"), end: t("2026-11-22T01:00")),
                                    NightPart(start: t("2026-11-22T04:30"), end: t("2026-11-22T07:00"))])
            #expect(diary.sleepMinutes == 270)
            #expect(diary.id == second.id)
        }
    }

    // 4. The second block still going on: only the first counts – until the wake-up.
    @Test func anOpenSecondBlockWaitsForTheWakeUp() throws {
        let first = try tapped(bed: "2026-11-21T23:00", up: "2026-11-22T01:00")
        let open = NightFlow.startNight(at: t("2026-11-22T04:30"), wakeDay: "2026-11-22")
        let diary = try #require(night([first, open]))
        #expect(diary.wokeAt == t("2026-11-22T01:00"))
        #expect(diary.sleepMinutes == 120)
        #expect(diary.id == first.id)
        let second = NightFlow.wakeUp(open, at: t("2026-11-22T07:00"), clock: clock)
        #expect(night([first, second])?.sleepMinutes == 270)
        #expect(night([first, second])?.id == second.id)
    }

    // 5. Copies of one night from two devices, changed at the same moment: the same night everywhere.
    @Test func copiesMergeAlikeOnEveryDevice() throws {
        let changed = t("2026-11-22T07:00")
        let one = NightLog(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, wakeDay: "2026-11-22",
                           inBedAt: t("2026-11-21T23:00"), wokeAt: t("2026-11-22T06:00"), modifiedAt: changed)
        let two = NightLog(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, wakeDay: "2026-11-22",
                           inBedAt: t("2026-11-21T22:30"), wokeAt: t("2026-11-22T07:00"), quality: 4, modifiedAt: changed)
        let diary = try #require(night([one, two]))
        #expect(night([two, one]) == diary)
        #expect(diary.id == one.id)
        #expect(diary.inBedAt == one.inBedAt)
        #expect(diary.qualityValue == 4)
    }

    // 6. An ordinary night stays exactly as it is.
    @Test func anOrdinaryNightStaysAsItIs() throws {
        let plain = try tapped(bed: "2026-11-21T23:20", up: "2026-11-22T06:50")
        #expect(NightFlow.nights([plain], clock: clock) == ["2026-11-22": plain])
        var typed = NightLog(wakeDay: "2026-11-23", inBedAt: t("2026-11-22T22:50"), asleepAt: t("2026-11-22T23:10"),
                             wokeAt: t("2026-11-23T06:30"), awakeMinutes: 12, quality: 4, energy: 3, tags: ["stress"],
                             note: "Unruhig", origin: .manual, modifiedAt: t("2026-11-23T07:00"))
        typed.outOfBedAt = t("2026-11-23T06:45")
        #expect(NightFlow.nights([plain, typed], clock: clock) == ["2026-11-22": plain, "2026-11-23": typed])
        // ThaliaFeed uses the same rule.
        #expect(ThaliaFeed.nights([plain, typed], clock: clock) == NightFlow.nights([plain, typed], clock: clock))
    }

    // 7. The nights of nights are the same nights – the diary can read its own result again.
    @Test func theRuleIsIdempotent() throws {
        let (night, nap) = try nightAndNap()
        let (first, second) = try twoBlocks()
        let open = NightFlow.startNight(at: t("2026-11-22T04:30"), wakeDay: "2026-11-22")
        let rating = NightLog(wakeDay: "2026-11-24", quality: 2, origin: .manual)
        for records in [[night, nap], [first, second], [first, open], [rating], [night, nap, rating]] {
            let once = NightFlow.nights(records, clock: clock)
            #expect(NightFlow.nights(Array(once.values), clock: clock) == once)
        }
    }

    // 8. The diary says what Thalia gets: hours, bedtime and wake-up of the same night.
    @Test func theDiaryMatchesThalia() throws {
        let (night, nap) = try nightAndNap()
        let (first, second) = try twoBlocks()
        let open = NightFlow.startNight(at: t("2026-11-22T04:30"), wakeDay: "2026-11-22")
        let copy = NightLog(wakeDay: "2026-11-22", inBedAt: t("2026-11-21T23:25"), quality: 2,
                            modifiedAt: t("2026-11-21T23:25"))
        for records in [[night], [night, nap], [first, second], [first, open], [night, copy]] {
            let diary = try #require(self.night(records))
            let thalia = facts(records)
            #expect(thalia.first { $0.metric == "sleep_h" }?.value == diary.sleepHours)
            #expect(thalia.first { $0.metric == "bedtime" }?.value == diary.sleepStart.map { Double(clock.minutesAfterMidnight($0)) })
            #expect(thalia.first { $0.metric == "wake_time" }?.value == diary.sleepEnd.map { Double(clock.minutesAfterMidnight($0)) })
        }
    }

    // 9. The analysis of the diary's nights: 4 h 30 min for the two blocks, 7 h 30 min despite the nap.
    @Test func theAnalysisCountsTheDiaryNights() throws {
        let (night, nap) = try nightAndNap()
        let (first, second) = try twoBlocks()
        func asleep(_ records: [NightLog]) -> Double? {
            let logs = Array(NightFlow.nights(records, clock: clock).values)
            let input = AnalysisInput(logs: logs, settings: SerenaSettings(), clock: clock, now: t("2026-11-22T13:00"))
            return DayAnalysis.run(input).nights["2026-11-22"]?.asleepMinutes
        }
        #expect(asleep([first, second]) == 270)
        #expect(asleep([second, first]) == 270)
        #expect(asleep([night, nap]) == 450)
        #expect(asleep([nap, night]) == 450)
    }

    // 10. A newer rating-only record (the morning check-in) on the timed night: edits go to the timed record.
    @Test func aRatingOnlyRecordDoesNotTakeTheNight() throws {
        let timed = try tapped(bed: "2026-11-21T23:20", up: "2026-11-22T06:50")
        let rating = NightLog(wakeDay: "2026-11-22", quality: 4, energy: 2, origin: .manual,
                              modifiedAt: t("2026-11-22T07:30"))
        for records in [[timed, rating], [rating, timed]] {
            let diary = try #require(night(records))
            #expect(diary.id == timed.id)
            #expect(diary.qualityValue == 4)
            #expect(diary.energy == 2)
            #expect(diary.sleepMinutes == 450)
        }
        // Only the rating: the night is that record.
        #expect(night([rating])?.id == rating.id)
    }
}
