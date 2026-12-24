import Foundation
import Testing
@testable import SerenaCore

@Suite("Score overview")
struct ScoreOverviewTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    /// A scored night of `day` ("2026-12-21" or an offset from `today`).
    func outcome(_ day: String, score: Double?, asleep: Double? = 440, bedtime: Int? = 1392, wake: Int? = 409) -> DayOutcome {
        DayOutcome(wakeDay: day, sleepScore: score, asleepMinutes: asleep, bedtime: bedtime, wakeTime: wake)
    }

    func nights(endingOn today: String, offsets: [Int], score: (Int) -> Double? = { _ in 80 }) -> [DayOutcome] {
        offsets.map { outcome(clock.day(today, adding: -$0), score: score($0)) }
    }

    // MARK: Kinds

    @Test func kinds() throws {
        #expect(ScorePeriodKind.allCases.map(\.title) == ["Tage", "Wochen", "Monate"])
        #expect(ScorePeriodKind.allCases.map(\.windowDays) == [7, 30, 90])
        #expect(ScorePeriodKind.allCases.map(\.windowTitle) == ["7 Tage", "30 Tage", "90 Tage"])
        #expect(ScorePeriodKind.allCases.map(\.period) == [.lastDays(7), .lastDays(30), .lastDays(90)])
        #expect(ScorePeriodKind.allCases.map(\.historyGrouping) == [nil, .week, .month])
        #expect(ScorePeriodKind.allCases.map(\.linkTitle) == ["In Nächte ansehen", "Alle Nächte nach Wochen",
                                                               "Alle Nächte nach Monaten"])
        #expect(ScorePeriodKind(windowDays: 30) == .weeks)
        #expect(ScorePeriodKind(windowDays: 14) == nil)
        #expect(ScorePeriodKind(rawValue: "months") == .months)
        // Stored as its raw value; a value a newer build writes reads as days.
        let decoded = try JSONDecoder().decode([ScorePeriodKind].self, from: Data(#"["weeks","years"]"#.utf8))
        #expect(decoded == [.weeks, .days])
        #expect(ScorePeriodKind.pickerTitle == "Zeitraum")
    }

    // MARK: Days

    @Test func daysShowTheLastSevenDaysWithGaps() throws {
        let today = "2026-12-24"
        let outcomes = nights(endingOn: today, offsets: [0, 1, 3, 5, 6], score: { Double(70 + $0) })
            + [outcome("2026-12-10", score: 50), outcome("2026-12-25", score: 10)]
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        #expect(overview.from == "2026-12-18")
        #expect(overview.to == today)
        #expect(overview.bars.map(\.id) == ["2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21", "2026-12-22",
                                            "2026-12-23", "2026-12-24"])
        #expect(overview.bars.map(\.label) == ["Fr", "Sa", "So", "Mo", "Di", "Mi", "Do"])
        #expect(overview.bars.map(\.score) == [76, 75, nil, 73, nil, 71, 70])
        #expect(overview.bars.map(\.nights) == [1, 1, 0, 1, 0, 1, 1])
        #expect(overview.bars.map(\.isCurrent) == [false, false, false, false, false, false, true])
        #expect(overview.bars.allSatisfy { !$0.isPartial && $0.start == $0.end })
        let monday = try #require(overview.bars.first { $0.id == "2026-12-21" })
        #expect(monday.title == "Mo., 21. Dez.")
        #expect(monday.valueText == "Schlafwert 73")
        #expect(monday.accessibilityValue == "Schlafwert 73")
        let gap = try #require(overview.bars.first { $0.id == "2026-12-22" })
        #expect(gap.valueText == "Keine Nacht")
        #expect(gap.accessibilityValue == "Keine Nacht")
        // Nights outside the window (before it, after today) don't count.
        #expect(overview.nights == 5)
        #expect(overview.averageScore == 73)
        #expect(overview.averageText == "Ø 73")
        #expect(overview.caption == "Schlafwert · 7 Tage · 5 Nächte")
    }

    @Test func barsStartAtTheFirstScoredNight() {
        let today = "2026-12-24"
        let outcomes = nights(endingOn: today, offsets: [1, 3]) + [outcome(clock.day(today, adding: -5), score: nil)]
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        // Day −5 has a night without a score and day −4 nothing: the chart starts at day −3. Today stays.
        #expect(overview.bars.map(\.id) == ["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24"])
        #expect(overview.bars.last?.isCurrent == true)
        #expect(overview.bars.last?.score == nil)
        #expect(overview.showsChart)
        let unscored = ScoreOverview.make([outcome(today, score: nil)], kind: .days, today: today, clock: clock)
        #expect(unscored.bars.isEmpty)
        #expect(!unscored.showsChart)
        #expect(unscored.averageAsleep == 440)
    }

    @Test func aNightWithoutAScoreReadsAsSuch() throws {
        let today = "2026-12-24"
        let outcomes = [outcome("2026-12-22", score: 80), outcome("2026-12-23", score: nil), outcome(today, score: 70)]
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        let unscored = try #require(overview.bars.first { $0.id == "2026-12-23" })
        #expect(unscored.hasNight)
        #expect(unscored.valueText == "Kein Schlafwert")
        #expect(overview.nights == 2)
        #expect(overview.averageScore == 75)
    }

    // MARK: Weeks

    @Test func weeksAcrossTheYearBoundary() throws {
        // Sunday 3 Jan 2027: the 30 days from Saturday 5 Dec 2026. 1 Jan 2027 is in 2026-W53.
        let today = "2027-01-03"
        let outcomes = nights(endingOn: today, offsets: Array(0..<40), score: { Double(60 + $0 % 7) })
        let overview = ScoreOverview.make(outcomes, kind: .weeks, today: today, clock: clock)
        #expect(overview.from == "2026-12-05")
        #expect(overview.bars.map(\.id) == ["2026-W49", "2026-W50", "2026-W51", "2026-W52", "2026-W53"])
        #expect(overview.bars.map(\.label) == ["KW 49", "KW 50", "KW 51", "KW 52", "KW 53"])
        #expect(overview.bars.map(\.title) == ["KW 49 · 5.–6. Dez.", "KW 50 · 7.–13. Dez.", "KW 51 · 14.–20. Dez.",
                                               "KW 52 · 21.–27. Dez.", "KW 53 · 28. Dez. – 3. Jän."])
        #expect(overview.bars.map(\.nights) == [2, 7, 7, 7, 7])
        #expect(overview.bars.map(\.nights).reduce(0, +) == overview.nights)
        #expect(overview.nights == 30)
        // The window cuts the first week; the current one ends today, a Sunday.
        #expect(overview.bars.map(\.isPartial) == [true, false, false, false, false])
        #expect(overview.bars.map(\.isCurrent) == [false, false, false, false, true])
        #expect(overview.bars[0].start == "2026-12-05")
        #expect(overview.bars[4].start == "2026-12-28")
        #expect(overview.bars[4].end == "2027-01-03")
        #expect(overview.caption == "Schlafwert · 30 Tage · 30 Nächte")
        let week = overview.bars[1]
        #expect(week.valueText == "Ø \(Int(week.score!.rounded())) · 7 Nächte")
        #expect(week.accessibilityValue == "Schlafwert im Schnitt \(Int(week.score!.rounded())) aus 7 Nächten")
    }

    @Test func theCurrentWeekIsPartial() {
        // Thursday 24 Dec: KW 52 runs Monday 21 to Thursday 24 so far.
        let overview = ScoreOverview.make(nights(endingOn: "2026-12-24", offsets: [0, 2, 20]), kind: .weeks,
                                          today: "2026-12-24", clock: clock)
        #expect(overview.bars.last?.id == "2026-W52")
        #expect(overview.bars.last?.title == "KW 52 · 21.–24. Dez.")
        #expect(overview.bars.last?.isPartial == true)
        #expect(overview.bars.last?.isCurrent == true)
        #expect(overview.bars.first?.id == "2026-W49")
        #expect(overview.bars.first?.valueText == "Ø 80 · 1 Nacht")
        #expect(overview.bars.first?.accessibilityValue == "Schlafwert im Schnitt 80 aus 1 Nacht")
        #expect(overview.bars.map(\.nights) == [1, 0, 0, 2])
        #expect(overview.bars[1].valueText == "Keine Nacht")
    }

    // MARK: Months

    @Test func monthsOfTheLastNinetyDays() throws {
        let today = "2026-12-24"
        let outcomes = nights(endingOn: today, offsets: Array(0..<120))
        let overview = ScoreOverview.make(outcomes, kind: .months, today: today, clock: clock)
        #expect(overview.from == "2026-09-26")
        #expect(overview.bars.map(\.id) == ["2026-09", "2026-10", "2026-11", "2026-12"])
        #expect(overview.bars.map(\.label) == ["Sept.", "Okt.", "Nov.", "Dez."])
        #expect(overview.bars.map(\.title) == ["September 2026 · 26.–30. Sept.", "Oktober 2026", "November 2026",
                                               "Dezember 2026 · 1.–24. Dez."])
        #expect(overview.bars.map(\.nights) == [5, 31, 30, 24])
        #expect(overview.bars.map(\.isPartial) == [true, false, false, true])
        #expect(overview.nights == 90)
        #expect(overview.bars[1].valueText == "Ø 80 · 31 Nächte")
    }

    @Test func monthsAcrossTheYear() {
        let overview = ScoreOverview.make(nights(endingOn: "2027-01-15", offsets: Array(0..<90)), kind: .months,
                                          today: "2027-01-15", clock: clock)
        #expect(overview.bars.map(\.id) == ["2026-10", "2026-11", "2026-12", "2027-01"])
        #expect(overview.bars.map(\.label) == ["Okt.", "Nov.", "Dez.", "Jän."])
        #expect(overview.bars[2].title == "Dezember 2026")
        #expect(overview.bars[3].title == "Jänner 2027 · 1.–15. Jän.")
        #expect(overview.bars[0].title == "Oktober 2026 · 18.–31. Okt.")
    }

    // MARK: Averages and the sentence

    @Test func averagesIgnoreUnscoredNightsAndAreCircular() {
        let today = "2026-12-24"
        let outcomes = [
            outcome("2026-12-23", score: 70, asleep: 420, bedtime: 1430, wake: 410),
            outcome(today, score: 90, asleep: 480, bedtime: 10, wake: 430),
            outcome("2026-12-22", score: nil, asleep: nil, bedtime: nil, wake: nil),
        ]
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        #expect(overview.averageScore == 80)
        #expect(overview.nights == 2)
        #expect(overview.averageAsleep == 450)
        // 23:50 and 00:10 → 00:00, not noon.
        #expect(overview.averageBedtime == 0)
        #expect(overview.averageWake == 420)
        #expect(overview.figures.map(\.title) == ["Geschlafen", "Eingeschlafen", "Aufgewacht"])
        #expect(overview.figures.map(\.value) == ["Ø 7 h 30 min", "Ø 00:00", "Ø 07:00"])
        let noClock = ScoreOverview.make([outcome(today, score: 80, asleep: nil, bedtime: nil, wake: nil)], kind: .days,
                                         today: today, clock: clock)
        #expect(noClock.figures.isEmpty)
    }

    @Test func sentenceIsTheTrendSentence() throws {
        let today = "2026-12-24"
        // This week of days: 80; the 7 days before: 74.
        let outcomes = nights(endingOn: today, offsets: Array(0..<14), score: { $0 < 7 ? 80 : 74 })
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        let change = Trends.change(outcomes, metric: .sleepScore, period: .lastDays(7), today: today, clock: clock)
        #expect(overview.sentence == change.sentence)
        #expect(overview.sentence == "Schlafwert in den letzten 7 Tagen: 80 im Durchschnitt, 6 Punkte höher als in den 7 Tagen davor.")
        #expect(overview.previousAverageScore == 74)
        #expect(overview.difference == 6)
        #expect(overview.isImprovement == true)
        #expect(overview.averageScore == change.current.mean)

        let weeks = ScoreOverview.make(nights(endingOn: today, offsets: Array(0..<60), score: { _ in 78 }), kind: .weeks,
                                       today: today, clock: clock)
        #expect(weeks.sentence == "Schlafwert in den letzten 30 Tagen: 78 im Durchschnitt, ähnlich wie in den 30 Tagen davor.")
        #expect(weeks.isImprovement == nil)
    }

    @Test func noSentenceWithFewerThanThreeNightsOnASide() {
        let today = "2026-12-24"
        let outcomes = nights(endingOn: today, offsets: [0, 1, 2, 7, 8])
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        #expect(overview.sentence == nil)
        #expect(overview.difference == nil)
        #expect(overview.previousAverageScore == nil)
        #expect(overview.averageScore == 80)
    }

    @Test func emptyInput() {
        for kind in ScorePeriodKind.allCases {
            let overview = ScoreOverview.make([], kind: kind, today: "2026-12-24", clock: clock)
            #expect(overview.bars.isEmpty)
            #expect(overview.averageScore == nil)
            #expect(overview.averageText == nil)
            #expect(overview.nights == 0)
            #expect(overview.sentence == nil)
            #expect(overview.figures.isEmpty)
            #expect(!overview.showsChart)
            #expect(overview.caption == "Schlafwert · \(kind.windowTitle) · 0 Nächte")
        }
        #expect(ScoreOverview.emptyText == "Ab zwei Nächten siehst du hier deinen Verlauf.")
        let broken = ScoreOverview.make([outcome("2026-12-24", score: 80)], kind: .days, today: "kaputt", clock: clock)
        #expect(broken.bars.isEmpty)
        #expect(broken.nights == 0)
        // One night is not yet a chart.
        let one = ScoreOverview.make([outcome("2026-12-24", score: 80)], kind: .days, today: "2026-12-24", clock: clock)
        #expect(one.nights == 1)
        #expect(!one.showsChart)
        #expect(one.caption == "Schlafwert · 7 Tage · 1 Nacht")
        // A young history: the first-use text.
        #expect(!one.hasOlderNights)
        #expect(one.emptyStateText == ScoreOverview.emptyText)
        for kind in ScorePeriodKind.allCases {
            let overview = ScoreOverview.make([], kind: kind, today: "2026-12-24", clock: clock)
            #expect(overview.emptyStateText == ScoreOverview.emptyText)
        }
    }

    @Test func aQuietWindowWithOlderNightsNamesTheWindow() {
        let today = "2026-12-24"
        // One scored night in the last 7 days and many before them (the watch was forgotten for a week).
        let outcomes = nights(endingOn: today, offsets: [0] + Array(8..<300))
        let days = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        #expect(days.nights == 1)
        #expect(!days.showsChart)
        #expect(days.hasOlderNights)
        #expect(days.emptyStateText == "In den letzten 7 Tagen hat nur eine Nacht einen Schlafwert.")
        // The weeks still have their chart.
        let weeks = ScoreOverview.make(outcomes, kind: .weeks, today: today, clock: clock)
        #expect(weeks.showsChart)
        #expect(weeks.hasOlderNights)

        // No scored night in the window at all.
        let none = ScoreOverview.make(nights(endingOn: today, offsets: Array(31..<60)), kind: .weeks, today: today,
                                      clock: clock)
        #expect(none.nights == 0)
        #expect(none.emptyStateText == "In den letzten 30 Tagen hat keine Nacht einen Schlafwert.")
        let months = ScoreOverview.make(nights(endingOn: today, offsets: [95]), kind: .months, today: today,
                                        clock: clock)
        #expect(months.emptyStateText == "In den letzten 90 Tagen hat keine Nacht einen Schlafwert.")

        // Older nights without a score, broken ones and nights after today don't count as a history.
        let unscored = [outcome(today, score: 80), outcome("2026-12-01", score: nil),
                        outcome("2026-12-02", score: .nan), outcome("not-a-day", score: 70),
                        outcome("2026-12-30", score: 75)]
        let young = ScoreOverview.make(unscored, kind: .days, today: today, clock: clock)
        #expect(!young.hasOlderNights)
        #expect(young.emptyStateText == ScoreOverview.emptyText)
        // An invalid day has no window and no history.
        #expect(!ScoreOverview.make(outcomes, kind: .days, today: "kaputt", clock: clock).hasOlderNights)
    }

    @Test func brokenValuesDontCount() {
        let today = "2026-12-24"
        let outcomes = [outcome(today, score: Double.nan), outcome("2026-12-23", score: -5), outcome("2026-12-22", score: 81.6),
                        outcome("not-a-day", score: 10)]
        let overview = ScoreOverview.make(outcomes, kind: .days, today: today, clock: clock)
        #expect(overview.nights == 1)
        #expect(overview.bars.map(\.id) == ["2026-12-22", "2026-12-23", "2026-12-24"])
        #expect(overview.bars.first?.valueText == "Schlafwert 82")
        #expect(overview.bars.first?.roundedScore == 82)
    }

    @Test func rangeTexts() {
        #expect(ScoreOverview.rangeText("2026-12-14", "2026-12-20") == "14.–20. Dez.")
        #expect(ScoreOverview.rangeText("2026-12-28", "2027-01-03") == "28. Dez. – 3. Jän.")
        #expect(ScoreOverview.rangeText("2026-03-30", "2026-04-05") == "30. März – 5. Apr.")
        #expect(ScoreOverview.rangeText("2026-12-21", "2026-12-21") == "21. Dez.")
    }

    @Test func codableRoundTrip() throws {
        let overview = ScoreOverview.make(nights(endingOn: "2026-12-24", offsets: Array(0..<20)), kind: .weeks,
                                          today: "2026-12-24", clock: clock)
        let data = try JSONEncoder().encode(overview)
        #expect(try JSONDecoder().decode(ScoreOverview.self, from: data) == overview)
    }

    // MARK: Demo nights

    @Test func demoNightsAddUp() throws {
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: clock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: clock)
        let now = clock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: SerenaSettings(), clock: clock,
                                                             now: now))
        let outcomes = SleepInsights.outcomes(analysis, logs: logs, clock: clock)
        for kind in ScorePeriodKind.allCases {
            let overview = ScoreOverview.make(outcomes, kind: kind, today: "2026-11-22", clock: clock)
            #expect(overview.showsChart, "\(kind)")
            #expect(overview.bars.map(\.nights).reduce(0, +) == overview.nights, "\(kind)")
            #expect(overview.bars.last?.isCurrent == true, "\(kind)")
            #expect(overview.bars.first.map { $0.nights > 0 } == true, "\(kind)")
            #expect(Set(overview.bars.map(\.id)).count == overview.bars.count, "\(kind)")
            #expect(overview.bars.map(\.start) == overview.bars.map(\.start).sorted(), "\(kind)")
            // The same number as the report's window (Trends.change over the same days).
            let change = Trends.change(outcomes, metric: .sleepScore, period: kind.period, today: "2026-11-22", clock: clock)
            if let mean = change.current.mean, let average = overview.averageScore {
                #expect(abs(mean - average) < 1e-9, "\(kind)")
            }
            for bar in overview.bars {
                #expect(bar.score.map { $0 >= 0 && $0 <= 100 } ?? (bar.nights == 0), "\(kind) \(bar.id)")
            }
        }
        // 45 demo nights: the months view starts in October, not with empty bars.
        let months = ScoreOverview.make(outcomes, kind: .months, today: "2026-11-22", clock: clock)
        #expect(months.bars.map(\.id) == ["2026-10", "2026-11"])
    }
}
