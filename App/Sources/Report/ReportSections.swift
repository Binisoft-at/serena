import SwiftUI
import BinisoftKit
import SerenaCore

// The Bericht's parts, top to bottom. Every text comes from Core (`TrendReport`, `ReportCopy`): the app only lays
// them out. In the evening and at night the report has no sleep bank and no points (`TrendReport.evening`); the
// figure of the Buddy never shows here.

/// The mean score with the comparison and how many nights it rests on.
struct ReportHeaderCard: View {
    let report: TrendReport
    /// The ring fills once, but stays still at night.
    let animated: Bool

    var body: some View {
        VStack(spacing: Spacing.item) {
            ScoreDial(score: report.meanText.flatMap { Int($0) }, caption: ReportCopy.meanTitle, size: 150,
                      animated: animated)
            VStack(spacing: 4) {
                Text(report.changeLine)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Text(report.coverageLine)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
        .serenaCard()
    }
}

/// Too few scored nights in the window: "Noch zu wenige Nächte" and how many are missing.
struct ReportEmptyCard: View {
    let report: TrendReport

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Label {
                Text(report.headline)
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: "hourglass")
                    .foregroundStyle(Palette.accent)
            }
            .font(.headline)
            ForEach(report.summary, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }
}

/// „So lief es“: the headline and its sentences (best and weakest night, sleep against the need, regularity, the
/// bank in the daytime).
struct ReportSummarySection: View {
    let report: TrendReport

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle(ReportCopy.summaryTitle)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(report.headline)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(report.summary, id: \.self) { line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textPrimary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .serenaCard()
            .accessibilityElement(children: .combine)
        }
    }
}

/// „Regelmäßigkeit“, „Schlafkonto“ (not in the evening) and „Schlafdauer“ side by side; under each other at the
/// accessibility sizes.
struct ReportTiles: View {
    let report: TrendReport
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let value: String
        let detail: String?
    }

    private var tiles: [Tile] {
        var tiles: [Tile] = []
        if let value = report.regularityValue {
            tiles.append(Tile(id: "regularity", title: ReportCopy.regularityTile, symbol: "metronome", value: value,
                              detail: report.regularity?.label.title))
        }
        if !report.evening, let value = report.bankValue {
            tiles.append(Tile(id: "bank", title: ReportCopy.bankTile, symbol: "banknote", value: value,
                              detail: report.bankSubtitle))
        }
        if let value = report.durationValue {
            tiles.append(Tile(id: "duration", title: ReportCopy.durationTile, symbol: "moon.zzz", value: value,
                              detail: report.durationSubtitle))
        }
        return tiles
    }

    var body: some View {
        let tiles = self.tiles
        if !tiles.isEmpty {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
            layout {
                ForEach(tiles) { tile in
                    VStack(alignment: .leading, spacing: 4) {
                        CaptionLabel(title: tile.title, symbol: tile.symbol, color: Palette.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(tile.value)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Palette.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if let detail = tile.detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .serenaCard(padding: 14)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// „Besser geworden“ and „Weniger gut“ (Core's `TrendChange` sentences, word for word), or "Nichts hat sich
/// deutlich verändert.".
struct ReportChangesSection: View {
    let report: TrendReport

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            if report.improved.isEmpty && report.worsened.isEmpty {
                Text(ReportCopy.noChanges)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .serenaCard()
            } else {
                if !report.improved.isEmpty {
                    group(ReportCopy.improvedTitle, symbol: "arrow.up.right", tint: Palette.successText,
                          rows: report.improved)
                }
                if !report.worsened.isEmpty {
                    // A neutral colour: a weaker value is no alarm.
                    group(ReportCopy.worsenedTitle, symbol: "arrow.down.right", tint: Palette.textSecondary,
                          rows: report.worsened)
                }
            }
        }
    }

    private func group(_ title: String, symbol: String, tint: Color, rows: [TrendChange]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle(title)
            VStack(alignment: .leading, spacing: Spacing.item) {
                ForEach(rows) { change in
                    Label {
                        Text(change.sentence)
                            .font(.subheadline)
                            .foregroundStyle(Palette.textPrimary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: symbol)
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                    }
                }
            }
            .serenaCard()
        }
    }
}

/// „Deine größten Hebel“: score parts that cost points, influences that go with worse (or better) nights in your
/// own data, and at most one early hint – each with its evidence. In the evening without points.
struct ReportLeversSection: View {
    let report: TrendReport

    var body: some View {
        if !report.levers.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.item) {
                SectionTitle(ReportCopy.leversTitle)
                VStack(alignment: .leading, spacing: Spacing.item + 4) {
                    ForEach(report.levers) { lever in
                        row(lever)
                    }
                }
                .serenaCard()
            }
        }
    }

    private func row(_ lever: ReportLever) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
                Text(lever.title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let badge = lever.badge {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.onSubtle)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Palette.subtleSurface, in: Capsule())
                }
            }
            Text(lever.text(evening: report.evening))
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// „Nächste Schritte“, numbered: the coach's step for a score part, the advice for an influence – and, where a
/// built-in habit fits, „Zur Abendroutine hinzufügen“ (it turns the habit on in the settings).
struct ReportStepsSection: View {
    let report: TrendReport
    @Environment(AppModel.self) private var app
    /// Counts habits turned on, for the one quiet haptic.
    @State private var added = 0

    var body: some View {
        if !report.steps.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.item) {
                SectionTitle(ReportCopy.stepsTitle)
                VStack(alignment: .leading, spacing: Spacing.item + 4) {
                    ForEach(Array(report.steps.enumerated()), id: \.element.id) { index, step in
                        row(step, number: index + 1)
                    }
                    // The coach's steps name tonight's times: the same note as on its card.
                    if report.steps.contains(where: { $0.leverID.hasPrefix("score.") }) {
                        Text(ScoreCoach.selfDetermination)
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .serenaCard()
            }
            .sensoryFeedback(.selection, trigger: added)
        }
    }

    private func row(_ step: ReportStep, number: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.item) {
            Text("\(number).")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(step.text)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                if let habitID = step.habitID, let habit = HabitCatalog.builtIn(habitID) {
                    habitButton(habit, isOn: step.isHabitEnabled)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// „Zur Abendroutine hinzufügen“, or „In deiner Abendroutine“ once it is on (a morning habit: the habits).
    @ViewBuilder
    private func habitButton(_ habit: HabitDefinition, isOn: Bool) -> some View {
        let evening = habit.timing == .evening
        if isOn {
            Label(evening ? ReportCopy.habitAdded : "In deinen Gewohnheiten", systemImage: "checkmark.circle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.successText)
        } else {
            Button {
                let id = habit.id
                app.settings.update { settings in
                    if !settings.enabledHabits.contains(id) { settings.enabledHabits.append(id) }
                }
                added += 1
            } label: {
                Label(evening ? ReportCopy.addHabit : "Zu den Gewohnheiten hinzufügen", systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: Spacing.touch, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Schaltet die Gewohnheit „\(habit.title)“ ein.")
        }
    }
}

/// „Was Serena noch lernen möchte“: influences that still need nights before anything can be said, then – in the
/// morning and the daytime – the morning's open question when it stands on its own, if there is one.
struct ReportLearningSection: View {
    let report: TrendReport
    let phase: BuddyPhase
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            if !report.learning.isEmpty {
                SectionTitle(ReportCopy.learningTitle)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(ReportCopy.learningIntro)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(report.learning) { progress in
                        Label {
                            Text(TrendReport.learningText(progress))
                                .font(.subheadline)
                                .foregroundStyle(Palette.textPrimary)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "hourglass")
                                .foregroundStyle(Palette.accent)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .serenaCard()
            }
            // The morning's question in the morning and the daytime, only one of its own: a quick tag's question is
            // the check-in's, and the evening's is the Abendroutine's.
            if phase == .morning || phase == .day {
                BuddyQuestionCard(moment: .morning, now: now, style: .card, standaloneOnly: true)
            }
        }
    }
}

/// "Zusammenhänge, keine Ursachen …", with the evening's addition.
struct ReportFooter: View {
    let report: TrendReport

    var body: some View {
        Text(report.footer)
            .font(.footnote)
            .foregroundStyle(Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
