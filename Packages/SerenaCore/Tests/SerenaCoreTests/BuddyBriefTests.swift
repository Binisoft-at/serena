import Foundation
import Testing
@testable import SerenaCore

private let bbClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

/// "2026-12-22" + "07:00" in Vienna.
private func bbTime(_ day: String, _ clock: String) -> Date {
    bbClock.date(day: day, minutes: ClockMinutes.parse(clock)!)!
}

private let bbQuestion = BuddyBrief.Question(id: "warm_room", wakeDay: "2026-12-22",
                                             text: "War es dir heute Nacht zu warm?", why: QuestionCopy.whyGeneral)
private let bbWeek = BuddyBrief.Week(endDay: "2026-12-21", reportDay: "2026-12-27", windowText: "15.–21. Dez.",
                                     mean: 78, changeText: "+4", headline: "Es geht aufwärts.",
                                     lever: "Schlafzeitpunkt", step: "Licht aus um 22:30.")
private let bbBuddy = BuddyBrief(question: bbQuestion, week: bbWeek)

private func bbNight(_ day: String, score: Int, basis: SerenaBrief.Basis, device: SerenaBrief.Device)
    -> SerenaBrief.LastNight {
    SerenaBrief.LastNight(wakeDay: day, score: score, label: ScoreLabel(score: score).title, asleepMinutes: 430,
                          headline: "Ruhig geschlafen", bedtime: bbTime(bbClock.day(day, adding: -1), "22:50"),
                          wakeTime: bbTime(day, "06:35"), basis: basis, device: device,
                          sourceName: basis == .health ? "Apple Watch" : "Schlaftagebuch")
}

/// The iPhone's brief of the morning of 22 Dec. with tonight's plan, the score basis and the Buddy's part.
private func bbPhoneBrief(night: SerenaBrief.LastNight? = bbNight("2026-12-22", score: 74, basis: .diary,
                                                                   device: .phone),
                          buddy: BuddyBrief? = bbBuddy) -> SerenaBrief {
    SerenaBrief(generatedAt: bbTime("2026-12-22", "06:00"), lastNight: night, debtMinutes: 35,
                tonight: SerenaBrief.Tonight(wakeDay: "2026-12-23", windDownAt: bbTime("2026-12-22", "22:00"),
                                             lightsOutAt: bbTime("2026-12-22", "22:45"),
                                             wakeAt: bbTime("2026-12-23", "06:30"), alarmOn: true,
                                             smartWindowMinutes: 25, needMinutes: 470),
                scoreBasis: ScoreBasis(wakeDay: "2026-12-23", needMinutes: 470, regularMidpoint: 185,
                                       regularWake: 395, madeAt: bbTime("2026-12-22", "06:00")),
                healthIsUsual: true, buddy: buddy)
}

@Suite("Buddy brief")
struct BuddyBriefTests {
    @Test func roundTripsAndReadsOlderPayloads() throws {
        let brief = BuddyBrief(
            question: .init(id: "alcohol", wakeDay: "2026-12-23", text: "Hast du gestern Alkohol getrunken?",
                            why: QuestionCopy.whyGeneral),
            week: .init(endDay: "2026-12-21", reportDay: "2026-12-21", windowText: "15.–21. Dez.", mean: 78, changeText: "+4",
                        headline: "Es geht aufwärts.", lever: "Schlafzeitpunkt", step: "Licht aus um 22:30."))
        let data = try JSONEncoder().encode(brief)
        #expect(try JSONDecoder().decode(BuddyBrief.self, from: data) == brief)
        #expect(brief.question?.inCheckIn == true)
        #expect(brief.week?.summaryText == "Ø 78 · +4")
        #expect(!brief.isEmpty)
        #expect(BuddyBrief().isEmpty)
        #expect(try JSONDecoder().decode(BuddyBrief.self, from: Data("{}".utf8)) == BuddyBrief())
        // A broken part is nil, the other one stays; missing optional fields get defaults.
        let partial = #"{"question":{"id":"warm_room","wakeDay":"2026-12-23","text":"War es zu warm?"},"week":{"mean":"x"}}"#
        let read = try JSONDecoder().decode(BuddyBrief.self, from: Data(partial.utf8))
        #expect(read.question?.why == QuestionCopy.whyGeneral)
        #expect(read.question?.inCheckIn == false)
        #expect(read.week == nil)
        let week = #"{"week":{"endDay":"2026-12-21","mean":"x","future":1}}"#
        let lenient = try JSONDecoder().decode(BuddyBrief.self, from: Data(week.utf8))
        #expect(lenient.week?.endDay == "2026-12-21")
        #expect(lenient.week?.mean == nil)
        #expect(lenient.week?.summaryText == nil)
        #expect(lenient.week?.headline == "")
    }

    @Test func madeFromAnOfferAndAReport() throws {
        let offer = QuestionOffer(questionID: "noise", wakeDay: "2026-12-23", moment: .morning,
                                  text: "Hat dich heute Nacht Lärm gestört?", why: QuestionCopy.whyCheckUp, inCheckIn: true)
        let question = try #require(BuddyBrief.Question(offer: offer))
        #expect(question == .init(id: "noise", wakeDay: "2026-12-23", text: "Hat dich heute Nacht Lärm gestört?",
                                  why: QuestionCopy.whyCheckUp))
        var evening = offer
        evening.moment = .evening
        #expect(BuddyBrief.Question(offer: evening) == nil)

        let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: clock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: clock)
        let settings = SerenaSettings()
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: settings, clock: clock,
                                                             now: clock.date(day: "2026-11-22", minutes: 9 * 60)!))
        let report = TrendReports.make(analysis: analysis, records: records, logs: logs, board: nil, insights: nil,
                                       settings: settings, range: .days, today: "2026-11-22", phase: .day, clock: clock)
        let glance = try #require(BuddyBrief.Week(report: report, reportDay: "2026-11-22"))
        #expect(glance.endDay == "2026-11-22")
        #expect(glance.windowText == "16.–22. Nov.")
        #expect(glance.mean == report.meanScore.map(InsightText.whole))
        #expect(glance.headline == report.headline)
        #expect(glance.lever == report.levers.first?.title)
        // An empty report gives no glance.
        let empty = TrendReports.make(analysis: analysis, records: records, logs: logs, board: nil, insights: nil,
                                      settings: settings, range: .days, today: "2026-01-10", phase: .day, clock: clock)
        #expect(empty.isEmpty)
        #expect(BuddyBrief.Week(report: empty) == nil)
    }

    // MARK: In the brief

    @Test func theBriefRoundTripsWithTheBuddy() throws {
        let brief = bbPhoneBrief()
        let data = try JSONEncoder().encode(brief)
        let decoded = try JSONDecoder().decode(SerenaBrief.self, from: data)
        #expect(decoded == brief)
        #expect(decoded.buddy == bbBuddy)
        #expect(decoded.buddy?.question?.why == QuestionCopy.whyGeneral)
        // Small enough for the application context, with the rest of the brief.
        #expect(try JSONEncoder().encode(bbBuddy).count < 1024)
        // Without a Buddy part the key isn't written at all.
        let plain = try #require(String(data: JSONEncoder().encode(bbPhoneBrief(buddy: nil)), encoding: .utf8))
        #expect(!plain.contains("\"buddy\""))
        // `make` leaves it to the iPhone's watch copy.
        let made = SerenaBrief.make(analysis: nil, story: nil, settings: SerenaSettings(), openNight: nil,
                                    clock: bbClock, now: bbTime("2026-12-22", "07:00"))
        #expect(made.buddy == nil)
    }

    @Test func aBriefFromBeforeTheBuddyStillDecodes() throws {
        // The format of the watch round: score basis and healthIsUsual, no Buddy part.
        let old = """
        {"generatedAt":788000000,"debtMinutes":25,"healthIsUsual":true,
         "scoreBasis":{"wakeDay":"2026-12-23","needMinutes":470,"regularMidpoint":185,"madeAt":788000000},
         "lastNight":{"wakeDay":"2026-12-22","score":84,"label":"Gut","asleepMinutes":452,"basis":"health"},
         "tonight":{"wakeDay":"2026-12-23","alarmOn":true,"smartWindowMinutes":25}}
        """
        let decoded = try JSONDecoder().decode(SerenaBrief.self, from: Data(old.utf8))
        #expect(decoded.buddy == nil)
        #expect(decoded.lastNight?.score == 84)
        #expect(decoded.scoreBasis?.wakeDay == "2026-12-23")
        #expect(decoded.healthIsUsual == true)

        // A Buddy part this build can't read is none; the rest of the brief stays.
        for broken in [#""buddy":"later""#, #""buddy":7"#, #""buddy":{"question":7,"week":"x"}"#, #""buddy":{}"#] {
            let json = #"{"generatedAt":788000000,"lastNight":{"wakeDay":"2026-12-22","score":84,"asleepMinutes":452},"#
                + broken + "}"
            let lenient = try JSONDecoder().decode(SerenaBrief.self, from: Data(json.utf8))
            #expect(lenient.buddy == nil, "\(broken)")
            #expect(lenient.lastNight?.score == 84, "\(broken)")
        }
        // A readable part next to a broken one stays.
        let half = #"{"generatedAt":788000000,"buddy":{"week":5,"#
            + #""question":{"id":"noise","wakeDay":"2026-12-22","text":"Lärm?"}}}"#
        let partial = try JSONDecoder().decode(SerenaBrief.self, from: Data(half.utf8))
        #expect(partial.buddy?.question?.id == "noise")
        #expect(partial.buddy?.week == nil)
    }

    @Test func theAppGroupFileNeverCarriesTheBuddy() throws {
        let full = bbPhoneBrief(night: bbNight("2026-12-22", score: 82, basis: .health, device: .phone))
        #expect(full.buddy != nil)
        let slims: [(String, SerenaBrief)] = [("forWidgets()", full.forWidgets()),
                                              ("watch", full.forWidgets(on: .watch)),
                                              ("phone", full.forWidgets(on: .phone))]
        for (name, slim) in slims {
            #expect(slim.buddy == nil, "\(name)")
            #expect(slim.lastNight?.score == 82, "\(name)")
            let json = try #require(String(data: JSONEncoder().encode(slim), encoding: .utf8))
            for key in ["\"buddy\"", "\"question\"", "\"week\"", "\"why\"", "\"windowText\"", "\"lever\"",
                        "warm_room", "War es dir heute Nacht zu warm?", "Es geht aufwärts."] {
                #expect(!json.contains(key), "\(key) in brief.json (\(name))")
            }
        }
    }

    @Test func mergeKeepsTheIPhonesBuddyWhicheverNightWins() throws {
        let today = "2026-12-22"
        let watchHealth = SerenaBrief(generatedAt: bbTime(today, "06:40"),
                                      lastNight: bbNight(today, score: 83, basis: .health, device: .watch))
        // The watch's Health night beats the iPhone's diary value: the Buddy's part still comes from the iPhone.
        let phoneDiary = bbPhoneBrief()
        let watchWins = try #require(SerenaBrief.merged(phone: phoneDiary, watch: watchHealth, today: today))
        #expect(watchWins.lastNight?.device == .watch)
        #expect(watchWins.lastNight?.score == 83)
        #expect(watchWins.buddy == bbBuddy)
        // The iPhone's Health night wins: the same.
        let phoneHealth = bbPhoneBrief(night: bbNight(today, score: 80, basis: .health, device: .phone))
        let phoneWins = try #require(SerenaBrief.merged(phone: phoneHealth, watch: watchHealth, today: today))
        #expect(phoneWins.lastNight?.device == .phone)
        #expect(phoneWins.buddy == bbBuddy)
        // The iPhone has no night at all (a new person, Health not read yet): its Buddy part still goes along.
        let phoneEmpty = bbPhoneBrief(night: nil)
        let noPhoneNight = try #require(SerenaBrief.merged(phone: phoneEmpty, watch: watchHealth, today: today))
        #expect(noPhoneNight.lastNight?.score == 83)
        #expect(noPhoneNight.buddy == bbBuddy)
        // A night of the iPhone's dated after today is ignored, not its Buddy part.
        let phoneFuture = bbPhoneBrief(night: bbNight("2026-12-23", score: 90, basis: .health, device: .phone))
        #expect(SerenaBrief.merged(phone: phoneFuture, watch: watchHealth, today: today)?.buddy == bbBuddy)
        // Only the iPhone makes the Buddy's part: never from the watch's side, also without an iPhone brief.
        var watchWithBuddy = watchHealth
        watchWithBuddy.buddy = BuddyBrief(question: .init(id: "noise", wakeDay: today, text: "Lärm?", why: "Warum"))
        #expect(SerenaBrief.merged(phone: nil, watch: watchWithBuddy, today: today)?.buddy == nil)
        #expect(SerenaBrief.merged(phone: bbPhoneBrief(buddy: nil), watch: watchWithBuddy, today: today)?.buddy == nil)
        #expect(SerenaBrief.merged(phone: phoneDiary, watch: watchWithBuddy, today: today)?.buddy == bbBuddy)
    }

    @Test func aNewQuestionOrWeekIsSentAgain() throws {
        let brief = bbPhoneBrief()
        // Re-made a minute later with the same content: nothing to send.
        var later = brief
        later.generatedAt = brief.generatedAt.addingTimeInterval(60)
        later.scoreBasis?.madeAt = bbTime("2026-12-22", "06:01")
        #expect(later.hasSameContent(as: brief))

        var question = later
        question.buddy?.question = BuddyBrief.Question(id: "noise", wakeDay: "2026-12-23",
                                                       text: "Hat dich heute Nacht Lärm gestört?",
                                                       why: QuestionCopy.whyCheckUp)
        #expect(!question.hasSameContent(as: brief))
        var why = later
        why.buddy?.question?.why = QuestionCopy.whyCheckUp
        #expect(!why.hasSameContent(as: brief))
        var answered = later
        answered.buddy?.question = nil
        #expect(!answered.hasSameContent(as: brief))
        var week = later
        week.buddy?.week?.mean = 79
        #expect(!week.hasSameContent(as: brief))
        var none = later
        none.buddy = nil
        #expect(!none.hasSameContent(as: brief))
        #expect(!brief.hasSameContent(as: none))
        // The widgets' file doesn't change with it (no reload for a new question).
        #expect(question.forWidgets(on: .watch).hasSameContent(as: brief.forWidgets(on: .watch)))
        #expect(question.forWidgets(on: .phone).hasSameContent(as: brief.forWidgets(on: .phone)))
    }
}
