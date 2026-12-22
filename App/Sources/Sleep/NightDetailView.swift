import SwiftUI
import BinisoftKit
import SerenaCore

/// One night in full: score and period, every contributor rated against your typical range, the story,
/// the stages, falling asleep, overnight vitals, the smart wake, night sounds and your notes. A sheet:
/// no Buddy here.
struct NightDetailView: View {
    let wakeDay: String
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if let night = app.analysis.night(wakeDay) {
                    SleepNightDetailContent(wakeDay: wakeDay, night: night)
                } else {
                    ContentUnavailableView("Keine Daten für diese Nacht", systemImage: "moon.zzz",
                                           description: Text("Für diese Nacht hat Serena keine Messwerte und keinen Tagebucheintrag."))
                }
            }
            .sleepBackground()
            .navigationTitle(SleepDates.short(wakeDay, clock: app.analysis.clock))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
        }
    }
}

private struct SleepNightDetailContent: View {
    let wakeDay: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: NightFactor?

    private static let storyID = "night-story"

    var body: some View {
        let story = app.analysis.story(wakeDay)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    SleepNightHeader(night: night)

                    let ratings = app.analysis.ratings(wakeDay)
                    if !ratings.isEmpty {
                        SectionTitle("Was die Nacht ausgemacht hat", subtitle: "Tippe auf einen Punkt für die Erklärung")
                        SleepContributorGrid(ratings: ratings, expanded: $expanded)
                    }

                    SleepSourceLine(night: night)

                    if let story {
                        SleepStoryText(story: story, showsTonightHint: app.sleepPhase.showsSleepDebt)
                            .serenaCard()
                            .id(Self.storyID)
                    }

                    SleepStagesSection(wakeDay: wakeDay, night: night)

                    if let need = night.need {
                        Button {
                            app.sheet = .sleepNeed(wakeDay)
                        } label: {
                            SleepLinkRow(title: "Schlafbedarf", symbol: "bed.double.fill",
                                         value: SerenaFormat.duration(Double(need.totalMinutes)))
                        }
                        .buttonStyle(.plain)
                    }

                    SleepLatencyCard(minutes: night.metrics?.latencyMinutes,
                                     typical: app.analysis.sleepTypical(before: wakeDay) { $0.metrics?.latencyMinutes })

                    SleepVitalsSection(wakeDay: wakeDay, night: night)
                        .id(NightDetailAnchor.vitals)

                    SleepSmartWakeCard(wakeDay: wakeDay)

                    NightSoundsCard(wakeDay: wakeDay)

                    SleepDiaryCard(wakeDay: wakeDay, log: app.analysis.log(wakeDay))

                    if night.isDiaryOnly {
                        Button(role: .destructive) {
                            deleteDiaryNight()
                        } label: {
                            Label("Tagebucheintrag löschen", systemImage: "trash")
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .padding(.top, 4)
                    }
                }
                .padding(Spacing.page)
            }
            .task {
                // A `-DemoScreen night-vitals` launch: jump to the vitals once the sheet is up.
                guard let target = app.nightDetailAnchor else { return }
                app.nightDetailAnchor = nil
                try? await Task.sleep(for: .milliseconds(500))
                proxy.scrollTo(target, anchor: .top)
            }
            .safeAreaInset(edge: .bottom) {
                if let story {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) {
                            proxy.scrollTo(Self.storyID, anchor: .top)
                        }
                    } label: {
                        GlassPill {
                            Label(story.headline, systemImage: story.mood.symbol)
                                .lineLimit(1)
                                .foregroundStyle(Palette.textPrimary)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 6)
                    .accessibilityHint("Springt zur Geschichte der Nacht")
                }
            }
        }
    }

    private func deleteDiaryNight() {
        let store = app.store
        let toasts = app.toasts
        app.sheet = nil
        store.trashDiaryNight(wakeDay: wakeDay, toasts: toasts)
    }
}

// MARK: - Header

private struct SleepNightHeader: View {
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 68 pt at the default text size; grows with the number, up to 120 pt.
    @ScaledMetric(relativeTo: .title2) private var ringSize: CGFloat = 68

    var body: some View {
        let clock = app.analysis.clock
        // At the accessibility sizes the ring sits above the words and the three values stack, so no word
        // has to break.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let scoreLayout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        let valuesLayout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(alignment: .leading, spacing: 14) {
            scoreLayout {
                if let score = night.score {
                    let size = min(120, max(68, ringSize))
                    ZStack {
                        // Still at night: the value at once.
                        ScoreRing(progress: Double(score.score) / 100, color: Palette.score(score.score), lineWidth: 8,
                                  animated: app.sleepPhase != .night)
                        Text("\(score.score)")
                            .font(.title2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .padding(10)
                    }
                    .frame(width: size, height: size)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Schlafwert")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(score.label.title)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(score.summary)
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Für diese Nacht gibt es keinen Schlafwert.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)

            if let m = night.metrics {
                Divider().overlay(Palette.divider)
                valuesLayout {
                    SleepHeaderValue(title: "Schlafenszeit",
                                     value: "\(SleepText.clock(m.inBedStart, clock: clock)) – \(SleepText.clock(m.inBedEnd, clock: clock))")
                    SleepHeaderValue(title: "Zeit im Bett", value: SerenaFormat.duration(m.inBedMinutes))
                    SleepHeaderValue(title: "Geschlafen", value: SerenaFormat.duration(m.asleepMinutes))
                }
            }
        }
        .serenaCard()
    }
}

private struct SleepHeaderValue: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Contributors

/// The rated factors, grouped Excellent → Poor, then what the source didn't measure ("Nicht gemessen",
/// without a rating word or bar); a tap opens the explanation under its group.
private struct SleepContributorGrid: View {
    let ratings: [RatedFactor]
    @Binding var expanded: NightFactor?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A group: a rating with its measured factors, or (nil) the factors that weren't measured.
    private struct FactorGroup: Identifiable {
        let rating: Rating?
        let factors: [RatedFactor]
        var id: String { rating?.rawValue ?? "unmeasured" }
        var title: String { rating?.title ?? "Nicht gemessen" }
        var color: Color { rating.map { Palette.rating($0) } ?? Palette.controlBorder }
    }

    private var groups: [FactorGroup] {
        var list = Rating.allCases.map { rating in
            FactorGroup(rating: rating, factors: ratings.filter { $0.isMeasured && $0.rating == rating })
        }
        list.append(FactorGroup(rating: nil, factors: ratings.filter { !$0.isMeasured }))
        return list.filter { !$0.factors.isEmpty }
    }

    /// Two columns; one at the accessibility sizes, so the titles keep their words whole.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(group.color)
                            .frame(width: 8, height: 8)
                        Text(group.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(group.factors) { rated in
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) {
                                    expanded = expanded == rated.factor ? nil : rated.factor
                                }
                            } label: {
                                SleepFactorTile(rated: rated, isExpanded: expanded == rated.factor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let open = group.factors.first(where: { $0.factor == expanded }) {
                        SleepFactorExplanation(rated: open)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
    }
}

private struct SleepFactorTile: View {
    let rated: RatedFactor
    let isExpanded: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 6) {
            Label(rated.factor.title, systemImage: rated.factor.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(isLarge ? 0.5 : 0.8)
            if rated.isMeasured {
                Text(rated.rating.title)
                    .font(.headline)
                    .foregroundStyle(Palette.rating(rated.rating))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                RatingBar(rating: rated.rating)
                Text(rated.valueText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                // The source recorded no wake-ups: no rating word and no bar, only what is known
                // ("Wachphasen nicht gemessen").
                Text(rated.valueText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            if let typical = rated.typicalText {
                Text(typical)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(isLarge ? nil : 2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .padding(Spacing.item)
        .background(isExpanded ? Palette.surfaceRaised : Palette.surface,
                    in: .rect(cornerRadius: Radius.small, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                .strokeBorder(isExpanded ? accent : Palette.divider, lineWidth: isExpanded ? 1.5 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(isExpanded ? "Schließt die Erklärung" : "Zeigt die Erklärung")
    }

    private var accent: Color {
        rated.isMeasured ? Palette.rating(rated.rating) : Palette.controlBorder
    }
}

private struct SleepFactorExplanation: View {
    let rated: RatedFactor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // One line: „Herzfrequenz-Absenkung“ shrinks rather than break inside the word.
            Label(rated.factor.title, systemImage: rated.factor.symbol)
                .font(.headline)
                .foregroundStyle(rated.isMeasured ? Palette.rating(rated.rating) : Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Text(rated.explanation)
                .font(.subheadline)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            SleepExplanationLine(title: "Der Maßstab", text: rated.factor.rule, symbol: "ruler")
            if let typical = rated.typicalText {
                SleepExplanationLine(title: "Dein typischer Bereich", text: typical, symbol: "chart.bar.fill")
            }
            SleepExplanationLine(title: "Was hilft", text: rated.factor.advice, symbol: "leaf")
        }
        .serenaCard(raised: true)
    }
}

private struct SleepExplanationLine: View {
    let title: String
    let text: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.accent)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Source

private struct SleepSourceLine: View {
    let night: NightAnalysis

    var body: some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.footnote)
        .foregroundStyle(Palette.textSecondary)
        .padding(.horizontal, 4)
    }

    private var symbol: String {
        guard let health = night.night else { return "book.closed" }
        switch health.source.kind {
        case .appleWatch: return "applewatch"
        case .iPhone: return "iphone"
        case .serena: return "moon.stars"
        case .ring, .band, .app: return "sensor"
        }
    }

    /// Apple's devices by kind ("Apple Watch"), never the device's own name (it often carries a person's
    /// name); apps, rings and bands by their own name ("Gemessen mit Sleep Cycle").
    private var text: String {
        guard let health = night.night else { return "Von dir im Tagebuch eingetragen" }
        let name = health.source.displayName
        var parts = ["Gemessen mit \(name)"]
        if night.usesDiaryTimes {
            parts.append("Zubettgehen aus deinem Tagebuch")
        }
        let others = Set(health.otherSources.filter { $0.id != health.source.id }.map(\.displayName))
            .subtracting([name])
        if !others.isEmpty {
            parts.append("auch aufgezeichnet von \(others.sorted().joined(separator: ", "))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Stages

private struct SleepStagesSection: View {
    let wakeDay: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Two columns; one at the accessibility sizes, so the tiles keep their words whole.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        let clock = app.analysis.clock
        let segments = SleepSegments.of(night)
        if !segments.isEmpty, let m = night.metrics {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Schlafphasen",
                             subtitle: "\(SleepText.clock(m.inBedStart, clock: clock)) – \(SleepText.clock(m.inBedEnd, clock: clock)) · \(SerenaFormat.duration(m.inBedMinutes))")
                VStack(alignment: .leading, spacing: 10) {
                    SleepHypnogramChart(segments: segments, clock: clock)
                        .frame(height: 190)
                    SleepStageLegend(hasStages: m.hasStages)
                }
                .serenaCard()

                if m.hasStages {
                    LazyVGrid(columns: columns, spacing: 10) {
                        SleepStageTile(stage: .awake, minutes: m.wasoMinutes, share: SleepSegments.awakeShare(m),
                                       typical: typicalRange({ $0.metrics.flatMap(SleepSegments.awakeShare) }),
                                       isMeasured: m.interruptionsMeasured)
                        SleepStageTile(stage: .rem, minutes: m.remMinutes, share: m.share(of: .rem),
                                       typical: typicalRange({ $0.metrics?.share(of: .rem) }))
                        SleepStageTile(stage: .core, minutes: m.coreMinutes, share: m.share(of: .core),
                                       typical: typicalRange({ $0.metrics?.share(of: .core) }))
                        SleepStageTile(stage: .deep, minutes: m.deepMinutes, share: m.share(of: .deep),
                                       typical: typicalRange({ $0.metrics?.share(of: .deep) }))
                    }
                } else {
                    Text(m.interruptionsMeasured
                         ? "Diese Nacht hat keine Schlafphasen – die Quelle zeichnet nur Schlaf und Wachsein auf."
                         : "Diese Nacht hat keine Schlafphasen, und Wachphasen hat die Quelle nicht aufgezeichnet – nur einen durchgehenden Schlafblock.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func typicalRange(_ value: (NightAnalysis) -> Double?) -> ClosedRange<Double>? {
        app.analysis.sleepTypical(before: wakeDay, value)
    }
}

/// A stage tile: duration (h:mm:ss), share of the night with a small ring and your typical range.
/// "Wach" says "nicht gemessen" when the source recorded no wake-ups.
private struct SleepStageTile: View {
    let stage: SleepStage
    let minutes: Double
    let share: Double?
    let typical: ClosedRange<Double>?
    var isMeasured = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stage.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(isMeasured ? SerenaFormat.clockDuration(seconds: minutes * 60) : "nicht gemessen")
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isMeasured ? Palette.textPrimary : Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let share {
                    Text(SerenaFormat.percent(share))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                }
                // Wraps between its short words at the accessibility sizes instead of cutting off.
                Text(typical.map { "Typisch: \(SleepText.percentRange($0))" } ?? "Typisch: ab 5 Nächten")
                    .font(.caption2)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            ShareRing(share: share ?? 0, typical: typical, color: Palette.stage(stage), size: 40)
        }
        .padding(Spacing.item)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.small, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                .strokeBorder(Palette.divider, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Falling asleep

/// Time to fall asleep on a Fast · Normal · Slow scale (5–20 min is the healthy middle).
private struct SleepLatencyCard: View {
    let minutes: Double?
    let typical: ClosedRange<Double>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CaptionLabel(title: "Einschlafen", symbol: "moon.zzz")
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let minutes {
                HStack(alignment: .firstTextBaseline) {
                    ValueText(value: SerenaFormat.duration(minutes), size: 26)
                    Spacer()
                    if let typical {
                        Text(SleepText.typicalDuration(typical))
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                SleepLatencyScale(minutes: minutes)
                    .frame(height: 14)
                HStack {
                    Text("Schnell")
                    Spacer()
                    Text("Normal")
                    Spacer()
                    Text("Langsam")
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityHidden(true)
                Text(verdict(minutes))
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Tippe heute Abend auf „Ins Bett“, wenn du das Licht ausmachst – dann misst Serena, wie lange du zum Einschlafen brauchst.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }

    private func verdict(_ minutes: Double) -> String {
        if minutes < 5 { return "Sehr schnell eingeschlafen – das kann ein Hinweis auf Müdigkeit sein." }
        if minutes <= 20 { return "Im ruhigen Bereich von 5 bis 20 Minuten." }
        return "Länger als 20 Minuten. Eine ruhige Abendroutine hilft beim Abschalten."
    }
}

/// Three equal parts: under 5 min, 5–20 min, over 20 min (up to an hour), with a marker.
private struct SleepLatencyScale: View {
    let minutes: Double

    var body: some View {
        GeometryReader { proxy in
            let width: CGFloat = proxy.size.width
            let third: CGFloat = (width - 6) / 3
            let markerX: CGFloat = max(0, min(width - 14, position * width - 7))
            ZStack(alignment: .leading) {
                HStack(spacing: 3) {
                    Capsule().fill(Palette.core.opacity(0.55)).frame(width: third)
                    Capsule().fill(Palette.good).frame(width: third)
                    Capsule().fill(Palette.awake.opacity(0.75)).frame(width: third)
                }
                .frame(height: 6)
                Circle()
                    .fill(Palette.textPrimary)
                    .overlay(Circle().stroke(Palette.surface, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .offset(x: markerX)
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    /// 0…1 along the scale.
    private var position: CGFloat {
        let m = max(0, minutes)
        if m < 5 { return CGFloat(m / 5) / 3 }
        if m <= 20 { return (1 + CGFloat((m - 5) / 15)) / 3 }
        return (2 + CGFloat(min(1, (m - 20) / 40))) / 3
    }
}

// MARK: - Vitals

/// The overnight readings Serena can chart.
enum SleepVitalKind: String, CaseIterable, Identifiable {
    case heartRate, hrv, breathing, oxygen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heartRate: "Puls"
        case .hrv: "HRV"
        case .breathing: "Atmung"
        case .oxygen: "SpO₂"
        }
    }

    var longTitle: String {
        switch self {
        case .heartRate: "Puls im Schlaf"
        case .hrv: "Herzfrequenzvariabilität"
        case .breathing: "Atemfrequenz"
        case .oxygen: "Blutsauerstoff"
        }
    }

    var color: Color {
        switch self {
        case .heartRate: Palette.heart
        case .hrv: Palette.hrv
        case .breathing: Palette.breath
        case .oxygen: Palette.oxygen
        }
    }

    /// The units Core uses for the matching trends ("S/min", "ms", "Atemzüge/min").
    var unit: String {
        switch self {
        case .heartRate: TrendMetric.sleepingHeartRate.unit
        case .hrv: TrendMetric.hrv.unit
        case .breathing: TrendMetric.respiratoryRate.unit
        case .oxygen: "%"
        }
    }

    /// Display scale of the readings (SpO2 is stored 0…1).
    var scale: Double { self == .oxygen ? 100 : 1 }

    func readings(_ series: NightSeries?) -> [TimedValue] {
        guard let series else { return [] }
        switch self {
        case .heartRate: return series.heartRate
        case .hrv: return series.hrv
        case .breathing: return series.respiratoryRate
        case .oxygen: return series.oxygen
        }
    }

    /// The night's average in display units.
    func average(_ vitals: NightVitals?) -> Double? {
        guard let vitals else { return nil }
        switch self {
        case .heartRate: return vitals.heartRate
        case .hrv: return vitals.hrv
        case .breathing: return vitals.respiratoryRate
        case .oxygen: return vitals.oxygen.map { $0 * 100 }
        }
    }

    func text(_ value: Double) -> String {
        switch self {
        case .heartRate, .breathing: SleepText.decimal(value)
        case .hrv, .oxygen: "\(Int(value.rounded()))"
        }
    }

    var explanation: String {
        switch self {
        case .heartRate: "Im Schlaf sinkt dein Puls deutlich unter den Wert am Tag. Bleibt er hoch, war die Nacht oft belastet – etwa durch spätes Essen, Alkohol oder Training."
        case .hrv: "Wie fein dein Herzschlag schwankt. Höher als sonst spricht meist für eine ruhige, erholsame Nacht; vergleiche sie nur mit dir selbst."
        case .breathing: "Atemzüge pro Minute. Sie bleiben meist sehr gleichmäßig von Nacht zu Nacht."
        case .oxygen: "Der Sauerstoff im Blut liegt im Schlaf meist über 90 %. Einzelne kurze Senken sind normal."
        }
    }
}

private struct SleepVitalsSection: View {
    let wakeDay: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @State private var kind: SleepVitalKind = .heartRate

    var body: some View {
        let clock = app.analysis.clock
        let series = app.analysis.record(wakeDay)?.series
        let available = SleepVitalKind.allCases.filter { !$0.readings(series).isEmpty || $0.average(night.vitals) != nil }
        if let current = available.contains(kind) ? Optional(kind) : available.first {
            let readings = current.readings(series)
            let average = current.average(night.vitals)
            let band = app.analysis.sleepTypical(before: wakeDay) { current.average($0.vitals) }
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Vitalwerte in der Nacht")
                VStack(alignment: .leading, spacing: 12) {
                    if available.count > 1 {
                        // Bound to the kind shown, so the picker never sits on a reading this night lacks.
                        Picker("Messwert", selection: Binding<SleepVitalKind>(get: { current }, set: { kind = $0 })) {
                            ForEach(available) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        if let average {
                            ValueText(value: current.text(average), unit: current.unit, size: 30)
                            Text("Durchschnitt")
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        } else {
                            // „Herzfrequenzvariabilität“ shrinks rather than break inside the word.
                            Text(current.longTitle)
                                .font(.headline)
                                .foregroundStyle(Palette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                        }
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                    if readings.count >= 2 {
                        SleepVitalsChart(values: readings, color: current.color, clock: clock, average: average,
                                         band: band, guide: current == .oxygen ? 90 : nil,
                                         showsDots: current == .oxygen || current == .hrv, scale: current.scale)
                            .frame(height: 170)
                    } else {
                        Text("Für diese Nacht gibt es keinen Verlauf, nur den Durchschnitt.")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    if let band {
                        Text("Dein typischer Bereich: \(current.text(band.lowerBound))–\(current.text(band.upperBound)) \(current.unit)")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Text(current.explanation)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .serenaCard()
            }
        }
    }
}

// MARK: - Smart wake

private struct SleepSmartWakeCard: View {
    let wakeDay: String
    @Environment(AppModel.self) private var app

    var body: some View {
        // The record that holds the night's times (not a nap of the same wake day).
        let extras = app.store.diaryRecord(wakeDay: wakeDay)?.extras
        if let extras, let at = extras.smartWakeAt {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "alarm.waves.left.and.right")
                    .font(.title3)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline(at: at, early: extras.smartWakeMinutesEarly))
                        .font(.subheadline.weight(.semibold))
                    if let reason = reasonText(extras.smartWakeReason) {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    if let snoozes = extras.snoozes, snoozes > 0 {
                        Text(snoozes == 1 ? "Einmal geschlummert" : "\(snoozes)-mal geschlummert")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .serenaCard()
            .accessibilityElement(children: .combine)
        }
    }

    private func headline(at: Date, early: Double?) -> String {
        let time = SerenaFormat.clock(at, clock: app.analysis.clock)
        if let early, early >= 1 {
            return "Sanft geweckt um \(time), \(SerenaFormat.duration(early)) vor deiner Weckzeit"
        }
        return "Geweckt um \(time)"
    }

    /// The watch stores `SmartWakeReason.rawValue`. What the watch noticed, never a sleep phase.
    private func reasonText(_ raw: String?) -> String? {
        guard let raw, let reason = SmartWakeReason(rawValue: raw) else { return nil }
        switch reason {
        case .movement: return "Deine Uhr hat Bewegung bemerkt."
        case .heartRate: return "Dein Puls ist gestiegen."
        case .alreadyAwake: return "Du warst schon wach und in Bewegung."
        case .latest: return "Im Weckfenster hat deine Uhr keine Bewegung bemerkt, darum zur geplanten Zeit."
        }
    }
}

// MARK: - Notes

private struct SleepDiaryCard: View {
    let wakeDay: String
    let log: NightLog?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The diary has its own times for this night (tapped, alarm, typed or imported).
    private var hasDiaryTimes: Bool {
        guard let log else { return false }
        return log.inBedAt != nil || log.asleepAt != nil || log.wokeAt != nil || !log.parts.isEmpty
    }

    private var hasCheckIn: Bool {
        guard let log else { return false }
        return log.qualityValue != nil || (log.energy ?? 0) > 0 || !log.tags.isEmpty
            || !log.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let title = Text("Deine Notizen")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            let edit = Button("Bearbeiten") {
                // A night only Apple Health knows gets the check-in (rating, tags, note – no times):
                // Health's times must never become diary times (they would sync to iCloud and go to Thalia).
                app.sheet = hasDiaryTimes ? .editNight(wakeDay) : .checkIn(wakeDay)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.accent)
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
            if dynamicTypeSize.isAccessibilitySize {
                // Under each other: side by side, the words would break apart.
                VStack(alignment: .leading, spacing: 4) {
                    title
                    edit
                }
            } else {
                HStack {
                    title
                    Spacer()
                    edit
                }
            }
            if let log, let parts = SleepNightParts.text(log) {
                Label(parts, systemImage: "square.split.1x2")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let log, hasCheckIn {
                VStack(alignment: .leading, spacing: 12) {
                    if let quality = log.qualityValue {
                        SleepDotsRow(title: "Schlafqualität", value: quality, symbol: "moon.fill", color: Palette.accent)
                    }
                    if let energy = log.energy, energy > 0 {
                        SleepDotsRow(title: "Energie am Morgen", value: min(5, energy), symbol: "bolt.fill", color: Palette.temperature)
                    }
                    if !log.tags.isEmpty {
                        SleepTagCloud(tags: log.tags)
                    }
                    let note = log.note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !note.isEmpty {
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    noteButton(hasNote: !note.isEmpty)
                }
                .serenaCard()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Wie war die Nacht? Bewerte sie und füge Tags hinzu – so lernt Serena, was deinen Schlaf verändert.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        app.sheet = .checkIn(wakeDay)
                    } label: {
                        Label("Einchecken", systemImage: "sun.horizon")
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .serenaPrimaryAction()
                    noteButton(hasNote: false)
                }
                .serenaCard()
            }
        }
    }

    /// A short note for this night (tags and text, no times), saved into the diary record of the night.
    private func noteButton(hasNote: Bool) -> some View {
        Button {
            app.addSleepNote(wakeDay: wakeDay)
        } label: {
            Label(hasNote ? "Notiz bearbeiten" : "Notiz hinzufügen", systemImage: "square.and.pencil")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(minHeight: Spacing.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// "Schlafqualität ●●●●○".
private struct SleepDotsRow: View {
    let title: String
    let value: Int
    let symbol: String
    let color: Color
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let label = Text(title)
            .font(.subheadline)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        let dots = HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: symbol)
                    .font(.footnote)
                    .foregroundStyle(index <= value ? color : Palette.divider)
            }
        }
        .accessibilityHidden(true)
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // The dots under the title: beside it, they leave „Schlafqualität“ no room.
                VStack(alignment: .leading, spacing: 6) {
                    label
                    dots
                }
            } else {
                HStack {
                    label
                    Spacer()
                    dots
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value) von 5")
    }
}

/// The night's tags as small chips.
private struct SleepTagCloud: View {
    let tags: [String]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // One tag per row at the accessibility sizes, so the names are not cut off.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let column = isLarge
            ? GridItem(.flexible(), spacing: 8, alignment: .leading)
            : GridItem(.adaptive(minimum: 140), spacing: 8, alignment: .leading)
        LazyVGrid(columns: [column], alignment: .leading, spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                Label(NightTag.title(of: tag), systemImage: NightTag.named(tag)?.symbol ?? "tag")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(isLarge ? 0.5 : 0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Palette.textPrimary)
                    .background(Palette.surfaceRaised, in: .capsule)
            }
        }
    }
}
