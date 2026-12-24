import Foundation

/// Where an alarm rings.
public enum AlarmDevices: String, Codable, CaseIterable, Sendable {
    /// Apple Watch only (haptics on the wrist; the iPhone stays silent).
    case watch
    /// iPhone only (AlarmKit: rings through Silent and Focus).
    case phone
    /// Watch first, the iPhone a few minutes later as a backup – stopped on the watch, the backup is cancelled.
    case watchWithPhoneBackup
    /// Both at the same time.
    case both

    public var title: String {
        switch self {
        case .watch: "Apple Watch"
        case .phone: "iPhone"
        case .watchWithPhoneBackup: "Watch, iPhone als Reserve"
        case .both: "Watch und iPhone"
        }
    }

    public var usesWatch: Bool { self != .phone }
    public var usesPhone: Bool { self != .watch }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AlarmDevices(rawValue: raw) ?? .watchWithPhoneBackup
    }
}

/// One day of the sleep schedule, keyed by the **wake-up** weekday: "Monday: up at 06:30, lights out
/// 22:45 on Sunday evening".
public struct ScheduleDay: Codable, Equatable, Sendable, Identifiable {
    /// ISO weekday of the morning: 1 = Monday … 7 = Sunday.
    public var weekday: Int
    /// Wake-up, minutes after midnight.
    public var wake: Int
    /// Target bedtime (lights out) the evening before, minutes after midnight.
    public var bedtime: Int
    /// The alarm rings on this morning.
    public var alarmOn: Bool

    public var id: Int { weekday }

    public init(weekday: Int, wake: Int, bedtime: Int, alarmOn: Bool) {
        self.weekday = weekday
        self.wake = wake
        self.bedtime = bedtime
        self.alarmOn = alarmOn
    }

    public static let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    public static let shortNames = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    public var name: String { Self.weekdayNames[max(0, min(6, weekday - 1))] }
    public var shortName: String { Self.shortNames[max(0, min(6, weekday - 1))] }
}

/// A one-off change for one morning ("tomorrow at 05:45", "no alarm on Friday").
public struct AlarmOverride: Codable, Equatable, Sendable {
    /// The wake day it applies to.
    public var wakeDay: String
    /// Wake time; nil with `skip`.
    public var wake: Int?
    public var skip: Bool

    public init(wakeDay: String, wake: Int? = nil, skip: Bool = false) {
        self.wakeDay = wakeDay
        self.wake = wake
        self.skip = skip
    }
}

/// Serena's settings that every device shares (iCloud key-value store, key `SerenaSettings.storageKey`;
/// a mirror in UserDefaults for devices without iCloud). Decoding is lenient: a missing field keeps its
/// default, so older and newer builds read each other's settings.
public struct SerenaSettings: Codable, Equatable, Sendable {
    public static let storageKey = "serena.settings.v1"

    /// Sleep need goal (minutes asleep). Default 8 h.
    public var sleepGoalMinutes: Int = 480
    public var schedule: [ScheduleDay] = SerenaSettings.defaultSchedule
    public var overrides: [AlarmOverride] = []

    // Alarm
    public var alarmDevices: AlarmDevices = .watchWithPhoneBackup
    public var smartWake: Bool = true
    /// Smart wake watches for movement or a rising heart rate this long before the wake time (the wake time is
    /// the latest).
    public var smartWindowMinutes: Int = 30
    /// No smart wake before this much sleep (protects short nights).
    public var smartMinimumSleepMinutes: Int = 300
    /// The iPhone backup rings this long after the watch alarm (watch with iPhone backup).
    public var phoneBackupDelayMinutes: Int = 5
    public var snoozeMinutes: Int = 9
    /// Haptics/sound swell over this long before reaching full strength.
    public var gentleRampSeconds: Int = 90
    /// Alarm sound id (`AlarmSound`).
    public var alarmSound: String = "dawn"

    // Evening
    public var windDownReminder: Bool = true
    /// Wind-down reminder this long before the target bedtime.
    public var windDownMinutes: Int = 45
    /// Bedtime counts as "on time" up to this many minutes after the target.
    public var bedtimeGraceMinutes: Int = 0
    public var morningCheckIn: Bool = true
    /// "Mitteilung zur Nacht" – Serena's own message about the night shortly after waking (iPhone only), sent
    /// only when Hera doesn't send its morning message. On by default; a preference, so it syncs like
    /// `heraDeliver` – the message and its record never leave the iPhone.
    public var nightMessage: Bool = true

    // Habits
    /// Built-in habits that are on (`HabitCatalog`). Custom routines are records of their own.
    public var enabledHabits: [String] = ["wind_down", "in_bed_on_time", "sleep_goal"]

    // Analysis
    /// ISO weekdays that are workdays (for social jet lag and the free-day chronotype).
    public var workdays: [Int] = [1, 2, 3, 4, 5]
    /// Apple Health sources in order of preference (bundle ids). Empty = automatic (Apple Watch first).
    public var sourcePriority: [String] = []
    /// Sources the analysis ignores.
    public var ignoredSources: [String] = []
    public var birthYear: Int? = nil

    // Night recording (iPhone)
    public var recordSnoring: Bool = true
    public var keepClips: Bool = true
    public var clipKeepDays: Int = 14

    // Thalia (Binisoft exchange)
    /// "An Thalia liefern" – on by default, one switch for all devices.
    public var thaliaDeliver: Bool = true

    // Hera (sleep file on this device)
    /// "An Hera liefern" – on by default, one switch for all devices. Off: the app deletes the Hera file
    /// (`HeraWriter.remove`). The switch is a preference, not Health data, so it may sync; the file never does.
    public var heraDeliver: Bool = true

    // Buddy
    /// "Buddy-Hinweise": how present the Buddy is ("Kompakt" by default; "Leise" hides the figure and its
    /// comments, every function stays).
    public var buddyPresence: BuddyPresence = .compact

    // Buddy questions and reports (one block)
    /// "Kurze Fragen": at most one short question a day (`BuddyQuestions`), on by default. The answers become
    /// diary tags; the score never changes with them. "Leise" doesn't turn them off – this switch does.
    public var buddyQuestions: Bool = true
    /// Questions muted with "Nicht mehr fragen" (`BuddyQuestion.id`, a `NightTag` id). Ids only, no Health value.
    public var mutedQuestions: [String] = []
    /// The day of the weekly report ("Dein Wochenbericht ist da."), ISO weekday 1 = Monday … 7 = Sunday.
    public var reportWeekday: Int = 7

    public var modifiedAt: Date = Date(timeIntervalSince1970: 0)

    public init() {}

    public static let defaultSchedule: [ScheduleDay] = (1...7).map { weekday in
        let weekend = weekday >= 6
        return ScheduleDay(weekday: weekday, wake: weekend ? 8 * 60 : 6 * 60 + 45,
                           bedtime: weekend ? 23 * 60 + 30 : 22 * 60 + 30, alarmOn: !weekend)
    }

    private enum CodingKeys: String, CodingKey {
        case sleepGoalMinutes, schedule, overrides, alarmDevices, smartWake, smartWindowMinutes, smartMinimumSleepMinutes,
             phoneBackupDelayMinutes, snoozeMinutes, gentleRampSeconds, alarmSound, windDownReminder, windDownMinutes,
             bedtimeGraceMinutes, morningCheckIn, nightMessage, enabledHabits, workdays, sourcePriority, ignoredSources,
             birthYear, recordSnoring, keepClips, clipKeepDays, thaliaDeliver, heraDeliver, buddyPresence,
             buddyQuestions, mutedQuestions, reportWeekday, modifiedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SerenaSettings()
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        sleepGoalMinutes = v(.sleepGoalMinutes, d.sleepGoalMinutes)
        schedule = SerenaSettings.completed(v(.schedule, d.schedule))
        overrides = v(.overrides, d.overrides)
        alarmDevices = v(.alarmDevices, d.alarmDevices)
        smartWake = v(.smartWake, d.smartWake)
        smartWindowMinutes = v(.smartWindowMinutes, d.smartWindowMinutes)
        smartMinimumSleepMinutes = v(.smartMinimumSleepMinutes, d.smartMinimumSleepMinutes)
        phoneBackupDelayMinutes = v(.phoneBackupDelayMinutes, d.phoneBackupDelayMinutes)
        snoozeMinutes = v(.snoozeMinutes, d.snoozeMinutes)
        gentleRampSeconds = v(.gentleRampSeconds, d.gentleRampSeconds)
        alarmSound = v(.alarmSound, d.alarmSound)
        windDownReminder = v(.windDownReminder, d.windDownReminder)
        windDownMinutes = v(.windDownMinutes, d.windDownMinutes)
        bedtimeGraceMinutes = v(.bedtimeGraceMinutes, d.bedtimeGraceMinutes)
        morningCheckIn = v(.morningCheckIn, d.morningCheckIn)
        nightMessage = v(.nightMessage, d.nightMessage)
        enabledHabits = v(.enabledHabits, d.enabledHabits)
        workdays = v(.workdays, d.workdays)
        sourcePriority = v(.sourcePriority, d.sourcePriority)
        ignoredSources = v(.ignoredSources, d.ignoredSources)
        birthYear = (try? c.decodeIfPresent(Int.self, forKey: .birthYear)) ?? nil
        recordSnoring = v(.recordSnoring, d.recordSnoring)
        keepClips = v(.keepClips, d.keepClips)
        clipKeepDays = v(.clipKeepDays, d.clipKeepDays)
        thaliaDeliver = v(.thaliaDeliver, d.thaliaDeliver)
        heraDeliver = v(.heraDeliver, d.heraDeliver)
        buddyPresence = v(.buddyPresence, d.buddyPresence)
        buddyQuestions = v(.buddyQuestions, d.buddyQuestions)
        mutedQuestions = SerenaSettings.questionIDs(v(.mutedQuestions, d.mutedQuestions))
        let weekday = v(.reportWeekday, d.reportWeekday)
        reportWeekday = (1...7).contains(weekday) ? weekday : d.reportWeekday
        modifiedAt = v(.modifiedAt, d.modifiedAt)
    }

    /// Muted question ids as stored: trimmed, without blanks and repeats, in their order.
    static func questionIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The question was muted with "Nicht mehr fragen".
    public func isQuestionMuted(_ id: String) -> Bool {
        mutedQuestions.contains(id.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// "Nicht mehr fragen": the question stays away until the mutes are reset.
    public mutating func muteQuestion(_ id: String) {
        mutedQuestions = Self.questionIDs(mutedQuestions + [id])
    }

    /// "Stummgeschaltete Fragen wieder erlauben".
    public mutating func unmuteQuestions() { mutedQuestions = [] }

    /// Seven days, one per weekday, in order (missing days from the default).
    static func completed(_ days: [ScheduleDay]) -> [ScheduleDay] {
        (1...7).map { weekday in
            days.first { $0.weekday == weekday } ?? defaultSchedule[weekday - 1]
        }
    }

    // MARK: Reading

    public var sleepGoalHours: Double { Double(sleepGoalMinutes) / 60 }

    public func scheduleDay(weekday: Int) -> ScheduleDay {
        schedule.first { $0.weekday == weekday } ?? Self.defaultSchedule[max(0, min(6, weekday - 1))]
    }

    /// The plan for the morning of `wakeDay`, one-off changes applied.
    public func plan(wakeDay: String, clock: DayClock) -> NightPlan {
        let day = scheduleDay(weekday: clock.weekday(wakeDay))
        var wake = day.wake
        var alarm = day.alarmOn
        if let override = overrides.first(where: { $0.wakeDay == wakeDay }) {
            if override.skip { alarm = false }
            if let w = override.wake {
                wake = w
                alarm = true
            }
        }
        return NightPlan(wakeDay: wakeDay, wake: wake, bedtime: day.bedtime, alarmOn: alarm,
                         smartWindow: smartWake ? smartWindowMinutes : 0)
    }

    /// Overrides for days that are past are dropped.
    public mutating func pruneOverrides(today: String) {
        overrides.removeAll { $0.wakeDay < today }
    }

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return (try? encoder.encode(self)) ?? Data()
    }

    public static func decoded(_ data: Data?) -> SerenaSettings? {
        guard let data, !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(SerenaSettings.self, from: data)
    }
}

/// One night's plan: when to be in bed, when to get up, the alarm and its smart window.
public struct NightPlan: Equatable, Sendable {
    public var wakeDay: String
    /// Minutes after midnight on the wake day.
    public var wake: Int
    /// Minutes after midnight on the evening before (or after midnight for late targets).
    public var bedtime: Int
    public var alarmOn: Bool
    /// 0 = smart wake off.
    public var smartWindow: Int

    public init(wakeDay: String, wake: Int, bedtime: Int, alarmOn: Bool, smartWindow: Int) {
        self.wakeDay = wakeDay
        self.wake = wake
        self.bedtime = bedtime
        self.alarmOn = alarmOn
        self.smartWindow = smartWindow
    }

    /// The alarm's latest moment (the wake time).
    public func wakeDate(clock: DayClock) -> Date? {
        clock.date(day: wakeDay, minutes: wake)
    }

    /// The target bedtime as a date: the evening before (or that morning, for targets after midnight).
    public func bedtimeDate(clock: DayClock) -> Date? {
        let offset = bedtime >= 12 * 60 ? bedtime - 1440 : bedtime
        return clock.date(day: wakeDay, minutes: offset)
    }

    /// Time between target bedtime and wake time, in minutes.
    public var plannedMinutesInBed: Int {
        let start = bedtime >= 12 * 60 ? bedtime - 1440 : bedtime
        return wake - start
    }
}
