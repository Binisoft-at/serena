import Foundation

/// How a night got into Serena's own diary. Everything here is Serena's own data – never Apple Health
/// (guideline 5.1.3(ii)): Health nights are read live and kept on the device (`HealthNight`).
public enum NightOrigin: String, Codable, CaseIterable, Sendable {
    /// Typed in by hand (night editor, morning check-in).
    case manual
    /// "Going to bed" / "I'm up" taps in Serena (phone, watch, widget, Shortcut).
    case tapped
    /// Serena's alarm: the moment the alarm was stopped is the wake time.
    case alarm
    /// Serena's own night recording (phone on the nightstand: sound + motion).
    case recording
    /// Imported from a CSV (another sleep app's export, or an AI-made file).
    case imported

    public var title: String {
        switch self {
        case .manual: "Von Hand eingetragen"
        case .tapped: "Mit „Ins Bett“ und „Ich bin wach“"
        case .alarm: "Serena-Wecker"
        case .recording: "Serena-Nachtaufnahme"
        case .imported: "Importiert"
        }
    }

    /// Lenient decoding for values a newer build may write.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NightOrigin(rawValue: raw) ?? .manual
    }
}

/// One part of a night (a night in two parts: in bed 23:00–03:10, up, back 03:40–07:00).
public struct NightPart: Codable, Equatable, Hashable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

/// A night in Serena's own diary (value type of the synced `Night` record).
///
/// - `inBedAt`: "going to bed" (lights out). `asleepAt`: falling asleep, when Serena knows it.
/// - `wokeAt`: the final wake-up; `outOfBedAt`: getting up.
/// - `parts`: only for nights in several parts; then the sleep is their sum.
/// - `awakeMinutes`: known time awake inside the night (subtracted from the sleep).
public struct NightLog: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var wakeDay: String
    public var inBedAt: Date?
    public var asleepAt: Date?
    public var wokeAt: Date?
    public var outOfBedAt: Date?
    public var parts: [NightPart]
    public var awakeMinutes: Double?
    /// 1…5 (5 = very good); nil = not rated.
    public var quality: Int?
    /// Morning energy 1…5; nil = not rated.
    public var energy: Int?
    public var tags: [String]
    public var note: String
    public var origin: NightOrigin
    /// Last change (merging two copies of the same night from two devices keeps the newer values).
    public var modifiedAt: Date

    public init(id: UUID = UUID(), wakeDay: String, inBedAt: Date? = nil, asleepAt: Date? = nil, wokeAt: Date? = nil,
                outOfBedAt: Date? = nil, parts: [NightPart] = [], awakeMinutes: Double? = nil, quality: Int? = nil,
                energy: Int? = nil, tags: [String] = [], note: String = "", origin: NightOrigin = .manual,
                modifiedAt: Date = Date(timeIntervalSince1970: 0)) {
        self.id = id
        self.wakeDay = wakeDay
        self.inBedAt = inBedAt
        self.asleepAt = asleepAt
        self.wokeAt = wokeAt
        self.outOfBedAt = outOfBedAt
        self.parts = parts
        self.awakeMinutes = awakeMinutes
        self.quality = quality
        self.energy = energy
        self.tags = tags
        self.note = note
        self.origin = origin
        self.modifiedAt = modifiedAt
    }

    /// When sleep began: falling asleep if known, else going to bed, else the first part.
    public var sleepStart: Date? {
        asleepAt ?? inBedAt ?? parts.map(\.start).min()
    }

    /// When the night ended: the wake-up, else the end of the last part.
    public var sleepEnd: Date? {
        wokeAt ?? parts.map(\.end).max()
    }

    /// True when `bedtime` is only "went to bed" (Serena doesn't know when sleep came).
    public var bedtimeIsInBed: Bool { asleepAt == nil && inBedAt != nil }

    /// Minutes slept: the parts' sum, else start to wake-up; minus known awake minutes. nil when unknown.
    public var sleepMinutes: Double? {
        var total: Double
        if !parts.isEmpty {
            total = parts.map(\.minutes).reduce(0, +)
        } else if let start = sleepStart, let end = wokeAt, end > start {
            total = end.timeIntervalSince(start) / 60
        } else {
            return nil
        }
        total -= max(0, awakeMinutes ?? 0)
        guard total > 0, total < 24 * 60 else { return nil }
        return total
    }

    /// Hours slept, rounded to one decimal (7.4) – what Thalia gets.
    public var sleepHours: Double? {
        sleepMinutes.map { ($0 / 60 * 10).rounded() / 10 }
    }

    /// A rating clamped to 1…5.
    public var qualityValue: Int? {
        guard let quality, quality > 0 else { return nil }
        return min(5, max(1, quality))
    }

    /// Something worth keeping: a time, a rating, a tag or a note.
    public var hasContent: Bool {
        inBedAt != nil || asleepAt != nil || wokeAt != nil || !parts.isEmpty || qualityValue != nil
            || (energy ?? 0) > 0 || !tags.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The wake day this night's times point to (nil when they don't say, or the night ended 12:00–18:00).
    public func derivedWakeDay(clock: DayClock) -> String? {
        guard let end = sleepEnd else { return nil }
        return clock.wakeDay(forNightEndingAt: end)
    }
}

/// Factor tags for a night, the things people log because they change sleep. Ids are stable (they
/// go into exports and insights); titles are for display.
public struct NightTag: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    /// Grouping in the picker.
    public let group: String

    public init(_ id: String, _ title: String, _ symbol: String, group: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.group = group
    }

    public static let all: [NightTag] = [
        NightTag("caffeine_late", "Koffein nach 14 Uhr", "cup.and.saucer.fill", group: "Konsum"),
        NightTag("alcohol", "Alkohol", "wineglass.fill", group: "Konsum"),
        NightTag("late_meal", "Spätes, schweres Essen", "fork.knife", group: "Konsum"),
        NightTag("nicotine", "Nikotin", "smoke.fill", group: "Konsum"),
        NightTag("sleep_aid", "Schlafmittel / Melatonin", "pills.fill", group: "Konsum"),
        NightTag("late_workout", "Intensives Training am Abend", "figure.run", group: "Körper"),
        NightTag("sick", "Krank", "thermometer.medium", group: "Körper"),
        NightTag("pain", "Schmerzen", "bandage.fill", group: "Körper"),
        NightTag("nap", "Nickerchen am Tag", "powersleep", group: "Körper"),
        NightTag("stress", "Gestresst", "brain.head.profile", group: "Kopf"),
        NightTag("screens_late", "Bildschirm im Bett", "iphone", group: "Kopf"),
        NightTag("worry", "Gedankenkreisen", "cloud.bolt.rain.fill", group: "Kopf"),
        NightTag("meditated", "Meditiert / Atemübung", "wind", group: "Kopf"),
        NightTag("reading", "Vor dem Schlafen gelesen", "book.fill", group: "Kopf"),
        NightTag("noise", "Lärm", "speaker.wave.3.fill", group: "Umgebung"),
        NightTag("warm_room", "Zimmer zu warm", "thermometer.sun.fill", group: "Umgebung"),
        NightTag("light", "Licht im Zimmer", "lightbulb.fill", group: "Umgebung"),
        NightTag("partner", "Partner / Kinder haben mich geweckt", "person.2.fill", group: "Umgebung"),
        NightTag("travel", "Reise / fremdes Bett", "airplane", group: "Umgebung"),
        NightTag("dreams", "Lebhafte Träume", "sparkles", group: "Nacht"),
        NightTag("nightmare", "Albtraum", "moon.zzz.fill", group: "Nacht"),
        NightTag("bathroom", "Zur Toilette aufgestanden", "drop.fill", group: "Nacht"),
    ]

    /// The English titles of earlier builds, so a file that names a tag by its old title still finds it.
    static let englishTitles: [String: String] = [
        "caffeine after 2 pm": "caffeine_late", "late heavy meal": "late_meal", "sleep aid / melatonin": "sleep_aid",
        "hard workout in the evening": "late_workout", "napped during the day": "nap", "stressed": "stress",
        "screens in bed": "screens_late", "racing thoughts": "worry", "meditated / breathing": "meditated",
        "read before sleep": "reading", "noisy": "noise", "room too warm": "warm_room", "light in the room": "light",
        "partner / kids woke me": "partner", "travel / other bed": "travel", "vivid dreams": "dreams",
        "bad dream": "nightmare", "up for the bathroom": "bathroom",
    ]

    public static func named(_ id: String) -> NightTag? { all.first { $0.id == id } }

    /// A tag from an import: known ids as they are, anything else as a custom tag ("custom:…").
    public static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = trimmed.lowercased().replacingOccurrences(of: " ", with: "_")
        if named(key) != nil { return key }
        if let match = all.first(where: { $0.title.lowercased() == trimmed.lowercased() }) { return match.id }
        if let id = englishTitles[trimmed.lowercased()] { return id }
        return key.hasPrefix("custom:") ? key : "custom:" + trimmed
    }

    /// Display title of any stored tag id.
    public static func title(of id: String) -> String {
        if let tag = named(id) { return tag.title }
        if id.hasPrefix("custom:") { return String(id.dropFirst(7)) }
        return id
    }
}
