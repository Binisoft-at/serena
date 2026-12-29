import SwiftUI
import TipKit
import BinisoftKit
import SerenaCore

/// The Nächte tab: one night at a time (pick a day or swipe) with its score, story and stages, today's
/// energy, tonight's plan, in the daytime what lifts the score, the way to the Buddy's Bericht and the trends of
/// the last two weeks.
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
        .navigationTitle("Nächte")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.sheet = .settings
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsHistory = true
                } label: {
                    Label("Alle Nächte", systemImage: "calendar")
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
            VStack(spacing: Spacing.section) {
                if let inBedOnly = app.analysis.analysis?.latestInBedOnly {
                    SleepInBedOnlyCard(night: inBedOnly)
                        .padding(.horizontal, Spacing.page)
                }
                if let selected, let night = app.analysis.night(selected) {
                    SleepHeroSection(day: selected, night: night)
                    // Each minute, so the daytime-only parts (the debt hint, the coach) leave at the evening
                    // start even when nothing else re-renders the tab.
                    TimelineView(.everyMinute) { context in
                        SleepNightSections(day: selected, night: night, now: app.demoNow ?? context.date)
                    }
                    .padding(.horizontal, Spacing.page)
                }
            }
            .padding(.top, Spacing.tight)
            .padding(.bottom, 28)
        }
        .sleepBackground()
        .refreshable {
            await app.analysis.refresh(days: AnalysisStore.refreshDays)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: selected)
    }
}

/// The day strip, the score dial and the time tiles. Swiping left or right moves to the next or
/// previous night.
private struct SleepHeroSection: View {
    let day: String
    let night: NightAnalysis
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clock = app.analysis.clock
        let metrics = night.metrics
        // Side by side; stacked at the accessibility sizes, where half the width breaks words apart.
        let tiles = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.item))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
        VStack(spacing: 14) {
            SleepDayStrip(days: stripDays, selected: day)
                .popoverTip(SerenaTips.DayStripTip(), arrowEdge: .top)
            VStack(spacing: 14) {
                Text(SleepDates.relative(day, clock: clock))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                Button {
                    app.sheet = .nightDetail(day)
                } label: {
                    // Still at night: the value at once.
                    ScoreDial(score: night.score?.score, caption: night.score?.label.title ?? "Ohne Wert", size: 190,
                              animated: app.sleepPhase != .night)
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
            .padding(.horizontal, Spacing.page)
            .contentShape(.rect)
            .simultaneousGesture(swipe)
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
        withAnimation(reduceMotion ? nil : .snappy) {
            app.showSleep(day: days[index + offset])
        }
    }
}

/// Everything below the hero. `now` comes from a minute timeline, so the phase-dependent parts follow the clock.
private struct SleepNightSections: View {
    let day: String
    let night: NightAnalysis
    let now: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        let today = clock.day(now)
        let phase = app.sleepPhase(at: now)
        VStack(spacing: Spacing.section) {
            if let story = app.analysis.story(day) {
                VStack(alignment: .leading, spacing: Spacing.item) {
                    // The debt and tonight's lights-out only in the morning and the daytime.
                    SleepStoryText(story: story, showsTonightHint: phase.showsSleepDebt)
                    Button {
                        app.sheet = .nightDetail(day)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Nacht öffnen")
                            Image(systemName: "chevron.right")
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .serenaCard()
            }

            Button {
                app.sheet = .insights
            } label: {
                SleepLinkRow(title: "Was deinen Schlaf beeinflusst", symbol: "sparkles", tint: Palette.accent)
            }
            .buttonStyle(.plain)

            let segments = SleepSegments.of(night)
            if !segments.isEmpty {
                Button {
                    app.sheet = .nightDetail(day)
                } label: {
                    SleepStagesPreview(night: night, segments: segments, clock: clock)
                }
                .buttonStyle(.plain)
            }

            // Today's energy belongs to last night only: an older night never shows today's curve.
            if let forecast = app.analysis.analysis?.energy, forecast.wakeDay == day, day == today {
                VStack(alignment: .leading, spacing: Spacing.item) {
                    SectionTitle("Energie heute", subtitle: "Aus deiner letzten Nacht und deinem Rhythmus")
                    SleepEnergyCard(forecast: forecast, clock: clock)
                }
            }

            if let tonight = app.analysis.tonight {
                SleepTonightSection(tonight: tonight)
            }

            // In the morning and the daytime only: never numbers or advice in the evening or at night.
            if [BuddyPhase.morning, .day].contains(phase),
               let analysis = app.analysis.analysis,
               let coaching = ScoreCoach.coach(analysis, clock: clock) {
                SleepCoachCard(coaching: coaching)
            }

            // The Buddy's report for 7, 30 or 90 days – in the evening and at night without bank and points.
            Button {
                app.openReport(.days)
            } label: {
                SleepReportRow()
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Bericht.")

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

/// „Bericht – 7, 30 oder 90 Tage im Überblick“ with a chevron; opens the Bericht.
private struct SleepReportRow: View {
    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: "chart.bar.doc.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ReportCopy.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.textPrimary)
                Text(ReportCopy.nightsRowSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .serenaCard(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

/// The night's stages as a small card ("Schlafphasen 23:10 – 06:55"); opens the night detail.
private struct SleepStagesPreview: View {
    let night: NightAnalysis
    let segments: [StageSegment]
    let clock: DayClock
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let caption = CaptionLabel(title: "Schlafphasen", symbol: "chart.bar.xaxis")
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            let period = night.metrics.map { metrics in
                Text("\(SleepText.clock(metrics.inBedStart, clock: clock)) – \(SleepText.clock(metrics.inBedEnd, clock: clock))")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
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
            if night.metrics?.interruptionsMeasured == false {
                Text("Wachphasen nicht gemessen")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .serenaCard()
    }
}

// MARK: - In bed only

/// The most recent night when its source wrote only the time in bed: shown as incomplete, never scored.
/// Its times stay here: they never go into the diary.
private struct SleepInBedOnlyCard: View {
    let night: InBedOnlyNight
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Label {
                Text(SleepDates.relative(night.wakeDay, clock: clock))
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: "bed.double")
                    .foregroundStyle(Palette.accent)
            }
            .font(.headline)
            Text("Im Bett \(SleepText.clock(night.start, clock: clock)) – \(SleepText.clock(night.end, clock: clock)) · \(SerenaFormat.duration(night.minutes))")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
            Text(night.message)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Day strip

private struct SleepDayStrip: View {
    /// Oldest first.
    let days: [String]
    let selected: String
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clock = app.analysis.clock
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Spacing.tight) {
                    ForEach(days, id: \.self) { day in
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) {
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
                .padding(.horizontal, Spacing.page)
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
                withAnimation(reduceMotion ? nil : .snappy) {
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
                .foregroundStyle(isSelected ? Palette.onSubtle : Palette.textSecondary)
            Text(SleepDates.dayNumber(day, clock: clock))
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Palette.onSubtle : Palette.textPrimary)
            Circle()
                .fill(score.map { Palette.score($0) } ?? Palette.divider)
                .frame(width: 6, height: 6)
        }
        // Never below 44 × 64: the smaller text sizes keep today's chips (and the 44 pt tap target).
        .frame(width: max(Spacing.touch, width), height: max(64, height))
        .background(isSelected ? Palette.subtleSurface : Palette.surface,
                    in: .rect(cornerRadius: Radius.small, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                    .stroke(Palette.accent, lineWidth: 1.5)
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
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let position, position != .within {
                    Image(systemName: position.symbol)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                }
            }
            Text(position?.text ?? "Typischer Bereich ab 5 Nächten")
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard(padding: 16)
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
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
        }
        .serenaCard(padding: 16)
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
            ? AnyLayout(VStackLayout(spacing: Spacing.item))
            : AnyLayout(HStackLayout(spacing: Spacing.item))
        VStack(alignment: .leading, spacing: Spacing.item) {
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

// MARK: - Coach

/// "Was deinen Schlafwert hebt" (morning and daytime only): the parts of the score that cost the most
/// points in your last nights, each with one step for tonight, and the reminder that how you feel comes
/// first. Never a projected score.
private struct SleepCoachCard: View {
    let coaching: ScoreCoaching

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Was deinen Schlafwert hebt", subtitle: "Aus deinen letzten \(coaching.nights) Nächten")
            VStack(alignment: .leading, spacing: Spacing.item) {
                if coaching.levers.isEmpty {
                    Text(coaching.dayHeadline)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // At most two levers (Core already caps them).
                    let levers = Array(coaching.levers.prefix(2))
                    ForEach(levers) { lever in
                        SleepLeverRow(lever: lever)
                        if lever.id != levers.last?.id {
                            Divider()
                                .overlay(Palette.divider)
                        }
                    }
                    Text(coaching.selfDetermination)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .serenaCard()
        }
    }
}

/// One lever: the part of the score, its average cost and tonight's step.
private struct SleepLeverRow: View {
    let lever: ScoreLever

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(lever.factor.title)
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: lever.factor.sleepSymbol)
                    .foregroundStyle(Palette.accent)
            }
            .font(.subheadline.weight(.semibold))
            Text("Im Schnitt \(Int(lever.averageLostPoints.rounded())) Punkte pro Nacht")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
            Text(lever.actionText)
                .font(.subheadline)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Trends

private struct SleepTrendsSection: View {
    let day: String
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The cards the Nächte tab shows (the trend detail has every metric). The three vitals only show
    /// when a source measured them (the filter below), so a diary-only night keeps a short grid.
    static let metrics: [TrendMetric] = [
        .sleepScore, .timeAsleep, .sleepBank, .deep, .rem, .heartRateDip, .bedtime, .wakeTime, .latency, .efficiency,
        .sleepingHeartRate, .hrv, .respiratoryRate,
    ]

    var body: some View {
        let cards = app.analysis.trendCards(day, metrics: Self.metrics)
            .filter { $0.value != nil || $0.samples.count >= 2 }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.item) {
                SectionTitle("Trends", subtitle: "Die letzten 14 Nächte und dein typischer Bereich")
                // One column at the accessibility sizes, so the titles keep their words whole.
                let columns = dynamicTypeSize.isAccessibilitySize ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.item), count: columns),
                          spacing: Spacing.item) {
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
        VStack(alignment: .leading, spacing: Spacing.tight) {
            CaptionLabel(title: card.metric.title, symbol: card.metric.symbol, color: Palette.metric(card.metric))
                .lineLimit(1)
                .minimumScaleFactor(isLarge ? 0.5 : 1)
            Text(card.valueText)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            StatusLabel(status: card.status, tone: card.tone)
                .lineLimit(1)
                .minimumScaleFactor(isLarge ? 0.5 : 0.8)
            Spacer(minLength: 0)
            BandSparkline(samples: card.samples, band: card.band, color: Palette.metric(card.metric),
                          marksLast: card.value != nil)
                .frame(height: 34)
        }
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
        .serenaCard(padding: 16)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Verlauf")
    }
}

// MARK: - Empty state

/// No night yet: the Buddy tile (not in "Leise", not at the accessibility sizes), the handoff's empty
/// sentence and the ways to a first night.
private struct SleepEmptyState: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.section) {
                if let inBedOnly = app.analysis.analysis?.latestInBedOnly {
                    SleepInBedOnlyCard(night: inBedOnly)
                }
                VStack(spacing: Spacing.item) {
                    if showsBuddy {
                        // The small tile (its 64 pt art); the one Buddy anchor on this screen.
                        BuddyAvatar(size: 64)
                    }
                    Text(BuddyCopy.empty)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: Spacing.item) {
                    if canConnect {
                        Button {
                            app.sheet = .connectHealth
                        } label: {
                            Label("Mit Apple Health verbinden", systemImage: "heart.text.square")
                                .frame(maxWidth: .infinity)
                        }
                        .serenaPrimaryAction()
                    }
                    Button {
                        app.sheet = .editNight(nil)
                    } label: {
                        Label("Nacht eintragen", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .serenaSecondaryAction()
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, 48)
            .padding(.bottom, Spacing.section)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .sleepBackground()
        .refreshable {
            await app.analysis.refresh(days: AnalysisStore.refreshDays)
        }
    }

    /// The figure is decorative: hidden in "Leise" and at the accessibility sizes, where the text needs
    /// the room.
    private var showsBuddy: Bool {
        app.settings.value.buddyPresence != .quiet && !dynamicTypeSize.isAccessibilitySize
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
