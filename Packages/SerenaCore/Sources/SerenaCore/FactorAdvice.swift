import Foundation

/// One concrete step for an influence on sleep (a diary tag, a Health factor), for the report's "Nächste
/// Schritte": what to try, the built-in habit that matches it, the score parts it touches, and whether the
/// influence is a helpful one (keep doing it) or a harmful one (do less of it). Steps speak of trying, never of
/// a cure, and a step is only given when the person's own data point the same way (`matches`).
public struct FactorAdvice: Equatable, Sendable, Identifiable {
    /// "alcohol", "caffeine_late", "daylight" … (`key(for:)`).
    public let key: String
    /// "Letzter Kaffee oder Tee mit Koffein vor 14 Uhr."
    public let text: String
    /// The built-in habit for the Abendroutine (`HabitCatalog.builtIn`), when one fits.
    public let habitID: String?
    /// Score parts this influence is linked to (the question bank and the levers use the same links).
    public let levers: [SleepScore.Factor]
    /// The influence as a short noun phrase for a sentence ("Alkohol am Abend").
    public let phrase: String
    /// A helpful influence (more of it goes with better nights); false for a harmful one.
    public let helpful: Bool

    public var id: String { key }

    public init(key: String, text: String, habitID: String?, levers: [SleepScore.Factor], phrase: String, helpful: Bool) {
        self.key = key
        self.text = text
        self.habitID = habitID
        self.levers = levers
        self.phrase = phrase
        self.helpful = helpful
    }

    /// The step fits what the data show: a harmful influence that goes with worse nights, or a helpful one
    /// that goes with better nights.
    public func matches(isPositive: Bool) -> Bool { helpful == isPositive }

    /// Every step, in the order the report lists them when they tie.
    public static let all: [FactorAdvice] = [
        FactorAdvice(key: "alcohol", text: "Probier diese Woche zwei Abende ohne Alkohol und schau, was dein Schlafwert macht.",
                     habitID: "no_alcohol", levers: [.continuity, .depth], phrase: "Alkohol am Abend", helpful: false),
        FactorAdvice(key: "caffeine_late", text: "Letzter Kaffee oder Tee mit Koffein vor 14 Uhr.",
                     habitID: "no_late_caffeine", levers: [.latency, .timing], phrase: "Koffein am Nachmittag", helpful: false),
        FactorAdvice(key: "screens_late", text: "Leg das Handy eine halbe Stunde vor dem Licht-aus weg.",
                     habitID: "screens_off", levers: [.latency, .timing], phrase: "Bildschirm im Bett", helpful: false),
        FactorAdvice(key: "warm_room", text: "Kühl das Schlafzimmer auf etwa 17 bis 19 °C.",
                     habitID: "cool_dark_room", levers: [.continuity], phrase: "Ein warmes Zimmer", helpful: false),
        FactorAdvice(key: "late_meal", text: "Die letzte größere Mahlzeit etwa drei Stunden vor dem Schlafen.",
                     habitID: nil, levers: [.continuity], phrase: "Spätes, schweres Essen", helpful: false),
        FactorAdvice(key: "nap", text: "Halte Nickerchen kurz (unter 30 Minuten) und vor 15 Uhr.",
                     habitID: nil, levers: [.latency, .timing], phrase: "Nickerchen am Tag", helpful: false),
        FactorAdvice(key: "stress", text: "Nimm dir am Abend fünf Minuten, um aufzuschreiben, was dich beschäftigt.",
                     habitID: HabitCatalog.windDown, levers: [.latency], phrase: "Stress", helpful: false),
        FactorAdvice(key: "worry", text: "Nimm dir am Abend fünf Minuten, um aufzuschreiben, was dich beschäftigt.",
                     habitID: HabitCatalog.windDown, levers: [.latency], phrase: "Kreisende Gedanken", helpful: false),
        FactorAdvice(key: "noise", text: "Probier Ohrstöpsel oder ein gleichmäßiges Rauschen aus den Schlafklängen.",
                     habitID: nil, levers: [.continuity], phrase: "Lärm", helpful: false),
        FactorAdvice(key: "light", text: "Mach das Schlafzimmer dunkler – Vorhänge zu oder eine Schlafmaske.",
                     habitID: "cool_dark_room", levers: [.continuity], phrase: "Licht im Zimmer", helpful: false),
        FactorAdvice(key: "late_workout",
                     text: "Leg intensives Training möglichst nicht in die letzten zwei bis drei Stunden vor dem Schlafen.",
                     habitID: nil, levers: [.depth, .latency], phrase: "Spätes Training", helpful: false),
        FactorAdvice(key: "exercise", text: "An Tagen mit Bewegung schläfst du besser – versuch, das beizubehalten.",
                     habitID: nil, levers: [.depth], phrase: "Bewegung am Tag", helpful: true),
        FactorAdvice(key: "steps", text: "An Tagen mit vielen Schritten schläfst du besser – bleib in Bewegung.",
                     habitID: nil, levers: [.depth], phrase: "Viele Schritte", helpful: true),
        FactorAdvice(key: "daylight", text: "Geh morgens eine Viertelstunde ins Tageslicht.",
                     habitID: "morning_light", levers: [.timing], phrase: "Tageslicht", helpful: true),
        FactorAdvice(key: "meditation", text: "Deine Entspannung am Abend passt – bleib dabei.",
                     habitID: nil, levers: [.latency], phrase: "Entspannung am Abend", helpful: true),
    ]

    public static func named(_ key: String) -> FactorAdvice? { all.first { $0.key == key } }

    /// The advice key of an insight factor: a flag and the tag it covers share one key (`flag.alcohol` and
    /// `tag.alcohol` → "alcohol"); Health quantities map to their influence (caffeine → "caffeine_late",
    /// exercise minutes and workouts → "exercise", steps → "steps", daylight → "daylight", mindful minutes →
    /// "meditation"); other tags to their id. nil when there is no advice for it.
    public static func key(for factor: InsightFactor) -> String? {
        let key: String? = switch factor.rule {
        case .tag(let id): tagKeys[id] ?? id
        case .flag(let flag): flagKey(flag)
        case .atLeast(let quantity, _), .above(let quantity, _): quantityKey(quantity)
        }
        return key.flatMap { named($0) != nil ? $0 : nil }
    }

    /// The advice for an insight factor (`key(for:)`).
    public static func of(_ factor: InsightFactor) -> FactorAdvice? { key(for: factor).flatMap(named) }

    /// Tags whose advice has another key than their id.
    static let tagKeys = ["meditated": "meditation"]

    static func flagKey(_ flag: FactorFlag) -> String {
        switch flag {
        case .alcohol: "alcohol"
        case .lateCaffeine: "caffeine_late"
        case .lateWorkout: "late_workout"
        case .nap: "nap"
        case .meditation: "meditation"
        case .workout: "exercise"
        }
    }

    static func quantityKey(_ quantity: FactorQuantity) -> String? {
        switch quantity {
        case .caffeineMg: "caffeine_late"
        case .alcoholDrinks: "alcohol"
        case .exerciseMinutes, .activeEnergyKcal: "exercise"
        case .steps: "steps"
        case .daylightMinutes: "daylight"
        case .mindfulMinutes: "meditation"
        case .napMinutes: "nap"
        }
    }
}
