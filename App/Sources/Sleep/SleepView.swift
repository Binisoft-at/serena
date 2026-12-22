import SwiftUI
import TipKit
import BinisoftKit
import SerenaCore

/// The Sleep tab: one night at a time under the night sky (pick a day or swipe), its score, story and
/// stages, tonight's plan and the trends of the last two weeks.
struct SleepView: View {
    @Environment(AppModel.self) private var app
    @State private var showsHistory = false

    var body: some View {
        Group {
            if app.analysis.hasNights {
                SleepOverview()
            } else {
                SleepEmptyState()
            }
        }
        .navigationTitle("Schlaf")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showsHistory = true
                } label: {
                    Label("Alle Nächte", systemImage: "calendar")
                }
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
        .navigationDestination(isPresented: $showsHistory) {
            HistoryView()
        }
    }
}

// MARK: - Overview

private struct SleepOverview: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let selected = app.sleepSelectedDay
        ScrollView {
            VStack(spacing: 16) {
                if let selected, let night = app.analysis.night(selected) {
                    SleepHeroSection(day: selected, night: night)
                    SleepNightSections(day: selected, night: night)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 28)
        }
        .background(SerenaBackground())
        .refreshable {
            await app.analysis.refresh(days: AnalysisStore.refreshDays)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: selected)
    }
}

/// The night sky with the day strip, the score dial and the time tiles. Swiping left or right moves
/// to the next or previous night.
private struct SleepHeroSection: View {
    let day: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        let metrics = night.metrics
        // Side by side; stacked at the accessibility sizes, where half the width breaks words apart.
        let tiles = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(spacing: 14) {
            SleepDayStrip(days: stripDays, selected: day)
                .popoverTip(SerenaTips.DayStripTip(), arrowEdge: .top)
            VStack(spacing: 14) {
                Text(SleepDates.relative(day, clock: clock))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                Button {
                    app.sheet = .nightDetail(day)
                } label: {
                    ScoreDial(score: night.score?.score, caption: night.score?.label.title ?? "Ohne Wert", size: 190)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet die Details der Nacht")
                if let metrics {
                    tiles {
                        SleepMinutesTile(title: "Zeit im Bett", symbol: "bed.double", minutes: metrics.inBedMinutes,
                                         typical: app.analysis.sleepTypical(before: day) { $0.metrics?.inBedMinutes })
                        SleepMinutesTile(title: "Geschlafen", symbol: "moon.zzz", minutes: metrics.asleepMinutes,
                                         typical: app.analysis.sleepTypical(before: day) { $0.metrics?.asleepMinutes })
                    }
                }
            }
            .padding(.horizontal, 16)
            .contentShape(.rect)
            .simultaneousGesture(swipe)
        }
        .padding(.top, 8)
        .background(alignment: .top) {
            NightSky(height: 470)
                .ignoresSafeArea(edges: .top)
        }
    }

    /// The last 14 nights, oldest first; the selected night is always in it.
    private var stripDays: [String] {
        var days = Array(app.analysis.days.prefix(14))
        if !days.contains(day) { days.append(day) }
        return days.sorted()
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 60, abs(dx) > abs(dy) * 1.5 else { return }
                step(dx < 0 ? -1 : 1)
            }
    }

    /// -1: the next (newer) night, +1: the previous (older) one.
    private func step(_ offset: Int) {
        let days = app.analysis.days
        guard let index = days.firstIndex(of: day), days.indices.contains(index + offset) else { return }
        withAnimation(.snappy) {
            app.showSleep(day: days[index + offset])
        }
    }
}

/// Everything below the hero.
private struct SleepNightSections: View {
    let day: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        VStack(spacing: 16) {
            if let story = app.analysis.story(day) {
                VStack(alignment: .leading, spacing: 12) {
                    SleepStoryText(story: story)
                    Button {
                        app.sheet = .nightDetail(day)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Nacht öffnen")
                            Image(systemName: "chevron.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.moon)
                    }
                    .buttonStyle(.plain)
                }
                .serenaCard()
            }

            Button {
                app.sheet = .insights
            } label: {
                SleepLinkRow(title: "Was deinen Schlaf beeinflusst", symbol: "sparkles", tint: Palette.rem)
            }
            .buttonStyle(.plain)

            let segments = SleepSegments.of(night)
            if !segments.isEmpty {
                Button {
                    app.sheet = .nightDetail(day)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        let caption = CaptionLabel(title: "Schlafphasen", symbol: "chart.bar.xaxis")
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        let period = night.metrics.map { metrics in
                            Text("\(SleepText.clock(metrics.inBedStart, clock: clock)) – \(SleepText.clock(metrics.inBedEnd, clock: clock))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Palette.inkSoft)
                        }
                        if dynamicTypeSize.isAccessibilitySize {
                            // Under each other: side by side, the title would break inside the word.
                            VStack(alignment: .leading, spacing: 4) {
                                caption
                                period
                            }
                        } else {
                            HStack {
                                caption
                                Spacer()
                                period
                            }
                        }
                        SleepHypnogramChart(segments: segments, clock: clock, compact: true)
                            .frame(height: 72)
                        SleepStageLegend(hasStages: night.metrics?.hasStages ?? false)
                    }
                    .serenaCard()
                }
                .buttonStyle(.plain)
            }

            if let tonight = app.analysis.tonight {
                SleepTonightSection(tonight: tonight)
            }

            SleepTrendsSection(day: day)

            NavigationLink {
                HistoryView()
            } label: {
                SleepLinkRow(title: "Alle Nächte", symbol: "list.bullet.rectangle")
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Day strip

private struct SleepDayStrip: View {
    /// Oldest first.
    let days: [String]
    let selected: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(days, id: \.self) { day in
                        Button {
                            withAnimation(.snappy) {
                                app.showSleep(day: day)
                            }
                        } label: {
                            SleepDayChip(day: day, isSelected: day == selected,
                                         score: app.analysis.night(day)?.score?.score, clock: clock)
                        }
                        .buttonStyle(.plain)
                        .id(day)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }
            // A compact date picker, capped like the ones in Calendar and Health: up to the first
            // accessibility size the chips grow with the text; beyond it they would show two or three days.
            // The day stays readable in full under the strip, to VoiceOver and in the large content viewer.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .scrollIndicators(.hidden)
            .onAppear {
                proxy.scrollTo(selected, anchor: .center)
            }
            .onChange(of: selected) { _, value in
                withAnimation(.snappy) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
    }
}

private struct SleepDayChip: View {
    let day: String
    let isSelected: Bool
    let score: Int?
    let clock: DayClock
    /// 44 × 64 pt at the default text size, growing with the day number.
    @ScaledMetric(relativeTo: .headline) private var width: CGFloat = 44
    @ScaledMetric(relativeTo: .headline) private var height: CGFloat = 64

    var body: some View {
        VStack(spacing: 4) {
            Text(SleepDates.weekday(day, clock: clock))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isSelected ? Palette.ink : Palette.inkSoft)
            Text(SleepDates.dayNumber(day, clock: clock))
                .font(.system(.headline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
            Circle()
                .fill(score.map { Palette.score($0) } ?? Palette.hairline)
                .frame(width: 6, height: 6)
        }
        // Never below 44 × 64: the smaller text sizes keep today's chips (and the 44 pt tap target).
        .frame(width: max(44, width), height: max(64, height))
        .background(isSelected ? Palette.moon.opacity(0.28) : Palette.card.opacity(0.55),
                    in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.moon, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Text(accessibilityText)
        }
    }

    private var accessibilityText: String {
        let date = SleepDates.relative(day, clock: clock)
        guard let score else { return date }
        return "\(date), Schlafwert \(score)"
    }
}

// MARK: - Tiles

/// "Zeit im Bett 8 h 7 min ↑" with its position against your typical range.
private struct SleepMinutesTile: View {
    let title: String
    let symbol: String
    let minutes: Double
    let typical: ClosedRange<Double>?

    var body: some View {
        let position = SleepRangePosition(minutes, in: typical)
        VStack(alignment: .leading, spacing: 6) {
            // One line: a word like „Geschlafen“ shrinks a little rather than break in two.
            CaptionLabel(title: title, symbol: symbol)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(SerenaFormat.duration(minutes))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let position, position != .within {
                    Image(systemName: position.symbol)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.moon)
                }
            }
            Text(position?.text ?? "Typischer Bereich ab 5 Nächten")
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// A clock time tile ("Licht aus 22:35").
private struct SleepClockTile: View {
    let title: String
    let symbol: String
    let date: Date?
    let clock: DayClock

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CaptionLabel(title: title, symbol: symbol)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(date.map { SerenaFormat.clock($0, clock: clock) } ?? "–")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .serenaCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tonight

private struct SleepTonightSection: View {
    let tonight: TonightOutlook
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        let lightsOut = tonight.bedtime?.lightsOut ?? tonight.plan.bedtimeDate(clock: clock)
        let windDown = tonight.bedtime?.windDownAt
            ?? lightsOut.map { $0.addingTimeInterval(-Double(app.settings.value.windDownMinutes) * 60) }
        let tiles = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Heute Nacht", subtitle: wakeText(clock: clock))
            tiles {
                SleepClockTile(title: "Abendroutine", symbol: "sparkles", date: windDown, clock: clock)
                SleepClockTile(title: "Licht aus", symbol: "moon.fill", date: lightsOut, clock: clock)
            }
            Button {
                app.sheet = .sleepNeed(tonight.wakeDay)
            } label: {
                SleepLinkRow(title: "Schlafbedarf heute Nacht", symbol: "bed.double.fill",
                             value: SerenaFormat.duration(Double(tonight.need.totalMinutes)))
            }
            .buttonStyle(.plain)
        }
    }

    private func wakeText(clock: DayClock) -> String? {
        guard let wake = tonight.plan.wakeDate(clock: clock) else { return nil }
        let time = SerenaFormat.clock(wake, clock: clock)
        return tonight.plan.alarmOn ? "Wecker um \(time)" : "Aufwachen um \(time) · Wecker aus"
    }
}

// MARK: - Trends

private struct SleepTrendsSection: View {
    let day: String
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The cards the Sleep tab shows (the trend detail has every metric).
    static let metrics: [TrendMetric] = [
        .sleepScore, .timeAsleep, .sleepBank, .deep, .rem, .heartRateDip, .bedtime, .wakeTime, .latency, .efficiency,
    ]

    var body: some View {
        let cards = app.analysis.trendCards(day, metrics: Self.metrics)
            .filter { $0.value != nil || $0.samples.count >= 2 }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Trends", subtitle: "Die letzten 14 Nächte und dein typischer Bereich")
                // One column at the accessibility sizes, so the titles keep their words whole.
                let columns = dynamicTypeSize.isAccessibilitySize ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                          spacing: 12) {
                    ForEach(cards) { card in
                        Button {
                            app.sheet = .trend(card.metric, day)
                        } label: {
                            SleepTrendCardView(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// One trend card: value, status against your typical range and a sparkline over the band.
private struct SleepTrendCardView: View {
    let card: TrendCard
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the accessibility sizes long words („Herzfrequenz-Absenkung“) shrink rather than cut off.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 8) {
            CaptionLabel(title: card.metric.title, symbol: card.metric.symbol, color: Palette.metric(card.metric))
                .lineLimit(1)
                .minimumScaleFactor(isLarge ? 0.5 : 1)
            Text(card.valueText)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            StatusLabel(status: card.status, tone: card.tone)
                .lineLimit(1)
                .minimumScaleFactor(isLarge ? 0.5 : 0.8)
            Spacer(minLength: 0)
            BandSparkline(samples: card.samples, band: card.band, color: Palette.metric(card.metric))
                .frame(height: 34)
        }
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
        .serenaCard(padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Verlauf")
    }
}

// MARK: - Empty state

private struct SleepEmptyState: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack(alignment: .top) {
            SerenaBackground()
            NightSky(height: 360)
                .ignoresSafeArea(edges: .top)
            ContentUnavailableView {
                Label("Noch keine Nächte", systemImage: "moon.zzz")
            } description: {
                Text(message)
            } actions: {
                if canConnect {
                    Button("Mit Apple Health verbinden", systemImage: "heart.text.square") {
                        app.sheet = .connectHealth
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.moon)
                    .foregroundStyle(Color.black.opacity(0.85))
                }
                Button("Nacht eintragen", systemImage: "plus") {
                    app.sheet = .editNight(nil)
                }
                .buttonStyle(.bordered)
                .tint(Palette.moon)
            }
        }
    }

    private var canConnect: Bool {
        !app.analysis.healthAsked && !app.analysis.isDemo && !app.isSandbox
    }

    private var message: String {
        if canConnect {
            return "Serena liest deine Nächte aus Apple Health, zum Beispiel von deiner Apple Watch. Du kannst eine Nacht auch selbst eintragen."
        }
        return "Sobald Apple Health eine Nacht hat, siehst du sie hier. Du kannst eine Nacht auch selbst eintragen."
    }
}

#Preview {
    // The tour's practice store: demo nights only, no Health, no alarms, no network.
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return NavigationStack { SleepView() }
        .environment(model)
}
