import Foundation
import Testing
@testable import SerenaCore

private let sbClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let sbEnd = "2026-12-20"
private let sbRecords = DemoSleep.records(endingOn: sbEnd, nights: 45, clock: sbClock)
private let sbLogs = DemoSleep.logs(endingOn: sbEnd, nights: 28, clock: sbClock)

private let sbSettings: SerenaSettings = {
    var settings = SerenaSettings()
    settings.birthYear = 1984
    return settings
}()

private func sbTime(_ day: String, _ minutes: Int) -> Date { sbClock.date(day: day, minutes: minutes)! }

/// The iPhone's brief the evening before the night of `day`, at 21:00: every night before it, and the day's
/// strain and naps (they sit in the night's record), but neither that night nor its diary night yet.
private func eveningBrief(_ day: String, records: [HealthDayRecord] = sbRecords,
                          logs: [NightLog] = sbLogs) -> SerenaBrief {
    var known = records.filter { $0.wakeDay < day }
    if let own = records.first(where: { $0.wakeDay == day }) {
        known.append(HealthDayRecord(wakeDay: day, naps: own.naps, strain: own.strain))
    }
    let now = sbTime(sbClock.day(day, adding: -1), 21 * 60)
    let analysis = DayAnalysis.run(HealthDayRecord.input(known, logs: logs.filter { $0.wakeDay < day },
                                                         settings: sbSettings, clock: sbClock, now: now))
    return SerenaBrief.make(analysis: analysis, story: nil, settings: sbSettings, openNight: nil, clock: sbClock, now: now)
}

/// The iPhone's analysis the morning after, at 11:00, with everything up to the night of `day`.
private func morningAnalysis(_ day: String, records: [HealthDayRecord] = sbRecords,
                             logs: [NightLog] = sbLogs) -> SleepAnalysis {
    DayAnalysis.run(HealthDayRecord.input(records.filter { $0.wakeDay <= day }, logs: logs.filter { $0.wakeDay <= day },
                                          settings: sbSettings, clock: sbClock, now: sbTime(day, 11 * 60)))
}

/// What the watch has: its own reads of the last two days and its diary of the last three.
private func watchNight(_ day: String, records: [HealthDayRecord] = sbRecords, logs: [NightLog] = sbLogs,
                        bases: [ScoreBasis]) -> SerenaBrief.LastNight? {
    let recent = records.filter { $0.wakeDay <= day && $0.wakeDay >= sbClock.day(day, adding: -1) }
    let diary = logs.filter { $0.wakeDay <= day && $0.wakeDay >= sbClock.day(day, adding: -2) }
    return WatchScore.lastNight(wakeDay: day, records: recent, logs: diary, bases: bases, settings: sbSettings,
                                clock: sbClock, now: sbTime(day, 7 * 60 + 50))
}

@Suite("The watch's own score")
struct ScoreBasisTests {
    // MARK: Parity

    /// The basis made the evening before plus the watch's own night give exactly the iPhone's score of the next
    /// morning – contributors, minutes, times and source included – over nights with and without naps, strain,
    /// weekends and diary lights-out.
    @Test func theWatchsScoreEqualsTheIPhones() throws {
        var napped = false
        var strained = false
        var withDiaryTimes = false
        for offset in 0..<14 {
            let day = sbClock.day(sbEnd, adding: -offset)
            let basis = try #require(eveningBrief(day).scoreBasis)
            #expect(basis.wakeDay == day)
            let morning = morningAnalysis(day)
            let analysed = try #require(morning.nights[day])
            let phone = try #require(SerenaBrief.make(analysis: morning, story: nil, settings: sbSettings, openNight: nil,
                                                      clock: sbClock, now: sbTime(day, 11 * 60)).lastNight)
            #expect(phone.wakeDay == day)
            #expect(basis.needMinutes == analysed.need?.totalMinutes)

            let watch = try #require(watchNight(day, bases: [basis]))
            #expect(watch.score == analysed.score?.score, "score of \(day)")
            #expect(watch.contributors == analysed.score?.contributors, "contributors of \(day)")
            #expect(watch.device == .watch)
            #expect(watch.basis == .health)
            #expect(watch.sourceName == "Apple Watch")
            #expect(watch.headline == nil)
            #expect(watch.isApproximate == nil)
            var asPhone = watch
            asPhone.device = phone.device
            asPhone.headline = phone.headline
            #expect(asPhone == phone, "night of \(day)")

            napped = napped || (analysed.need?.napMinutes ?? 0) > 0
            strained = strained || (analysed.need?.strainMinutes ?? 0) > 0
            withDiaryTimes = withDiaryTimes || analysed.usesDiaryTimes
        }
        // The fixture covers the parts that come from the day before.
        #expect(napped)
        #expect(strained)
        #expect(withDiaryTimes)
    }

    @Test func aDiaryOnlyNightScoresAlike() throws {
        let day = sbEnd
        let records = sbRecords.map { record -> HealthDayRecord in
            guard record.wakeDay == day else { return record }
            var copy = record
            copy.night = nil
            return copy
        }
        let basis = try #require(eveningBrief(day, records: records).scoreBasis)
        let morning = morningAnalysis(day, records: records)
        #expect(morning.nights[day]?.isDiaryOnly == true)
        let phone = try #require(SerenaBrief.make(analysis: morning, story: nil, settings: sbSettings, openNight: nil,
                                                  clock: sbClock, now: sbTime(day, 11 * 60)).lastNight)
        #expect(phone.basis == .diary)
        let watch = try #require(watchNight(day, records: records, bases: [basis]))
        #expect(watch.basis == .diary)
        #expect(watch.sourceName == "Schlaftagebuch")
        var asPhone = watch
        asPhone.device = phone.device
        #expect(asPhone == phone)
    }

    @Test func theBriefCarriesTonightsBasis() throws {
        let brief = eveningBrief(sbEnd)
        let basis = try #require(brief.scoreBasis)
        #expect(basis.wakeDay == sbEnd)
        #expect(basis.madeAt == brief.generatedAt)
        #expect(basis.regularMidpoint != nil)
        #expect(basis.regularWake != nil)
        #expect(brief.tonight?.wakeDay == sbEnd)
        #expect(brief.tonight?.needMinutes == basis.needMinutes)
        #expect(brief.healthIsUsual == true)
        // Without an analysis there is nothing to send.
        let empty = SerenaBrief.make(analysis: nil, story: nil, settings: sbSettings, openNight: nil, clock: sbClock,
                                     now: sbTime(sbEnd, 21 * 60))
        #expect(empty.scoreBasis == nil)
        #expect(empty.healthIsUsual == nil)
    }

    // MARK: Which basis

    @Test func anOlderBasisServesThreeDaysAndNeverALaterOne() throws {
        let day = sbEnd
        let exact = try #require(eveningBrief(day).scoreBasis)
        let yesterdays = try #require(eveningBrief(sbClock.day(day, adding: -1)).scoreBasis)
        #expect(exact.isExact(for: day))
        #expect(!yesterdays.isExact(for: day))
        #expect(yesterdays.serves(day))
        // Approximate, but a number.
        let approximate = try #require(watchNight(day, bases: [yesterdays]))
        #expect(approximate.score != nil)
        #expect(approximate.isApproximate == true)
        #expect(try #require(watchNight(day, bases: [exact])).isApproximate == nil)
        // The flag stays out of the App Group file.
        let slim = SerenaBrief(lastNight: approximate).forWidgets()
        #expect(slim.lastNight?.isApproximate == nil)

        func shifted(_ days: Int) -> ScoreBasis {
            var basis = exact
            basis.wakeDay = sbClock.day(day, adding: days)
            return basis
        }
        #expect(shifted(-3).serves(day))
        #expect(!shifted(-4).serves(day))
        #expect(!shifted(1).serves(day))
        #expect(watchNight(day, bases: [shifted(-4)]) == nil)
        #expect(watchNight(day, bases: [shifted(1)]) == nil)
        #expect(watchNight(day, bases: []) == nil)

        #expect(ScoreBasis.best(for: day, in: [shifted(-2), shifted(-1), shifted(1)])?.wakeDay == shifted(-1).wakeDay)
        #expect(ScoreBasis.best(for: day, in: [shifted(-1), exact, shifted(1)]) == exact)
        #expect(ScoreBasis.best(for: day, in: [shifted(-5), shifted(2)]) == nil)
    }

    @Test func onlyAnEndedNightIsScored() throws {
        let day = sbEnd
        let basis = try #require(eveningBrief(day).scoreBasis)
        let record = try #require(sbRecords.first { $0.wakeDay == day })
        let lightsOut = sbTime(sbClock.day(day, adding: -1), 22 * 60 + 40)
        let open = NightLog(wakeDay: day, inBedAt: lightsOut, origin: .tapped)
        // A diary night still open is no night yet …
        #expect(WatchScore.lastNight(night: nil, log: open, basis: basis, settings: sbSettings, clock: sbClock,
                                     now: sbTime(day, 6 * 60)) == nil)
        // … but Health's night is scored, with the open night's lights-out.
        let withOpen = try #require(WatchScore.lastNight(night: record.night, log: open, basis: basis,
                                                         settings: sbSettings, clock: sbClock, now: sbTime(day, 7 * 60)))
        #expect(withOpen.bedtime == lightsOut)
        // A diary night of another day is ignored.
        var other = open
        other.wakeDay = sbClock.day(day, adding: -1)
        let alone = WatchScore.lastNight(night: record.night, log: nil, basis: basis, settings: sbSettings, clock: sbClock,
                                         now: sbTime(day, 7 * 60))
        #expect(WatchScore.lastNight(night: record.night, log: other, basis: basis, settings: sbSettings, clock: sbClock,
                                     now: sbTime(day, 7 * 60)) == alone)
        #expect(WatchScore.lastNight(night: nil, log: nil, basis: basis, settings: sbSettings, clock: sbClock,
                                     now: sbTime(day, 7 * 60)) == nil)
    }

    // MARK: The watch's cache

    @Test func theCacheKeepsTheLatestBasisOfTheNewestThreeNights() throws {
        func basis(_ day: String, need: Int = 470, made minutes: Int) -> ScoreBasis {
            ScoreBasis(wakeDay: day, needMinutes: need, regularMidpoint: 190, regularWake: 400,
                       madeAt: sbTime("2026-12-19", minutes))
        }
        let older = basis("2026-12-20", made: 20 * 60)
        let newer = basis("2026-12-20", need: 485, made: 22 * 60)
        let cache = ScoreBasis.keeping([older, basis("2026-12-19", made: 0), basis("2026-12-18", made: 0)], adding: newer)
        #expect(cache.map(\.wakeDay) == ["2026-12-20", "2026-12-19", "2026-12-18"])
        #expect(cache.first?.needMinutes == 485)
        // An earlier one for the same night doesn't replace a later one.
        #expect(ScoreBasis.keeping([newer], adding: older).first?.needMinutes == 485)
        // The newest three nights, newest first; days that aren't days are dropped.
        let full = ScoreBasis.keeping(cache, adding: basis("2026-12-21", made: 60))
        #expect(full.map(\.wakeDay) == ["2026-12-21", "2026-12-20", "2026-12-19"])
        #expect(ScoreBasis.keeping([], adding: basis("gestern", made: 0)).isEmpty)

        let data = try #require(ScoreBasis.encoded(full))
        #expect(ScoreBasis.decodedList(data) == full)
        #expect(ScoreBasis.decodedList(Data("kaputt".utf8)).isEmpty)
        #expect(ScoreBasis.decodedList(nil).isEmpty)
        // Lenient: a basis without its optional parts still decodes.
        let minimal = try JSONDecoder().decode(ScoreBasis.self, from: Data(#"{"wakeDay":"2026-12-20","needMinutes":470}"#.utf8))
        #expect(minimal.regularMidpoint == nil)
        #expect(minimal.madeAt == Date(timeIntervalSince1970: 0))
    }

    // MARK: Background refresh schedule

    @Test func refreshesFollowTheMorningsAnchor() {
        let day = "2026-12-22"
        let anchor = sbTime(day, 6 * 60 + 30)
        let tomorrow = sbTime("2026-12-23", 6 * 60 + 30)
        func next(_ now: Date, scored: Bool = false) -> Date {
            WatchScoreSchedule.nextRefresh(now: now, todayHasScore: scored, anchor: anchor, tomorrowAnchor: tomorrow,
                                           clock: sbClock)
        }
        #expect(next(anchor) == sbTime(day, 6 * 60 + 40))
        // Never sooner than 5 minutes from now.
        #expect(next(sbTime(day, 6 * 60 + 38)) == sbTime(day, 6 * 60 + 55))
        // With a score, or after the window: tomorrow's anchor + 10 min.
        #expect(next(sbTime(day, 7 * 60), scored: true) == sbTime("2026-12-23", 6 * 60 + 40))
        #expect(next(sbTime(day, 11 * 60 + 31)) == sbTime("2026-12-23", 6 * 60 + 40))

        // The whole chain of one morning without a score: 8 attempts, at most 3 in any hour, 5+ min apart.
        var attempts: [Date] = []
        var now = anchor
        while attempts.count < 20 {
            let at = next(now)
            #expect(at.timeIntervalSince(now) >= WatchScoreSchedule.minimumLead)
            attempts.append(at)
            if sbClock.day(at) != day { break }
            now = at
        }
        #expect(attempts.count == 9)
        #expect(attempts.last == sbTime("2026-12-23", 6 * 60 + 40))
        let morning = attempts.dropLast()
        for attempt in morning {
            let inHour = morning.filter { $0 >= attempt && $0 < attempt.addingTimeInterval(3600) }
            #expect(inHour.count <= 3)
        }
    }

    @Test func refreshesWithoutAPlan() {
        let day = "2026-12-22"
        // No anchors: 07:00 + 10 min.
        #expect(WatchScoreSchedule.nextRefresh(now: sbTime(day, 5 * 60), todayHasScore: false, anchor: nil,
                                               tomorrowAnchor: nil, clock: sbClock) == sbTime(day, 7 * 60 + 10))
        #expect(WatchScoreSchedule.nextRefresh(now: sbTime(day, 13 * 60), todayHasScore: true, anchor: nil,
                                               tomorrowAnchor: nil, clock: sbClock) == sbTime("2026-12-23", 7 * 60 + 10))
        // Tomorrow's first attempt is still at least 5 minutes ahead.
        let now = sbTime(day, 23 * 60)
        #expect(WatchScoreSchedule.nextRefresh(now: now, todayHasScore: true, anchor: nil,
                                               tomorrowAnchor: now.addingTimeInterval(-8 * 60), clock: sbClock)
            == now.addingTimeInterval(5 * 60))
    }

    @Test func aNightIsSettledOnceHealthHasIt() {
        let day = "2026-12-22"
        func brief(_ basis: SerenaBrief.Basis?, day night: String = day, score: Int? = 80, usual: Bool?) -> SerenaBrief {
            SerenaBrief(generatedAt: sbTime(day, 7 * 60),
                        lastNight: SerenaBrief.LastNight(wakeDay: night, score: score, asleepMinutes: 430, basis: basis),
                        healthIsUsual: usual)
        }
        #expect(brief(.health, usual: true).hasSettledNight(on: day))
        #expect(!brief(.diary, usual: true).hasSettledNight(on: day))
        #expect(brief(.diary, usual: false).hasSettledNight(on: day))
        #expect(brief(nil, usual: nil).hasSettledNight(on: day))
        #expect(!brief(.health, day: "2026-12-21", usual: true).hasSettledNight(on: day))
        #expect(!brief(.health, score: nil, usual: true).hasSettledNight(on: day))
        #expect(!SerenaBrief(generatedAt: sbTime(day, 7 * 60)).hasSettledNight(on: day))
    }

    @Test func theAnchorIsTheWakeSignElseThePlan() {
        let day = "2026-12-22"
        let woke = sbTime(day, 6 * 60 + 12)
        let logs = [NightLog(wakeDay: day, inBedAt: sbTime("2026-12-21", 22 * 60 + 40), wokeAt: woke, origin: .alarm)]
        #expect(WatchScoreSchedule.anchor(wakeDay: day, logs: logs, settings: sbSettings, clock: sbClock) == woke)
        let plan = sbSettings.plan(wakeDay: "2026-12-23", clock: sbClock).wakeDate(clock: sbClock)
        #expect(WatchScoreSchedule.anchor(wakeDay: "2026-12-23", logs: logs, settings: sbSettings, clock: sbClock) == plan)
    }
}
