import SwiftUI
import SerenaCore

/// How much sleep a night needs and why: base need, training, debt payback and naps, tonight's
/// recommended lights-out and the sleep debt of the last 14 nights.
struct SleepNeedView: View {
    let wakeDay: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                SleepNeedContent(wakeDay: wakeDay)
                    .padding(Spacing.page)
            }
            .sleepBackground()
            .navigationTitle("Schlafbedarf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
        }
    }
}

private struct SleepNeedContent: View {
    let wakeDay: String?
    @Environment(AppModel.self) private var app

    /// Tonight when `wakeDay` is nil or tonight's wake day; otherwise a past night.
    private var tonight: TonightOutlook? {
        guard let tonight = app.analysis.tonight else { return nil }
        guard let wakeDay else { return tonight }
        return tonight.wakeDay == wakeDay ? tonight : nil
    }

    var body: some View {
        let clock = app.analysis.clock
        let tonight = self.tonight
        let past = tonight == nil ? wakeDay.flatMap { app.analysis.night($0) } : nil
        let need = tonight?.need ?? past?.need
        let debt = tonight?.debt ?? past?.debt
        VStack(alignment: .leading, spacing: Spacing.section) {
            if let need {
                SleepNeedTotalCard(need: need, title: title(tonight: tonight != nil, clock: clock),
                                   slept: past?.metrics.map { $0.asleepMinutes + (past?.napMinutes ?? 0) })
                SleepNeedPartsCard(need: need)
            } else {
                ContentUnavailableView("Kein Schlafbedarf berechnet", systemImage: "bed.double",
                                       description: Text("Für diese Nacht gibt es noch keine Berechnung."))
            }

            if let tonight {
                SleepLightsOutCard(tonight: tonight)
            }

            if let debt {
                SleepDebtCard(debt: debt, isTonight: tonight != nil)
            }

            SleepNeedMethodCard()
        }
    }

    private func title(tonight: Bool, clock: DayClock) -> String {
        if tonight { return "Heute Nacht brauchst du" }
        guard let wakeDay else { return "Schlafbedarf" }
        return "Bedarf für die Nacht auf \(SleepDates.short(wakeDay, clock: clock))"
    }
}

// MARK: - Total and parts

private struct SleepNeedTotalCard: View {
    let need: SleepNeed
    let title: String
    /// For a past night: what you slept (incl. naps).
    let slept: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
            ValueText(value: SerenaFormat.duration(Double(need.totalMinutes)), size: 40)
            if let slept {
                Text(sleptText(slept))
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .serenaCard()
        .accessibilityElement(children: .combine)
    }

    private func sleptText(_ slept: Double) -> String {
        let diff = slept - Double(need.totalMinutes)
        if diff >= 0 { return "Geschlafen: \(SerenaFormat.duration(slept)) – Bedarf gedeckt." }
        return "Geschlafen: \(SerenaFormat.duration(slept)) – \(SerenaFormat.duration(-diff)) weniger als dein Bedarf."
    }
}

private struct SleepNeedPartsCard: View {
    let need: SleepNeed

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("So setzt er sich zusammen")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(need.parts) { part in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: symbol(part.kind))
                        .foregroundStyle(color(part.kind))
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(part.kind))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                        if part.kind == .base {
                            Text(need.base.explanation)
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(part.text)
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(amount(part))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
            Divider().overlay(Palette.divider)
            HStack {
                Text("Gesamt")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(SerenaFormat.duration(Double(need.totalMinutes)))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
            }
            .foregroundStyle(Palette.textPrimary)
            .accessibilityElement(children: .combine)
        }
        .serenaCard()
    }

    private func amount(_ part: SleepNeed.Part) -> String {
        if part.kind == .base { return SerenaFormat.duration(Double(part.minutes)) }
        return SerenaFormat.signedDuration(Double(part.minutes))
    }

    private func label(_ kind: SleepNeed.PartKind) -> String {
        switch kind {
        case .base: "Grundbedarf"
        case .strain: "Aktiver Tag"
        case .debt: "Schlafschuld ausgleichen"
        case .naps: "Nickerchen"
        }
    }

    private func symbol(_ kind: SleepNeed.PartKind) -> String {
        switch kind {
        case .base: "bed.double.fill"
        case .strain: "figure.run"
        case .debt: "arrow.uturn.backward.circle"
        case .naps: "sofa.fill"
        }
    }

    /// Calm icon colours: the debt part is a plain part of the sum, never a warning.
    private func color(_ kind: SleepNeed.PartKind) -> Color {
        switch kind {
        case .base, .strain, .naps: Palette.accent
        case .debt: Palette.textSecondary
        }
    }
}

// MARK: - Lights out

private struct SleepLightsOutCard: View {
    let tonight: TonightOutlook
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        // Three side by side; under each other at the accessibility sizes.
        let clocks = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
        VStack(alignment: .leading, spacing: 12) {
            Text("Heute Abend")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let bedtime = tonight.bedtime {
                clocks {
                    SleepNeedClock(title: "Abendroutine", symbol: "sparkles", date: bedtime.windDownAt, clock: clock)
                    SleepNeedClock(title: "Licht aus", symbol: "moon.fill", date: bedtime.lightsOut, clock: clock)
                    SleepNeedClock(title: tonight.plan.alarmOn ? "Wecker" : "Aufwachen", symbol: "alarm",
                                   date: bedtime.wake, clock: clock)
                }
                Text(bedtime.summary)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Mit einer Weckzeit schlägt Serena dir vor, wann Licht aus gut passt.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    app.showAlarms()
                } label: {
                    Label("Wecker stellen", systemImage: "alarm")
                }
                .serenaSecondaryAction()
            }
        }
        .serenaCard()
    }
}

private struct SleepNeedClock: View {
    let title: String
    let symbol: String
    let date: Date
    let clock: DayClock

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Three side by side: „Abendroutine“ shrinks rather than cut off.
            CaptionLabel(title: title, symbol: symbol)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(SerenaFormat.clock(date, clock: clock))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Debt

private struct SleepDebtCard: View {
    let debt: SleepDebt
    let isTonight: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Schlafschuld")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if debt.hasData {
                    Text(debt.level.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            if debt.hasData {
                // Neutral: the amount is information, never an alarm.
                ValueText(value: SerenaFormat.duration(debt.minutes), size: 28)
                SleepDebtChart(nights: debt.nights, clock: app.analysis.clock)
                    .frame(height: 170)
                let legend = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
                    : AnyLayout(HStackLayout(spacing: 14))
                legend {
                    SleepLegendItem(title: "Mehr als Bedarf", color: Palette.good)
                    SleepLegendItem(title: "Weniger als Bedarf", color: Palette.awake)
                    SleepLegendItem(title: "Schuld", color: Palette.textSecondary)
                }
            }
            Text(debt.text)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(isTonight ? "Stand vor heute Nacht, über die letzten 14 Nächte." : "Stand am Morgen nach dieser Nacht, über die 14 Nächte davor.")
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
        }
        .serenaCard()
    }
}

// MARK: - Method

private struct SleepNeedMethodCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("So rechnet Serena", systemImage: "function")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
            Text("Der Grundbedarf ist dein Schlafziel. Nach zwei Wochen passt Serena ihn an das an, was du an freien Tagen ohne Wecker schläfst.")
            Text("Nach einem aktiven Tag kommt etwas dazu, höchstens 45 Minuten. Zum Ausgleich der Schlafschuld rechnet Serena höchstens eine Stunde pro Nacht dazu. Nickerchen am Tag zieht Serena ab.")
            Text("Die Schlafschuld zählt die letzten 14 Nächte. Neuere Nächte wiegen mehr als ältere.")
        }
        .font(.footnote)
        .foregroundStyle(Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .serenaCard()
    }
}
