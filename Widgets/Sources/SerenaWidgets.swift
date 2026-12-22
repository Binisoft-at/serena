import WidgetKit
import SwiftUI
import SerenaCore

/// iPhone widgets: last night's Schlafwert on the Home Screen, tonight's plan, and the next alarm on the
/// Lock Screen. They read only the small brief the app writes into the shared App Group (`WidgetBridge`).
@main
struct SerenaWidgets: WidgetBundle {
    var body: some Widget {
        SerenaLastNightWidget()
        SerenaAlarmWidget()
    }
}

// MARK: - Timeline

struct SerenaWidgetEntry: TimelineEntry {
    let date: Date
    let brief: SerenaBrief?
    var isSample = false
    var relevance: TimelineEntryRelevance?

    var lastNight: SerenaBrief.LastNight? { brief?.lastNight }
    var score: Int? { lastNight?.score }

    /// Tonight's alarm while it is still ahead.
    var alarmAt: Date? {
        guard let tonight = brief?.tonight, tonight.alarmOn, let wakeAt = tonight.wakeAt, wakeAt > date else { return nil }
        return wakeAt
    }

    var alarmText: String? { alarmAt.map { SerenaFormat.clock($0, clock: .current) } }

    var lightsOutText: String? { Self.ahead(brief?.tonight?.lightsOutAt, of: date) }
    var windDownText: String? { Self.ahead(brief?.tonight?.windDownAt, of: date) }

    var inBedSinceText: String? { brief?.inBedSince.map { SerenaFormat.clock($0, clock: .current) } }

    private static func ahead(_ moment: Date?, of now: Date) -> String? {
        guard let moment, moment > now else { return nil }
        return SerenaFormat.clock(moment, clock: .current)
    }
}

struct SerenaWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> SerenaWidgetEntry {
        SerenaWidgetEntry(date: Date(), brief: SerenaWidgetSample.brief(now: Date()), isSample: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SerenaWidgetEntry) -> Void) {
        let now = Date()
        if let brief = WidgetBridge.read() {
            completion(SerenaWidgetEntry(date: now, brief: brief))
        } else {
            // The widget gallery shows a clearly marked sample until the app has written its first brief.
            completion(SerenaWidgetEntry(date: now, brief: context.isPreview ? SerenaWidgetSample.brief(now: now) : nil,
                                         isSample: context.isPreview))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SerenaWidgetEntry>) -> Void) {
        let now = Date()
        let brief = WidgetBridge.read()
        var moments = [now]
        // Times leave the widget once they have passed; the app reloads the widgets whenever the brief changes.
        for moment in [brief?.tonight?.windDownAt, brief?.tonight?.lightsOutAt, brief?.tonight?.wakeAt] {
            if let moment, moment > now { moments.append(moment.addingTimeInterval(60)) }
        }
        let entries = moments.sorted().map { moment in
            SerenaWidgetEntry(date: moment, brief: brief, relevance: Self.relevance(brief, at: moment))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    /// Higher in a Smart Stack in the evening before lights out and in the morning around the alarm.
    static func relevance(_ brief: SerenaBrief?, at moment: Date) -> TimelineEntryRelevance {
        guard let tonight = brief?.tonight else { return TimelineEntryRelevance(score: 5) }
        if let wakeAt = tonight.wakeAt, abs(wakeAt.timeIntervalSince(moment)) < 60 * 60 {
            return TimelineEntryRelevance(score: 80, duration: 60 * 60)
        }
        if let windDown = tonight.windDownAt ?? tonight.lightsOutAt,
           moment >= windDown.addingTimeInterval(-60 * 60), moment < windDown.addingTimeInterval(2 * 3600) {
            return TimelineEntryRelevance(score: 60, duration: 30 * 60)
        }
        return TimelineEntryRelevance(score: 10)
    }
}

/// The clearly made-up brief of the widget gallery ("Beispiel" is shown on it).
enum SerenaWidgetSample {
    static func brief(now: Date) -> SerenaBrief {
        let clock = DayClock.current
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        return SerenaBrief(
            generatedAt: now,
            lastNight: SerenaBrief.LastNight(wakeDay: today, score: 82, label: ScoreLabel(score: 82).title,
                                             asleepMinutes: 447, headline: "Beispiel"),
            tonight: SerenaBrief.Tonight(wakeDay: tomorrow, windDownAt: clock.date(day: tomorrow, minutes: -120),
                                         lightsOutAt: clock.date(day: tomorrow, minutes: -75),
                                         wakeAt: clock.date(day: tomorrow, minutes: 390), alarmOn: true,
                                         smartWindowMinutes: 25, needMinutes: 465))
    }
}

// MARK: - Widgets

/// "Letzte Nacht": Schlafwert and time asleep (small), with tonight's plan (medium), and on the Lock Screen.
struct SerenaLastNightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.lastNight", provider: SerenaWidgetProvider()) { entry in
            SerenaLastNightView(entry: entry)
                .containerBackground(for: .widget) { SerenaWidgetBackground() }
        }
        .configurationDisplayName("Letzte Nacht")
        .description("Dein Schlafwert, wie lange du geschlafen hast und dein Plan für heute Nacht.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// "Wecker": the next alarm on the Lock Screen.
struct SerenaAlarmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.alarm", provider: SerenaWidgetProvider()) { entry in
            SerenaAlarmLockView(entry: entry)
                .containerBackground(for: .widget) { SerenaWidgetBackground() }
        }
        .configurationDisplayName("Wecker")
        .description("Dein nächster Wecker und wann das Licht ausgeht.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Home Screen

struct SerenaLastNightView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SerenaWidgetEntry

    var body: some View {
        switch family {
        case .systemSmall:
            SerenaWidgetSmall(entry: entry)
        case .systemMedium:
            SerenaWidgetMedium(entry: entry)
        case .accessoryCircular:
            if let score = entry.score {
                SerenaWidgetGauge(score: score)
            } else {
                SerenaWidgetEmptyCircle()
            }
        case .accessoryInline:
            if let score = entry.score {
                Label("Schlafwert \(score)", systemImage: "moon.zzz")
            } else {
                Label("Noch kein Schlafwert", systemImage: "moon.zzz")
            }
        case .accessoryRectangular:
            SerenaWidgetLockSummary(entry: entry, leadsWithAlarm: false)
        default:
            SerenaWidgetSmall(entry: entry)
        }
    }
}

/// Small: the score ring with its word and the time asleep.
struct SerenaWidgetSmall: View {
    @Environment(\.colorScheme) private var scheme
    let entry: SerenaWidgetEntry

    var body: some View {
        let ink = SerenaWidgetInk(scheme)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.isSample ? "Beispiel" : "Letzte Nacht")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink.soft)
                Spacer(minLength: 0)
                Image(systemName: "moon.zzz.fill")
                    .font(.caption)
                    .foregroundStyle(ink.accent)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            if let lastNight = entry.lastNight {
                HStack(spacing: 10) {
                    SerenaWidgetRing(score: lastNight.score, ink: ink, size: 58)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Schlafwert")
                            .font(.caption2)
                            .foregroundStyle(ink.soft)
                        Text(lastNight.label ?? "–")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink.primary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Geschlafen")
                        .font(.caption2)
                        .foregroundStyle(ink.soft)
                    Text(SerenaFormat.duration(lastNight.asleepMinutes))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            } else {
                Spacer(minLength: 0)
                Text(SerenaWidgetCopy.empty)
                    .font(.footnote)
                    .foregroundStyle(ink.primary)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Medium: last night on the left, tonight's plan on the right.
struct SerenaWidgetMedium: View {
    @Environment(\.colorScheme) private var scheme
    let entry: SerenaWidgetEntry

    var body: some View {
        let ink = SerenaWidgetInk(scheme)
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.isSample ? "Beispiel" : "Letzte Nacht")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink.soft)
                if let lastNight = entry.lastNight {
                    SerenaWidgetRing(score: lastNight.score, ink: ink, size: 70)
                    Text(SerenaFormat.duration(lastNight.asleepMinutes))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel("Geschlafen \(SerenaFormat.duration(lastNight.asleepMinutes))")
                } else {
                    Text(SerenaWidgetCopy.empty)
                        .font(.footnote)
                        .foregroundStyle(ink.primary)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(width: 92, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
                Text(entry.inBedSinceText == nil ? "Heute Nacht" : "Gute Nacht")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink.soft)
                if let since = entry.inBedSinceText {
                    SerenaWidgetPlanRow(symbol: "bed.double.fill", title: "Im Bett seit", value: since, ink: ink)
                } else {
                    if let windDown = entry.windDownText {
                        SerenaWidgetPlanRow(symbol: "sparkles", title: "Abendroutine", value: windDown, ink: ink)
                    }
                    if let lightsOut = entry.lightsOutText {
                        SerenaWidgetPlanRow(symbol: "lightbulb.slash.fill", title: "Licht aus", value: lightsOut, ink: ink)
                    }
                }
                SerenaWidgetPlanRow(symbol: "alarm.fill", title: "Wecker", value: entry.alarmText ?? "Aus", ink: ink)
                Spacer(minLength: 0)
                if let headline = entry.lastNight?.headline, !entry.isSample {
                    Text(headline)
                        .font(.caption2)
                        .foregroundStyle(ink.soft)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SerenaWidgetPlanRow: View {
    let symbol: String
    let title: String
    let value: String
    let ink: SerenaWidgetInk

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(ink.accent)
                .widgetAccentable()
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(.footnote)
                .foregroundStyle(ink.soft)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ink.primary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The score ring (0–100) with the number inside.
struct SerenaWidgetRing: View {
    let score: Int?
    let ink: SerenaWidgetInk
    var size: CGFloat = 60

    var body: some View {
        let progress = Double(score ?? 0) / 100
        ZStack {
            Circle()
                .stroke(ink.track, lineWidth: size * 0.11)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(ink.score(score ?? 0), style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            Text(number)
                .font(.system(size: size * 0.36, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(ink.primary)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    private var number: String {
        guard let score else { return "–" }
        return "\(score)"
    }

    private var spoken: String {
        guard let score else { return "Noch kein Schlafwert" }
        return "Schlafwert \(score)"
    }
}

// MARK: - Lock Screen

struct SerenaAlarmLockView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SerenaWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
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
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Wecker \(time)")
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "alarm")
                        .font(.title3)
                }
                .accessibilityLabel("Kein Wecker")
            }
        case .accessoryInline:
            if let time = entry.alarmText {
                Label("Wecker \(time)", systemImage: "alarm")
            } else {
                Label("Kein Wecker", systemImage: "alarm")
            }
        default:
            SerenaWidgetLockSummary(entry: entry, leadsWithAlarm: true)
        }
    }
}

/// Rectangular Lock Screen widget: "Wecker 06:30 · Schlafwert 82".
struct SerenaWidgetLockSummary: View {
    let entry: SerenaWidgetEntry
    let leadsWithAlarm: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(title, systemImage: leadsWithAlarm ? "alarm.fill" : "moon.zzz.fill")
                .font(.headline)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(footer)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var alarm: String { entry.alarmText.map { "Wecker \($0)" } ?? "Kein Wecker" }
    private var score: String { entry.score.map { "Schlafwert \($0)" } ?? "Noch kein Schlafwert" }

    private var title: String { leadsWithAlarm ? alarm : score }

    private var detail: String {
        if leadsWithAlarm { return score }
        if let minutes = entry.lastNight?.asleepMinutes, entry.score != nil {
            return "Geschlafen " + SerenaFormat.duration(minutes)
        }
        return alarm
    }

    private var footer: String {
        if entry.isSample { return "Beispiel" }
        if let since = entry.inBedSinceText { return "Im Bett seit \(since)" }
        if let lightsOut = entry.lightsOutText { return "Licht aus \(lightsOut)" }
        // Led by the score, the alarm comes last (without a score it is the detail already).
        if !leadsWithAlarm, entry.score != nil { return alarm }
        if let label = entry.lastNight?.label { return label }
        if let minutes = entry.lastNight?.asleepMinutes { return "Geschlafen " + SerenaFormat.duration(minutes) }
        return SerenaWidgetCopy.short
    }
}

struct SerenaWidgetGauge: View {
    let score: Int

    var body: some View {
        Gauge(value: Double(score), in: 0...100) {
            Image(systemName: "moon.zzz.fill")
        } currentValueLabel: {
            Text("\(score)")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityLabel("Schlafwert \(score)")
    }
}

struct SerenaWidgetEmptyCircle: View {
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "moon.zzz")
                .font(.title3)
        }
        .accessibilityLabel("Noch kein Schlafwert")
    }
}

// MARK: - Look

/// The widgets' empty texts: the handoff's sentence where there is room, a short variant on the Lock Screen.
enum SerenaWidgetCopy {
    /// "Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt."
    static let empty = BuddyCopy.empty
    static let short = "Noch keine Aufzeichnung"
}

/// The widgets' colours for dark and light mode: copies of the handoff tokens (DATA/design_tokens.json), the same
/// values as `Palette` in Shared/Theme/SerenaTheme.swift, which the widget extension doesn't compile. Solid
/// colours only: no gradient, no stars, no Buddy.
struct SerenaWidgetInk {
    /// textPrimary.
    let primary: Color
    /// textSecondary.
    let soft: Color
    /// accent (accent_text): icons and an excellent score.
    let accent: Color
    /// divider: the ring's track.
    let track: Color
    /// surface: the widget background.
    let surface: Color
    let isDark: Bool

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        isDark = dark
        primary = Color(serenaWidgetHex: dark ? 0xF5F7FC : 0x17213B)
        soft = Color(serenaWidgetHex: dark ? 0xB8C2D6 : 0x526078)
        accent = Color(serenaWidgetHex: dark ? 0xBEB5FF : 0x4D46A6)
        track = Color(serenaWidgetHex: dark ? 0x3C4860 : 0xD8DDE5)
        surface = Color(serenaWidgetHex: dark ? 0x1B2438 : 0xFFFFFF)
    }

    /// The colour of a score, by Core's label cut-offs (as `Palette.score`: accent, successText, warningText).
    func score(_ score: Int) -> Color {
        switch ScoreLabel(score: score) {
        case .excellent: accent
        case .good: Color(serenaWidgetHex: isDark ? 0x8DDAB0 : 0x17653F)
        case .fair, .poor: Color(serenaWidgetHex: isDark ? 0xF1CD79 : 0x825500)
        }
    }
}

extension Color {
    /// 0xRRGGBB in sRGB.
    init(serenaWidgetHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

/// The widget background: the solid surface token, light or dark.
struct SerenaWidgetBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SerenaWidgetInk(scheme).surface
            .accessibilityHidden(true)
    }
}
