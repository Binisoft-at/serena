import Foundation
import Observation
import SerenaCore

/// The Buddy's reports on the iPhone: the Bericht for 7, 30 or 90 days (`TrendReports.make`), the week at a
/// glance for the watch, and the day's Buddy line on Heute (the report day's "Dein Wochenbericht ist da." or at
/// most one trend sentence). Core builds every sentence; this caches the results per recompute (Heute asks
/// every minute) and remembers, device-only in `BuddyMemory`, the day the report was opened and the kind of the
/// day's trend line. Computed in memory, never stored, never sent anywhere but the person's own watch.
@MainActor
@Observable
final class BuddyReports {
    @ObservationIgnored let analysis: AnalysisStore
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let memory: BuddyMemory
    /// Reports of the current recompute and settings, by window, day and mode.
    @ObservationIgnored private var reports: [ReportKey: TrendReport] = [:]
    @ObservationIgnored private var basis: (revision: Int, settings: SerenaSettings)?
    /// The day's Buddy line for the current recompute.
    @ObservationIgnored private var line: (key: LineKey, text: String?)?

    private struct ReportKey: Hashable {
        var range: ScorePeriodKind
        var today: String
        var evening: Bool
    }

    private struct LineKey: Equatable {
        var revision: Int
        var settings: SerenaSettings
        var today: String
        var seen: Bool
        var pinned: TrendNotice.Kind?
    }

    init(analysis: AnalysisStore, settings: SettingsStore, memory: BuddyMemory) {
        self.analysis = analysis
        self.settings = settings
        self.memory = memory
    }

    var clock: DayClock { analysis.clock }

    // MARK: The report

    /// The report for the window of `range` ending on the newest analysed night up to `now`'s day. In the evening
    /// and at night (`phase`) without the sleep bank and without points. nil before the first analysis.
    func report(_ range: ScorePeriodKind, phase: BuddyPhase, now: Date) -> TrendReport? {
        guard let sleep = analysis.analysis else { return nil }
        let value = settings.value
        if basis?.revision != analysis.revision || basis?.settings != value {
            reports = [:]
            basis = (analysis.revision, value)
        }
        let today = clock.day(now)
        let key = ReportKey(range: range, today: today, evening: !phase.showsSleepDebt)
        if let cached = reports[key] { return cached }
        let report = TrendReports.make(analysis: sleep, records: Array(analysis.records.values),
                                       logs: Array(analysis.logs.values), board: analysis.impactBoard,
                                       insights: analysis.insightReport, settings: value, range: range, today: today,
                                       phase: phase, clock: clock)
        reports[key] = report
        return report
    }

    /// The report was opened (the report day's line goes then).
    func markSeen(now: Date) {
        memory.markReportSeen(day: clock.day(now))
    }

    /// `now`'s day is the report day (Settings › Buddy, Sunday by default).
    func isReportDay(now: Date) -> Bool {
        TrendReports.isReportDay(clock.day(now), settings: settings.value, clock: clock)
    }

    // MARK: The watch

    /// "Deine Woche" for the watch (`BuddyBrief.Week`, WatchConnectivity only – never the widgets' brief.json):
    /// the 7-day report in the day's words, shown there on the report day (the next one from `now`'s day on).
    /// nil without a report (fewer than three scored nights).
    func weekGlance(now: Date = Date()) -> BuddyBrief.Week? {
        guard let report = report(.days, phase: .day, now: now) else { return nil }
        return BuddyBrief.Week(report: report, reportDay: nextReportDay(from: clock.day(now)))
    }

    /// The first report day on or after `day`.
    private func nextReportDay(from day: String) -> String {
        let ahead = (settings.value.reportWeekday - clock.weekday(day) + 7) % 7
        return clock.day(day, adding: ahead)
    }

    // MARK: The Buddy line

    /// The Buddy's line for Heute (`BuddyContext.reportLine`), in the daytime only: on the report day "Dein
    /// Wochenbericht ist da." until the report was opened (when there is a 7-day report), otherwise the day's
    /// trend sentence (`TrendReports.notice`). The first trend found on a day stays that day – by its kind; its
    /// sentence is rebuilt from the analysis – and it never turns into another one. nil in the morning, the
    /// evening and at night, and when there is nothing to say.
    func buddyLine(phase: BuddyPhase, now: Date) -> String? {
        guard phase == .day, let sleep = analysis.analysis else { return nil }
        let today = clock.day(now)
        let key = LineKey(revision: analysis.revision, settings: settings.value, today: today,
                          seen: memory.isReportSeen(day: today), pinned: memory.pinnedNotice(day: today))
        if let line, line.key == key { return line.text }
        let logs = Array(analysis.logs.values)
        let notice: TrendNotice?
        if let pinned = key.pinned {
            notice = TrendReports.notice(analysis: sleep, logs: logs, phase: phase, today: today, clock: clock,
                                         kind: pinned)
        } else {
            notice = TrendReports.notice(analysis: sleep, logs: logs, phase: phase, today: today, clock: clock)
            if let notice { memory.pinNotice(notice.kind, day: today) }
        }
        // The report day's line only when there is a report to open. Asked only on that day while it isn't opened
        // (the line doesn't depend on it otherwise), and by the count alone: this runs in Heute's body, and the
        // whole report (with the board and the insights) waits until the Bericht or the watch needs it.
        let reportSeen = key.seen || !TrendReports.isReportDay(today, settings: key.settings, clock: clock)
            || !TrendReports.hasReport(outcomes: analysis.sleepOutcomes, analysis: sleep, range: .days, today: today,
                                       clock: clock)
        let text = TrendReports.buddyLine(today: today, settings: settings.value, notice: notice,
                                          reportSeen: reportSeen, clock: clock)
        line = (LineKey(revision: key.revision, settings: key.settings, today: today, seen: key.seen,
                        pinned: memory.pinnedNotice(day: today)), text)
        return text
    }
}

extension AppModel {
    /// The Bericht sheet for a window (Heute's „Verlauf“, the Buddy's „Bericht ansehen“, the Nächte tab). Like every
    /// sheet it waits while one with input is open (`present`). Opening it marks the report as seen
    /// (`ReportView`).
    func openReport(_ range: ScorePeriodKind = .days) {
        present(.report(range))
    }
}
