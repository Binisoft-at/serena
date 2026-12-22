import SwiftUI
import WidgetKit
import SerenaCore

/// Watch complications and Smart Stack widgets: the next alarm and last night's Schlafwert, from the brief the
/// iPhone app (and the watch app, with alarm changes made on the wrist) writes into the shared App Group.
@main
struct SerenaWatchWidgets: WidgetBundle {
    var body: some Widget {
        WatchAlarmComplication()
        WatchScoreComplication()
    }
}

// MARK: - Timeline

struct WatchComplicationEntry: TimelineEntry {
    let date: Date
    let brief: SerenaBrief?
    var isSample = false
    var relevance: TimelineEntryRelevance?

    /// Tonight's alarm while it is still ahead.
    var alarmAt: Date? {
        guard let tonight = brief?.tonight, tonight.alarmOn, let wakeAt = tonight.wakeAt, wakeAt > date else { return nil }
        return wakeAt
    }

    var score: Int? { brief?.lastNight?.score }

    var alarmText: String? { alarmAt.map { SerenaFormat.clock($0, clock: .current) } }

    /// Lights out tonight while it is still ahead.
    var lightsOutText: String? {
        guard let lightsOut = brief?.tonight?.lightsOutAt, lightsOut > date else { return nil }
        return SerenaFormat.clock(lightsOut, clock: .current)
    }

    var isInBed: Bool { brief?.inBedSince != nil }

    /// The corner's curved label when no alarm is ahead.
    var cornerText: String {
        guard let score else { return "Kein Wecker" }
        return "Schlafwert \(score)"
    }
}

struct WatchComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchComplicationEntry {
        WatchComplicationEntry(date: Date(), brief: WatchComplicationSample.brief(now: Date()), isSample: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchComplicationEntry) -> Void) {
        let now = Date()
        if context.isPreview, WidgetBridge.read() == nil {
            completion(WatchComplicationEntry(date: now, brief: WatchComplicationSample.brief(now: now), isSample: true))
        } else {
            completion(WatchComplicationEntry(date: now, brief: WidgetBridge.read()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchComplicationEntry>) -> Void) {
        let now = Date()
        let brief = WidgetBridge.read()
        var moments = [now]
        // The alarm leaves the face once it has rung.
        if let wakeAt = brief?.tonight?.wakeAt, wakeAt > now { moments.append(wakeAt.addingTimeInterval(60)) }
        if let lightsOut = brief?.tonight?.lightsOutAt, lightsOut > now { moments.append(lightsOut.addingTimeInterval(60)) }
        let entries = moments.sorted().map { moment in
            WatchComplicationEntry(date: moment, brief: brief, relevance: Self.relevance(brief, at: moment))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    /// Higher in the Smart Stack in the evening before lights out and in the morning around the alarm.
    static func relevance(_ brief: SerenaBrief?, at moment: Date) -> TimelineEntryRelevance {
        guard let tonight = brief?.tonight else { return TimelineEntryRelevance(score: 5) }
        if let wakeAt = tonight.wakeAt, abs(wakeAt.timeIntervalSince(moment)) < 45 * 60 {
            return TimelineEntryRelevance(score: 80, duration: 45 * 60)
        }
        if let windDown = tonight.windDownAt ?? tonight.lightsOutAt,
           moment >= windDown.addingTimeInterval(-60 * 60), moment < windDown.addingTimeInterval(2 * 3600) {
            return TimelineEntryRelevance(score: 60, duration: 30 * 60)
        }
        return TimelineEntryRelevance(score: 10)
    }
}

/// The clearly made-up brief of the widget gallery.
enum WatchComplicationSample {
    static func brief(now: Date) -> SerenaBrief {
        let clock = DayClock.current
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        return SerenaBrief(
            generatedAt: now,
            lastNight: SerenaBrief.LastNight(wakeDay: today, score: 82, label: ScoreLabel(score: 82).title,
                                             asleepMinutes: 447, headline: "Beispiel"),
            tonight: SerenaBrief.Tonight(wakeDay: tomorrow, lightsOutAt: clock.date(day: tomorrow, minutes: -75),
                                         wakeAt: clock.date(day: tomorrow, minutes: 390), alarmOn: true,
                                         smartWindowMinutes: 25))
    }
}

// MARK: - Widgets

/// "Wecker": the next alarm (circular, rectangular, inline, corner).
struct WatchAlarmComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.watch.alarm", provider: WatchComplicationProvider()) { entry in
            WatchAlarmComplicationView(entry: entry)
                .containerBackground(for: .widget) { WatchComplicationColor.surface }
        }
        .configurationDisplayName("Wecker")
        .description("Dein nächster Wecker und der Schlafwert der letzten Nacht.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

/// "Schlafwert": last night's score as a gauge.
struct WatchScoreComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.brief", provider: WatchComplicationProvider()) { entry in
            WatchScoreComplicationView(entry: entry)
                .containerBackground(for: .widget) { WatchComplicationColor.surface }
        }
        .configurationDisplayName("Schlafwert")
        .description("Der Schlafwert der letzten Nacht.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

// MARK: - Views

struct WatchAlarmComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchComplicationEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryInline:
            inline
        case .accessoryCorner:
            corner
        default:
            WatchComplicationSummary(entry: entry, leadsWithAlarm: true)
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let time = entry.alarmText {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "alarm.fill")
                        .font(.caption)
                        .widgetAccentable()
                    Text(time)
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Wecker \(time)")
        } else if let score = entry.score {
            WatchScoreGauge(score: score)
        } else {
            WatchComplicationEmpty()
        }
    }

    @ViewBuilder
    private var inline: some View {
        if let time = entry.alarmText {
            Label("Wecker \(time)", systemImage: "alarm")
        } else if let score = entry.score {
            Label("Schlafwert \(score)", systemImage: "moon.zzz")
        } else {
            Label("Kein Wecker", systemImage: "alarm")
        }
    }

    @ViewBuilder
    private var corner: some View {
        if let time = entry.alarmText {
            Image(systemName: "alarm.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Text("Wecker \(time)")
                }
                .accessibilityLabel("Wecker \(time)")
        } else {
            Image(systemName: "moon.zzz.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Text(entry.cornerText)
                }
        }
    }
}

struct WatchScoreComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchComplicationEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            if let score = entry.score {
                WatchScoreGauge(score: score)
            } else {
                WatchComplicationEmpty()
            }
        case .accessoryInline:
            if let score = entry.score {
                Label("Schlafwert \(score)", systemImage: "moon.zzz")
            } else {
                Label("Noch kein Schlafwert", systemImage: "moon.zzz")
            }
        case .accessoryCorner:
            if let score = entry.score {
                Text("\(score)")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .widgetCurvesContent()
                    .widgetLabel {
                        Gauge(value: Double(score), in: 0...100) {
                            Text("Schlafwert")
                        }
                        .tint(WatchComplicationColor.score(score))
                    }
                    .accessibilityLabel("Schlafwert \(score)")
            } else {
                Image(systemName: "moon.zzz.fill")
                    .font(.title3)
                    .widgetAccentable()
                    .widgetLabel {
                        Text("Schlafwert")
                    }
                    .accessibilityLabel("Noch kein Schlafwert")
            }
        default:
            WatchComplicationSummary(entry: entry, leadsWithAlarm: false)
        }
    }
}

/// The rectangular complication / Smart Stack widget: "Wecker 06:30 · Schlafwert 82".
struct WatchComplicationSummary: View {
    let entry: WatchComplicationEntry
    let leadsWithAlarm: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: leadsWithAlarm ? "alarm.fill" : "moon.zzz.fill")
                    .widgetAccentable()
                Text(title)
                    .font(.headline)
                    .widgetAccentable()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(detail)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(footer)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var alarm: String { entry.alarmText.map { "Wecker \($0)" } ?? "Kein Wecker" }
    private var score: String { entry.score.map { "Schlafwert \($0)" } ?? "Noch kein Schlafwert" }

    private var title: String { leadsWithAlarm ? alarm : score }

    private var detail: String {
        if leadsWithAlarm {
            if entry.score != nil { return score }
            return entry.isInBed ? "Gute Nacht" : "Serena"
        }
        if let minutes = entry.brief?.lastNight?.asleepMinutes, entry.score != nil {
            return "Geschlafen " + SerenaFormat.duration(minutes)
        }
        return alarm
    }

    private var footer: String {
        if entry.isSample { return "Beispiel" }
        if entry.isInBed { return "Im Bett" }
        if let lightsOut = entry.lightsOutText { return "Licht aus \(lightsOut)" }
        // Led by the score, the alarm comes last (without a score it is the detail already).
        if !leadsWithAlarm, entry.score != nil { return alarm }
        if let label = entry.brief?.lastNight?.label { return label }
        if let minutes = entry.brief?.lastNight?.asleepMinutes { return "Geschlafen " + SerenaFormat.duration(minutes) }
        return WatchComplicationCopy.short
    }
}

/// Last night's score in a circular gauge.
struct WatchScoreGauge: View {
    let score: Int

    var body: some View {
        Gauge(value: Double(score), in: 0...100) {
            Image(systemName: "moon.zzz.fill")
        } currentValueLabel: {
            Text("\(score)")
        }
        .gaugeStyle(.accessoryCircular)
        .tint(WatchComplicationColor.score(score))
        .widgetAccentable()
        .accessibilityLabel("Schlafwert \(score)")
    }
}

struct WatchComplicationEmpty: View {
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "moon.zzz")
                .font(.title3)
                .widgetAccentable()
        }
        .accessibilityLabel("Noch kein Schlafwert")
    }
}

// MARK: - Look

/// The complications' empty text: the short variant of the handoff's "Hier erscheint deine Nacht, sobald eine
/// Aufzeichnung vorliegt." (the full sentence doesn't fit any watch family).
enum WatchComplicationCopy {
    static let short = "Noch keine Aufzeichnung"
}

/// The complications' colours: copies of the handoff's dark tokens (DATA/design_tokens.json; the watch is always
/// dark), the same values as `Palette` in Shared/Theme/SerenaTheme.swift, which the widget extension doesn't
/// compile. Solid colours only: no gradient, no stars, no Buddy.
enum WatchComplicationColor {
    /// surface: the Smart Stack background.
    static let surface = Color(watchComplicationHex: 0x1B2438)
    /// accent (accent_text): an excellent score.
    static let accent = Color(watchComplicationHex: 0xBEB5FF)
    /// successText: a good score.
    static let good = Color(watchComplicationHex: 0x8DDAB0)
    /// warningText: a fair or poor score (no red for a night).
    static let attention = Color(watchComplicationHex: 0xF1CD79)

    /// The colour of a score, by Core's label cut-offs (as `Palette.score`).
    static func score(_ score: Int) -> Color {
        switch ScoreLabel(score: score) {
        case .excellent: accent
        case .good: good
        case .fair, .poor: attention
        }
    }
}

extension Color {
    /// 0xRRGGBB in sRGB.
    init(watchComplicationHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
