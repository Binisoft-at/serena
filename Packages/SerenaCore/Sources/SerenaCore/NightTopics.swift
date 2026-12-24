import Foundation

/// One topic of a night on Heute's „Deine Nacht“ card: a tile (times, sleep, wake-ups, falling asleep,
/// stages) or a row (sleep debt, how you felt, what you noted).
public struct NightTopic: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case sleepTimes
        case asleep
        case wakeUps
        case latency
        case stages
        case debt
        case feeling
        case tags

        /// Shown as a tile in the card's grid; the others are rows below it.
        public var isTile: Bool {
            switch self {
            case .sleepTimes, .asleep, .wakeUps, .latency, .stages: true
            case .debt, .feeling, .tags: false
            }
        }
    }

    public var kind: Kind
    public var title: String
    /// SF Symbol name.
    public var symbol: String
    public var value: String
    /// A second, smaller line ("Im Bett 22:58–06:55", "Bedarf 8 h").
    public var detail: String?
    /// False when the night's source couldn't measure it: the value reads „nicht gemessen“, never 0.
    public var isMeasured: Bool

    public var id: String { kind.rawValue }

    public init(kind: Kind, title: String, symbol: String, value: String, detail: String? = nil,
                isMeasured: Bool = true) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.value = value
        self.detail = detail
        self.isMeasured = isMeasured
    }

    /// VoiceOver: "Wachphasen: 3 · 14 min wach" plus the detail.
    public var accessibilityText: String {
        ["\(title): \(value)", detail].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The topics of one night for Heute's „Deine Nacht“ card (only in `HomeScoreStyle.full`, so never in the
/// evening or at night).
public enum NightTopics {
    public static let title = "Deine Nacht"
    public static let subtitle = "Zeiten, Wachphasen und Schlafphasen"
    /// The button that opens the morning check-in when the night isn't rated yet.
    public static let checkInTitle = "Wie hast du geschlafen?"
    /// The sleep debt shows from this many minutes on (below it is no debt worth a row).
    public static let minimumDebtMinutes: Double = 15

    /// The topics of `night` in a fixed order: sleep times, asleep, wake-ups, falling asleep, stages, sleep
    /// debt, feeling, tags.
    /// - Without metrics there are no measured topics; how you felt and what you noted still show.
    /// - Falling asleep is left out when Serena doesn't know it; wake-ups and stages read „nicht gemessen“
    ///   when the source couldn't record them (`NightMetrics.interruptionsMeasured`, `hasStages`), and a
    ///   total typed in as awake minutes shows without a count (`awakeningsMeasured`).
    /// - The sleep debt (after this night) shows only from `minimumDebtMinutes` on, in a neutral row.
    /// - `.hidden` style gives no topics at all.
    public static func make(_ night: NightAnalysis, log: NightLog?, style: HomeScoreStyle, clock: DayClock) -> [NightTopic] {
        guard style == .full else { return [] }
        var topics: [NightTopic] = []
        if let m = night.metrics {
            topics.append(sleepTimes(m, clock: clock))
            topics.append(asleep(m, night: night))
            topics.append(wakeUps(m))
            if let latency = m.latencyMinutes, latency.isFinite {
                topics.append(NightTopic(kind: .latency, title: "Eingeschlafen nach", symbol: "moon.zzz",
                                         value: SerenaFormat.duration(latency)))
            }
            topics.append(stages(m))
        }
        if let debt = night.debt, debt.hasData, debt.minutes >= minimumDebtMinutes {
            // Neutral, never alarming: a calendar, the same row as the plan card had.
            topics.append(NightTopic(kind: .debt, title: "Schlafschuld (\(SleepDebt.windowNights) Nächte)",
                                     symbol: "calendar", value: SerenaFormat.duration(debt.minutes)))
        }
        if let feeling = feelingText(log) {
            topics.append(NightTopic(kind: .feeling, title: "Dein Gefühl", symbol: "face.smiling", value: feeling))
        }
        let tags = (log?.tags ?? []).filter { !$0.isEmpty }
        if !tags.isEmpty {
            topics.append(NightTopic(kind: .tags, title: "Notiert", symbol: "tag",
                                     value: tags.map(NightTag.title(of:)).joined(separator: " · ")))
        }
        return topics
    }

    /// The check-in button shows in `.full` style, for today's night, while the night has no quality rating.
    public static func offersCheckIn(log: NightLog?, wakeDay: String, today: String, style: HomeScoreStyle) -> Bool {
        style == .full && wakeDay == today && log?.qualityValue == nil
    }

    /// "Schlafqualität 4 von 5 · Energie 3 von 5"; nil without either.
    public static func feelingText(_ log: NightLog?) -> String? {
        guard let log else { return nil }
        var parts: [String] = []
        if let quality = log.qualityValue { parts.append("Schlafqualität \(quality) von 5") }
        if let energy = log.energy, energy > 0 { parts.append("Energie \(min(5, energy)) von 5") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Topics

    /// "23:12–06:49", with "Im Bett 22:58–06:55" when time in bed reaches beyond the sleep.
    static func sleepTimes(_ m: NightMetrics, clock: DayClock) -> NightTopic {
        func span(_ a: Date, _ b: Date) -> String {
            "\(SerenaFormat.clock(a, clock: clock))–\(SerenaFormat.clock(b, clock: clock))"
        }
        let inBed = m.inBedStart < m.sleepOnset.addingTimeInterval(-59) || m.inBedEnd > m.finalWake.addingTimeInterval(59)
        return NightTopic(kind: .sleepTimes, title: "Schlafenszeit", symbol: "bed.double",
                          value: span(m.sleepOnset, m.finalWake),
                          detail: inBed ? "Im Bett \(span(m.inBedStart, m.inBedEnd))" : nil)
    }

    /// "7 h 20 min" with "Bedarf 8 h" (the need the night was judged against).
    static func asleep(_ m: NightMetrics, night: NightAnalysis) -> NightTopic {
        let need = night.need.map { Double($0.totalMinutes) } ?? night.score?.needMinutes
        return NightTopic(kind: .asleep, title: "Geschlafen", symbol: "clock",
                          value: SerenaFormat.duration(m.asleepMinutes),
                          detail: need.flatMap { $0 > 0 ? "Bedarf \(SerenaFormat.duration($0))" : nil })
    }

    /// "3 · 14 min wach", „Keine“, "14 min wach" (count unknown) or „nicht gemessen“.
    static func wakeUps(_ m: NightMetrics) -> NightTopic {
        let title = "Wachphasen"
        let symbol = "waveform.path"
        guard m.interruptionsMeasured else {
            return NightTopic(kind: .wakeUps, title: title, symbol: symbol, value: "nicht gemessen", isMeasured: false)
        }
        let awake = SerenaFormat.duration(m.wasoMinutes)
        guard m.awakeningsMeasured else {
            return NightTopic(kind: .wakeUps, title: title, symbol: symbol, value: "\(awake) wach")
        }
        guard m.awakenings > 0 else {
            // Brief arousals (under `NightMetrics.awakeningMinutes`) aren't wake-ups, but their time is named.
            let detail = m.wasoMinutes.rounded() >= 1 ? "insgesamt \(awake) wach" : nil
            return NightTopic(kind: .wakeUps, title: title, symbol: symbol, value: "Keine", detail: detail)
        }
        return NightTopic(kind: .wakeUps, title: title, symbol: symbol, value: "\(m.awakenings) · \(awake) wach")
    }

    /// "1 h 12 min · 1 h 40 min" with "16 % · 22 %", or „nicht gemessen“ without stages.
    static func stages(_ m: NightMetrics) -> NightTopic {
        let title = "Tief- & REM-Schlaf"
        let symbol = "water.waves"
        guard m.hasStages, let deep = m.share(of: .deep), let rem = m.share(of: .rem) else {
            return NightTopic(kind: .stages, title: title, symbol: symbol, value: "nicht gemessen", isMeasured: false)
        }
        return NightTopic(kind: .stages, title: title, symbol: symbol,
                          value: "\(SerenaFormat.duration(m.deepMinutes)) · \(SerenaFormat.duration(m.remMinutes))",
                          detail: "\(SerenaFormat.percent(deep)) · \(SerenaFormat.percent(rem))")
    }
}
