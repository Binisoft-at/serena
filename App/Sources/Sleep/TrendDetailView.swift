import SwiftUI
import SerenaCore

/// One metric over 7, 30, 90 or 365 days: the chart with your typical band and rolling average, the
/// summary against the period before, the status explained, your records and what the metric means.
struct TrendDetailView: View {
    let metric: TrendMetric
    let wakeDay: String?
    @Environment(AppModel.self) private var app
    @State private var range: SleepTrendRange = .month
    @State private var selection: Date?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let end = wakeDay ?? app.analysis.latest?.wakeDay {
                    SleepTrendDetailContent(metric: metric, end: end, range: $range, selection: $selection)
                        .padding(Spacing.page)
                } else {
                    ContentUnavailableView("Noch keine Nächte", systemImage: metric.symbol,
                                           description: Text("Sobald Serena Nächte hat, siehst du hier den Verlauf."))
                        .padding(.top, 60)
                }
            }
            .sleepBackground()
            .navigationTitle(metric.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
            .onChange(of: range) { _, _ in selection = nil }
        }
    }
}

/// Everything the trend detail shows for one range, worked out once per render.
private struct SleepTrendData {
    let values: [SleepDayValue]
    let rolling: [SleepDayValue]
    let card: TrendCard?
    let average: Double?
    let previousAverage: Double?
    let best: TrendSample?
    let worst: TrendSample?

    var band: ClosedRange<Double>? { card?.band }

    var change: Double? {
        guard let average, let previousAverage else { return nil }
        return average - previousAverage
    }

    @MainActor
    init(metric: TrendMetric, end: String, range: SleepTrendRange, store: AnalysisStore) {
        let clock = store.clock
        let from = clock.day(end, adding: -(range.days - 1))
        let summary = store.trendSummary(metric, from: from, to: end)
        let window = range.rollingWindow
        let wide = store.trendSummary(metric, from: clock.day(from, adding: -(window - 1)), to: end)
        let previous = store.trendSummary(metric, from: clock.day(from, adding: -range.days), to: clock.day(from, adding: -1))

        var values: [SleepDayValue] = []
        for sample in summary?.samples ?? [] {
            guard let date = SleepDates.date(sample.day, clock: clock) else { continue }
            values.append(SleepDayValue(day: sample.day, date: date, value: sample.value))
        }

        let all = wide?.samples ?? []
        var rolling: [SleepDayValue] = []
        for value in values {
            let start = clock.day(value.day, adding: -(window - 1))
            let inWindow = all.filter { $0.day >= start && $0.day <= value.day }.map(\.value)
            guard inWindow.count >= 3 else { continue }
            rolling.append(SleepDayValue(day: value.day, date: value.date,
                                         value: inWindow.reduce(0, +) / Double(inWindow.count)))
        }

        self.values = values
        self.rolling = rolling
        card = store.trendCards(end, metrics: [metric]).first
        average = summary?.average
        previousAverage = previous?.average
        best = summary?.best
        worst = summary?.worst
    }
}

private struct SleepTrendDetailContent: View {
    let metric: TrendMetric
    let end: String
    @Binding var range: SleepTrendRange
    @Binding var selection: Date?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Bars for amounts, a line for rates and clock times.
    private var usesBars: Bool {
        switch metric {
        case .sleepScore, .timeAsleep, .rem, .deep, .latency, .sleepBank: true
        case .heartRateDip, .bedtime, .wakeTime, .efficiency, .sleepingHeartRate, .hrv, .respiratoryRate: false
        }
    }

    var body: some View {
        let clock = app.analysis.clock
        let data = SleepTrendData(metric: metric, end: end, range: range, store: app.analysis)
        let legend = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: Spacing.section) {
            Picker("Zeitraum", selection: $range) {
                ForEach(SleepTrendRange.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 12) {
                readout(data: data, clock: clock)
                if data.values.isEmpty {
                    Text("In diesem Zeitraum gibt es keine Werte.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    SleepTrendChart(metric: metric, values: data.values, rolling: data.rolling, band: data.band,
                                    usesBars: usesBars, range: range, clock: clock, selection: $selection)
                        .frame(height: 220)
                    legend {
                        if data.band != nil {
                            SleepLegendItem(title: "Typischer Bereich", color: Palette.metric(metric).opacity(0.35))
                        }
                        if !data.rolling.isEmpty {
                            SleepLegendItem(title: "Durchschnitt aus \(range.rollingWindow) Nächten", color: Palette.textSecondary)
                        }
                    }
                }
            }
            .serenaCard()

            SleepTrendSummaryCard(metric: metric, data: data, range: range)

            if let card = data.card {
                SleepTrendStatusCard(metric: metric, card: card)
            }

            SleepRecordsCard(metric: metric)

            SleepTrendMeaningCard(metric: metric)
        }
    }

    /// The selected night's value, else the period's average.
    @ViewBuilder
    private func readout(data: SleepTrendData, clock: DayClock) -> some View {
        let chosen: SleepDayValue? = selection.flatMap { date in
            data.values.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        VStack(alignment: .leading, spacing: 2) {
            if let chosen {
                Text(SleepDates.long(chosen.day, clock: clock))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.textSecondary)
                Text(metric.text(chosen.value))
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
            } else {
                Text("Durchschnitt · \(range.title)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.textSecondary)
                Text(data.average.map { metric.text($0) } ?? "–")
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Summary

private struct SleepTrendSummaryCard: View {
    let metric: TrendMetric
    let data: SleepTrendData
    let range: SleepTrendRange
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        VStack(alignment: .leading, spacing: 12) {
            Text("Zusammenfassung")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            SleepSummaryRow(title: "Durchschnitt", value: data.average.map { metric.text($0) } ?? "–",
                            detail: SleepText.nights(data.values.count))
            if let change = data.change {
                SleepSummaryRow(title: "Gegenüber \(range.previousTitle)", value: SleepTrendFormat.change(metric, change),
                                detail: nil, color: changeColor(change))
            }
            if let best = data.best {
                SleepSummaryRow(title: "Bester Wert", value: metric.text(best.value),
                                detail: SleepDates.short(best.day, clock: clock))
            }
            if let worst = data.worst, worst.day != data.best?.day {
                SleepSummaryRow(title: "Schwächster Wert", value: metric.text(worst.value),
                                detail: SleepDates.short(worst.day, clock: clock))
            }
        }
        .serenaCard()
    }

    private func changeColor(_ change: Double) -> Color {
        guard let higher = metric.higherIsBetter, abs(change) >= 0.5 else { return Palette.textPrimary }
        return (change > 0) == higher ? Palette.successText : Palette.warningText
    }
}

private struct SleepSummaryRow: View {
    let title: String
    let value: String
    let detail: String?
    var color: Color = Palette.textPrimary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            Spacer()
            Text(value)
                .font(.body.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Status

private struct SleepTrendStatusCard: View {
    let metric: TrendMetric
    let card: TrendCard
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(SleepDates.short(card.day, clock: app.analysis.clock))
                    .font(.headline)
                Spacer()
                Text(card.valueText)
                    .font(.headline)
                    .monospacedDigit()
            }
            .foregroundStyle(Palette.textPrimary)
            StatusLabel(status: card.status, tone: card.tone)
            if let bandText = card.bandText {
                Text(bandText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }

    private var explanation: String {
        let range = "deinem typischen Bereich – der mittleren Hälfte deiner letzten 30 Nächte"
        switch card.status {
        case .aboveNormal: return "Dieser Wert liegt über \(range)."
        case .normal: return "Dieser Wert liegt in \(range)."
        case .belowNormal: return "Dieser Wert liegt unter \(range)."
        case .later: return "Später als sonst. Einzelne Ausreißer sind normal; häufen sie sich, verschiebt sich deine innere Uhr."
        case .earlier: return "Früher als sonst. Bleibt es dabei, passt sich deine innere Uhr nach und nach an."
        case .debt: return "Dir fehlt gerade Schlaf gegenüber deinem Bedarf. Ein paar etwas frühere Nächte gleichen das aus."
        case .surplus: return "Du hast zuletzt etwas mehr geschlafen, als du brauchst."
        case .balanced: return "Dein Schlafkonto ist ausgeglichen."
        case .calibrating:
            let nights = max(1, card.nightsToBand)
            return "Serena lernt deinen typischen Bereich noch kennen – noch \(SleepText.nights(nights))."
        case .noData: return "Für diese Nacht gibt es keinen Wert."
        }
    }
}

// MARK: - Records

private struct SleepRecordsCard: View {
    let metric: TrendMetric
    @Environment(AppModel.self) private var app

    /// The record that belongs to this metric, shown first.
    private var matchingKind: TrendRecordKind? {
        switch metric {
        case .sleepScore: .bestScore
        case .timeAsleep: .longestSleep
        case .hrv: .highestHRV
        case .efficiency: .bestEfficiency
        case .rem, .deep, .heartRateDip, .sleepBank, .bedtime, .wakeTime, .latency, .sleepingHeartRate, .respiratoryRate: nil
        }
    }

    /// 0 for this metric's own record (shown first), 1 for the rest.
    private func rank(_ record: TrendRecord) -> Int {
        record.kind == matchingKind ? 0 : 1
    }

    var body: some View {
        let clock = app.analysis.clock
        let records = Trends.personalRecords(app.analysis.sleepOutcomes)
            .sorted { rank($0) < rank($1) }
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Deine Bestwerte")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(records) { record in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: record.kind == matchingKind ? "trophy.fill" : "trophy")
                            .foregroundStyle(record.kind == matchingKind ? Palette.accent : Palette.textSecondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.kind.title)
                                .font(.subheadline)
                                .foregroundStyle(Palette.textPrimary)
                            Text(SleepDates.short(record.wakeDay, clock: clock))
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                        }
                        Spacer()
                        Text(record.kind.metric.formatted(record.value))
                            .font(.body.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .serenaCard()
        }
    }
}

// MARK: - Meaning

private struct SleepTrendMeaningCard: View {
    let metric: TrendMetric

    var body: some View {
        let text = SleepTrendExplainer.text(metric)
        VStack(alignment: .leading, spacing: 12) {
            Text("Was das bedeutet")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            SleepMeaningBlock(title: "Was es ist", text: text.what, symbol: "info.circle")
            SleepMeaningBlock(title: "Warum es zählt", text: text.why, symbol: "heart.text.square")
            SleepMeaningBlock(title: "Was hilft", text: text.how, symbol: "leaf")
        }
        .serenaCard()
    }
}

private struct SleepMeaningBlock: View {
    let title: String
    let text: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Short, plain explanations of every trend metric: what it is, why it matters, what helps.
enum SleepTrendExplainer {
    struct Copy {
        let what: String
        let why: String
        let how: String
    }

    static func text(_ metric: TrendMetric) -> Copy {
        switch metric {
        case .sleepScore:
            return Copy(
                what: "Dein Schlafwert fasst die Nacht in einer Zahl von 0 bis 100 zusammen: Dauer, Ruhe, Zeitpunkt, Tief- und REM-Schlaf und wie schnell du eingeschlafen bist.",
                why: "Einzelne Nächte schwanken. Aussagekräftig ist, wohin sich der Wert über Wochen bewegt.",
                how: "Am meisten zählt genug Schlaf für deinen Bedarf. Danach helfen regelmäßige Zeiten – auch beim Aufstehen – und ruhige Nächte.")
        case .timeAsleep:
            return Copy(
                what: "Die Zeit, die du wirklich geschlafen hast – ohne die Wachphasen im Bett.",
                why: "Die meisten Erwachsenen brauchen 7 bis 9 Stunden. Zu kurze Nächte summieren sich zu einer Schlafschuld, die man im Alltag oft nicht bemerkt.",
                how: "Rechne dein Schlaffenster von der Weckzeit zurück und geh rechtzeitig ins Bett.")
        case .rem:
            return Copy(
                what: "REM-Schlaf ist die Phase mit lebhaften Träumen. Er kommt vor allem in der zweiten Nachthälfte.",
                why: "Er hängt mit Gedächtnis, Lernen und der Verarbeitung von Gefühlen zusammen.",
                how: "Schlaf dein ganzes Fenster aus und lass Alkohol am Abend weg – beides kostet REM-Schlaf am Morgen.")
        case .deep:
            return Copy(
                what: "Tiefschlaf ist die erholsamste Phase. Er kommt vor allem in den ersten Stunden der Nacht.",
                why: "Der Körper erholt sich darin am stärksten. Mit dem Alter wird er natürlich weniger.",
                how: "Bewegung am Tag, ein kühles, dunkles Zimmer und kein Alkohol am Abend vertiefen den Schlaf.")
        case .heartRateDip:
            return Copy(
                what: "Wie stark dein Puls im Schlaf unter deinen Puls am Tag fällt.",
                why: "Ein Abfall von etwa 10 bis 25 % spricht für eine ruhige Nacht. Ein kleiner Abfall passt oft zu spätem Essen, Alkohol, spätem Training oder einer beginnenden Erkältung.",
                how: "Beende Abendessen, Alkohol und hartes Training möglichst drei Stunden vor dem Schlafengehen.")
        case .sleepBank:
            return Copy(
                what: "Dein Schlafkonto der letzten 14 Nächte: wie viel Schlaf dir gegenüber deinem Bedarf fehlt oder wie viel du darüber liegst. Neuere Nächte zählen mehr.",
                why: "Schlafschuld zeigt sich in Konzentration und Stimmung, auch wenn du dich an sie gewöhnt hast.",
                how: "Gleich dein Schlafkonto über einige Nächte aus – jeweils etwas früher ins Bett statt einmal lange ausschlafen.")
        case .bedtime:
            return Copy(
                what: "Wann du ins Bett gehst – laut Apple Health oder deinem Tagebuch.",
                why: "Ein gleichmäßiger Zeitpunkt hält deine innere Uhr im Takt. Große Sprünge wirken wie ein kleiner Jetlag.",
                how: "Wähle eine Zeit, die du auch am Wochenende halten kannst, und fang rechtzeitig mit dem Abschalten an.")
        case .wakeTime:
            return Copy(
                what: "Wann du am Morgen endgültig aufwachst.",
                why: "Eine feste Weckzeit ist der stärkste Taktgeber für deine innere Uhr.",
                how: "Steh auch am Wochenende ungefähr zur gleichen Zeit auf und hol dir morgens Tageslicht.")
        case .latency:
            return Copy(
                what: "Wie lange du von „Licht aus“ bis zum Einschlafen brauchst. Serena misst das, wenn du auf „Ins Bett“ tippst.",
                why: "5 bis 20 Minuten sind ein ruhiger Bereich. Sehr schnelles Einschlafen kann ein Hinweis auf Müdigkeit sein, langes Wachliegen auf einen unruhigen Kopf oder eine zu frühe Bettzeit.",
                how: "Eine ruhige Abendroutine und gedimmtes Licht in der letzten Stunde helfen. Liegst du lange wach, steh kurz auf.")
        case .efficiency:
            return Copy(
                what: "Der Anteil deiner Zeit im Bett, in der du geschlafen hast.",
                why: "Ab etwa 85 % gilt Schlaf als effizient. Darunter fühlt sich eine Nacht oft unruhig an.",
                how: "Geh ins Bett, wenn du müde bist, und nutze das Bett nicht zum Wachliegen.")
        case .sleepingHeartRate:
            return Copy(
                what: "Dein durchschnittlicher Puls, während du schläfst.",
                why: "Liegt er über deinem üblichen Bereich, war die Nacht oft belastet – etwa durch Alkohol, spätes Essen, Stress oder eine Erkältung.",
                how: "Ruhige Abende und regelmäßige Ausdauerbewegung senken ihn mit der Zeit.")
        case .hrv:
            return Copy(
                what: "Die Herzfrequenzvariabilität: wie fein dein Herzschlag von Schlag zu Schlag schwankt, gemessen in der Nacht.",
                why: "Höhere Werte als sonst sprechen meist für eine ruhige, erholsame Nacht. Vergleiche sie nur mit deinen eigenen Werten – die HRV ist von Mensch zu Mensch sehr verschieden.",
                how: "Genug Schlaf, regelmäßige Bewegung, wenig Alkohol und Pausen nach harten Trainingstagen.")
        case .respiratoryRate:
            return Copy(
                what: "Wie viele Atemzüge du im Schlaf pro Minute machst.",
                why: "Sie bleibt meist sehr gleichmäßig. Ein deutlicher Anstieg kann mit Belastung oder einer beginnenden Erkrankung zusammenhängen.",
                how: "Hier geht es ums Beobachten. Bleibt der Wert länger auffällig, sprich mit deiner Ärztin oder deinem Arzt.")
        }
    }
}
