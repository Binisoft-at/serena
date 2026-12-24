import SwiftUI
import BinisoftKit
import SerenaCore

/// „Bericht“ (sheet): how the last 7, 30 or 90 days went – the mean Schlafwert against the same time before, the
/// chart of Heute's „Verlauf“ for the same window, „So lief es“, regularity, sleep bank and sleep against the need,
/// what got better or weaker, the biggest levers with next steps, and what Serena still wants to learn (with the
/// morning's open question when it stands on its own). Built by Core (`TrendReports.make`, via `BuddyReports`);
/// links, never causes.
///
/// In the evening and at night it speaks without the sleep bank and without points, and at night it stays still.
/// Opened from Heute's „Verlauf“, the Buddy's „Bericht ansehen“ and the Nächte tab (`AppModel.openReport`);
/// opening it marks the report as seen.
struct ReportView: View {
    @Environment(AppModel.self) private var app
    @State private var range: ScorePeriodKind

    init(range: ScorePeriodKind = .days) {
        _range = State(initialValue: range)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Each minute, so the evening wording starts on time while the sheet is open.
                TimelineView(.everyMinute) { context in
                    ReportContent(range: $range, now: app.demoNow ?? context.date)
                }
                .padding(Spacing.page)
                .padding(.bottom, Spacing.item)
            }
            .sleepBackground()
            .navigationTitle(ReportCopy.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: range)
        .onAppear {
            app.reports.markSeen(now: app.now)
        }
    }
}

/// The report of one window at one moment.
private struct ReportContent: View {
    @Binding var range: ScorePeriodKind
    let now: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        let phase = app.sleepPhase(at: now)
        let report = app.reports.report(range, phase: phase, now: now)
        VStack(alignment: .leading, spacing: Spacing.section) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Picker(ScorePeriodKind.pickerTitle, selection: $range) {
                    ForEach(ScorePeriodKind.allCases) { kind in
                        Text(kind.windowTitle).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                if let report {
                    Text(report.windowTitle(clock: clock))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            if let report {
                if report.isEmpty {
                    ReportEmptyCard(report: report)
                    ReportLearningSection(report: report, phase: phase, now: now)
                } else {
                    ReportHeaderCard(report: report, animated: phase != .night)
                    // A new window starts without a selected bar.
                    ReportChart(overview: report.overview, clock: clock)
                        .id(report.range)
                    ReportSummarySection(report: report)
                    ReportTiles(report: report)
                    ReportChangesSection(report: report)
                    ReportLeversSection(report: report)
                    ReportStepsSection(report: report)
                    ReportLearningSection(report: report, phase: phase, now: now)
                    ReportFooter(report: report)
                }
            } else {
                Text("Sobald Serena eine Nacht hat, steht hier dein Bericht.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .serenaCard()
            }
        }
    }
}

#Preview {
    // The tour's practice store: demo nights only, no Health, no alarms, no network.
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return ReportView(range: .days)
        .environment(model)
}
