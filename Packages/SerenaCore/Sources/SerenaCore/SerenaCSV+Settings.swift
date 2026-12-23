import Foundation

// `setting` rows: key/value pairs for `SerenaSettings`. Schedule keys name the weekday of the
// MORNING, as Serena's schedule does ("wake.mon" = Monday's wake-up, "bedtime.mon" = the bedtime on
// Sunday evening before it), so a night always has one weekday – the wake day's.

public extension SerenaSettings {
    /// Every setting the CSV covers, in export order.
    static let csvKeys: [String] = ["sleep_goal_min"]
        + SettingsDays.names.map { "wake." + $0 }
        + SettingsDays.names.map { "bedtime." + $0 }
        + SettingsDays.names.map { "alarm." + $0 }
        + ["smart_wake", "smart_window_min", "smart_min_sleep_min", "alarm_devices", "backup_delay_min", "snooze_min",
           "wind_down_reminder", "wind_down_min", "bedtime_grace_min", "morning_check_in", "night_message", "habits",
           "workdays"]

    /// The settings as `setting` rows (the export).
    var csvEntries: [SettingEntry] {
        Self.csvKeys.compactMap { key in csvValue(key).map { SettingEntry(key: key, value: $0) } }
    }

    /// A readable name for a setting key ("wake.mon" → "Aufwachzeit Montag").
    static func settingTitle(_ key: String) -> String {
        if let split = SettingsDays.split(key), split.days.count == 1 {
            let name = ScheduleDay.weekdayNames[split.days[0] - 1]
            switch split.field {
            case "wake": return "Aufwachzeit \(name)"
            case "bedtime": return "Schlafenszeit vor \(name)"
            default: return "Wecker \(name)"
            }
        }
        switch key {
        case "sleep_goal_min": return "Schlafziel"
        case "smart_wake": return "Smartes Wecken"
        case "smart_window_min": return "Weckfenster"
        case "smart_min_sleep_min": return "Mindestens geschlafen"
        case "alarm_devices": return "Wo der Wecker klingelt"
        case "backup_delay_min": return "iPhone als Reserve nach"
        case "snooze_min": return "Schlummern"
        case "wind_down_reminder": return "An die Abendroutine erinnern"
        case "wind_down_min": return "Abendroutine vor der Schlafenszeit"
        case "bedtime_grace_min": return "Spielraum beim Zubettgehen"
        case "morning_check_in": return "Morgen-Check-in"
        case "night_message": return "Mitteilung zur Nacht"
        case "habits": return "Gewohnheiten"
        case "workdays": return "Arbeitstage"
        default: return key
        }
    }

    /// A setting's CSV value as the app shows it, for the import preview: "yes" → "An", "480" → "8 h",
    /// "watch_with_phone_backup" → "Watch, iPhone als Reserve", "mon|tue" → "Mo, Di", habit IDs → their
    /// names ("Kein Alkohol · Tageslicht am Morgen"), "none" → "Keine". Times ("06:45"), empty and unknown values stay as they are. Display only:
    /// `SettingChange` keeps the CSV value, which the import writes back.
    static func settingValueText(_ key: String, _ value: String) -> String {
        guard !value.isEmpty else { return value }
        func onOff() -> String { SerenaValue.bool(value).map { $0 ? "An" : "Aus" } ?? value }
        if let split = SettingsDays.split(key), split.days.count == 1 {
            return split.field == "alarm" ? onOff() : value
        }
        switch key {
        case "smart_wake", "wind_down_reminder", "morning_check_in", "night_message":
            return onOff()
        case "sleep_goal_min", "smart_window_min", "smart_min_sleep_min", "backup_delay_min", "snooze_min",
             "wind_down_min", "bedtime_grace_min":
            return Int(value).map { SerenaFormat.duration(Double($0)) } ?? value
        case "alarm_devices":
            return devices(value)?.title ?? value
        case "habits":
            if isNone(value) { return "Keine" }
            // " · ", since a name may hold a comma ("Kühles, dunkles Schlafzimmer").
            return value.split(separator: "|").map { id in
                HabitCatalog.builtIn(String(id))?.title ?? String(id)
            }.joined(separator: " · ")
        case "workdays":
            if isNone(value) { return "Keine" }
            return value.split(separator: "|").map { part in
                SettingsDays.days(String(part)).map { days in days.map { ScheduleDay.shortNames[$0 - 1] }.joined(separator: ", ") }
                    ?? String(part)
            }.joined(separator: ", ")
        default:
            return value
        }
    }

    /// Applies one `setting` row; returns why it couldn't be applied (nil = applied).
    mutating func apply(_ entry: SettingEntry) -> String? {
        let key = SettingsDays.normalizedKey(entry.key)
        let raw = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "\(entry.key) hat keinen Wert" }

        if let split = SettingsDays.split(key) {
            let days = split.days
            switch split.field {
            case "wake", "bedtime":
                guard let minutes = SerenaValue.clock(raw) else { return "\(entry.key): „\(raw)“ ist keine Uhrzeit (HH:MM)" }
                for day in days {
                    var schedule = scheduleDay(weekday: day)
                    if split.field == "wake" { schedule.wake = minutes } else { schedule.bedtime = minutes }
                    setSchedule(schedule)
                }
            default:
                guard let on = SerenaValue.bool(raw) else { return "\(entry.key): erlaubt sind yes oder no" }
                for day in days {
                    var schedule = scheduleDay(weekday: day)
                    schedule.alarmOn = on
                    setSchedule(schedule)
                }
            }
            return nil
        }

        func minutes(_ range: ClosedRange<Int>, _ apply: (inout SerenaSettings, Int) -> Void) -> String? {
            guard let value = SerenaValue.int(raw) else { return "\(entry.key): „\(raw)“ ist keine Minutenzahl" }
            guard range.contains(value) else { return "\(entry.key) muss zwischen \(range.lowerBound) und \(range.upperBound) Minuten liegen" }
            apply(&self, value)
            return nil
        }

        func flag(_ apply: (inout SerenaSettings, Bool) -> Void) -> String? {
            guard let value = SerenaValue.bool(raw) else { return "\(entry.key): erlaubt sind yes oder no" }
            apply(&self, value)
            return nil
        }

        switch key {
        case "sleep_goal_min", "sleep_goal":
            guard let value = Self.goalMinutes(raw) else { return "\(entry.key): „\(raw)“ ist keine Dauer (Minuten, 7.5h oder 7:30)" }
            guard (240...720).contains(value) else { return "\(entry.key) muss zwischen 4 und 12 Stunden liegen" }
            sleepGoalMinutes = value
            return nil
        case "smart_wake": return flag { $0.smartWake = $1 }
        // A smart window longer than 45 minutes wakes people far too early for little gain: in the
        // last third of the night deep sleep is rare (docs/SMART_WAKE.md: watch up to 25, iPhone 10–45).
        case "smart_window_min": return minutes(0...45) { $0.smartWindowMinutes = $1 }
        case "smart_min_sleep_min": return minutes(0...720) { $0.smartMinimumSleepMinutes = $1 }
        case "backup_delay_min": return minutes(1...30) { $0.phoneBackupDelayMinutes = $1 }
        case "snooze_min": return minutes(1...30) { $0.snoozeMinutes = $1 }
        case "wind_down_reminder": return flag { $0.windDownReminder = $1 }
        case "wind_down_min": return minutes(0...180) { $0.windDownMinutes = $1 }
        case "bedtime_grace_min": return minutes(0...120) { $0.bedtimeGraceMinutes = $1 }
        case "morning_check_in": return flag { $0.morningCheckIn = $1 }
        case "night_message": return flag { $0.nightMessage = $1 }
        case "alarm_devices":
            guard let devices = Self.devices(raw) else {
                return "\(entry.key): erlaubt sind watch, phone, watch_with_phone_backup oder both"
            }
            alarmDevices = devices
            return nil
        case "habits":
            if Self.isNone(raw) {
                enabledHabits = []
                return nil
            }
            let ids = SerenaValue.list(raw, loose: true).map { SerenaValue.token($0) }
            let known = ids.filter { HabitCatalog.builtIn($0) != nil }
            guard known.count == ids.count else {
                let unknown = ids.filter { HabitCatalog.builtIn($0) == nil }
                return "habits: unbekannte Gewohnheit \(unknown.joined(separator: ", ")) – nimm eingebaute IDs"
            }
            var seen = Set<String>()
            enabledHabits = known.filter { seen.insert($0).inserted }
            return nil
        case "workdays":
            if Self.isNone(raw) {
                workdays = []
                return nil
            }
            var days: [Int] = []
            for part in SerenaValue.list(raw, loose: true) {
                guard let group = SettingsDays.days(part) else { return "workdays: „\(part)“ ist kein Wochentag" }
                days += group
            }
            workdays = Array(Set(days)).sorted()
            return nil
        default:
            return "Unbekannte Einstellung „\(entry.key)“"
        }
    }

    /// The settings after `entries`, the changes for the preview, and the rows that couldn't be applied.
    func applying(_ entries: [SettingEntry]) -> (settings: SerenaSettings, changes: [SettingChange], problems: [(entry: Int, message: String)]) {
        var updated = self
        var problems: [(entry: Int, message: String)] = []
        for (index, entry) in entries.enumerated() {
            if let problem = updated.apply(entry) { problems.append((index, problem)) }
        }
        return (updated, changes(to: updated), problems)
    }

    /// What differs between these settings and `other`, key by key (CSV keys only).
    func changes(to other: SerenaSettings) -> [SettingChange] {
        Self.csvKeys.compactMap { key in
            let old = csvValue(key) ?? ""
            let new = other.csvValue(key) ?? ""
            return old == new ? nil : SettingChange(key: key, title: Self.settingTitle(key), old: old, new: new)
        }
    }

    // MARK: Internals

    /// The CSV text of one key.
    internal func csvValue(_ key: String) -> String? {
        if let split = SettingsDays.split(key), split.days.count == 1 {
            let day = scheduleDay(weekday: split.days[0])
            switch split.field {
            case "wake": return ClockMinutes.text(day.wake)
            case "bedtime": return ClockMinutes.text(day.bedtime)
            default: return day.alarmOn ? "yes" : "no"
            }
        }
        switch key {
        case "sleep_goal_min": return String(sleepGoalMinutes)
        case "smart_wake": return smartWake ? "yes" : "no"
        case "smart_window_min": return String(smartWindowMinutes)
        case "smart_min_sleep_min": return String(smartMinimumSleepMinutes)
        case "alarm_devices": return Self.deviceText(alarmDevices)
        case "backup_delay_min": return String(phoneBackupDelayMinutes)
        case "snooze_min": return String(snoozeMinutes)
        case "wind_down_reminder": return windDownReminder ? "yes" : "no"
        case "wind_down_min": return String(windDownMinutes)
        case "bedtime_grace_min": return String(bedtimeGraceMinutes)
        case "morning_check_in": return morningCheckIn ? "yes" : "no"
        case "night_message": return nightMessage ? "yes" : "no"
        // An empty list is written as "none": an empty cell would mean "keep what is there".
        case "habits": return enabledHabits.isEmpty ? "none" : enabledHabits.joined(separator: "|")
        case "workdays":
            let days = Set(workdays.filter { (1...7).contains($0) }).sorted()
            return days.isEmpty ? "none" : days.map { SettingsDays.names[$0 - 1] }.joined(separator: "|")
        default: return nil
        }
    }

    private mutating func setSchedule(_ day: ScheduleDay) {
        if let index = schedule.firstIndex(where: { $0.weekday == day.weekday }) {
            schedule[index] = day
        } else {
            schedule.append(day)
            schedule.sort { $0.weekday < $1.weekday }
        }
    }

    /// "none", "no", "-": an empty list.
    private static func isNone(_ raw: String) -> Bool {
        let token = SerenaValue.token(raw)
        return token.isEmpty || ["none", "no", "nothing", "off", "keine"].contains(token)
    }

    /// "480", "8h", "7.5h", "7,5 h", "7:30" → minutes.
    private static func goalMinutes(_ raw: String) -> Int? {
        let t = raw.lowercased().replacingOccurrences(of: " ", with: "")
        if t.contains(":"), let minutes = SerenaValue.clock(t) { return minutes }
        for suffix in ["hours", "hour", "hrs", "hr", "std", "h"] where t.hasSuffix(suffix) {
            return SerenaValue.number(String(t.dropLast(suffix.count))).flatMap { SerenaValue.whole($0 * 60) }
        }
        guard let value = SerenaValue.number(t) else { return nil }
        // "8" or "7.5" alone are hours; anything above 24 is minutes.
        return value <= 24 ? SerenaValue.whole(value * 60) : SerenaValue.whole(value)
    }

    private static func devices(_ raw: String) -> AlarmDevices? {
        switch SerenaValue.token(raw) {
        case "watch", "apple_watch": return .watch
        case "phone", "iphone": return .phone
        case "watch_with_phone_backup", "watchwithphonebackup", "watch_phone_backup", "backup", "watch_then_phone":
            return .watchWithPhoneBackup
        case "both", "watch_and_phone", "all": return .both
        default: return nil
        }
    }

    private static func deviceText(_ devices: AlarmDevices) -> String {
        switch devices {
        case .watch: "watch"
        case .phone: "phone"
        case .watchWithPhoneBackup: "watch_with_phone_backup"
        case .both: "both"
        }
    }
}

/// Weekday names and groups in setting keys ("mon", "weekdays", "weekend", "all").
enum SettingsDays {
    static let names = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    /// ISO weekdays of a name or group; nil for anything else.
    static func days(_ raw: String) -> [Int]? {
        let t = SerenaValue.token(raw)
        switch t {
        case "all", "daily", "every_day", "everyday", "week", "alle": return Array(1...7)
        case "weekdays", "workdays", "weekday", "mon_fri", "werktags": return Array(1...5)
        case "weekend", "weekends", "sat_sun", "wochenende": return [6, 7]
        default: break
        }
        let table: [String: Int] = [
            "mon": 1, "monday": 1, "mo": 1, "montag": 1,
            "tue": 2, "tues": 2, "tuesday": 2, "tu": 2, "di": 2, "dienstag": 2,
            "wed": 3, "wednesday": 3, "we": 3, "mi": 3, "mittwoch": 3,
            "thu": 4, "thur": 4, "thurs": 4, "thursday": 4, "th": 4, "do": 4, "donnerstag": 4,
            "fri": 5, "friday": 5, "fr": 5, "freitag": 5,
            "sat": 6, "saturday": 6, "sa": 6, "samstag": 6,
            "sun": 7, "sunday": 7, "su": 7, "so": 7, "sonntag": 7,
        ]
        return table[t].map { [$0] }
    }

    /// "Wake.Mon", "wake_mon", "wake mon" → "wake.mon"; other keys lower-cased with `_`.
    static func normalizedKey(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for field in ["wake", "bedtime", "alarm"] {
            for separator in [".", "_", " ", "-", ":"] where lowered.hasPrefix(field + separator) {
                let rest = String(lowered.dropFirst(field.count + 1))
                if days(rest) != nil { return field + "." + SerenaValue.token(rest) }
            }
        }
        return SerenaValue.token(lowered)
    }

    /// ("wake", [1]) for "wake.mon", ("alarm", [6, 7]) for "alarm.weekend"; nil for other keys.
    static func split(_ key: String) -> (field: String, days: [Int])? {
        let normalized = normalizedKey(key)
        guard let dot = normalized.firstIndex(of: ".") else { return nil }
        let field = String(normalized[..<dot])
        guard ["wake", "bedtime", "alarm"].contains(field),
              let days = days(String(normalized[normalized.index(after: dot)...])) else { return nil }
        return (field, days)
    }
}
