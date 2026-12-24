import SwiftUI
import WidgetKit
import SerenaCore

/// Watch complications and Smart Stack widgets: the next alarm and Serena's Schlafwert of last night, from the
/// brief the watch app writes into the shared App Group (the iPhone's brief with the watch's own score where it is
/// better, tonight's alarm from the watch's settings; slimmed by `SerenaBrief.forWidgets`). What shows at a moment
/// is Core's `BriefFace`, the table the watch's home follows too: a number only for this morning's night, never
/// from the evening start (DESIGN.md: nothing before sleep), "Wird ausgewertet …" until the night is there, an
/// older night only with its day.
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
    /// What shows at `date` (Core's table); the gallery's sample shows its night.
    let face: BriefFace

    init(date: Date, brief: SerenaBrief?, isSample: Bool = false, relevance: TimelineEntryRelevance? = nil) {
        self.date = date
        self.brief = brief
        self.isSample = isSample
        self.relevance = relevance
        if isSample, let night = brief?.lastNight {
            face = .score(night)
        } else {
            face = brief?.face(at: date, clock: .current) ?? .empty
        }
    }

    var clock: DayClock { .current }

    /// Tonight's alarm while it is still ahead (the "Wecker" complication shows it whatever the face).
    var alarmAt: Date? {
        guard let tonight = brief?.tonight, tonight.alarmOn, let wakeAt = tonight.wakeAt, wakeAt > date else { return nil }
        return wakeAt
    }

    var alarmText: String? { alarmAt.map { SerenaFormat.clock($0, clock: clock) } }

    /// "Wecker 06:30" or "Kein Wecker".
    var alarmLine: String { alarmText.map { "Wecker \($0)" } ?? WatchComplicationCopy.noAlarm }

    /// The number: only on `.score`, this morning's night.
    var score: Int? { face.score }

    /// How long after waking the "Wecker" complication leads with the score rather than the next alarm (the same
    /// span as the Smart Stack's raised relevance).
    static let morningScoreSpan: TimeInterval = 3 * 3600

    /// This morning's number in the first hours after waking: the "Wecker" complication's circular, inline and
    /// corner faces show it then, because after the stop the next alarm is a day away.
    var morningScore: Int? {
        guard let score, let wake = face.lastNight?.wakeTime, date >= wake,
              date.timeIntervalSince(wake) < Self.morningScoreSpan else { return nil }
        return score
    }

    /// The number's word ("Gut").
    var word: String? {
        guard let night = face.lastNight else { return nil }
        return night.label ?? night.score.map { ScoreLabel(score: $0).title }
    }

    /// "Schlafwert 82 · Gut".
    var scoreLine: String? {
        guard let score else { return nil }
        return word.map { "\(WatchComplicationCopy.title) \(score) · \($0)" } ?? "\(WatchComplicationCopy.title) \(score)"
    }

    /// "7 h 12 min geschlafen" with the number.
    var asleepLine: String? {
        face.lastNight.map { SerenaFormat.duration($0.asleepMinutes) + " geschlafen" }
    }

    /// The evening's lights-out ("Licht aus 22:30") or the night's "Gute Nacht" – the faces without a number.
    var tonightLine: String? {
        switch face {
        case .evening(let lightsOutAt, _):
            guard let lightsOutAt else { return WatchComplicationCopy.tonight }
            return WatchComplicationCopy.lightsOut(SerenaFormat.clock(lightsOutAt, clock: clock))
        case .night(_, _):
            return WatchComplicationCopy.goodNight
        case .score(_), .pending, .missing(_), .empty:
            return nil
        }
    }

    /// "Zuletzt 78 · Mo." on `.missing` with an older night.
    var previousLine: String? {
        guard case .missing(let previous) = face, let previous else { return nil }
        return WatchComplicationCopy.previous(previous, now: date, clock: clock)
    }

    /// "Im Bett seit 22:41" while a night is open.
    var inBedLine: String? {
        guard case .night(_, let inBedSince) = face, let inBedSince else { return nil }
        return "Im Bett seit \(SerenaFormat.clock(inBedSince, clock: clock))"
    }

    /// The short word of a face without a number (corner labels, inline, the alarm-led summary).
    var faceWord: String {
        if let scoreLine { return scoreLine }
        if let tonightLine { return tonightLine }
        switch face {
        case .pending: return WatchComplicationCopy.pending
        case .missing(_): return WatchComplicationCopy.missing
        case .empty: return WatchComplicationCopy.noScoreYet
        case .score(_), .evening(_, _), .night(_, _): return WatchComplicationCopy.title
        }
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

    /// One entry now and one at every moment the face changes in the next 24 hours (Core's `faceChanges`), plus
    /// the alarm leaving the face once it has rung and lights-out. Reloaded at the face's next change, when the
    /// brief may say more; the app reloads on every publish anyway, so there is no extra reload while "Wird
    /// ausgewertet …" shows (the extension can't read Health itself).
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchComplicationEntry>) -> Void) {
        let now = Date()
        let clock = DayClock.current
        let brief = WidgetBridge.read()
        let changes = brief?.faceChanges(after: now, clock: clock) ?? []
        let entries = ([now] + Self.moments(brief, changes: changes, after: now)).map { moment in
            var entry = WatchComplicationEntry(date: moment, brief: brief)
            entry.relevance = Self.relevance(entry)
            return entry
        }
        let reload = changes.first ?? now.addingTimeInterval(Self.quietReload)
        completion(Timeline(entries: entries, policy: .after(reload)))
    }

    /// Without a change of the face in the next 24 hours, the timeline is rebuilt after this long.
    static let quietReload: TimeInterval = 6 * 3600

    /// The face's changes, the alarm (+ 60 s), lights-out (+ 60 s) and the end of the morning's score lead
    /// (`morningScoreSpan`, + 60 s) within 24 hours after `now`, sorted and at least `BriefFace.minimumSpacing`
    /// apart (from `now` too; a moment that comes sooner is taken that much later).
    static func moments(_ brief: SerenaBrief?, changes: [Date], after now: Date) -> [Date] {
        let end = now.addingTimeInterval(86_400)
        var candidates = changes
        let scoreLeadEnds = brief?.lastNight?.wakeTime?.addingTimeInterval(WatchComplicationEntry.morningScoreSpan)
        for moment in [brief?.tonight?.wakeAt, brief?.tonight?.lightsOutAt, scoreLeadEnds].compactMap({ $0 })
        where moment > now {
            candidates.append(moment.addingTimeInterval(BriefFace.changeDelay))
        }
        var result: [Date] = []
        var last = now
        for moment in candidates.sorted() where moment > last && moment <= end {
            let at = max(moment, last.addingTimeInterval(BriefFace.minimumSpacing))
            guard at <= end else { break }
            result.append(at)
            last = at
        }
        return result
    }

    /// Higher in the Smart Stack in the first hours after waking with the score, around the alarm, while the
    /// night is on its way, and in the evening.
    static func relevance(_ entry: WatchComplicationEntry) -> TimelineEntryRelevance {
        let moment = entry.date
        let span = WatchComplicationEntry.morningScoreSpan
        if case .score(let night) = entry.face, let wake = night.wakeTime, moment >= wake,
           moment.timeIntervalSince(wake) < span {
            return TimelineEntryRelevance(score: 90, duration: wake.addingTimeInterval(span).timeIntervalSince(moment))
        }
        if let wakeAt = entry.brief?.tonight?.wakeAt, abs(wakeAt.timeIntervalSince(moment)) < 45 * 60 {
            return TimelineEntryRelevance(score: 80, duration: 45 * 60)
        }
        switch entry.face {
        case .pending:
            return TimelineEntryRelevance(score: 70)
        case .evening(_, _):
            return TimelineEntryRelevance(score: 60)
        case .score(_), .missing(_), .night(_, _), .empty:
            return TimelineEntryRelevance(score: entry.brief?.tonight == nil ? 5 : 10)
        }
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

/// "Wecker": the next alarm (circular, rectangular, inline, corner); in the first hours after waking and without
/// an alarm, this morning's Schlafwert (the rectangular face shows both).
struct WatchAlarmComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.watch.alarm", provider: WatchComplicationProvider()) { entry in
            WatchAlarmComplicationView(entry: entry)
                .containerBackground(for: .widget) { WatchComplicationColor.surface }
        }
        .configurationDisplayName("Wecker")
        .description("Dein nächster Wecker und am Morgen der Schlafwert der letzten Nacht.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

/// "Schlafwert": Serena's score of last night as a gauge, in the morning and the day.
struct WatchScoreComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.brief", provider: WatchComplicationProvider()) { entry in
            WatchScoreComplicationView(entry: entry)
                .containerBackground(for: .widget) { WatchComplicationColor.surface }
        }
        .configurationDisplayName("Schlafwert")
        .description("Serenas Schlafwert der letzten Nacht – am Morgen, sobald die Nacht ausgewertet ist.")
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
        if let score = entry.morningScore {
            WatchScoreGauge(score: score, word: entry.word)
        } else if let time = entry.alarmText {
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
            WatchScoreGauge(score: score, word: entry.word)
        } else {
            WatchComplicationSymbol(symbol: "moon.zzz", spoken: WatchComplicationCopy.noAlarm)
        }
    }

    @ViewBuilder
    private var inline: some View {
        if let score = entry.morningScore {
            Label("\(WatchComplicationCopy.title) \(score)", systemImage: "moon.zzz")
                .privacySensitive()
        } else if let time = entry.alarmText {
            Label("Wecker \(time)", systemImage: "alarm")
        } else if let score = entry.score {
            Label("\(WatchComplicationCopy.title) \(score)", systemImage: "moon.zzz")
                .privacySensitive()
        } else {
            Label(WatchComplicationCopy.noAlarm, systemImage: "moon.zzz")
        }
    }

    @ViewBuilder
    private var corner: some View {
        if let score = entry.morningScore {
            scoreCorner(score)
        } else if let time = entry.alarmText {
            Image(systemName: "alarm.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Text("Wecker \(time)")
                }
                .accessibilityLabel("Wecker \(time)")
        } else if let score = entry.score {
            scoreCorner(score)
        } else {
            Image(systemName: "moon.zzz.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Text(WatchComplicationCopy.noAlarm)
                }
        }
    }

    private func scoreCorner(_ score: Int) -> some View {
        Image(systemName: "moon.zzz.fill")
            .font(.title3)
            .widgetAccentable()
            .widgetLabel {
                Text("\(WatchComplicationCopy.title) \(score)")
                    .privacySensitive()
            }
            .accessibilityLabel(entry.scoreLine ?? "\(WatchComplicationCopy.title) \(score)")
    }
}

struct WatchScoreComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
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
            WatchComplicationSummary(entry: entry, leadsWithAlarm: false)
        }
    }

    @ViewBuilder
    private var circular: some View {
        switch entry.face {
        case .score(_):
            if let score = entry.score {
                WatchScoreGauge(score: score, word: entry.word)
            }
        case .pending:
            ZStack {
                AccessoryWidgetBackground()
                Text("–")
                    .font(.title2.weight(.semibold))
                    .widgetAccentable()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WatchComplicationCopy.pending)
        case .missing(_):
            WatchComplicationSymbol(symbol: "moon.zzz", spoken: WatchComplicationCopy.missing)
        case .evening(_, _), .night(_, _):
            WatchComplicationSymbol(symbol: "moon.zzz.fill", spoken: entry.tonightLine ?? WatchComplicationCopy.tonight)
        case .empty:
            WatchComplicationSymbol(symbol: "moon.zzz", spoken: WatchComplicationCopy.noScoreYet)
        }
    }

    @ViewBuilder
    private var inline: some View {
        if let score = entry.score {
            ViewThatFits {
                Label(entry.scoreLine ?? "\(WatchComplicationCopy.title) \(score)", systemImage: "moon.zzz")
                Label("\(WatchComplicationCopy.title) \(score)", systemImage: "moon.zzz")
            }
            .privacySensitive()
        } else {
            Label(entry.faceWord, systemImage: "moon.zzz")
        }
    }

    @ViewBuilder
    private var corner: some View {
        if let score = entry.score {
            Text("\(score)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .privacySensitive()
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: Double(score), in: 0...100) {
                        Text(WatchComplicationCopy.title)
                    }
                    .tint(WatchComplicationColor.gauge(score, dimmed: isLuminanceReduced))
                    .privacySensitive()
                }
                .accessibilityLabel(entry.scoreLine ?? "\(WatchComplicationCopy.title) \(score)")
        } else {
            Image(systemName: "moon.zzz.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Text(cornerLabel)
                }
                .accessibilityLabel(cornerLabel)
        }
    }

    /// "Schlafwert folgt", "Kein Schlafwert", "Licht aus 22:30", "Gute Nacht"; "Schlafwert" with no night yet.
    private var cornerLabel: String {
        if case .empty = entry.face { return WatchComplicationCopy.title }
        return entry.faceWord
    }
}

/// The rectangular complication / Smart Stack widget, three short rows. Led by the score: "Schlafwert" / "82 Gut" /
/// "7 h 12 min geschlafen", or "Wird ausgewertet …", "Kein Schlafwert", tonight's lights-out. Led by the alarm:
/// "Wecker 06:30" / "Schlafwert 82 · Gut" / the time asleep.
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
            middle
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive(footerIsSensitive)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if leadsWithAlarm { return entry.alarmLine }
        switch entry.face {
        case .evening(_, _), .night(_, _): return WatchComplicationCopy.tonight
        case .score(_), .pending, .missing(_), .empty: return WatchComplicationCopy.title
        }
    }

    @ViewBuilder
    private var middle: some View {
        if !leadsWithAlarm, let score = entry.score {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(score)")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .privacySensitive()
                if let word = entry.word {
                    Text(word)
                        .font(.footnote)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        } else {
            Text(detail)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive(entry.score != nil)
        }
    }

    /// The middle row without the big number.
    private var detail: String {
        if leadsWithAlarm { return entry.faceWord }
        switch entry.face {
        case .pending: return WatchComplicationCopy.evaluating
        case .missing(_): return WatchComplicationCopy.missing
        case .evening(_, _), .night(_, _): return entry.tonightLine ?? WatchComplicationCopy.goodNight
        case .score(_), .empty: return WatchComplicationCopy.none
        }
    }

    /// The last row: the sample's mark, the time asleep, an older night with its day, the open night, the alarm.
    private var footer: String? {
        if entry.isSample { return "Beispiel" }
        if let asleep = entry.asleepLine { return asleep }
        if let previous = entry.previousLine { return previous }
        if let inBed = entry.inBedLine, entry.alarmText == nil || leadsWithAlarm { return inBed }
        return leadsWithAlarm ? nil : entry.alarmLine
    }

    private var footerIsSensitive: Bool {
        !entry.isSample && (entry.asleepLine != nil || entry.previousLine != nil)
    }
}

/// This morning's score in a circular gauge, white and dimmer while the face is dimmed (Always On).
struct WatchScoreGauge: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let score: Int
    var word: String?

    var body: some View {
        Gauge(value: Double(score), in: 0...100) {
            Image(systemName: "moon.zzz.fill")
        } currentValueLabel: {
            Text("\(score)")
        }
        .gaugeStyle(.accessoryCircular)
        .tint(WatchComplicationColor.gauge(score, dimmed: isLuminanceReduced))
        .widgetAccentable()
        .privacySensitive()
        .accessibilityLabel(word.map { "\(WatchComplicationCopy.title) \(score), \($0)" } ?? "\(WatchComplicationCopy.title) \(score)")
    }
}

/// A moon without a number: no night yet, no measurement, the evening and the night.
struct WatchComplicationSymbol: View {
    let symbol: String
    let spoken: String

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: symbol)
                .font(.title3)
                .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

// MARK: - Look

/// The complications' texts (German, calm). `none` is the short variant of the handoff's "Hier erscheint deine
/// Nacht, sobald eine Aufzeichnung vorliegt." (the full sentence doesn't fit any watch family).
enum WatchComplicationCopy {
    /// Serena's number, named so it isn't taken for the system's sleep score.
    static let title = "Schlafwert"
    static let pending = "Schlafwert folgt"
    static let evaluating = "Wird ausgewertet …"
    /// Neutral on purpose: the extension can't tell "no night" from "a night the watch has but can't score yet".
    static let missing = "Kein Schlafwert"
    static let tonight = "Heute Nacht"
    static let goodNight = "Gute Nacht"
    static let noAlarm = "Kein Wecker"
    static let noScoreYet = "Noch kein Schlafwert"
    static let none = "Noch keine Aufzeichnung"

    /// "Licht aus 22:30".
    static func lightsOut(_ time: String) -> String { "Licht aus \(time)" }

    /// "Zuletzt 78 · Mo." (within the week, so the weekday is enough), "Zuletzt 78 · Gestern".
    static func previous(_ night: SerenaBrief.LastNight, now: Date, clock: DayClock) -> String {
        let yesterday = clock.day(clock.day(now), adding: -1)
        let weekday = clock.weekday(night.wakeDay)
        let day = night.wakeDay == yesterday
            ? "Gestern"
            : ScheduleDay.shortNames[max(0, min(6, weekday - 1))] + "."
        guard let score = night.score else { return "Zuletzt \(day)" }
        return "Zuletzt \(score) · \(day)"
    }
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

    /// A score gauge's tint: the score colour, white and dimmer while the face is dimmed (Always On).
    static func gauge(_ score: Int, dimmed: Bool) -> Color {
        dimmed ? Color.white.opacity(0.6) : self.score(score)
    }
}

extension Color {
    /// 0xRRGGBB in sRGB.
    init(watchComplicationHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
