import Foundation
import Testing
@testable import SerenaCore

private let bqClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

private func bqAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

/// Tuesday 22 Dec. 2026, 14:00: the day before wake day 23 Dec.
private let afternoon = bqAt("2026-12-22T14:00:00+01:00")

/// Every bank factor compared already (5 nights with and without): only check-ups.
private func settledProgress(except: [String: Int] = [:]) -> [InsightFactorProgress] {
    BuddyQuestions.bank.map { question in
        InsightFactorProgress(factor: question.factor, withCount: 5 - (except[question.id] ?? 0), withoutCount: 9,
                              minimumNights: 5)
    }
}

private func row(_ id: String, _ percent: Double) -> ImpactRow {
    ImpactRow(factor: BuddyQuestions.question(id)!.factor, impactPercent: percent, withCount: 6, withoutCount: 12,
              confidence: nil)
}

@Suite("Buddy questions")
struct BuddyQuestionsTests {
    @Test func theBankUsesDiaryTagsAndCalmTexts() {
        let ids = BuddyQuestions.bank.map(\.id)
        #expect(ids == ["caffeine_late", "alcohol", "late_meal", "screens_late", "stress", "worry", "warm_room", "noise",
                        "light", "nap", "late_workout"])
        let tags = Set(NightTag.all.map(\.id))
        #expect(ids.allSatisfy(tags.contains))
        #expect(NightTag.quickCheckInIDs.allSatisfy(tags.contains))
        #expect(NightTag.quickCheckInIDs == ["caffeine_late", "alcohol", "late_meal", "late_workout", "stress", "worry",
                                             "screens_late", "noise"])
        // Outside the check-in only these three stand on their own.
        #expect(BuddyQuestions.bank.filter { !$0.inCheckIn }.map(\.id) == ["warm_room", "light", "nap"])
        for question in BuddyQuestions.bank {
            #expect(question.morning.hasSuffix("?"), "\(question.id)")
            #expect(question.evening?.hasSuffix("?") ?? true, "\(question.id)")
            // Things of the night itself can't be asked the evening before.
            if question.unit == .nights { #expect(question.evening == nil, "\(question.id)") }
            for text in [question.morning, question.evening].compactMap({ $0 }) {
                #expect(!text.contains("!"))
                #expect(BuddyCopy.isCalmForEvening(text), "\(text)")
            }
            // The factor is the flag that covers the tag, or the tag itself.
            switch question.factor.rule {
            case .flag(let flag): #expect(flag.coveredTags == [question.id])
            case .tag(let tag): #expect(tag == question.id)
            default: Issue.record("\(question.id)")
            }
            #expect(!question.levers.isEmpty)
        }
        #expect(BuddyQuestions.question("alcohol")?.morning == "Hast du gestern Alkohol getrunken?")
        #expect(BuddyQuestions.question("alcohol")?.text(.evening) == "Hast du heute Alkohol getrunken?")
        #expect(BuddyQuestions.question("worry")?.text(.evening) == nil)
        #expect(BuddyQuestions.question("exercise") == nil)
    }

    /// Picked only on the day before the wake day, from 12:00, never at night, once.
    @Test func pickedOnTheDayBeforeFromNoon() {
        let context = QuestionContext(settings: SerenaSettings())
        let log = QuestionLog()
        let first = BuddyQuestions.pick(for: "2026-12-23", log: log, context: context, phase: .day, now: afternoon, clock: bqClock)
        #expect(first?.id == "caffeine_late")
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: log, context: context, phase: .evening,
                                    now: bqAt("2026-12-22T21:00:00+01:00"), clock: bqClock)?.id == "caffeine_late")
        // Before noon, at night, for another day, with the setting off, or once pinned: nothing.
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: log, context: context, phase: .morning,
                                    now: bqAt("2026-12-22T11:59:00+01:00"), clock: bqClock) == nil)
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: log, context: context, phase: .night,
                                    now: bqAt("2026-12-22T23:30:00+01:00"), clock: bqClock) == nil)
        #expect(BuddyQuestions.pick(for: "2026-12-24", log: log, context: context, phase: .day, now: afternoon,
                                    clock: bqClock) == nil)
        #expect(BuddyQuestions.pick(for: "2026-12-22", log: log, context: context, phase: .day, now: afternoon,
                                    clock: bqClock) == nil)
        var off = SerenaSettings()
        off.buddyQuestions = false
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: log, context: QuestionContext(settings: off), phase: .day,
                                    now: afternoon, clock: bqClock) == nil)
        var pinned = log
        pinned.pin("noise", for: "2026-12-23", on: "2026-12-22")
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: pinned, context: context, phase: .day, now: afternoon,
                                    clock: bqClock) == nil)
    }

    @Test func eligibilityLeavesOutWhatIsKnown() {
        var settings = SerenaSettings()
        settings.muteQuestion("late_meal")
        var health: [String: DayFactors] = [:]
        // Health measured caffeine yesterday (the factor day of wake day 23 Dec.).
        health["2026-12-22"] = DayFactors(day: "2026-12-22", caffeineMg: 0)
        // … and tracks drinks: 5 of the 14 days before.
        for offset in [1, 3, 5, 8, 12] {
            let day = bqClock.day("2026-12-22", adding: -offset)
            health[day] = DayFactors(day: day, alcoholDrinks: 0)
        }
        let diary = ["2026-12-23": NightLog(wakeDay: "2026-12-23", tags: ["screens_late"])]
        let context = QuestionContext(settings: settings, diary: diary, healthFactors: health,
                                      healthSleepDays: ["2026-12-20"])
        var log = QuestionLog()
        log.record(.no, questionID: "stress", wakeDay: "2026-12-20", at: afternoon)
        log.record(.no, questionID: "worry", wakeDay: "2026-12-19", at: afternoon)
        let ranked = BuddyQuestions.ranked(for: "2026-12-23", log: log, context: context, clock: bqClock).map(\.question.id)
        // caffeine (measured), alcohol (tracked), late_meal (muted), screens_late (tagged), stress (asked 3 days ago)
        // and nap (Health has sleep) are out; worry, asked 4 days ago, is back.
        #expect(ranked == ["worry", "warm_room", "noise", "light", "late_workout"])

        // Four days of drinks aren't tracking yet.
        var fewer = health
        fewer[bqClock.day("2026-12-22", adding: -12)] = nil
        let fewerContext = QuestionContext(settings: settings, diary: diary, healthFactors: fewer)
        #expect(BuddyQuestions.ranked(for: "2026-12-23", log: log, context: fewerContext, clock: bqClock)
            .map(\.question.id).contains("alcohol"))

        // A late workout counts as measured when Health has a workout that day.
        let workout = QuestionContext(settings: SerenaSettings(), healthFactors: [
            "2026-12-22": DayFactors(day: "2026-12-22", lastWorkoutEnd: bqAt("2026-12-22T19:30:00+01:00")),
        ])
        #expect(!BuddyQuestions.ranked(for: "2026-12-23", log: QuestionLog(), context: workout, clock: bqClock)
            .map(\.question.id).contains("late_workout"))
    }

    /// Locked factors first (closer ones before), then hints, the top lever, then rare check-ups.
    @Test func priorities() throws {
        var context = QuestionContext(settings: SerenaSettings(), progress: settledProgress(except: ["noise": 2, "alcohol": 4]))
        context.board = ImpactBoard(confirmed: [row("caffeine_late", -7)], hints: [row("stress", -4)], locked: [], nights: 30)
        let log = QuestionLog()
        var ranked = BuddyQuestions.ranked(for: "2026-12-23", log: log, context: context, clock: bqClock)
        #expect(ranked.prefix(3).map(\.question.id) == ["noise", "alcohol", "stress"])
        #expect(ranked.prefix(3).map(\.priority) == [35, 30, 25])
        #expect(ranked.prefix(3).map(\.reason) == [.locked, .locked, .hint])
        // The confirmed one before the settled ones.
        #expect(ranked[3].question.id == "caffeine_late")
        #expect(ranked[3].priority == 5)
        #expect(ranked.dropFirst(4).allSatisfy { $0.priority == 3 && $0.reason == .checkUp })

        // The top lever adds 10: latency questions move up.
        context.topLever = .latency
        ranked = BuddyQuestions.ranked(for: "2026-12-23", log: log, context: context, clock: bqClock)
        #expect(ranked.prefix(2).map(\.question.id) == ["stress", "noise"])
        #expect(ranked.first?.priority == 35)
        #expect(ranked.first { $0.question.id == "worry" }?.reason == .lever)
        #expect(ranked.first { $0.question.id == "worry" }?.priority == 13)

        // Check-ups wait: a confirmed factor 7 days, a settled one 14; a recent "Ja" adds 5, four "Nein" take 10.
        context.topLever = nil
        var history = QuestionLog()
        history.record(.yes, questionID: "caffeine_late", wakeDay: "2026-12-17", at: afternoon)
        history.record(.no, questionID: "warm_room", wakeDay: "2026-12-12", at: afternoon)
        for day in ["2026-11-01", "2026-11-10", "2026-11-20", "2026-11-28"] {
            history.record(.no, questionID: "light", wakeDay: day, at: afternoon)
        }
        ranked = BuddyQuestions.ranked(for: "2026-12-23", log: history, context: context, clock: bqClock)
        let ids = ranked.map(\.question.id)
        #expect(!ids.contains("caffeine_late"))
        #expect(!ids.contains("warm_room"))
        #expect(!ids.contains("light"))
        history.record(.yes, questionID: "caffeine_late", wakeDay: "2026-12-16", at: afternoon)
        history = QuestionLog(entries: history.entries.filter { $0.wakeDay != "2026-12-17" })
        let caffeine = try #require(BuddyQuestions.ranked(for: "2026-12-23", log: history, context: context, clock: bqClock)
            .first { $0.question.id == "caffeine_late" })
        #expect(caffeine.priority == 10)
        // Locked stays above the 4-"Nein" penalty floor.
        var locked = QuestionLog()
        for day in ["2026-11-01", "2026-11-10", "2026-11-20", "2026-11-28"] {
            locked.record(.no, questionID: "noise", wakeDay: day, at: afternoon)
        }
        #expect(BuddyQuestions.ranked(for: "2026-12-23", log: locked, context: context, clock: bqClock)
            .first { $0.question.id == "noise" }?.priority == 25)
    }

    /// Pauses from the question's own answers and after three ignored days.
    @Test func pausesKeepQuestionsAway() {
        let context = QuestionContext(settings: SerenaSettings())
        var unsure = QuestionLog()
        for day in ["2026-12-05", "2026-12-10", "2026-12-15"] {
            unsure.record(.unsure, questionID: "caffeine_late", wakeDay: day, at: afternoon)
        }
        // Paused until 29 Dec.: the next one in the bank comes.
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: unsure, context: context, phase: .day, now: afternoon,
                                    clock: bqClock)?.id == "alcohol")
        var ignored = QuestionLog()
        for day in ["2026-12-19", "2026-12-20", "2026-12-21"] {
            ignored.pin("noise", for: day, on: bqClock.day(day, adding: -1))
        }
        #expect(BuddyQuestions.pick(for: "2026-12-23", log: ignored, context: context, phase: .day, now: afternoon,
                                    clock: bqClock) == nil)
    }

    /// The morning re-check may only drop the pinned question – never swap it.
    @Test func theMorningRecheckOnlyDrops() {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-12-23", on: "2026-12-22")
        let morning = bqAt("2026-12-23T07:30:00+01:00")
        let plain = QuestionContext(settings: SerenaSettings())
        #expect(BuddyQuestions.status(for: "2026-12-23", log: log, context: plain, clock: bqClock)
            == .open(BuddyQuestions.question("alcohol")!))
        #expect(BuddyQuestions.status(for: "2026-12-24", log: log, context: plain, clock: bqClock) == .none)

        let tagged = QuestionContext(settings: SerenaSettings(),
                                     diary: ["2026-12-23": NightLog(wakeDay: "2026-12-23", tags: ["alcohol"])])
        #expect(BuddyQuestions.status(for: "2026-12-23", log: log, context: tagged, clock: bqClock) == .dropped(.tagged))
        let checkedIn = QuestionContext(settings: SerenaSettings(),
                                        diary: ["2026-12-23": NightLog(wakeDay: "2026-12-23", quality: 4, tags: ["stress"])])
        #expect(BuddyQuestions.status(for: "2026-12-23", log: log, context: checkedIn, clock: bqClock) == .dropped(.checkIn))
        let measured = QuestionContext(settings: SerenaSettings(),
                                       healthFactors: ["2026-12-22": DayFactors(day: "2026-12-22", alcoholDrinks: 2)])
        #expect(BuddyQuestions.status(for: "2026-12-23", log: log, context: measured, clock: bqClock) == .dropped(.measured))
        var muted = SerenaSettings()
        muted.muteQuestion("alcohol")
        #expect(BuddyQuestions.status(for: "2026-12-23", log: log, context: QuestionContext(settings: muted), clock: bqClock)
            == .dropped(.off))

        // A question outside the check-in stays after the check-in.
        var room = QuestionLog()
        room.pin("warm_room", for: "2026-12-23", on: "2026-12-22")
        #expect(BuddyQuestions.status(for: "2026-12-23", log: room, context: checkedIn, clock: bqClock)
            == .open(BuddyQuestions.question("warm_room")!))

        // `update` stores the drop and never pins another question for the day.
        var stored = log
        do {
            let changed = BuddyQuestions.update(&stored, context: tagged, phase: .morning, now: morning, clock: bqClock)
            #expect(changed)
        }
        #expect(stored.pinned(for: "2026-12-23")?.dropped == .tagged)
        #expect(stored.pinned(for: "2026-12-23")?.questionID == "alcohol")
        do {
            let changed = BuddyQuestions.update(&stored, context: tagged, phase: .morning, now: morning, clock: bqClock)
            #expect(!changed)
        }
        #expect(BuddyQuestions.offer(.morning, log: stored, context: plain, phase: .morning, now: morning, clock: bqClock) == nil)
        // Answered stays answered.
        stored.record(.no, questionID: "alcohol", wakeDay: "2026-12-23", at: morning)
        #expect(BuddyQuestions.status(for: "2026-12-23", log: stored, context: tagged, clock: bqClock) == .answered(.no))
    }

    @Test func updatePinsTomorrowOnce() {
        var log = QuestionLog()
        let context = QuestionContext(settings: SerenaSettings())
        do {
            let changed = BuddyQuestions.update(&log, context: context, phase: .morning, now: bqAt("2026-12-22T09:00:00+01:00"),
                                           clock: bqClock)
            #expect(!changed)
        }
        do {
            let changed = BuddyQuestions.update(&log, context: context, phase: .day, now: afternoon, clock: bqClock)
            #expect(changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.questionID == "caffeine_late")
        #expect(log.pinned(for: "2026-12-23")?.pinnedOn == "2026-12-22")
        // Later the same day nothing changes, even if the data would pick another one now.
        let other = QuestionContext(settings: SerenaSettings(), progress: settledProgress(except: ["noise": 1]))
        do {
            let changed = BuddyQuestions.update(&log, context: other, phase: .evening, now: bqAt("2026-12-22T21:00:00+01:00"),
                                           clock: bqClock)
            #expect(!changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.questionID == "caffeine_late")
        do {
            let changed = BuddyQuestions.update(&log, context: context, phase: .night, now: bqAt("2026-12-22T23:50:00+01:00"),
                                           clock: bqClock)
            #expect(!changed)
        }
    }

    @Test func offersForTheMorningAndTheEvening() throws {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-12-23", on: "2026-12-22")
        let context = QuestionContext(settings: SerenaSettings())
        let evening = try #require(BuddyQuestions.offer(.evening, log: log, context: context, phase: .evening,
                                                        now: bqAt("2026-12-22T21:00:00+01:00"), clock: bqClock))
        #expect(evening.text == "Hast du heute Alkohol getrunken?")
        #expect(evening.wakeDay == "2026-12-23")
        #expect(!evening.inCheckIn)
        #expect(evening.why == QuestionCopy.whyGeneral)
        let morning = try #require(BuddyQuestions.offer(.morning, log: log, context: context, phase: .morning,
                                                        now: bqAt("2026-12-23T07:30:00+01:00"), clock: bqClock))
        #expect(morning.text == "Hast du gestern Alkohol getrunken?")
        #expect(morning.inCheckIn)
        #expect(morning.id == "alcohol|2026-12-23")
        #expect(BuddyQuestions.offer(.morning, log: log, context: context, phase: .day,
                                     now: bqAt("2026-12-23T15:00:00+01:00"), clock: bqClock)?.questionID == "alcohol")
        // Never at night, not the morning question in the evening phase.
        #expect(BuddyQuestions.offer(.evening, log: log, context: context, phase: .night,
                                     now: bqAt("2026-12-22T23:30:00+01:00"), clock: bqClock) == nil)
        #expect(BuddyQuestions.offer(.morning, log: log, context: context, phase: .night,
                                     now: bqAt("2026-12-23T02:00:00+01:00"), clock: bqClock) == nil)
        #expect(BuddyQuestions.offer(.morning, log: log, context: context, phase: .evening,
                                     now: bqAt("2026-12-23T20:00:00+01:00"), clock: bqClock) == nil)
        // A night question has no evening text.
        var worry = QuestionLog()
        worry.pin("worry", for: "2026-12-23", on: "2026-12-22")
        #expect(BuddyQuestions.offer(.evening, log: worry, context: context, phase: .evening,
                                     now: bqAt("2026-12-22T21:00:00+01:00"), clock: bqClock) == nil)
        let room = QuestionLog(entries: [.init(questionID: "warm_room", wakeDay: "2026-12-23", pinnedOn: "2026-12-22")])
        #expect(BuddyQuestions.offer(.morning, log: room, context: context, phase: .morning,
                                     now: bqAt("2026-12-23T07:30:00+01:00"), clock: bqClock)?.inCheckIn == false)
    }

    @Test func whyLines() {
        let alcohol = BuddyQuestions.question("alcohol")!
        let noise = BuddyQuestions.question("noise")!
        let locked = QuestionContext(settings: SerenaSettings(), progress: settledProgress(except: ["alcohol": 3, "noise": 1]))
        #expect(BuddyQuestions.why(alcohol, moment: .morning, context: locked)
            == "Es fehlen noch 3 Tage mit Alkohol, um einen Zusammenhang mit deinem Schlaf prüfen zu können.")
        #expect(BuddyQuestions.why(noise, moment: .morning, context: locked)
            == "Es fehlt noch eine Nacht mit Lärm, um einen Zusammenhang mit deinem Schlaf prüfen zu können.")
        #expect(QuestionCopy.whyMissing(1, subject: "Alkohol", unit: .days)
            == "Es fehlt noch ein Tag mit Alkohol, um einen Zusammenhang mit deinem Schlaf prüfen zu können.")
        #expect(QuestionCopy.whyMissing(4, subject: "Lärm", unit: .nights)
            == "Es fehlen noch 4 Nächte mit Lärm, um einen Zusammenhang mit deinem Schlaf prüfen zu können.")
        var hint = QuestionContext(settings: SerenaSettings(), progress: settledProgress())
        hint.board = ImpactBoard(confirmed: [], hints: [row("alcohol", -5)], locked: [], nights: 20)
        #expect(BuddyQuestions.why(alcohol, moment: .morning, context: hint) == QuestionCopy.whyHint)
        hint.topLever = .continuity
        #expect(BuddyQuestions.why(noise, moment: .morning, context: hint)
            == "Das Durchschlafen hat zuletzt die meisten Punkte gekostet.")
        hint.topLever = .duration
        #expect(BuddyQuestions.why(noise, moment: .morning, context: hint) == QuestionCopy.whyCheckUp)
        // The evening never speaks of points.
        for context in [locked, hint] {
            for question in BuddyQuestions.bank {
                let line = BuddyQuestions.why(question, moment: .evening, context: context)
                #expect(line == QuestionCopy.whyGeneral)
                #expect(BuddyCopy.isCalmForEvening(line))
            }
        }
        // Without progress (no data yet) the general line.
        #expect(BuddyQuestions.why(alcohol, moment: .morning, context: QuestionContext(settings: SerenaSettings()))
            == QuestionCopy.whyGeneral)
    }

    @Test func copyIsCalm() {
        let texts = [QuestionCopy.caption, QuestionCopy.eveningCaption, QuestionCopy.checkInCaption, QuestionCopy.moreAnswers,
                     QuestionCopy.otherAnswer, QuestionCopy.whyTitle, QuestionCopy.thanks, QuestionCopy.undo,
                     QuestionCopy.muted, QuestionCopy.mutedHint, QuestionCopy.settingTitle, QuestionCopy.settingFooter,
                     QuestionCopy.unmuteAll, QuestionCopy.unmuted, QuestionCopy.whyHint, QuestionCopy.whyCheckUp,
                     QuestionCopy.whyGeneral] + QuestionAnswer.allCases.map(\.title)
        for text in texts {
            #expect(!text.contains("!"), "\(text)")
            #expect(BuddyCopy.isCalmForEvening(text), "\(text)")
        }
        #expect(QuestionCopy.settingFooter.contains("Der Schlafwert selbst ändert sich dadurch nie."))
        for factor in SleepScore.Factor.allCases {
            if let line = QuestionCopy.whyLever(factor) { #expect(line.hasSuffix("Punkte gekostet.")) }
        }
    }

    /// The demo nights: the context builds, progress covers every bank factor, and a question is pinned.
    @Test func demoContext() throws {
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: bqClock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: bqClock)
        let now = bqClock.date(day: "2026-11-22", minutes: 14 * 60)!
        let settings = SerenaSettings()
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: settings, clock: bqClock, now: now))
        let board = SleepInsights.board(analysis, records: records, logs: logs, settings: settings, clock: bqClock)
        let context = QuestionContext.make(settings: settings, analysis: analysis, records: records, logs: logs, board: board,
                                           topLever: .timing, clock: bqClock)
        #expect(context.progress.map(\.factor.id) == BuddyQuestions.factors.map(\.id))
        #expect(!context.healthFactors.isEmpty)
        #expect(!context.healthSleepDays.isEmpty)
        var log = QuestionLog()
        BuddyQuestions.update(&log, context: context, phase: .day, now: now, clock: bqClock)
        let entry = try #require(log.pinned(for: "2026-11-23"))
        let question = try #require(BuddyQuestions.question(entry.questionID))
        // Health has sleep in the demo, so no nap question.
        #expect(question.id != "nap")
        let offer = try #require(BuddyQuestions.offer(.morning, log: log, context: context, phase: .morning,
                                                      now: bqClock.date(day: "2026-11-23", minutes: 8 * 60)!, clock: bqClock))
        #expect(offer.questionID == question.id)
        #expect(!offer.why.isEmpty)
    }
}
