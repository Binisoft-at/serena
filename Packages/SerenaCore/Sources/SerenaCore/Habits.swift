import Foundation

/// When a habit happens – decides which night a check-off belongs to.
public enum HabitTiming: String, Codable, Sendable {
    /// Before the night (evening, afternoon): counts for the coming night.
    case evening
    /// After the night: counts for the night that just ended.
    case morning
}

/// How a habit gets ticked: by hand, or by Serena from the night itself.
public enum HabitRule: String, Codable, Sendable {
    case manual
    /// Asleep (or in bed) no later than the target bedtime (+ grace).
    case inBedOnTime
    /// Slept at least the sleep goal.
    case sleepGoal
    /// Up within 30 minutes of the planned wake time.
    case consistentWake
}

/// A sleep habit. Built-in ones have fixed ids; custom routines are `routine-<uuid>`.
public struct HabitDefinition: Equatable, Sendable, Identifiable {
    /// Stable id – the `ref` Thalia links to.
    public let id: String
    public let title: String
    /// German name (the exchange's `refTitle`).
    public let germanTitle: String
    public let symbol: String
    public let timing: HabitTiming
    public let rule: HabitRule
    /// Why it helps, in one or two sentences (shown in the habit's info).
    public let why: String

    public init(id: String, title: String, germanTitle: String, symbol: String, timing: HabitTiming, rule: HabitRule,
                why: String) {
        self.id = id
        self.title = title
        self.germanTitle = germanTitle
        self.symbol = symbol
        self.timing = timing
        self.rule = rule
        self.why = why
    }

    public var isAutomatic: Bool { rule != .manual }
}

/// A custom routine (value of the synced `Routine` record).
public struct CustomRoutine: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var symbol: String
    public var timing: HabitTiming
    /// Steps of the routine ("Dim the lights", "Write tomorrow's list").
    public var steps: [String]
    public var isActive: Bool

    public init(id: UUID = UUID(), title: String, symbol: String = "sparkles", timing: HabitTiming = .evening,
                steps: [String] = [], isActive: Bool = true) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.timing = timing
        self.steps = steps
        self.isActive = isActive
    }

    /// `routine-<uuid>` – the synced id, the same on every device.
    public var ref: String { HabitCatalog.routineRef(id) }

    public var definition: HabitDefinition {
        HabitDefinition(id: ref, title: title, germanTitle: title, symbol: symbol, timing: timing, rule: .manual,
                        why: steps.isEmpty ? "Your own routine." : steps.joined(separator: " · "))
    }
}

/// A habit ticked for a night (value of the synced `HabitCheck` record).
public struct HabitCheck: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// The habit's id (`wind_down`, `routine-<uuid>`).
    public var habit: String
    public var wakeDay: String
    public var doneAt: Date

    public init(id: UUID = UUID(), habit: String, wakeDay: String, doneAt: Date) {
        self.id = id
        self.habit = habit
        self.wakeDay = wakeDay
        self.doneAt = doneAt
    }
}

public enum HabitCatalog {
    public static let windDown = "wind_down"
    public static let inBedOnTime = "in_bed_on_time"
    public static let sleepGoal = "sleep_goal"
    public static let consistentWake = "consistent_wake"

    /// The built-in habits, in display order.
    public static let builtIn: [HabitDefinition] = [
        HabitDefinition(id: windDown, title: "Wind-down routine", germanTitle: "Abendroutine erledigt",
                        symbol: "moon.stars.fill", timing: .evening, rule: .manual,
                        why: "A calm, repeated routine in the last 30–60 minutes tells your brain the day is over; people fall asleep faster with one."),
        HabitDefinition(id: inBedOnTime, title: "In bed on time", germanTitle: "Rechtzeitig im Bett",
                        symbol: "bed.double.fill", timing: .evening, rule: .inBedOnTime,
                        why: "Serena ticks it when you fell asleep (or went to bed) before your target bedtime. Regular bedtimes keep your inner clock steady."),
        HabitDefinition(id: sleepGoal, title: "Sleep goal reached", germanTitle: "Schlafziel erreicht",
                        symbol: "target", timing: .morning, rule: .sleepGoal,
                        why: "Serena ticks it when your night's sleep reached your sleep goal."),
        HabitDefinition(id: consistentWake, title: "Up on time", germanTitle: "Pünktlich aufgestanden",
                        symbol: "sunrise.fill", timing: .morning, rule: .consistentWake,
                        why: "A steady wake-up time, within 30 minutes, every day – also on weekends – is the strongest anchor of your body clock."),
        HabitDefinition(id: "screens_off", title: "Screens off an hour before bed", germanTitle: "Bildschirmfrei vor dem Schlafen",
                        symbol: "iphone.slash", timing: .evening, rule: .manual,
                        why: "Bright, engaging screens late in the evening delay sleep; the content keeps you awake more than the light."),
        HabitDefinition(id: "no_late_caffeine", title: "No caffeine after 2 pm", germanTitle: "Kein Koffein am Nachmittag",
                        symbol: "cup.and.saucer", timing: .evening, rule: .manual,
                        why: "Caffeine has a half-life of about 5 hours; a 3 pm coffee is still a quarter active at midnight and costs deep sleep."),
        HabitDefinition(id: "no_alcohol", title: "No alcohol", germanTitle: "Kein Alkohol",
                        symbol: "wineglass", timing: .evening, rule: .manual,
                        why: "Alcohol helps you fall asleep but fragments the second half of the night and suppresses REM sleep."),
        HabitDefinition(id: "morning_light", title: "Morning daylight", germanTitle: "Morgenlicht getankt",
                        symbol: "sun.max.fill", timing: .morning, rule: .manual,
                        why: "10–30 minutes of outdoor light soon after waking sets your inner clock earlier and makes the evening sleepiness come on time."),
        HabitDefinition(id: "cool_dark_room", title: "Cool, dark bedroom", germanTitle: "Kühles, dunkles Schlafzimmer",
                        symbol: "snowflake", timing: .evening, rule: .manual,
                        why: "Around 17–19 °C and real darkness make deep sleep easier."),
    ]

    public static func builtIn(_ id: String) -> HabitDefinition? { builtIn.first { $0.id == id } }

    public static func routineRef(_ id: UUID) -> String { "routine-" + id.uuidString.lowercased() }

    /// The habits that are on: enabled built-ins (in catalog order), then active custom routines.
    public static func active(settings: SerenaSettings, routines: [CustomRoutine]) -> [HabitDefinition] {
        let enabled = Set(settings.enabledHabits)
        return builtIn.filter { enabled.contains($0.id) }
            + routines.filter(\.isActive).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map(\.definition)
    }

    /// The night a check-off at `date` belongs to.
    public static func wakeDay(for habit: HabitDefinition, doneAt date: Date, clock: DayClock) -> String {
        switch habit.timing {
        case .evening: return clock.nightDay(for: date)
        case .morning: return clock.hour(date) < DayClock.nightStartHour ? clock.day(date) : clock.day(clock.day(date), adding: 1)
        }
    }

    /// When an automatic habit is met for `night`: the moment it counts (bedtime, wake-up), else nil.
    public static func automaticMet(_ rule: HabitRule, night: NightLog, plan: NightPlan, settings: SerenaSettings,
                                    clock: DayClock) -> Date? {
        switch rule {
        case .manual:
            return nil
        case .inBedOnTime:
            guard let start = night.sleepStart else { return nil }
            let late = ClockMinutes.signedDifference(clock.minutesAfterMidnight(start), plan.bedtime)
            return late <= settings.bedtimeGraceMinutes ? start : nil
        case .sleepGoal:
            guard let hours = night.sleepHours, let end = night.sleepEnd else { return nil }
            let goal = (settings.sleepGoalHours * 10).rounded() / 10
            return hours + 1e-9 >= goal ? end : nil
        case .consistentWake:
            guard let end = night.sleepEnd else { return nil }
            let off = abs(ClockMinutes.signedDifference(clock.minutesAfterMidnight(end), plan.wake))
            return off <= 30 ? end : nil
        }
    }
}
