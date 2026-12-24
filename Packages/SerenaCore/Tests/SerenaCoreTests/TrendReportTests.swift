import Foundation
import Testing
@testable import SerenaCore

private let trClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

/// The demo nights (45, ending Sunday 22 Nov. 2026) analysed at 09:00.
private struct Demo {
    let records = DemoSleep.records(endingOn: "2026-11-22", clock: trClock)
    let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: trClock)
    let settings = SerenaSettings()
    let analysis: SleepAnalysis
    let board: ImpactBoard
    let insights: InsightReport

    init() {
        let now = trClock.date(day: "2026-11-22", minutes: 9 * 60)!
        analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: settings, clock: trClock, now: now))
        board = SleepInsights.board(analysis, records: records, logs: logs, settings: settings, clock: trClock)
        insights = SleepInsights.report(analysis, records: records, logs: logs, settings: settings, clock: trClock,
                                        today: "2026-11-22")
    }

    func report(_ range: ScorePeriodKind, today: String = "2026-11-22", phase: BuddyPhase = .day,
                settings: SerenaSettings? = nil) -> TrendReport {
        TrendReports.make(analysis: analysis, records: records, logs: logs, board: board, insights: insights,
                          settings: settings ?? self.settings, range: range, today: today, phase: phase, clock: trClock)
    }
}

/// A report with only an overview, for the templates.
private func shell(difference: Double?, mean: Double = 78, evening: Bool = false, range: ScorePeriodKind = .days,
                   nights: Int = 6) -> TrendReport {
    let overview = ScoreOverview(kind: range, from: "2026-12-15", to: "2026-12-21", bars: [], averageScore: mean,
                                 nights: nights, averageAsleep: nil, averageBedtime: nil, averageWake: nil,
                                 previousAverageScore: difference.map { mean - $0 }, difference: difference,
                                 isImprovement: difference.map { $0 > 0 }, sentence: nil)
    var report = TrendReport(range: range, from: "2026-12-15", to: "2026-12-21", evening: evening, overview: overview,
                             nightsNeeded: 0, headline: "", summary: [])
    report.headline = ReportCopy.headline(report)
    return report
}

@Suite("Trend report")
struct TrendReportTests {
    @Test func headlineTemplates() {
        #expect(shell(difference: 3.4).headline
            == "Es geht aufwärts: Dein Schlafwert liegt im Schnitt 3 Punkte über den 7 Tagen davor.")
        #expect(shell(difference: 2.4).headline == "Stabil: Dein Schlafwert liegt etwa auf dem Niveau der 7 Tage davor.")
        #expect(shell(difference: -2.6).headline
            == "Etwas schwächer als davor: Dein Schlafwert liegt im Schnitt 3 Punkte darunter.")
        #expect(shell(difference: -3.6, range: .weeks).headline
            == "Etwas schwächer als davor: Dein Schlafwert liegt im Schnitt 4 Punkte darunter.")
        #expect(shell(difference: 6, range: .months).headline
            == "Es geht aufwärts: Dein Schlafwert liegt im Schnitt 6 Punkte über den 90 Tagen davor.")
        #expect(shell(difference: nil, mean: 77.6).headline == "Dein Schlafwert lag im Schnitt bei 78.")
        // The evening leaves out the points.
        #expect(shell(difference: 5, evening: true).headline
            == "Es geht aufwärts: Dein Schlafwert liegt im Schnitt über den 7 Tagen davor.")
        #expect(shell(difference: -5, evening: true).headline
            == "Etwas schwächer als davor: Dein Schlafwert liegt im Schnitt etwas darunter.")
        for difference in [-8.0, -3, 0, 3, 8] {
            #expect(BuddyCopy.isCalmForEvening(shell(difference: difference, evening: true).headline))
        }
    }

    @Test func lines() {
        let report = shell(difference: 4.2)
        #expect(report.changeLine == "+4 gegenüber den 7 Tagen davor")
        #expect(shell(difference: -3.4, range: .weeks).changeLine == "−3 gegenüber den 30 Tagen davor")
        #expect(shell(difference: 0.4).changeLine == "Wie in den 7 Tagen davor")
        #expect(shell(difference: nil).changeLine == "Noch kein Vergleich mit davor")
        #expect(report.coverageLine == "6 von 7 Nächten mit Schlafwert")
        #expect(report.windowTitle(clock: trClock) == "Di., 15. Dez. – Mo., 21. Dez.")
        #expect(report.meanText == "78")
        #expect(report.footer == ReportCopy.footer)
        #expect(shell(difference: 1, evening: true).footer.hasSuffix(ReportCopy.eveningFooter))
        #expect(ReportCopy.emptyText(missing: 2)
            == "Für einen Bericht braucht Serena mindestens 3 Nächte mit Schlafwert in diesem Zeitraum. Es fehlen noch 2.")
        #expect(TrendReport.signed(0) == "±0")
        #expect(TrendReport.signed(-2) == "−2")
    }

    @Test func summarySentences() {
        #expect(ReportCopy.durationSentence(.init(asleepMinutes: 432, needMinutes: 450))
            == "Geschlafen hast du im Schnitt 7 h 12 min, 18 min weniger als dein Bedarf.")
        #expect(ReportCopy.durationSentence(.init(asleepMinutes: 492, needMinutes: 450))
            == "Geschlafen hast du im Schnitt 8 h 12 min, 42 min mehr als dein Bedarf.")
        #expect(ReportCopy.durationSentence(.init(asleepMinutes: 455, needMinutes: 450))
            == "Geschlafen hast du im Schnitt 7 h 35 min, etwa so viel, wie du brauchst.")
        #expect(ReportCopy.durationSentence(.init(asleepMinutes: 455, needMinutes: nil)) == "Geschlafen hast du im Schnitt 7 h 35 min.")
        let regular = TrendReport.Regularity(sri: 82.4, label: .regular, previousSRI: 74, days: 7, onsetSpread: nil, wakeSpread: nil)
        #expect(ReportCopy.regularitySentence(regular)
            == "Deine Schlafzeiten waren in den letzten 7 Tagen regelmäßig (Regelmäßigkeit 82 von 100). Regelmäßiger als davor.")
        let worse = TrendReport.Regularity(sri: 66, label: .irregular, previousSRI: 75, days: 28, onsetSpread: nil, wakeSpread: nil)
        #expect(ReportCopy.regularitySentence(worse).hasSuffix("(Regelmäßigkeit 66 von 100). Unregelmäßiger als davor."))
        let same = TrendReport.Regularity(sri: 80, label: .regular, previousSRI: 78, days: 7, onsetSpread: nil, wakeSpread: nil)
        #expect(ReportCopy.regularitySentence(same).hasSuffix("von 100)."))
        #expect(ReportCopy.bankSentence(.init(end: -80, start: -125), days: 7) == "Schlafkonto: −1 h 20 min, vor 7 Tagen −2 h 5 min.")
        #expect(ReportCopy.bankSentence(.init(end: 10, start: nil), days: 30) == "Schlafkonto: 0 min.")
        #expect(ReportCopy.scorePartEvidence(points: 5.6, nights: 6, of: 7)
            == "Im Schnitt 6 Punkte pro Nacht verloren, in 6 von 7 Nächten.")
        #expect(ReportCopy.scorePartEvidence(points: 1.2, nights: 1, of: 1) == "Im Schnitt 1 Punkt pro Nacht verloren, in 1 von 1 Nacht.")
        #expect(ReportCopy.occurrence(with: 3, known: 7) == "In diesem Zeitraum an 3 von 7 Tagen.")
        let alcohol = ImpactRow(factor: .flag(.alcohol), impactPercent: -6.3, withCount: 6, withoutCount: 20, confidence: .moderate)
        #expect(ReportCopy.impactSentence(alcohol) == "An Tagen mit Alkohol ist dein Schlafwert im Schnitt 6 % niedriger.")
        #expect(ReportCopy.confirmedEvidence(alcohol, sentence: nil, with: 2, known: 7)
            == "An Tagen mit Alkohol ist dein Schlafwert im Schnitt 6 % niedriger. In diesem Zeitraum an 2 von 7 Tagen.")
        #expect(ReportCopy.hintEvidence(alcohol, with: 2, known: 7)
            == "Deutet sich an, ist aber noch nicht sicher (Schlafwert −6 %). In diesem Zeitraum an 2 von 7 Tagen.")
    }

    /// Fewer than 3 scored nights in the window: only the empty state.
    @Test func emptyState() throws {
        let demo = Demo()
        let oldest = try #require(demo.analysis.days.last)
        let report = demo.report(.days, today: oldest)
        #expect(report.isEmpty)
        #expect(report.nightsNeeded == 3 - report.scoredNights)
        #expect(report.headline == "Noch zu wenige Nächte")
        #expect(report.summary == [ReportCopy.emptyText(missing: report.nightsNeeded)])
        #expect(report.levers.isEmpty && report.steps.isEmpty && report.learning.isEmpty)
        let nothing = demo.report(.weeks, today: "2026-01-10")
        #expect(nothing.nightsNeeded == 3)
        #expect(nothing.to == "2026-01-10")
        #expect(nothing.summary.last?.hasSuffix("Es fehlen noch 3.") == true)
    }

    /// The Buddy line's cheap check says exactly what the full report says: every window, every phase, days with
    /// and without enough nights, before, inside and after the demo nights.
    @Test func hasReportMatchesTheReport() throws {
        let demo = Demo()
        let outcomes = SleepInsights.outcomes(demo.analysis, logs: demo.logs, clock: trClock)
        let oldest = try #require(demo.analysis.days.last)
        var days = ["2026-01-10", "2026-12-30", "2026-11-23", "2026-11-29"]
        for offset in [-1, 0, 1, 2, 3, 6, 7, 9, 20, 44] { days.append(trClock.day(oldest, adding: offset)) }
        var both = (with: false, without: false)
        for today in days {
            for range in ScorePeriodKind.allCases {
                for phase in [BuddyPhase.morning, .day, .evening, .night] {
                    let report = demo.report(range, today: today, phase: phase)
                    let cheap = TrendReports.hasReport(outcomes: outcomes, analysis: demo.analysis, range: range,
                                                       today: today, clock: trClock)
                    #expect(cheap == !report.isEmpty, "\(today) \(range) \(phase)")
                    #expect(TrendReports.hasReport(analysis: demo.analysis, logs: demo.logs, range: range, today: today,
                                                   clock: trClock) == cheap)
                    if cheap { both.with = true } else { both.without = true }
                }
            }
        }
        // Both answers occur, so the comparison means something.
        #expect(both.with && both.without)
    }

    @Test func demoReports() {
        let demo = Demo()
        let outcomes = SleepInsights.outcomes(demo.analysis, logs: demo.logs, clock: trClock)
        for range in ScorePeriodKind.allCases {
            let report = demo.report(range)
            #expect(!report.isEmpty, "\(range)")
            #expect(report.to == "2026-11-22")
            #expect(report.days == range.windowDays)
            #expect(trClock.daysBetween(report.from, report.to) == range.windowDays - 1)
            // The same chart and numbers as Heute's „Verlauf“.
            #expect(report.overview == ScoreOverview.make(outcomes, kind: range, today: "2026-11-22", clock: trClock))
            #expect(report.scoredNights >= 3)
            #expect(report.best != nil && report.worst != nil)
            if let best = report.best, let worst = report.worst { #expect(best.value >= worst.value) }
            #expect(report.duration != nil)
            #expect(report.regularity.map { $0.days == min(28, range.windowDays) } ?? true)
            #expect(report.levers.count <= TrendReports.maximumLevers)
            #expect(!report.levers.isEmpty)
            #expect(report.levers.map(\.expectedPoints) == report.levers.map(\.expectedPoints).sorted(by: >))
            #expect(report.levers.filter { if case .hint = $0.kind { true } else { false } }.count <= 1)
            // A confirmed influence is explained by its link to the score, not by another metric.
            for lever in report.levers {
                if case .confirmed = lever.kind { #expect(lever.dayText.contains("Schlafwert"), "\(lever.dayText)") }
            }
            #expect(report.steps.count <= TrendReports.maximumSteps)
            #expect(report.steps.allSatisfy { step in report.levers.contains { $0.id == step.leverID } })
            #expect(Set(report.steps.map(\.text)).count == report.steps.count)
            let habits = report.steps.compactMap(\.habitID)
            #expect(Set(habits).count == habits.count)
            #expect(report.learning.count <= TrendReports.maximumLearning)
            #expect(report.learning.allSatisfy { $0.missingWith > 0 })
            #expect(report.learning.map(\.fraction) == report.learning.map(\.fraction).sorted(by: >))
            #expect(!report.headline.isEmpty)
            #expect(report.summary.contains { $0.hasPrefix("Geschlafen hast du im Schnitt") })
            for text in report.texts + report.levers.map(\.title) {
                #expect(!text.contains("!"), "\(text)")
                #expect(!BuddyCopy.bannedPhrases.contains { text.lowercased().contains($0.lowercased()) }, "\(text)")
            }
            // Improved and worsened are other metrics than the score, sorted into their side.
            #expect(report.improved.allSatisfy { $0.metric != .sleepScore && $0.isImprovement == true })
            #expect(report.worsened.allSatisfy { $0.metric != .sleepScore && $0.isImprovement == false })
        }
    }

    /// In the evening and at night: no bank, no points, no debt.
    @Test func eveningReportsAreCalm() {
        let demo = Demo()
        for range in ScorePeriodKind.allCases {
            let day = demo.report(range, phase: .day)
            for phase in [BuddyPhase.evening, .night] {
                let report = demo.report(range, phase: phase)
                #expect(report.evening)
                #expect(report.bank == nil)
                #expect(report.bankValue == nil)
                #expect(!report.summary.contains { $0.hasPrefix("Schlafkonto") })
                for text in report.texts {
                    #expect(BuddyCopy.isCalmForEvening(text), "\(range) \(text)")
                }
                // The same levers, in calm words.
                #expect(report.levers.map(\.id) == day.levers.map(\.id))
            }
            #expect(!day.evening)
        }
    }

    @Test func stepsOfferHabitsThatArentOnYet() {
        let demo = Demo()
        var all = SerenaSettings()
        all.enabledHabits = HabitCatalog.builtIn.map(\.id)
        for range in ScorePeriodKind.allCases {
            let fresh = demo.report(range, settings: SerenaSettings())
            let enabled = demo.report(range, settings: all)
            #expect(fresh.steps.map(\.text) == enabled.steps.map(\.text))
            #expect(enabled.steps.allSatisfy { !$0.offersHabit })
            for step in fresh.steps where step.habitID != nil {
                #expect(step.offersHabit == !SerenaSettings().enabledHabits.contains(step.habitID!))
            }
        }
    }

    @Test func noticesAndTheBuddyLine() {
        let demo = Demo()
        #expect(TrendReports.notice(analysis: demo.analysis, logs: demo.logs, phase: .night, today: "2026-11-22",
                                    clock: trClock) == nil)
        for phase in [BuddyPhase.morning, .day, .evening] {
            if let notice = TrendReports.notice(analysis: demo.analysis, logs: demo.logs, phase: phase, today: "2026-11-22",
                                                clock: trClock) {
                #expect(notice.day == "2026-11-22")
                #expect(!notice.text.contains("!"))
                if phase == .evening { #expect(BuddyCopy.isCalmForEvening(notice.text), "\(notice.text)") }
                // Rebuilt from its kind alone (a pinned notice).
                #expect(TrendReports.notice(analysis: demo.analysis, logs: demo.logs, phase: phase, today: "2026-11-22",
                                            clock: trClock, kind: notice.kind) == notice)
            }
            for kind in TrendNotice.Kind.allCases {
                let only = TrendReports.notice(analysis: demo.analysis, logs: demo.logs, phase: phase, today: "2026-11-22",
                                               clock: trClock, kind: kind)
                #expect(only.map { $0.kind == kind } ?? true)
                if phase == .evening { #expect(only?.kind != .bankDown) }
            }
        }
        // New bests only on the day of the newest night.
        #expect(TrendReports.notice(analysis: demo.analysis, logs: demo.logs, phase: .day, today: "2026-11-25", clock: trClock,
                                    kind: .newBestScore) == nil)
        #expect(TrendNotice.Kind.allCases.map(\.rawValue)
            == ["newBestScore", "newLongestSleep", "scoreUp", "scoreDown", "moreRegular", "lessRegular", "bankDown"])

        // Sunday is the report day by default; once the report was opened the notice speaks again.
        var settings = SerenaSettings()
        #expect(TrendReports.isReportDay("2026-12-27", settings: settings, clock: trClock))
        #expect(!TrendReports.isReportDay("2026-12-28", settings: settings, clock: trClock))
        let notice = TrendNotice(kind: .scoreUp, day: "2026-12-27", text: ReportCopy.scoreUp(4))
        #expect(notice.text == "Dein Schlafwert ist in den letzten 7 Tagen um 4 Punkte gestiegen.")
        #expect(TrendReports.buddyLine(today: "2026-12-27", settings: settings, notice: notice, reportSeen: false, clock: trClock)
            == "Dein Wochenbericht ist da.")
        #expect(TrendReports.buddyLine(today: "2026-12-27", settings: settings, notice: notice, reportSeen: true, clock: trClock)
            == notice.text)
        #expect(TrendReports.buddyLine(today: "2026-12-28", settings: settings, notice: nil, reportSeen: false, clock: trClock) == nil)
        settings.reportWeekday = 1
        #expect(TrendReports.isReportDay("2026-12-28", settings: settings, clock: trClock))
        #expect(ReportCopy.scoreDown(1).hasPrefix("Dein Schlafwert ist in den letzten 7 Tagen um 1 Punkt gesunken."))
        #expect(ReportCopy.bankDown(70) == "Dein Schlafkonto ist in den letzten 7 Tagen um 1 h 10 min gesunken.")
    }

    @Test func copyIsCalm() {
        let texts = [ReportCopy.title, ReportCopy.nightsRowSubtitle, ReportCopy.meanTitle, ReportCopy.chartTitle,
                     ReportCopy.rollingTitle, ReportCopy.summaryTitle, ReportCopy.improvedTitle, ReportCopy.worsenedTitle,
                     ReportCopy.noChanges, ReportCopy.leversTitle, ReportCopy.stepsTitle, ReportCopy.learningTitle,
                     ReportCopy.learningIntro, ReportCopy.addHabit, ReportCopy.habitAdded, ReportCopy.footer,
                     ReportCopy.eveningFooter, ReportCopy.emptyTitle, ReportCopy.weekTitle, ReportCopy.weekLeverTitle,
                     ReportCopy.weekStepTitle, ReportCopy.watchFooter, ReportCopy.scorePartEvening, ReportCopy.hintEvening,
                     ReportCopy.moreRegular, ReportCopy.lessRegular]
        for text in texts {
            #expect(!text.contains("!"), "\(text)")
            #expect(BuddyCopy.isCalmForEvening(text), "\(text)")
        }
        #expect(ReportCopy.footer.hasPrefix("Zusammenhänge, keine Ursachen"))
        #expect(ReportCopy.hintBadge == "Erster Hinweis")
    }
}
