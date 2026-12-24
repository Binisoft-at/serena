import SwiftUI
import Charts
import BinisoftKit
import SerenaCore

/// The Bericht's chart: the Schlafwert of the window from Core's `ScoreOverview` – the same bars, periods and
/// averages as Heute's „Verlauf“ (7 days by day, 30 days by ISO week, 90 days by month), so both screens tell the
/// same story. A selected bar shows its period above the chart; the dashed line is the window's average.
struct ReportChart: View {
    let overview: ScoreOverview
    let clock: DayClock
    /// The selected bar's id.
    @State private var selection: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let selected = selection.flatMap { id in overview.bars.first { $0.id == id } }
        VStack(alignment: .leading, spacing: Spacing.item) {
            header(selected)
            if overview.showsChart {
                chart(selected)
                    .frame(height: 160)
            } else {
                // The first-use text, or the window by name when older nights exist (as on Heute).
                Text(overview.emptyStateText)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            figures
        }
        .serenaCard()
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// "Schlafwert pro Nacht" (or per week or month) and the window, or the selected bar.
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
                Text(Self.title(overview.kind))
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(overview.caption)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    /// The bars' period in the title: a night, a week, a month.
    static func title(_ kind: ScorePeriodKind) -> String {
        switch kind {
        case .days: ReportCopy.chartTitle
        case .weeks: "Schlafwert pro Woche"
        case .months: "Schlafwert pro Monat"
        }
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
        .chartXSelection(value: $selection)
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
