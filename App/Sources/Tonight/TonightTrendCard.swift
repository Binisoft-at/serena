import SwiftUI
import Charts
import BinisoftKit
import SerenaCore

/// Heute's „Verlauf“: the Schlafwert over the last 7 days (by day), 30 days (by ISO week) or 90 days (by month),
/// from Core's `ScoreOverview` – the same windows, bars and sentence as the Buddy report. A tap on a bar selects it
/// (its period shows above the chart) until a second tap or another segment; the link opens the nights (Tage: the
/// Nächte tab, at the selected day; Wochen and Monate: all nights grouped that way, pushed by value onto Heute's
/// stack – `TonightView` holds the destination, so the list stays open when this card leaves at the evening
/// start), and „Bericht ansehen“ the Bericht for the same window. Morning and daytime only (`HomeScoreStyle.full`).
struct TonightTrendCard: View {
    /// The chosen segment (a UI preference on this iPhone, not synced, no Health value).
    static let storageKey = "serena.home.trendRange"
    /// The card's scroll anchor (`-DemoScreen tonight-trend` scrolls here).
    static let anchor = "tonight-trend"

    var now: Date = Date()
    @Environment(AppModel.self) private var app
    @AppStorage(TonightTrendCard.storageKey) private var storedKind: ScorePeriodKind = .days
    /// Demo launches and the tour's practice page keep the segment in memory only.
    @State private var sessionKind: ScorePeriodKind?

    private var isEphemeral: Bool { app.launch.isDemo || app.isSandbox }

    private var kind: ScorePeriodKind {
        guard isEphemeral else { return storedKind }
        // The screenshot of the card shows the weeks.
        return sessionKind ?? (app.launch.screen == "tonight-trend" ? .weeks : .days)
    }

    private var kindBinding: Binding<ScorePeriodKind> {
        Binding(get: { kind }, set: { value in
            if isEphemeral { sessionKind = value } else { storedKind = value }
        })
    }

    var body: some View {
        let clock = app.analysis.clock
        let kind = self.kind
        // The outcomes once per body (they are rebuilt on every access).
        let overview = ScoreOverview.make(app.analysis.sleepOutcomes, kind: kind, today: clock.day(now), clock: clock)
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle(ScoreOverview.title, subtitle: ScoreOverview.subtitle)
            Picker(ScorePeriodKind.pickerTitle, selection: kindBinding) {
                ForEach(ScorePeriodKind.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if overview.showsChart {
                // A new segment starts without a selected bar.
                TonightTrendContent(overview: overview, clock: clock)
                    .id(kind)
            } else {
                // The first-use text, or the window by name when older nights exist.
                Text(overview.emptyStateText)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TonightTrendLink(kind: kind, day: nil)
            }
            // The Bericht for the chosen window; only once there is something to report.
            if overview.showsChart {
                TonightReportLink(kind: kind)
            }
        }
        .serenaCard()
        .sensoryFeedback(.selection, trigger: kind)
    }
}

/// The chart with its header, the comparison sentence, the averages and the link. Holds the bar selection, so
/// tapping the bars doesn't rebuild the overview.
private struct TonightTrendContent: View {
    let overview: ScoreOverview
    let clock: DayClock
    /// The selected bar's id: set by a tap and kept after the finger lifts, so the link can open that day; a
    /// second tap on the same bar clears it, and a new segment starts without one (`.id(kind)`).
    @State private var selection: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let selected = selection.flatMap { id in overview.bars.first { $0.id == id } }
        VStack(alignment: .leading, spacing: Spacing.item) {
            header(selected)
            chart(selected)
                .frame(height: 150)
            if let sentence = overview.sentence {
                Text(sentence)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            figures
            TonightTrendLink(kind: overview.kind, day: selected?.kind == .days ? selected?.start : nil)
        }
        // Only when a bar gets selected, not when the selection clears.
        .sensoryFeedback(.selection, trigger: selection) { _, new in new != nil }
    }

    /// The window's average („Ø 78“, „Schlafwert · 30 Tage · 12 Nächte“), or the selected bar
    /// („KW 51 · 14.–20. Dez.“, „Ø 81 · 6 Nächte“).
    private func header(_ selected: ScorePeriodBar?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let selected {
                Text(selected.title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text(selected.valueText)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            } else {
                ValueText(value: overview.averageText ?? "–", size: 30)
                Text(overview.caption)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func chart(_ selected: ScorePeriodBar?) -> some View {
        let bars = overview.bars
        let ids = bars.map(\.id)
        return Chart {
            ForEach(bars) { bar in
                // An empty period keeps its place on the axis with a bar of no height (never a 0 score).
                BarMark(x: .value("Zeitraum", bar.id), y: .value("Schlafwert", bar.score ?? 0))
                    .foregroundStyle(color(bar, selected: selected))
                    .cornerRadius(4)
                    .accessibilityLabel(Text(bar.title))
                    .accessibilityValue(Text(bar.accessibilityValue))
            }
            if let average = overview.averageScore {
                RuleMark(y: .value("Durchschnitt", average))
                    .foregroundStyle(Palette.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: ids)
        .chartYScale(domain: 0.0...100.0)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: ids) { value in
                AxisValueLabel {
                    if let id = value.as(String.self), let bar = bars.first(where: { $0.id == id }) {
                        Text(bar.label)
                    }
                }
            }
        }
        // A tap selects and the selection stays (the default gesture drops it again when the finger lifts); a
        // second tap on the selected bar clears it.
        .chartXSelection(value: $selection)
        .chartGesture { proxy in
            SpatialTapGesture()
                .onEnded { tap in
                    let before = selection
                    proxy.selectXValue(at: tap.location.x)
                    if before != nil, selection == before {
                        selection = nil
                    }
                }
        }
    }

    private func color(_ bar: ScorePeriodBar, selected: ScorePeriodBar?) -> Color {
        guard let score = bar.roundedScore else { return .clear }
        let base = Palette.score(score)
        guard let selected else { return base.opacity(0.85) }
        return selected.id == bar.id ? base : base.opacity(0.4)
    }

    /// „Geschlafen Ø 7 h 12 min“, „Eingeschlafen Ø 23:15“, „Aufgewacht Ø 06:50“: side by side, stacked at the
    /// accessibility sizes.
    @ViewBuilder
    private var figures: some View {
        let figures = overview.figures
        if !figures.isEmpty {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
            layout {
                ForEach(figures) { figure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(figure.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(figure.value)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// „Bericht ansehen · 30 Tage ›“: the Buddy's Bericht for the window the card shows (`AppModel.openReport`, a sheet
/// that waits while one with input is open). The report reuses `ScoreOverview`, so it opens on the same bars and
/// sentence.
private struct TonightReportLink: View {
    let kind: ScorePeriodKind
    @Environment(AppModel.self) private var app

    var body: some View {
        TonightLinkRow(symbol: "chart.bar.doc.horizontal", title: BuddyAction.showReport.title,
                       value: kind.windowTitle, hint: "Öffnet den Bericht für die letzten \(kind.windowTitle).") {
            app.openReport(kind)
        }
    }
}

/// „In Nächte ansehen ›“ (the Nächte tab, at the selected day), „Alle Nächte nach Wochen ›“ or „… nach
/// Monaten ›“ (the full history on Heute's own stack: a value link, its destination is `TonightView`'s).
private struct TonightTrendLink: View {
    let kind: ScorePeriodKind
    /// The selected day (Tage only).
    let day: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        if let grouping = kind.historyGrouping {
            NavigationLink(value: grouping) {
                TonightLinkLabel(symbol: "list.bullet.rectangle", title: kind.linkTitle)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Zeigt alle Nächte.")
        } else {
            TonightLinkRow(symbol: "moon.zzz", title: kind.linkTitle, hint: "Öffnet den Tab „Nächte“.") {
                app.showSleep(day: day)
                app.show(.sleep)
            }
        }
    }
}
