import Foundation
import Testing
@testable import SerenaCore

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
}
