import SwiftUI
import BinisoftKit
import SerenaCore

// Small helpers shared by the Nächte screens: German dates, numbers, typical ranges and the selected
// night. Everything here is prefixed "Sleep" so it can't clash with the other areas.

/// German dates for the Nächte screens (de_AT): "So., 22. Nov.", "Sonntag, 22. November", "Heute".
enum SleepDates {
    private static let cache = SleepFormatterCache()

    /// Noon of a wake day (a safe anchor for formatting and charts).
    static func date(_ day: String, clock: DayClock) -> Date? {
        clock.date(day: day, minutes: 12 * 60)
    }

    static func string(_ date: Date, format: String, clock: DayClock) -> String {
        cache.formatter(format, timeZone: clock.timeZone).string(from: date)
    }

    static func text(_ day: String, format: String, clock: DayClock) -> String {
        guard let date = date(day, clock: clock) else { return day }
        return string(date, format: format, clock: clock)
    }

    /// "So., 22. Nov."
    static func short(_ day: String, clock: DayClock) -> String {
        text(day, format: "EEE, d. MMM", clock: clock)
    }

    /// "Sonntag, 22. November" (with the year for nights longer ago than about ten months).
    static func long(_ day: String, clock: DayClock) -> String {
        let today = clock.day(Date())
        return text(day, format: clock.daysBetween(day, today) > 300 ? "EEEE, d. MMMM yyyy" : "EEEE, d. MMMM", clock: clock)
    }

    /// "Heute", "Gestern" or "Sonntag, 22. November".
    static func relative(_ day: String, clock: DayClock) -> String {
        let today = clock.day(Date())
        if day == today { return "Heute" }
        if day == clock.day(today, adding: -1) { return "Gestern" }
        return long(day, clock: clock)
    }

    /// "So"
    static func weekday(_ day: String, clock: DayClock) -> String {
        text(day, format: "EEEEEE", clock: clock)
    }

    /// "22"
    static func dayNumber(_ day: String, clock: DayClock) -> String {
        text(day, format: "d", clock: clock)
    }
}

/// DateFormatters are costly to make; the Nächte screens format many dates per frame.
private final class SleepFormatterCache: @unchecked Sendable {
    private var formatters: [String: DateFormatter] = [:]
    private let lock = NSLock()

    func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        lock.lock()
        defer { lock.unlock() }
        let key = format + "|" + timeZone.identifier
        if let cached = formatters[key] { return cached }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        formatters[key] = formatter
        return formatter
    }
}

/// Numbers and short phrases in German.
enum SleepText {
    /// One decimal with a decimal comma: 58.13 → "58,1" (SerenaFormat already writes the comma).
    static func decimal(_ value: Double) -> String {
        SerenaFormat.oneDecimal(value)
    }

    /// "1 Nacht", "5 Nächte".
    static func nights(_ count: Int) -> String {
        count == 1 ? "1 Nacht" : "\(count) Nächte"
    }

    /// "Typisch 7 h 5 min – 7 h 50 min" for a minutes range.
    static func typicalDuration(_ range: ClosedRange<Double>) -> String {
        "Typisch \(SerenaFormat.duration(range.lowerBound)) – \(SerenaFormat.duration(range.upperBound))"
    }

    /// "18–24 %" for a share range (0…1).
    static func percentRange(_ range: ClosedRange<Double>) -> String {
        "\(Int((range.lowerBound * 100).rounded()))–\(Int((range.upperBound * 100).rounded())) %"
    }

    /// Clock time of a date: "22:54".
    static func clock(_ date: Date, clock: DayClock) -> String {
        SerenaFormat.clock(date, clock: clock)
    }
}

/// Where a value sits against a typical range.
enum SleepRangePosition {
    case below, within, above

    init?(_ value: Double, in range: ClosedRange<Double>?) {
        guard let range else { return nil }
        if value < range.lowerBound {
            self = .below
        } else if value > range.upperBound {
            self = .above
        } else {
            self = .within
        }
    }

    var symbol: String {
        switch self {
        case .below: "arrow.down"
        case .within: "equal"
        case .above: "arrow.up"
        }
    }

    var text: String {
        switch self {
        case .below: "Unter deinem typischen Bereich"
        case .within: "In deinem typischen Bereich"
        case .above: "Über deinem typischen Bereich"
        }
    }
}

/// A night's stage segments for the charts: Apple Health's hypnogram, or one asleep block for a
/// night from the diary.
enum SleepSegments {
    static func of(_ night: NightAnalysis) -> [StageSegment] {
        if let segments = night.night?.segments, !segments.isEmpty {
            return segments.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        }
        guard let m = night.metrics, m.finalWake > m.sleepOnset else { return [] }
        var result: [StageSegment] = []
        if m.sleepOnset > m.inBedStart {
            result.append(StageSegment(start: m.inBedStart, end: m.sleepOnset, stage: .inBed))
        }
        result.append(StageSegment(start: m.sleepOnset, end: m.finalWake, stage: .asleep))
        return result
    }

    /// Share of awake time between falling asleep and the final wake-up (0…1); nil when the source
    /// recorded no wake-ups at all (one unbroken block: "Wachphasen nicht gemessen", not "none").
    static func awakeShare(_ m: NightMetrics) -> Double? {
        guard m.interruptionsMeasured else { return nil }
        let total = m.asleepMinutes + m.wasoMinutes
        guard total > 0 else { return nil }
        return m.wasoMinutes / total
    }
}

/// A diary night in several parts ("In 2 Teilen · dazwischen 25 min wach").
enum SleepNightParts {
    /// The text for a night with two or more parts (the breaks between them count as awake); nil otherwise.
    static func text(_ log: NightLog) -> String? {
        let parts = log.parts.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        guard parts.count > 1 else { return nil }
        let breaks = zip(parts, parts.dropFirst()).map { max(0, $1.start.timeIntervalSince($0.end)) }.reduce(0, +)
        let minutes = (breaks / 60).rounded()
        let count = "In \(parts.count) Teilen"
        guard minutes >= 1 else { return count }
        return "\(count) · dazwischen \(SerenaFormat.duration(minutes)) wach"
    }
}

extension SleepScore.Factor {
    /// SF Symbol of a Sleep Score part (the coach card).
    var sleepSymbol: String {
        switch self {
        case .duration: "clock"
        case .continuity: "waveform.path"
        case .timing: "calendar.badge.clock"
        case .depth: "water.waves"
        case .latency: "moon.zzz"
        }
    }
}

extension View {
    /// The Nächte screens' solid background (no gradients outside the Buddy tile).
    func sleepBackground() -> some View {
        background {
            Palette.background.ignoresSafeArea()
        }
    }
}

extension AnalysisStore {
    /// Up to `limit` analysed nights before `day`, newest first (for typical ranges).
    func sleepNights(before day: String, limit: Int = 30) -> [NightAnalysis] {
        guard let analysis else { return [] }
        return analysis.days.filter { $0 < day }.prefix(limit).compactMap { analysis.nights[$0] }
    }

    /// The middle half of a value over the 30 nights before `day`; nil with fewer than five nights.
    func sleepTypical(before day: String, _ value: (NightAnalysis) -> Double?) -> ClosedRange<Double>? {
        TypicalRange.of(sleepNights(before: day).compactMap(value), minimum: NightRatings.typicalMinimum)
    }

    /// Every analysed night as an outcome (history, records).
    var sleepOutcomes: [DayOutcome] {
        guard let analysis else { return [] }
        return SleepInsights.outcomes(analysis, logs: Array(logs.values), clock: clock)
    }
}

extension AppModel {
    /// The part of the day on the Nächte tab (`BuddyPhase`, the same rule as the Heute card): the coach
    /// card shows only in the morning and the daytime, never in the evening or at night.
    var sleepPhase: BuddyPhase { sleepPhase(at: now) }

    /// The part of the day at `date` (a view that re-renders each minute passes its timeline's date).
    func sleepPhase(at date: Date) -> BuddyPhase {
        let bedtime = analysis.tonight?.bedtime
        // The night in progress by the night button's rule (started in the last 18 hours), so an old night
        // that was never ended doesn't keep the tab in the night.
        let openSince = NightFlow.openNight(at: date, nights: Array(analysis.logs.values))?.inBedAt
        return BuddyPhase.phase(now: date, openNightSince: openSince, windDownAt: bedtime?.windDownAt,
                                lightsOutAt: bedtime?.lightsOut, wokeAt: analysis.latest?.metrics?.finalWake,
                                clock: analysis.clock)
    }

    /// The night the Nächte tab shows: the chosen wake day while it has a night, else the latest.
    var sleepSelectedDay: String? {
        if let day = sleepDay, analysis.night(day) != nil { return day }
        return analysis.latest?.wakeDay
    }

    /// Moves the Nächte tab to a night (nil for the latest one).
    func showSleep(day: String?) {
        if let day, day != analysis.latest?.wakeDay {
            sleepDay = day
        } else {
            sleepDay = nil
        }
    }
}

extension SerenaStore {
    /// Moves a diary night to the trash and offers Undo. Returns false when there was nothing to delete.
    @discardableResult
    func trashDiaryNight(wakeDay: String, toasts: ToastCenter) -> Bool {
        let records = nights().filter { $0.wakeDay == wakeDay }
        guard !records.isEmpty else { return false }
        trash(records)
        let store = self
        toasts.show("Nacht gelöscht", symbol: "trash") {
            store.restore(records)
        }
        return true
    }
}

/// A small legend dot with a word ("● Tiefschlaf").
struct SleepLegendItem: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
        }
        .font(.caption)
        .foregroundStyle(Palette.textSecondary)
    }
}

/// The legend under a hypnogram.
struct SleepStageLegend: View {
    var hasStages = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // In a row; under each other at the accessibility sizes, where four would not fit.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if hasStages {
                ForEach([SleepStage.awake, .rem, .core, .deep], id: \.self) { stage in
                    SleepLegendItem(title: stage.title, color: Palette.stage(stage))
                }
            } else {
                SleepLegendItem(title: SleepStage.awake.title, color: Palette.stage(.awake))
                SleepLegendItem(title: SleepStage.asleep.title, color: Palette.stage(.asleep))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A tappable card row: symbol, title, value and a chevron.
struct SleepLinkRow: View {
    let title: String
    let symbol: String
    var value: String?
    var tint: Color = Palette.accent

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .serenaCard(padding: 16)
    }
}

/// The night story as text: mood symbol, headline and body (from SerenaCore `NightStory`).
struct SleepStoryText: View {
    let story: NightStory
    /// The sleep debt and tonight's lights-out (`NightStory.tonightHint`): only in the morning and the daytime
    /// (`BuddyPhase.showsSleepDebt`), never in the evening or at night.
    var showsTonightHint = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(story.headline)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: story.mood.symbol)
                    .foregroundStyle(story.mood.color)
            }
            Text(story.body)
                .font(.subheadline)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if showsTonightHint, let hint = story.tonightHint {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
