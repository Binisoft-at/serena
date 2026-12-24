import SwiftUI
import SerenaCore

// Heute's score cards below the hero (morning and daytime only, `HomeScoreStyle.full`): „Warum 82?“ with the
// score's parts and „Deine Nacht“ with the night's topics. All texts and rules come from Core (`HomeScore`,
// `ScorePart`, `NightTopics`); the views only lay them out. No Buddy figure, never over numbers or charts.

// MARK: - Warum

/// „Warum 82?“: one row per part of the score – the value, the rating word with its bar and the whole points
/// („34 von 40 Punkten“, they add up to the score). The part that cost the most is marked; a tap opens its
/// explanation.
struct TonightScoreWhyCard: View {
    let day: String
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The part whose explanation is open.
    @State private var expanded: String?

    var body: some View {
        if let score = app.analysis.night(day)?.score {
            let parts = score.parts
            VStack(alignment: .leading, spacing: Spacing.item) {
                SectionTitle(HomeScore.whyTitle(score), subtitle: HomeScore.whySubtitle(score))
                if !parts.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                            if index > 0 {
                                Divider().overlay(Palette.divider)
                            }
                            row(part)
                        }
                    }
                }
                Divider().overlay(Palette.divider)
                TonightLinkRow(symbol: "chart.bar.xaxis", title: "Alle Details der Nacht",
                               hint: "Öffnet die Details der Nacht.") {
                    app.present(.nightDetail(day))
                }
            }
            .serenaCard()
        }
    }

    private func row(_ part: ScorePart) -> some View {
        let isOpen = expanded == part.id
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) {
                expanded = isOpen ? nil : part.id
            }
        } label: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                TonightScorePartLine(part: part)
                if isOpen {
                    Text(part.explanation)
                        .font(.footnote)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(Spacing.item)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
                        .transition(.opacity)
                }
            }
            .padding(.vertical, 10)
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.title)
        .accessibilityValue(accessibilityValue(part, isOpen: isOpen))
        .accessibilityHint("Zeigt die Begründung.")
    }

    /// "Gut, 34 von 40 Punkten, 7 h 20 min von 8 h, Kostete am meisten, Begründung geschlossen".
    private func accessibilityValue(_ part: ScorePart, isOpen: Bool) -> String {
        var items = [part.rating.title, part.pointsText, part.valueText]
        if part.isWeakest { items.append(ScorePart.weakestText) }
        items.append(isOpen ? "Begründung offen" : "Begründung geschlossen")
        if isOpen { items.append(part.explanation) }
        return items.joined(separator: ", ")
    }
}

/// One part of the score: symbol, title and value on the leading side; rating word, bar and points on the
/// trailing side (below at the accessibility sizes).
private struct TonightScorePartLine: View {
    let part: ScorePart
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.item) {
                Image(systemName: part.factor?.sleepSymbol ?? "circle.dashed")
                    .foregroundStyle(Palette.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(part.valueText)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    if part.isWeakest {
                        // Neutral, never alarming.
                        Label(ScorePart.weakestText, systemImage: "arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            if !stacked {
                Spacer(minLength: Spacing.tight)
            }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 4) {
                Text(part.rating.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.rating(part.rating))
                    .lineLimit(1)
                RatingBar(rating: part.rating)
                Text(part.pointsText)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.leading, stacked ? 24 + Spacing.item : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Deine Nacht

/// „Deine Nacht“: the night's topics as tiles (times, sleep, wake-ups, falling asleep, stages), the stages as a
/// small chart, the sleep debt (neutral), „Dein Gefühl“ (the check-in values, or the button to rate the night;
/// once it is rated – or in the button's place while „Morgen-Check-in“ is off –, the Buddy's short question), what
/// you noted and one calm tip for tonight.
struct TonightNightTopicsCard: View {
    let day: String
    /// Today's wake day (the check-in is offered for today's night only).
    let today: String
    let style: HomeScoreStyle
    /// `HomeScore.tip` from the Heute card's coaching (nil: no tip).
    var tip: HomeScore.Tip?
    /// The Buddy's morning question (`BuddyQuestionCard`), handed in by `TonightView` for today's night only while
    /// there is a question or its "Danke, ist notiert."; nil otherwise. It shows inside „Dein Gefühl“ and only
    /// where the check-in button doesn't, so Heute never asks twice at once. A question about one of the
    /// check-in's quick tags (`NightTag.quickCheckInIDs`) is asked inside the check-in itself, and a rated night
    /// has settled it (Core's drop rule), so it never comes back here as a question.
    var question: AnyView?
    /// „Morgen-Check-in“ is off and `question` stands on its own: it takes the check-in button's place (as on the
    /// watch's home), so a night nobody rates doesn't hide it for good. The button comes back once the question
    /// and its "Danke" are gone.
    var questionReplacesCheckIn = false
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if style.showsScore, let night = app.analysis.night(day) {
            let clock = app.analysis.clock
            let log = app.analysis.log(day)
            let topics = NightTopics.make(night, log: log, style: style, clock: clock)
            let tiles = topics.filter { $0.kind.isTile }
            let segments = (night.night?.segments.isEmpty ?? true) ? [] : SleepSegments.of(night)
            VStack(alignment: .leading, spacing: Spacing.item + 2) {
                SectionTitle(NightTopics.title, subtitle: NightTopics.subtitle)
                if !tiles.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(tiles) { topic in
                            TonightTopicTile(topic: topic)
                        }
                    }
                }
                if !segments.isEmpty {
                    stages(segments, hasStages: night.metrics?.hasStages ?? false, clock: clock)
                }
                if let debt = topics.first(where: { $0.kind == .debt }) {
                    // Neutral, never alarming: a calendar in the secondary text colour.
                    TonightLinkRow(symbol: debt.symbol, tint: Palette.textSecondary, title: debt.title,
                                   value: debt.value, hint: "Zeigt, wie sich dein Schlafbedarf zusammensetzt.") {
                        app.present(.sleepNeed(nil))
                    }
                }
                feeling(topics.first(where: { $0.kind == .feeling }), log: log)
                if let tags = topics.first(where: { $0.kind == .tags }) {
                    VStack(alignment: .leading, spacing: 4) {
                        CaptionLabel(title: tags.title, symbol: tags.symbol, color: Palette.accent)
                        Text(tags.value)
                            .font(.subheadline)
                            .foregroundStyle(Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let tip {
                    TonightTipView(tip: tip)
                }
            }
            .serenaCard()
        }
    }

    /// Two columns; one at the accessibility sizes, so the titles keep their words whole.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top),
              count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    /// The night's stages, small and still; a tap opens the night.
    private func stages(_ segments: [StageSegment], hasStages: Bool, clock: DayClock) -> some View {
        Button {
            app.present(.nightDetail(day))
        } label: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                CaptionLabel(title: "Schlafphasen", symbol: "chart.bar.xaxis", color: Palette.accent)
                SleepHypnogramChart(segments: segments, clock: clock, compact: true)
                    .frame(height: 64)
                SleepStageLegend(hasStages: hasStages)
            }
            .padding(Spacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Öffnet die Details der Nacht.")
    }

    /// „Dein Gefühl“: the check-in values, or „Wie hast du geschlafen?“ (today's night without a rating) – or,
    /// with „Morgen-Check-in“ off, the Buddy's question of its own in the button's place.
    @ViewBuilder
    private func feeling(_ topic: NightTopic?, log: NightLog?) -> some View {
        let checkInDue = NightTopics.offersCheckIn(log: log, wakeDay: day, today: today, style: style)
        let offersCheckIn = checkInDue && !(questionReplacesCheckIn && question != nil)
        let shownQuestion = offersCheckIn ? nil : question
        if topic != nil || offersCheckIn || shownQuestion != nil {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                CaptionLabel(title: "Dein Gefühl", symbol: topic?.symbol ?? "face.smiling", color: Palette.accent)
                if let topic {
                    Text(topic.value)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.textPrimary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                if offersCheckIn {
                    Button {
                        app.present(.checkIn(day))
                    } label: {
                        Label(NightTopics.checkInTitle, systemImage: "face.smiling")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .serenaSecondaryAction()
                    .accessibilityHint("Öffnet den Morgen-Check-in.")
                }
                // The Buddy's question (or its "Danke"), once the night is rated or in the button's place: never
                // beside the check-in button.
                if let shownQuestion {
                    shownQuestion
                }
            }
        }
    }
}

/// One topic of the night: caption with symbol, the value, and a smaller second line.
private struct TonightTopicTile: View {
    let topic: NightTopic

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // One line: a long caption shrinks a little rather than break inside a word.
            CaptionLabel(title: topic.title, symbol: topic.symbol, color: Palette.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(topic.value)
                .font(.headline)
                .foregroundStyle(topic.isMeasured ? Palette.textPrimary : Palette.textSecondary)
                .monospacedDigit()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = topic.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Spacing.item)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(topic.accessibilityText)
    }
}

/// „Für heute Nacht“: one calm step, with the reminder that how you feel decides.
private struct TonightTipView: View {
    let tip: HomeScore.Tip

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CaptionLabel(title: tip.caption, symbol: tip.factor?.sleepSymbol ?? "leaf", color: Palette.accent)
            Text(tip.text)
                .font(.subheadline)
                .foregroundStyle(Palette.onSubtle)
                .fixedSize(horizontal: false, vertical: true)
            Text(tip.note)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.item)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.subtleSurface, in: .rect(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
