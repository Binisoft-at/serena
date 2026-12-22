import SwiftUI
import TipKit
import SerenaCore

/// "Was deinen Schlaf beeinflusst": how your days, habits and tags go with your sleep score – confirmed
/// effects, early hints and behaviours that still need nights – plus the weekday rhythm, streaks and
/// what your best nights have in common. Associations only, never causes.
struct InsightsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                SleepInsightsContent()
                    .padding(16)
            }
            .background(SerenaBackground())
            .navigationTitle("Einflüsse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
        }
    }
}

private struct SleepInsightsContent: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let board = app.analysis.impactBoard
        let report = app.analysis.insightReport
        VStack(alignment: .leading, spacing: 18) {
            TipView(SerenaTips.InsightsTip())
            VStack(alignment: .leading, spacing: 4) {
                Text("Was deinen Schlaf beeinflusst")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Wie deine Tage und Gewohnheiten mit deinem Schlafwert zusammenhängen.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
            }

            if let report, report.nightsNeeded > 0 {
                SleepLearningCard(nights: report.nights, needed: report.nightsNeeded)
            }

            if let board {
                let scale = max(10, (board.confirmed + board.hints).map { abs($0.impactPercent) }.max() ?? 10)
                if !board.confirmed.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Deutliche Zusammenhänge", subtitle: "Unterschied im Schlafwert nach Tagen mit und ohne")
                        VStack(spacing: 14) {
                            ForEach(board.confirmed) { row in
                                SleepImpactRowView(row: row, scale: scale, isHint: false)
                            }
                        }
                        .serenaCard()
                    }
                }
                if !board.hints.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(InsightConfidence.low.title, subtitle: "Erst wenige Nächte – das kann sich noch ändern. Bleib dran.")
                        VStack(spacing: 14) {
                            ForEach(board.hints) { row in
                                SleepImpactRowView(row: row, scale: scale, isHint: true)
                            }
                        }
                        .serenaCard()
                    }
                }
                if board.confirmed.isEmpty && board.hints.isEmpty && (report?.nightsNeeded ?? 0) == 0 {
                    Text("Noch keine klaren Unterschiede. Trag weiter Tags und Bewertungen ein – je mehr Nächte, desto deutlicher wird das Bild.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSoft)
                        .serenaCard()
                }
                if !board.locked.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Noch gesperrt", subtitle: lockedSubtitle(board.locked))
                        VStack(spacing: 12) {
                            ForEach(board.locked) { progress in
                                SleepLockedRow(progress: progress)
                            }
                        }
                        .serenaCard()
                    }
                }
            }

            if let report {
                if let weekday = report.weekday {
                    SleepWeekdayCard(pattern: weekday)
                }
                if report.streaks.nights > 0 {
                    SleepStreaksCard(streaks: report.streaks)
                }
                if let best = report.bestNights, !best.sentences.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Was deine besten Nächte gemeinsam haben")
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(best.sentences, id: \.self) { sentence in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "star.fill")
                                        .font(.caption)
                                        .foregroundStyle(Palette.temperature)
                                        .padding(.top, 3)
                                        .accessibilityHidden(true)
                                    Text(sentence)
                                        .font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .serenaCard()
                    }
                }
            }

            Label {
                Text("Das sind Zusammenhänge in deinen eigenen Daten, keine Ursachen. Was dir auffällt, kannst du ausprobieren und schauen, ob es sich bestätigt.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "info.circle")
            }
            .font(.footnote)
            .foregroundStyle(Palette.inkSoft)
            .padding(.horizontal, 4)
        }
    }

    private func lockedSubtitle(_ locked: [InsightFactorProgress]) -> String {
        let minimum = locked.first?.minimumNights ?? 5
        return "Trag mindestens \(minimum) Nächte mit und \(minimum) ohne ein, dann vergleicht Serena."
    }
}

// MARK: - Learning

private struct SleepLearningCard: View {
    let nights: Int
    let needed: Int

    var body: some View {
        let total = max(1, nights + needed)
        HStack(spacing: 14) {
            ZStack {
                ScoreRing(progress: Double(nights) / Double(total), color: Palette.rem, lineWidth: 6)
                Text("\(nights)")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .monospacedDigit()
            }
            .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text("Serena lernt noch")
                    .font(.headline)
                Text("Noch \(SleepText.nights(needed)), dann vergleicht Serena deine Tage mit deinen Nächten.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Impact rows

private struct SleepImpactRowView: View {
    let row: ImpactRow
    /// The largest impact on the board (percent), for the bar length.
    let scale: Double
    let isHint: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.factor.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(row.impactText)
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(row.isPositive ? Palette.moon : Palette.awake)
            }
            SleepImpactBar(percent: row.impactPercent, scale: scale)
            HStack {
                Text("Mit: \(SleepText.nights(row.withCount)) · Ohne: \(SleepText.nights(row.withoutCount))")
                Spacer()
                Text((row.confidence ?? .low).title)
            }
            .font(.caption)
            .foregroundStyle(Palette.inkSoft)
        }
        .opacity(isHint ? 0.78 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.factor.title)
        .accessibilityValue(accessibilityText)
    }

    private var accessibilityText: String {
        let direction = row.isPositive ? "höherer" : "niedrigerer"
        return "\(row.impactText) \(direction) Schlafwert, \(row.withCount) Nächte mit, \(row.withoutCount) ohne, \((row.confidence ?? .low).title)"
    }
}

/// A bar from the centre: left (negative) in `awake`, right (positive) in `moon`.
private struct SleepImpactBar: View {
    let percent: Double
    let scale: Double

    var body: some View {
        GeometryReader { proxy in
            let half: CGFloat = proxy.size.width / 2
            let fraction: Double = min(1, abs(percent) / max(1, scale))
            let length: CGFloat = max(4, half * CGFloat(fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.hairline)
                    .frame(height: 6)
                Capsule()
                    .fill(percent >= 0 ? Palette.moon : Palette.awake)
                    .frame(width: length, height: 6)
                    .offset(x: percent >= 0 ? half : half - length)
                Rectangle()
                    .fill(Palette.inkSoft)
                    .frame(width: 2, height: 12)
                    .offset(x: half - 1)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

// MARK: - Locked

private struct SleepLockedRow: View {
    let progress: InsightFactorProgress

    var body: some View {
        HStack(spacing: 12) {
            ShareRing(share: progress.fraction, color: Palette.rem, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(progress.factor.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("✕ \(progress.withoutCount) · ✓ \(progress.withCount)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.inkSoft)
                }
                Text(progress.text)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.factor.title)
        .accessibilityValue("\(progress.withCount) Nächte mit, \(progress.withoutCount) ohne. \(progress.text)")
    }
}

// MARK: - Weekday pattern

/// Average sleep per night of the week, named after the evening ("So" = Sunday to Monday).
private struct SleepWeekdayCard: View {
    let pattern: InsightWeekdayPattern

    fileprivate struct Bar: Identifiable {
        let id: Int
        let title: String
        let value: Double?
        let wakeWeekday: Int
    }

    private var bars: [Bar] {
        (0..<7).map { evening -> Bar in
            let wake = (evening + 1) % 7 + 1
            return Bar(id: evening, title: ScheduleDay.shortNames[evening], value: pattern.averages[wake], wakeWeekday: wake)
        }
    }

    var body: some View {
        let bars = self.bars
        let highest = bars.compactMap(\.value).max() ?? 1
        let lowestValue = bars.compactMap(\.value).min() ?? 0
        let baseline = max(0, lowestValue - (highest - lowestValue) * 1.5)
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Deine Woche", subtitle: pattern.metric.title)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(bars) { bar in
                        VStack(spacing: 6) {
                            GeometryReader { proxy in
                                VStack {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(color(for: bar))
                                        .frame(height: barHeight(bar.value, baseline: baseline, top: highest, available: proxy.size.height))
                                }
                            }
                            .frame(height: 90)
                            Text(bar.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.inkSoft)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Durchschnitt nach Wochentag")
                .accessibilityValue(accessibilityText(bars))
                Text(pattern.sentence)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Benannt nach dem Abend: „So“ ist die Nacht von Sonntag auf Montag.")
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
            }
            .serenaCard()
        }
    }

    private func barHeight(_ value: Double?, baseline: Double, top: Double, available: CGFloat) -> CGFloat {
        guard let value, top > baseline else { return 4 }
        return max(4, available * CGFloat((value - baseline) / (top - baseline)))
    }

    private func color(for bar: Bar) -> Color {
        guard bar.value != nil else { return Palette.hairline }
        if pattern.isNoticeable && bar.wakeWeekday == pattern.lowest { return Palette.awake }
        if pattern.isNoticeable && bar.wakeWeekday == pattern.highest { return Palette.moon }
        return Palette.core.opacity(0.7)
    }

    private func accessibilityText(_ bars: [Bar]) -> String {
        bars.compactMap { bar in
            bar.value.map { "\(bar.title) \(pattern.metric.formatted($0))" }
        }
        .joined(separator: ", ")
    }
}

// MARK: - Streaks

private struct SleepStreaksCard: View {
    let streaks: InsightStreaks

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Serien", subtitle: "Nächte, in denen du dein Schlafziel erreicht hast")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    SleepStreakTile(title: "Aktuell", value: streaks.current?.length ?? 0, symbol: "flame.fill",
                                    color: Palette.temperature)
                    SleepStreakTile(title: "Rekord", value: streaks.longest?.length ?? 0, symbol: "trophy.fill",
                                    color: Palette.moon)
                    SleepStreakTile(title: "Erreicht", value: streaks.metNights, symbol: "checkmark.circle.fill",
                                    color: Palette.good, suffix: "/ \(streaks.nights)")
                }
                if !streaks.sentence.isEmpty {
                    Text(streaks.sentence)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .serenaCard()
        }
    }
}

private struct SleepStreakTile: View {
    let title: String
    let value: Int
    let symbol: String
    let color: Color
    var suffix: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CaptionLabel(title: title, symbol: symbol, color: color)
            ValueText(value: "\(value)", unit: suffix, size: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
