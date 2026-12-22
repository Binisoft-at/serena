import SwiftUI
import BinisoftKit
import SerenaCore

/// The Recovery tab ("Erholung", docs/DESIGN.md "Recovery"): this morning's Erholungswert with its
/// guidance, what went into it against your typical range, yesterday's load, today's energy curve, the
/// sleep bank and the overnight values of the last 14 nights. Every number and sentence comes from
/// SerenaCore's analysis; this screen only arranges it.
struct RecoveryView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let night = app.analysis.latest, let recovery = night.recovery {
                    RecoveryContent(night: night, recovery: recovery)
                    if !app.analysis.healthAsked {
                        RecoveryConnectCard(isCompact: true)
                    }
                } else if !app.analysis.healthAsked {
                    RecoveryConnectCard(isCompact: false)
                } else {
                    RecoveryEmptyCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .serenaScreen()
        .navigationTitle("Erholung")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    app.sheet = .alarms
                } label: {
                    Label("Wecker", systemImage: "alarm")
                }
                Button {
                    app.sheet = .settings
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
        }
        .refreshable {
            await refresh()
        }
    }

    /// Pull to refresh: reads the last few days from Health again. Demo launches, the tour and previews
    /// have no Health source, so this returns at once there.
    private func refresh() async {
        await app.analysis.refresh(days: AnalysisStore.refreshDays)
    }
}

// MARK: - Content

/// Everything below the dial, for the latest analysed night.
private struct RecoveryContent: View {
    let night: NightAnalysis
    let recovery: Recovery
    @Environment(AppModel.self) private var app

    /// The trend cards this screen uses (references for the contributors, the bank, the vitals cards).
    private static let cardMetrics: [TrendMetric] = [.hrv, .sleepingHeartRate, .respiratoryRate, .sleepScore, .sleepBank]
    /// The overnight values shown as cards with a 14-night sparkline.
    private static let vitalMetrics: [TrendMetric] = [.hrv, .sleepingHeartRate, .respiratoryRate]

    var body: some View {
        let clock = app.analysis.clock
        let today = clock.day(Date())
        let cards = app.analysis.trendCards(night.wakeDay, metrics: Self.cardMetrics)
        let vitalCards = cards.filter { Self.vitalMetrics.contains($0.metric) && !$0.samples.isEmpty }
        let bankCard = cards.first { $0.metric == .sleepBank }

        VStack(alignment: .leading, spacing: 12) {
            RecoveryHeader(night: night, recovery: recovery, today: today, clock: clock)

            if let warning = recovery.warning {
                RecoveryNote(symbol: "exclamationmark.triangle.fill", tint: Palette.awake, text: warning, isProminent: true)
            }
            if recovery.isCalibrating {
                RecoveryCalibrationCard(recovery: recovery)
            } else if !recovery.usesVitals {
                RecoveryNote(symbol: "applewatch", tint: Palette.moon,
                             text: "Ohne Herzwerte aus der Nacht beruht dein Erholungswert nur auf deinem Schlaf und deiner Schlafschuld. Trägst du deine Apple Watch im Schlaf, wird er genauer.")
            }

            if !recovery.contributors.isEmpty {
                SectionTitle("Was einfließt", subtitle: "Tippe auf einen Wert für die Erklärung.")
                RecoveryContributorsCard(recovery: recovery, references: references(cards: cards))
            }

            if let strain = app.analysis.record(night.wakeDay)?.strain,
               (strain.exerciseMinutes ?? 0) > 0 || (strain.activeEnergy ?? 0) > 0 {
                RecoveryStrainCard(strain: strain, need: night.need)
            }

            SectionTitle("Energie heute", subtitle: "Aus deiner letzten Nacht und deinem Rhythmus")
            if let forecast = app.analysis.analysis?.energy, forecast.wakeDay == today {
                RecoveryEnergyCard(forecast: forecast, clock: clock)
            } else {
                RecoveryNote(symbol: "bolt.fill", tint: Palette.moon,
                             text: "Deine Energiekurve für heute erscheint, sobald Serena deine letzte Nacht kennt.")
            }

            if let debt = night.debt, debt.hasData {
                SectionTitle("Schlafkonto")
                RecoveryBankCard(debt: debt, card: bankCard) {
                    app.sheet = .trend(.sleepBank, nil)
                }
            }

            if !vitalCards.isEmpty {
                SectionTitle("Werte der Nacht", subtitle: "Die letzten 14 Nächte")
                ForEach(vitalCards) { card in
                    RecoveryVitalCard(card: card) {
                        app.sheet = .trend(card.metric, nil)
                    }
                }
            }
        }
    }

    /// Today's value against the typical range, per contributor (none for sleep debt: the bank card has it).
    private func references(cards: [TrendCard]) -> [String: RecoveryReference] {
        func card(_ metric: TrendMetric) -> TrendCard? { cards.first { $0.metric == metric } }
        var result: [String: RecoveryReference] = [:]
        result[Recovery.Factor.hrv.rawValue] = RecoveryReference(card: card(.hrv))
        // Core falls back to the resting or lowest heart rate without a sleeping heart rate; the band
        // only fits when the sleeping heart rate was used.
        if night.vitals?.heartRate != nil {
            result[Recovery.Factor.heartRate.rawValue] = RecoveryReference(card: card(.sleepingHeartRate))
        }
        result[Recovery.Factor.sleep.rawValue] = RecoveryReference(card: card(.sleepScore))
        result[Recovery.Factor.respiratoryRate.rawValue] = RecoveryReference(card: card(.respiratoryRate))
        result[Recovery.Factor.temperature.rawValue] = RecoveryReference.temperature(analysis: app.analysis.analysis,
                                                                                    day: night.wakeDay)
        return result
    }
}

// MARK: - Header

private struct RecoveryHeader: View {
    let night: NightAnalysis
    let recovery: Recovery
    let today: String
    let clock: DayClock

    var body: some View {
        VStack(spacing: 12) {
            Text(dayLine)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.inkSoft)
            ScoreDial(score: recovery.score, caption: "Erholungswert", size: 200)
            VStack(spacing: 6) {
                Text(recovery.level.title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                if recovery.isCalibrating {
                    Label("Lernt noch", systemImage: "hourglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.moon)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Palette.cardRaised, in: .capsule)
                }
            }
            if recovery.warning == nil {
                Text(recovery.level.guidance)
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// "Heute", or the night the score belongs to when there is none for today yet.
    private var dayLine: String {
        if night.wakeDay == today { return "Heute" }
        return "Stand: " + SerenaFormat.relativeDay(night.wakeDay, today: today, clock: clock)
    }
}

// MARK: - Calibration

private struct RecoveryCalibrationCard: View {
    let recovery: Recovery

    var body: some View {
        let full = Baseline.fullConfidenceCount
        let counted = max(0, min(recovery.daysOfData, full))
        let missing = max(0, full - recovery.daysOfData)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                CaptionLabel(title: "Lernt noch", symbol: "hourglass", color: Palette.moon)
                Spacer(minLength: 8)
                Text("Noch \(SerenaFormat.plural(missing, "Nacht", "Nächte"))")
                    .font(.footnote.weight(.semibold))
            }
            ProgressView(value: Double(counted), total: Double(full))
                .tint(Palette.moon)
                .accessibilityLabel("Deine Normalwerte")
                .accessibilityValue("\(counted) von \(full) Nächten")
            if let text = recovery.calibrationText {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
    }
}

// MARK: - Contributors

private struct RecoveryContributorsCard: View {
    let recovery: Recovery
    let references: [String: RecoveryReference]
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(recovery.contributors) { contributor in
                if contributor.id != recovery.contributors.first?.id {
                    Rectangle()
                        .fill(Palette.hairline)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
                RecoveryContributorRow(contributor: contributor, reference: references[contributor.id],
                                       isExpanded: expanded.contains(contributor.id)) {
                    toggle(contributor.id)
                }
            }
        }
        .serenaCard()
    }

    private func toggle(_ id: String) {
        withAnimation(reduceMotion ? nil : .snappy) {
            if expanded.contains(id) {
                expanded.remove(id)
            } else {
                expanded.insert(id)
            }
        }
    }
}

private struct RecoveryContributorRow: View {
    let contributor: ScoreContributor
    let reference: RecoveryReference?
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        let factor = Recovery.Factor(rawValue: contributor.id)
        let rating = Rating(score: Double(contributor.score))
        let color = factor?.recoveryColor ?? Palette.moon
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: factor?.recoverySymbol ?? "circle.fill")
                        .foregroundStyle(color)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contributor.title)
                            .font(.subheadline.weight(.semibold))
                        Text(contributor.valueText)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Palette.inkSoft)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(rating.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.rating(rating))
                        RatingBar(rating: rating)
                    }
                }
                if let reference {
                    RecoveryRangeBar(reference: reference, color: color)
                    if let bandText = reference.bandText {
                        Text(bandText)
                            .font(.caption)
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
                if isExpanded {
                    Text(contributor.explanation)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Anteil am Erholungswert: \(SerenaFormat.percent(contributor.weight))")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSoft)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(isExpanded ? "Blendet die Erklärung aus" : "Zeigt die Erklärung")
    }
}

/// Today's value of a contributor, its typical range and the recent nights (for the range bar).
struct RecoveryReference {
    var value: Double
    var band: ClosedRange<Double>
    var history: [Double]
    var bandText: String?

    init(value: Double, band: ClosedRange<Double>, history: [Double], bandText: String?) {
        self.value = value
        self.band = band
        self.history = history
        self.bandText = bandText
    }

    /// From a trend card that has both a value and a typical range.
    init?(card: TrendCard?) {
        guard let card, let value = card.value, let band = card.band else { return nil }
        self.init(value: value, band: band, history: card.samples.map(\.value), bandText: card.bandText)
    }

    /// Wrist temperature has no trend card: the same rule as the trend bands (middle half of up to 30
    /// earlier nights, at least 5).
    static func temperature(analysis: SleepAnalysis?, day: String) -> RecoveryReference? {
        guard let analysis else { return nil }
        let ordered = analysis.nights.values.filter { $0.wakeDay <= day }.sorted { $0.wakeDay < $1.wakeDay }
        let samples: [TrendSample] = ordered.compactMap { night in
            night.vitals?.wristTemperature.map { TrendSample(day: night.wakeDay, value: $0) }
        }
        guard let current = samples.last, current.day == day else { return nil }
        let earlier = samples.filter { $0.day < day }.suffix(SleepTrends.bandWindow).map(\.value)
        guard let band = TypicalRange.of(Array(earlier), minimum: SleepTrends.bandMinimum) else { return nil }
        let text = "Typisch: \(SerenaFormat.oneDecimal(band.lowerBound)) – \(SerenaFormat.oneDecimal(band.upperBound)) °C"
        return RecoveryReference(value: current.value, band: band, history: samples.suffix(14).map(\.value), bandText: text)
    }
}

/// A thin track with the typical range shaded and today's value as a dot.
private struct RecoveryRangeBar: View {
    let reference: RecoveryReference
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let bandStart = position(reference.band.lowerBound, width: width)
            let bandEnd = position(reference.band.upperBound, width: width)
            let dot = position(reference.value, width: width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.hairline)
                    .frame(height: 6)
                Capsule()
                    .fill(color.opacity(0.35))
                    .frame(width: max(8, bandEnd - bandStart), height: 6)
                    .offset(x: bandStart)
                Circle()
                    .fill(color)
                    .overlay(Circle().stroke(Palette.card, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .offset(x: min(max(0, dot - 6), max(0, width - 12)))
            }
            .frame(width: width, height: proxy.size.height, alignment: .leading)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private var bounds: ClosedRange<Double> {
        let values = reference.history + [reference.value, reference.band.lowerBound, reference.band.upperBound]
        var low = values.min() ?? 0
        var high = values.max() ?? 1
        if high - low < 0.0001 { high = low + 1 }
        let pad = (high - low) * 0.08
        low -= pad
        high += pad
        return low...high
    }

    private func position(_ value: Double, width: CGFloat) -> CGFloat {
        let range = bounds
        let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return CGFloat(max(0, min(1, fraction))) * width
    }
}

extension Recovery.Factor {
    /// SF Symbol of a contributor on the Recovery tab.
    var recoverySymbol: String {
        switch self {
        case .hrv: "waveform.path.ecg"
        case .heartRate: "heart.fill"
        case .sleep: "moon.stars.fill"
        case .debt: "building.columns"
        case .respiratoryRate: "lungs.fill"
        case .temperature: "thermometer.medium"
        }
    }

    var recoveryColor: Color {
        switch self {
        case .hrv: Palette.hrv
        case .heartRate: Palette.heart
        case .sleep: Palette.moon
        case .debt: Palette.core
        case .respiratoryRate: Palette.breath
        case .temperature: Palette.temperature
        }
    }
}

// MARK: - Yesterday's load

private struct RecoveryStrainCard: View {
    let strain: DayStrain
    let need: SleepNeed?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CaptionLabel(title: "Belastung gestern", symbol: "figure.run", color: Palette.awake)
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                if let minutes = strain.exerciseMinutes {
                    VStack(alignment: .leading, spacing: 2) {
                        ValueText(value: SerenaFormat.duration(minutes), size: 24)
                        Text("Training")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
                if let energy = strain.activeEnergy {
                    VStack(alignment: .leading, spacing: 2) {
                        ValueText(value: "\(Int(energy.rounded()))", unit: "kcal", size: 24)
                        Text("Aktive Energie")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
            }
            Text(note)
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }

    private var note: String {
        if let extra = need?.strainMinutes, extra > 0 {
            return "Dafür hat Serena letzte Nacht \(SerenaFormat.duration(Double(extra))) mehr Schlaf eingeplant."
        }
        return "Belastung fließt in deinen Schlafbedarf ein, nicht direkt in den Erholungswert."
    }
}

// MARK: - Sleep bank

private struct RecoveryBankCard: View {
    let debt: SleepDebt
    let card: TrendCard?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CaptionLabel(title: TrendMetric.sleepBank.title, symbol: TrendMetric.sleepBank.symbol, color: Palette.moon)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkSoft)
                        .accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline) {
                    ValueText(value: card?.valueText ?? SerenaFormat.signedDuration(-debt.minutes), size: 28)
                    Spacer(minLength: 8)
                    if let card {
                        StatusLabel(status: card.status, tone: card.tone)
                    }
                }
                if let card, card.samples.count >= 2 {
                    BandSparkline(samples: card.samples, band: nil, color: Palette.moon)
                        .frame(height: 48)
                }
                Text(debt.text)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .serenaCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Verlauf")
    }
}

// MARK: - Overnight values

private struct RecoveryVitalCard: View {
    let card: TrendCard
    let action: () -> Void

    var body: some View {
        let color = Palette.metric(card.metric)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CaptionLabel(title: card.metric.title, symbol: card.metric.symbol, color: color)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkSoft)
                        .accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline) {
                    ValueText(value: card.valueText, size: 26)
                    Spacer(minLength: 8)
                    StatusLabel(status: card.status, tone: card.tone)
                }
                if card.samples.count >= 2 {
                    BandSparkline(samples: card.samples, band: card.band, color: color)
                        .frame(height: 56)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(SerenaFormat.plural(card.samples.count, "Nacht", "Nächte"))
                    Spacer(minLength: 8)
                    if let bandText = card.bandText {
                        Text(bandText)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
            }
            .serenaCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Verlauf")
    }
}

// MARK: - Notes and empty states

private struct RecoveryNote: View {
    let symbol: String
    var tint: Color = Palette.moon
    let text: String
    var isProminent = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(isProminent ? .title3 : .body)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(isProminent ? .subheadline : .footnote)
                .foregroundStyle(isProminent ? Palette.ink : Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard(raised: isProminent)
        .accessibilityElement(children: .combine)
    }
}

/// Health isn't connected yet: what Recovery needs it for, and the way to connect.
private struct RecoveryConnectCard: View {
    let isCompact: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "heart.text.square.fill")
                .font(isCompact ? .title2 : .largeTitle)
                .foregroundStyle(Palette.heart)
                .accessibilityHidden(true)
            if isCompact {
                Text("Genauer mit Apple Health")
                    .font(.headline)
                Text("Mit den Werten deiner Apple Watch aus der Nacht – HRV, Schlafpuls, Atemfrequenz und Handgelenkstemperatur – wird dein Erholungswert genauer.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Verbinde Apple Health")
                    .font(.title3.weight(.semibold))
                Text("Für deinen Erholungswert vergleicht Serena die Werte deiner Apple Watch aus der Nacht mit deinem Normalbereich: HRV, Schlafpuls, Atemfrequenz und Handgelenkstemperatur. Alles bleibt auf diesem iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                app.sheet = .connectHealth
            } label: {
                Text("Apple Health verbinden")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
        }
        .serenaCard()
    }
}

/// Connected, but no night yet.
private struct RecoveryEmptyCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "bolt.heart")
                .font(.largeTitle)
                .foregroundStyle(Palette.moon)
                .accessibilityHidden(true)
            Text("Noch keine Nacht")
                .font(.title3.weight(.semibold))
            Text("Sobald deine Apple Watch eine Nacht aufgezeichnet hat oder du eine Nacht einträgst, siehst du hier, wie erholt du bist.")
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                app.sheet = .editNight(nil)
            } label: {
                Label("Nacht eintragen", systemImage: "moon.fill")
            }
            .buttonStyle(.bordered)
            .tint(Palette.moon)
        }
        .serenaCard()
    }
}
