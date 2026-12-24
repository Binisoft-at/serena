import Foundation
import Testing
@testable import SerenaCore

private let bfClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

private func bfAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

/// "2026-12-22" + "07:00" in Vienna.
private func bfTime(_ day: String, _ clock: String) -> Date {
    bfClock.date(day: day, minutes: ClockMinutes.parse(clock)!)!
}

private func bfNight(_ day: String, score: Int = 82, basis: SerenaBrief.Basis? = .health,
                     device: SerenaBrief.Device? = .phone, wake: String = "06:35") -> SerenaBrief.LastNight {
    SerenaBrief.LastNight(wakeDay: day, score: score, label: ScoreLabel(score: score).title, asleepMinutes: 432,
                          headline: "Gut geschlafen", bedtime: bfTime(bfClock.day(day, adding: -1), "22:50"),
                          wakeTime: bfTime(day, wake), basis: basis, device: device,
                          sourceName: basis == .health ? "Apple Watch" : "Schlaftagebuch",
                          contributors: [
                              ScoreContributor(id: "duration", title: "Schlafdauer", score: 90, weight: 0.4,
                                               valueText: "7 h 12 min von 7 h 50 min", explanation: "Fast genug."),
                              ScoreContributor(id: "continuity", title: "Durchschlafen", score: 100, weight: 0.25,
                                               valueText: "96 %", explanation: "Ruhig."),
                              ScoreContributor(id: "timing", title: "Schlafzeitpunkt", score: 60, weight: 0.25,
                                               valueText: "40 min später", explanation: "Später als sonst."),
                              ScoreContributor(id: "depth", title: "Tief- & REM-Schlaf", score: 80, weight: 0.05,
                                               valueText: "18 % / 22 %", explanation: "Im Rahmen."),
                              ScoreContributor(id: "latency", title: "Einschlafzeit", score: 100, weight: 0.05,
                                               valueText: "9 min", explanation: "Rasch."),
                          ])
}

/// Tonight for the night of `wakeDay`: wind-down 22:00 and lights-out 22:45 the evening before, alarm 06:30.
private func bfTonight(_ wakeDay: String, alarmOn: Bool = true, windDown: String = "22:00",
                       lightsOut: String = "22:45") -> SerenaBrief.Tonight {
    let evening = bfClock.day(wakeDay, adding: -1)
    return SerenaBrief.Tonight(wakeDay: wakeDay, windDownAt: bfTime(evening, windDown),
                               lightsOutAt: bfTime(evening, lightsOut), wakeAt: bfTime(wakeDay, "06:30"),
                               alarmOn: alarmOn, smartWindowMinutes: 25, needMinutes: 470)
}

private func brief(_ night: SerenaBrief.LastNight?, tonight: SerenaBrief.Tonight?, inBedSince: Date? = nil,
                   debt: Double? = 30, healthIsUsual: Bool? = true,
                   generatedAt: Date = bfTime("2026-12-22", "06:00")) -> SerenaBrief {
    SerenaBrief(generatedAt: generatedAt, lastNight: night, debtMinutes: debt, tonight: tonight, inBedSince: inBedSince,
                healthIsUsual: healthIsUsual)
}

@Suite("Brief faces and the watch's merge")
struct BriefFaceTests {
    // MARK: merged

    @Test func theIPhonesHealthValueWinsThenTheWatchsHealthValue() throws {
        let today = "2026-12-22"
        let phoneHealth = brief(bfNight(today, score: 80), tonight: bfTonight("2026-12-23"), debt: 40)
        let watchHealth = brief(bfNight(today, score: 83, device: .watch), tonight: nil, debt: nil)
        let phoneDiary = brief(bfNight(today, score: 71, basis: .diary), tonight: bfTonight("2026-12-23"), debt: 50)
        let phoneOld = brief(bfNight(today, score: 74, basis: nil, device: nil), tonight: bfTonight("2026-12-23"))
        let watchDiary = brief(bfNight(today, score: 70, basis: .diary, device: .watch), tonight: nil, debt: nil)

        #expect(SerenaBrief.merged(phone: phoneHealth, watch: watchHealth, today: today)?.lastNight?.score == 80)
        #expect(SerenaBrief.merged(phone: phoneDiary, watch: watchHealth, today: today)?.lastNight?.score == 83)
        #expect(SerenaBrief.merged(phone: phoneOld, watch: watchHealth, today: today)?.lastNight?.score == 83)
        #expect(SerenaBrief.merged(phone: phoneDiary, watch: watchDiary, today: today)?.lastNight?.score == 71)
        #expect(SerenaBrief.merged(phone: phoneOld, watch: watchDiary, today: today)?.lastNight?.score == 74)
        #expect(SerenaBrief.merged(phone: nil, watch: watchDiary, today: today)?.lastNight?.score == 70)

        // The debt comes with the night; tonight and the score basis from the iPhone.
        let watchWins = try #require(SerenaBrief.merged(phone: phoneDiary, watch: watchHealth, today: today))
        #expect(watchWins.debtMinutes == nil)
        #expect(watchWins.tonight == phoneDiary.tonight)
        let phoneWins = try #require(SerenaBrief.merged(phone: phoneHealth, watch: watchHealth, today: today))
        #expect(phoneWins.debtMinutes == 40)
    }

    @Test func aNewerDayWinsAndAFutureDayIsIgnored() throws {
        let today = "2026-12-22"
        let phoneYesterday = brief(bfNight("2026-12-21", score: 88), tonight: bfTonight("2026-12-22"), debt: 20,
                                   generatedAt: bfTime("2026-12-21", "21:00"))
        let watchToday = brief(bfNight(today, score: 66, basis: .diary, device: .watch), tonight: nil, debt: nil,
                               generatedAt: bfTime(today, "06:40"))
        let merged = try #require(SerenaBrief.merged(phone: phoneYesterday, watch: watchToday, today: today))
        #expect(merged.lastNight?.wakeDay == today)
        #expect(merged.lastNight?.score == 66)
        #expect(merged.generatedAt == bfTime(today, "06:40"))
        #expect(merged.tonight == phoneYesterday.tonight)

        let phoneFuture = brief(bfNight("2026-12-23", score: 90), tonight: bfTonight("2026-12-24"))
        #expect(SerenaBrief.merged(phone: phoneFuture, watch: watchToday, today: today)?.lastNight?.score == 66)
        let onlyFuture = try #require(SerenaBrief.merged(phone: phoneFuture, watch: nil, today: today))
        #expect(onlyFuture.lastNight == nil)
        #expect(onlyFuture.debtMinutes == nil)
        #expect(SerenaBrief.merged(phone: nil, watch: nil, today: today) == nil)
    }

    @Test func mergeKeepsWhatOnlyTheIPhoneHas() throws {
        var phone = brief(bfNight("2026-12-21"), tonight: bfTonight("2026-12-22"),
                          inBedSince: bfTime("2026-12-21", "22:50"), healthIsUsual: true)
        phone.scoreBasis = ScoreBasis(wakeDay: "2026-12-22", needMinutes: 470, regularMidpoint: 180, regularWake: 400,
                                      madeAt: bfTime("2026-12-21", "21:00"))
        let watch = brief(bfNight("2026-12-22", device: .watch), tonight: nil, healthIsUsual: nil)
        let merged = try #require(SerenaBrief.merged(phone: phone, watch: watch, today: "2026-12-22"))
        #expect(merged.scoreBasis == phone.scoreBasis)
        #expect(merged.healthIsUsual == true)
        #expect(merged.inBedSince == phone.inBedSince)
        #expect(merged.lastNight?.device == .watch)
    }

    // MARK: Faces

    @Test func facesThroughOneMorning() {
        let yesterday = "2026-12-21"
        let today = "2026-12-22"
        // Last evening's brief: yesterday's night, tonight = the night ending this morning, in bed since 22:50.
        let evening = brief(bfNight(yesterday), tonight: bfTonight(today), inBedSince: bfTime(yesterday, "22:50"))
        #expect(evening.face(at: bfTime(yesterday, "21:30"), clock: bfClock)
            == .evening(lightsOutAt: bfTime(yesterday, "22:45"), alarmAt: bfTime(today, "06:30")))
        #expect(evening.face(at: bfTime(today, "03:00"), clock: bfClock)
            == .night(alarmAt: bfTime(today, "06:30"), inBedSince: bfTime(yesterday, "22:50")))

        // Not in bed (no "Ins Bett"): after lights-out it is night until 05:00 all the same.
        var notInBed = evening
        notInBed.inBedSince = nil
        #expect(notInBed.face(at: bfTime(today, "03:00"), clock: bfClock)
            == .night(alarmAt: bfTime(today, "06:30"), inBedSince: nil))
        #expect(notInBed.face(at: bfTime(today, "05:30"), clock: bfClock) == .pending)

        // This morning's night arrived.
        let morning = brief(bfNight(today), tonight: bfTonight("2026-12-23"))
        #expect(morning.face(at: bfTime(today, "07:00"), clock: bfClock) == .score(bfNight(today)))
        #expect(morning.face(at: bfTime(today, "13:00"), clock: bfClock) == .score(bfNight(today)))
        #expect(morning.face(at: bfTime(today, "13:00"), clock: bfClock).score == 82)
        // From the evening start (wind-down 22:00 − 60 min) no number.
        #expect(morning.face(at: bfTime(today, "21:00"), clock: bfClock)
            == .evening(lightsOutAt: bfTime(today, "22:45"), alarmAt: bfTime("2026-12-23", "06:30")))
        #expect(morning.face(at: bfTime(today, "21:00"), clock: bfClock).score == nil)
        #expect(morning.face(at: bfTime(today, "23:30"), clock: bfClock)
            == .night(alarmAt: bfTime("2026-12-23", "06:30"), inBedSince: nil))

        // Only yesterday's night in the day: missing, with yesterday as the previous night.
        let stale = brief(bfNight(yesterday), tonight: bfTonight("2026-12-23"))
        #expect(stale.face(at: bfTime(today, "13:00"), clock: bfClock) == .missing(previous: bfNight(yesterday)))
    }

    @Test func yesterdaysNightIsNeverTheScore() {
        let today = "2026-12-22"
        let briefs = [
            brief(bfNight("2026-12-21"), tonight: bfTonight("2026-12-23")),
            brief(bfNight("2026-12-21"), tonight: bfTonight(today)),
            brief(bfNight("2026-12-21"), tonight: nil),
            brief(bfNight("2026-12-21"), tonight: nil, inBedSince: bfTime("2026-12-21", "23:00")),
        ]
        for brief in briefs {
            for minutes in stride(from: 0, to: 24 * 60, by: 15) {
                let face = brief.face(at: bfClock.date(day: today, minutes: minutes)!, clock: bfClock)
                #expect(face.score == nil)
                if case .score = face { Issue.record("yesterday shown as last night at \(minutes)") }
            }
        }
    }

    @Test func oldNightsAndNoNights() {
        let today = "2026-12-22"
        let old = brief(bfNight("2026-12-14"), tonight: bfTonight("2026-12-23"))
        #expect(old.face(at: bfTime(today, "13:00"), clock: bfClock) == .missing(previous: nil))
        let weekOld = brief(bfNight("2026-12-15"), tonight: bfTonight("2026-12-23"))
        #expect(weekOld.face(at: bfTime(today, "13:00"), clock: bfClock) == .missing(previous: bfNight("2026-12-15")))
        #expect(old.face(at: bfTime(today, "08:00"), clock: bfClock) == .pending)

        let nothing = brief(nil, tonight: bfTonight("2026-12-23"))
        #expect(nothing.face(at: bfTime(today, "08:00"), clock: bfClock) == .empty)
        #expect(nothing.face(at: bfTime(today, "13:00"), clock: bfClock) == .empty)
        // The evening is calm with or without nights.
        #expect(nothing.face(at: bfTime(today, "21:30"), clock: bfClock)
            == .evening(lightsOutAt: bfTime(today, "22:45"), alarmAt: bfTime("2026-12-23", "06:30")))
    }

    @Test func aStaleTonightDoesNotMoveTheEvening() {
        let today = "2026-12-22"
        // Nobody refreshed the brief since last evening: its tonight already ended at 06:30.
        let stale = brief(bfNight(today), tonight: bfTonight(today, windDown: "23:30", lightsOut: "23:59"))
        // Without a current plan the evening starts at 18:00, and nothing of the old plan shows.
        #expect(stale.face(at: bfTime(today, "17:30"), clock: bfClock) == .score(bfNight(today)))
        #expect(stale.face(at: bfTime(today, "19:00"), clock: bfClock) == .evening(lightsOutAt: nil, alarmAt: nil))
        #expect(stale.face(at: bfTime("2026-12-23", "01:00"), clock: bfClock) == .night(alarmAt: nil, inBedSince: nil))
    }

    @Test func alarmOffAndAnOldOpenNight() {
        let today = "2026-12-22"
        let free = brief(bfNight(today), tonight: bfTonight("2026-12-23", alarmOn: false))
        #expect(free.face(at: bfTime(today, "21:30"), clock: bfClock)
            == .evening(lightsOutAt: bfTime(today, "22:45"), alarmAt: nil))
        // An open night older than 18 h no longer counts (NightFlow.openNight).
        let forgotten = brief(bfNight("2026-12-21"), tonight: bfTonight("2026-12-23"),
                              inBedSince: bfTime("2026-12-21", "13:00"))
        #expect(forgotten.face(at: bfTime(today, "13:00"), clock: bfClock) == .missing(previous: bfNight("2026-12-21")))
        #expect(forgotten.face(at: bfTime("2026-12-21", "23:00"), clock: bfClock).score == nil)
    }

    @Test func theMeasuredNightEndsAnOpenNightNobodyClosed() {
        let yesterday = "2026-12-21"
        let today = "2026-12-22"
        // "Ins Bett" at 23:00, the watch measured the night until 08:30, nobody tapped "Ich bin wach" (weekend, no
        // Serena alarm): the morning shows the number, not "Gute Nacht" until 17:00.
        let since = bfTime(yesterday, "23:00")
        let forgotten = brief(bfNight(today, wake: "08:30"), tonight: bfTonight("2026-12-23", alarmOn: false),
                              inBedSince: since)
        for time in ["09:00", "11:00", "14:00", "16:50"] {
            #expect(forgotten.face(at: bfTime(today, time), clock: bfClock) == .score(bfNight(today, wake: "08:30")),
                    "at \(time)")
        }
        #expect(forgotten.endsOpenNight(since: since, at: bfTime(today, "09:00"), clock: bfClock))
        // The slim brief of the complications decides alike.
        #expect(forgotten.forWidgets().face(at: bfTime(today, "09:00"), clock: bfClock).score == 82)
        // Before 05:00 an open night stays night, even with a night saved in the middle of it.
        let early = brief(bfNight(today, wake: "03:10"), tonight: bfTonight(today), inBedSince: since)
        #expect(early.face(at: bfTime(today, "04:00"), clock: bfClock)
            == .night(alarmAt: bfTime(today, "06:30"), inBedSince: since))
        // Back to bed after the wake-up (a nap): night again.
        let nap = bfTime(today, "14:00")
        let napping = brief(bfNight(today, wake: "08:30"), tonight: bfTonight("2026-12-23"), inBedSince: nap)
        #expect(!napping.endsOpenNight(since: nap, at: bfTime(today, "14:30"), clock: bfClock))
        #expect(napping.face(at: bfTime(today, "14:30"), clock: bfClock)
            == .night(alarmAt: bfTime("2026-12-23", "06:30"), inBedSince: nap))
        // Yesterday's night never ends tonight's open night.
        let stale = brief(bfNight(yesterday), tonight: bfTonight(today), inBedSince: since)
        #expect(!stale.endsOpenNight(since: since, at: bfTime(today, "09:00"), clock: bfClock))
    }

    @Test func aDiaryNightWaitsForHealthUntilNoon() {
        let today = "2026-12-22"
        let diary = bfNight(today, score: 71, basis: .diary)
        let waiting = brief(diary, tonight: bfTonight("2026-12-23"), healthIsUsual: true)
        #expect(waiting.face(at: bfTime(today, "07:00"), clock: bfClock) == .pending)
        #expect(waiting.face(at: bfTime(today, "11:59"), clock: bfClock) == .pending)
        #expect(waiting.face(at: bfTime(today, "12:00"), clock: bfClock) == .score(diary))
        // A diary user sees it at once; so does a brief from an older build.
        let diaryUser = brief(diary, tonight: bfTonight("2026-12-23"), healthIsUsual: false)
        #expect(diaryUser.face(at: bfTime(today, "07:00"), clock: bfClock) == .score(diary))
        let older = brief(diary, tonight: bfTonight("2026-12-23"), healthIsUsual: nil)
        #expect(older.face(at: bfTime(today, "07:00"), clock: bfClock) == .score(diary))
        // A Health night never waits.
        let health = brief(bfNight(today), tonight: bfTonight("2026-12-23"), healthIsUsual: true)
        #expect(health.face(at: bfTime(today, "07:00"), clock: bfClock) == .score(bfNight(today)))
        // The wait is decided on the slim brief of the complications, too.
        #expect(waiting.forWidgets().face(at: bfTime(today, "07:00"), clock: bfClock) == .pending)
        #expect(waiting.faceChanges(after: bfTime(today, "07:00"), clock: bfClock).first == bfTime(today, "12:00"))
    }

    // MARK: Face changes

    @Test func faceChangesAreTheRealChangesOnly() {
        let today = "2026-12-22"
        let morning = brief(bfNight(today), tonight: bfTonight("2026-12-23"))
        let start = bfTime(today, "07:00")
        let changes = morning.faceChanges(after: start, clock: bfClock)
        // 12:00 keeps the score (morning → day), midnight keeps the night: only the evening start, lights-out + 60 s
        // and 05:00 (the night is over, this morning's night isn't there yet).
        #expect(changes == [bfTime(today, "21:00"), bfTime(today, "22:46"), bfTime("2026-12-23", "05:00")])
        var previous = start
        var shown = morning.face(at: start, clock: bfClock)
        for change in changes {
            #expect(change > previous)
            #expect(change.timeIntervalSince(previous) >= BriefFace.minimumSpacing)
            #expect(change <= start.addingTimeInterval(86_400))
            let face = morning.face(at: change, clock: bfClock)
            #expect(face != shown)
            previous = change
            shown = face
        }
        // Nothing changes in a window without a boundary.
        #expect(morning.faceChanges(after: bfTime(today, "13:00"), within: 3600, clock: bfClock).isEmpty)
    }

    @Test func changesCloserThanFiveMinutesAreSpacedOut() {
        let today = "2026-12-22"
        // Evening start 21:00, lights-out 21:02: the night face follows 5 min after the evening one.
        let tight = brief(bfNight(today), tonight: bfTonight("2026-12-23", windDown: "22:00", lightsOut: "21:02"))
        let changes = tight.faceChanges(after: bfTime(today, "20:00"), within: 2 * 3600, clock: bfClock)
        #expect(changes == [bfTime(today, "21:00"), bfTime(today, "21:05")])
        #expect(tight.face(at: bfTime(today, "21:05"), clock: bfClock)
            == .night(alarmAt: bfTime("2026-12-23", "06:30"), inBedSince: nil))
        // A change within 5 min of now is taken 5 min after now.
        let soon = tight.faceChanges(after: bfTime(today, "20:58"), within: 3600, clock: bfClock)
        #expect(soon.first == bfTime(today, "21:03"))
    }

    // MARK: What the faces say

    @Test func whyLineAndLostPoints() {
        let night = bfNight("2026-12-22")
        #expect(night.weakest?.id == "timing")
        #expect(night.whyLine == "Am meisten gekostet: Schlafzeitpunkt")
        #expect(night.contributorsByLoss.map(\.id) == ["timing", "duration", "depth", "continuity", "latency"])
        #expect(night.contributorsByLoss.map(\.lostPoints) == [10, 4, 1, 0, 0])
        var calm = night
        calm.contributors = calm.contributors?.map { part in
            var part = part
            part.score = max(part.score, 80)
            return part
        }
        #expect(calm.whyLine == "Gut geschlafen")
        calm.headline = nil
        #expect(calm.whyLine == nil)
        var old = night
        old.contributors = nil
        #expect(old.weakest == nil)
        #expect(old.contributorsByLoss.isEmpty)
    }

    // MARK: The App Group file and decoding

    @Test func forWidgetsKeepsOnlyWhatTheFacesShow() throws {
        var full = brief(bfNight("2026-12-22"), tonight: bfTonight("2026-12-23"), inBedSince: nil)
        full.scoreBasis = ScoreBasis(wakeDay: "2026-12-23", needMinutes: 470, regularMidpoint: 185, regularWake: 395,
                                     madeAt: bfTime("2026-12-22", "06:00"))
        let slim = full.forWidgets()
        #expect(slim.scoreBasis == nil)
        #expect(slim.lastNight?.contributors == nil)
        #expect(slim.lastNight?.sourceName == nil)
        #expect(slim.lastNight?.device == nil)
        #expect(slim.lastNight?.basis == .health)
        #expect(slim.lastNight?.score == 82)
        #expect(slim.lastNight?.label == full.lastNight?.label)
        #expect(slim.lastNight?.headline == full.lastNight?.headline)
        #expect(slim.lastNight?.wakeTime == full.lastNight?.wakeTime)
        #expect(slim.lastNight?.bedtime == nil)
        #expect(slim.tonight?.windDownAt == full.tonight?.windDownAt)
        #expect(slim.tonight?.lightsOutAt == full.tonight?.lightsOutAt)
        #expect(slim.tonight?.wakeAt == full.tonight?.wakeAt)
        #expect(slim.tonight?.alarmOn == full.tonight?.alarmOn)
        #expect(slim.tonight?.needMinutes == nil)
        #expect(full.debtMinutes != nil)
        #expect(slim.debtMinutes == nil)
        #expect(slim.healthIsUsual == true)
        let json = try #require(String(data: JSONEncoder().encode(slim), encoding: .utf8))
        for key in ["contributors", "scoreBasis", "sourceName", "regularMidpoint", "explanation", "device",
                    "needMinutes", "debtMinutes", "bedtime", "isApproximate"] {
            #expect(!json.contains(key), "\(key) in brief.json")
        }
        // Every face reads the same from the slim brief.
        for minutes in stride(from: 0, to: 24 * 60, by: 30) {
            let moment = bfClock.date(day: "2026-12-22", minutes: minutes)!
            let fullFace = full.face(at: moment, clock: bfClock)
            let slimFace = slim.face(at: moment, clock: bfClock)
            #expect(fullFace.score == slimFace.score)
            #expect(full.faceChanges(after: moment, clock: bfClock) == slim.faceChanges(after: moment, clock: bfClock))
        }
    }

    @Test func eachDeviceKeepsOnlyWhatItsOwnSurfacesShow() throws {
        let full = brief(bfNight("2026-12-22"), tonight: bfTonight("2026-12-23"), inBedSince: nil)
        // The watch: the complications follow BriefFace, so every face and change reads the same; no headline.
        let watch = full.forWidgets(on: .watch)
        #expect(full.lastNight?.headline != nil)
        #expect(watch.lastNight?.headline == nil)
        #expect(watch.lastNight?.wakeTime == full.lastNight?.wakeTime)
        #expect(watch.lastNight?.basis == .health)
        #expect(watch.healthIsUsual == true)
        for minutes in stride(from: 0, to: 24 * 60, by: 30) {
            let moment = bfClock.date(day: "2026-12-22", minutes: minutes)!
            #expect(full.face(at: moment, clock: bfClock).score == watch.face(at: moment, clock: bfClock).score)
            #expect(full.faceChanges(after: moment, clock: bfClock) == watch.faceChanges(after: moment, clock: bfClock))
        }
        // The iPhone: the widgets show the headline and don't follow BriefFace.
        let phone = full.forWidgets(on: .phone)
        #expect(phone.lastNight?.headline == full.lastNight?.headline)
        #expect(phone.lastNight?.score == 82)
        #expect(phone.lastNight?.asleepMinutes == full.lastNight?.asleepMinutes)
        #expect(phone.tonight?.wakeAt == full.tonight?.wakeAt)
        let json = try #require(String(data: JSONEncoder().encode(phone), encoding: .utf8))
        for key in ["wakeTime", "basis", "healthIsUsual", "scoreBasis", "contributors", "debtMinutes"] {
            #expect(!json.contains("\"\(key)\""), "\(key) in the iPhone's brief.json")
        }
    }

    @Test func briefsFromAnOlderBuildStillDecode() throws {
        // The format before this version: no basis, device, source, contributors, score basis.
        let old = """
        {"generatedAt":788000000,"debtMinutes":25,"inBedSince":788010000,
         "lastNight":{"wakeDay":"2026-12-22","score":84,"label":"Gut","asleepMinutes":452,"headline":"Ruhig",
                      "bedtime":787960000,"wakeTime":787990000},
         "tonight":{"wakeDay":"2026-12-23","windDownAt":788030000,"lightsOutAt":788032000,"wakeAt":788060000,
                    "alarmOn":true,"smartWindowMinutes":25,"needMinutes":470}}
        """
        let decoded = try JSONDecoder().decode(SerenaBrief.self, from: Data(old.utf8))
        #expect(decoded.lastNight?.score == 84)
        #expect(decoded.lastNight?.headline == "Ruhig")
        #expect(decoded.lastNight?.basis == nil)
        #expect(decoded.lastNight?.contributors == nil)
        #expect(decoded.scoreBasis == nil)
        #expect(decoded.healthIsUsual == nil)
        #expect(decoded.tonight?.needMinutes == 470)
        #expect(decoded.inBedSince == Date(timeIntervalSinceReferenceDate: 788_010_000))

        // A value a newer build may write reads as nil instead of failing the brief.
        let newer = """
        {"generatedAt":788000000,"healthIsUsual":"sometimes","scoreBasis":{"wakeDay":7},
         "lastNight":{"wakeDay":"2026-12-22","score":84,"asleepMinutes":452,"basis":"ring","device":"tablet",
                      "contributors":"none"}}
        """
        let lenient = try JSONDecoder().decode(SerenaBrief.self, from: Data(newer.utf8))
        #expect(lenient.lastNight?.score == 84)
        #expect(lenient.lastNight?.basis == nil)
        #expect(lenient.lastNight?.device == nil)
        #expect(lenient.lastNight?.contributors == nil)
        #expect(lenient.scoreBasis == nil)
        #expect(lenient.healthIsUsual == nil)
    }

    @Test func theNewFieldsRoundTrip() throws {
        var full = brief(bfNight("2026-12-22", device: .watch), tonight: bfTonight("2026-12-23"),
                         inBedSince: bfTime("2026-12-22", "22:50"))
        full.scoreBasis = ScoreBasis(wakeDay: "2026-12-23", needMinutes: 470, regularMidpoint: 185, regularWake: nil,
                                     madeAt: bfTime("2026-12-22", "21:00"))
        let data = try JSONEncoder().encode(full)
        #expect(try JSONDecoder().decode(SerenaBrief.self, from: data) == full)

        // Re-made a minute later with the same content: nothing to send or reload.
        var later = full
        later.generatedAt = full.generatedAt.addingTimeInterval(60)
        later.scoreBasis?.madeAt = bfTime("2026-12-22", "21:01")
        #expect(later.hasSameContent(as: full))
        later.scoreBasis?.needMinutes = 480
        #expect(!later.hasSameContent(as: full))
    }
}
