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
            recoveryScore: 74, recoveryTitle: RecoveryLevel(score: 74).title,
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
                .containerBackground(for: .widget) { SerenaWidgetSky() }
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
                .containerBackground(for: .widget) { SerenaWidgetSky() }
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
                Image(systemName: "moon.stars.fill")
                    .font(.caption)
                    .foregroundStyle(ink.moon)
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
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            } else {
                Spacer(minLength: 0)
                Text("Öffne Serena – dann siehst du hier deine letzte Nacht.")
                    .font(.footnote)
                    .foregroundStyle(ink.primary)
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
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel("Geschlafen \(SerenaFormat.duration(lastNight.asleepMinutes))")
                } else {
                    Text("Öffne Serena – dann siehst du hier deine letzte Nacht.")
                        .font(.footnote)
                        .foregroundStyle(ink.primary)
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
                .foregroundStyle(ink.moon)
                .widgetAccentable()
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(.footnote)
                .foregroundStyle(ink.soft)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(.callout, design: .rounded).weight(.semibold))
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
                .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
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
                            .font(.system(.body, design: .rounded).weight(.semibold))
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
        if !leadsWithAlarm { return alarm }
        return entry.lastNight?.label ?? "Öffne Serena"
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

/// The widgets' colours for dark and light mode (the app's palette isn't part of the widget extension).
struct SerenaWidgetInk {
    let primary: Color
    let soft: Color
    let moon: Color
    let track: Color
    let isDark: Bool

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        isDark = dark
        primary = dark ? Color(serenaWidgetHex: 0xEEF2F8) : Color(serenaWidgetHex: 0x14202F)
        soft = dark ? Color(serenaWidgetHex: 0x9AA8BF) : Color(serenaWidgetHex: 0x5B6880)
        moon = dark ? Color(serenaWidgetHex: 0x8FD6C8) : Color(serenaWidgetHex: 0x2E9C8C)
        track = dark ? Color(serenaWidgetHex: 0x263754) : Color(serenaWidgetHex: 0xDDE3EC)
    }

    /// The colour of a score, by Core's label cut-offs.
    func score(_ score: Int) -> Color {
        switch ScoreLabel(score: score) {
        case .excellent: moon
        case .good: isDark ? Color(serenaWidgetHex: 0x6FD39A) : Color(serenaWidgetHex: 0x2F9E62)
        case .fair: isDark ? Color(serenaWidgetHex: 0xFFC56B) : Color(serenaWidgetHex: 0xD99A2B)
        case .poor: isDark ? Color(serenaWidgetHex: 0xFF9F6B) : Color(serenaWidgetHex: 0xE8793F)
        }
    }
}

extension Color {
    /// 0xRRGGBB.
    init(serenaWidgetHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The widget background: a calm night sky with a few stars (a soft dawn in light mode).
struct SerenaWidgetSky: View {
    @Environment(\.colorScheme) private var scheme

    /// Fixed star positions (fractions of the size) and sizes, so every render looks the same.
    private static let stars: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (0.12, 0.18, 1.6), (0.34, 0.09, 1.1), (0.58, 0.22, 1.4), (0.81, 0.12, 1.8), (0.92, 0.38, 1.0),
        (0.70, 0.46, 1.2), (0.22, 0.52, 1.0), (0.46, 0.66, 1.3), (0.88, 0.74, 1.1), (0.08, 0.84, 1.4),
    ]

    var body: some View {
        let isDark = scheme == .dark
        ZStack {
            LinearGradient(colors: isDark
                ? [Color(serenaWidgetHex: 0x0B1422), Color(serenaWidgetHex: 0x111C2E)]
                : [Color(serenaWidgetHex: 0xDCE6F2), Color(serenaWidgetHex: 0xF7F2EA)],
                startPoint: .top, endPoint: .bottom)
            if isDark {
                Canvas { context, size in
                    for star in Self.stars {
                        let rect = CGRect(x: star.x * size.width, y: star.y * size.height, width: star.size, height: star.size)
                        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.55)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
