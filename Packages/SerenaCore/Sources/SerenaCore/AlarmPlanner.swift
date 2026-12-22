import Foundation

// The alarm plan: which mornings ring, on which device, when the smart window opens and when the iPhone
// backup follows. The iPhone (AlarmKit) and the watch (smart alarm session) both compute it from the same
// synced settings, so their ids and times agree without talking to each other.

/// A device that rings.
public enum AlarmDevice: String, Codable, CaseIterable, Sendable {
    case watch
    case phone

    public var title: String {
        switch self {
        case .watch: "Apple Watch"
        case .phone: "iPhone"
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AlarmDevice(rawValue: raw) ?? .phone
    }
}

/// What a ring is for.
public enum AlarmRingRole: String, Codable, Sendable {
    /// The alarm itself.
    case main
    /// The iPhone after the watch – cancelled when the watch alarm was stopped.
    case backup
    /// A snoozed alarm ringing again.
    case snooze

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AlarmRingRole(rawValue: raw) ?? .main
    }
}

/// One device ringing once: what the phone schedules with AlarmKit, or the watch arms as a session.
public struct AlarmRing: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Stable per morning, device and role: "serena.alarm.2026-11-23.watch", "….phone-backup", "….snooze1.watch".
    public var id: String
    public var device: AlarmDevice
    public var role: AlarmRingRole
    /// When it rings at the latest.
    public var at: Date
    /// Smart wake may ring it from here on (nil: rings exactly at `at`).
    public var smartFrom: Date?

    public init(id: String, device: AlarmDevice, role: AlarmRingRole, at: Date, smartFrom: Date? = nil) {
        self.id = id
        self.device = device
        self.role = role
        self.at = at
        self.smartFrom = smartFrom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.wakeSoundField(.id, "")
        device = c.wakeSoundField(.device, .phone)
        role = c.wakeSoundField(.role, .main)
        at = c.wakeSoundField(.at, Date(timeIntervalSince1970: 0))
        smartFrom = c.wakeSoundOptional(.smartFrom)
    }

    /// Deterministic UUID of `id` – what AlarmKit and the watch session bookkeeping use, the same on every device.
    public var uuid: UUID { AlarmID.uuid(id) }
}

/// One morning's alarm.
public struct AlarmOccurrence: Codable, Equatable, Sendable, Identifiable {
    /// Stable per morning: "serena.alarm.2026-11-23".
    public var id: String
    public var wakeDay: String
    /// Wake time, minutes after midnight.
    public var wakeMinutes: Int
    /// The wake time: the latest moment of the alarm.
    public var wakeAt: Date
    /// Where the smart window opens first (nil: smart wake off).
    public var smartWindowStart: Date?
    public var devices: AlarmDevices
    /// Every ring of the morning, in time order.
    public var rings: [AlarmRing]
    /// When the iPhone backup rings (watch with iPhone backup).
    public var backupAt: Date?
    /// A one-off time for this morning (not the regular schedule).
    public var isOverride: Bool
    public var snoozeMinutes: Int
    public var sound: String

    public init(id: String, wakeDay: String, wakeMinutes: Int, wakeAt: Date, smartWindowStart: Date?,
                devices: AlarmDevices, rings: [AlarmRing], backupAt: Date?, isOverride: Bool, snoozeMinutes: Int,
                sound: String) {
        self.id = id
        self.wakeDay = wakeDay
        self.wakeMinutes = wakeMinutes
        self.wakeAt = wakeAt
        self.smartWindowStart = smartWindowStart
        self.devices = devices
        self.rings = rings
        self.backupAt = backupAt
        self.isOverride = isOverride
        self.snoozeMinutes = snoozeMinutes
        self.sound = sound
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SerenaSettings()
        wakeDay = c.wakeSoundField(.wakeDay, "")
        id = c.wakeSoundField(.id, "serena.alarm." + wakeDay)
        wakeMinutes = c.wakeSoundField(.wakeMinutes, 0)
        wakeAt = c.wakeSoundField(.wakeAt, Date(timeIntervalSince1970: 0))
        smartWindowStart = c.wakeSoundOptional(.smartWindowStart)
        devices = c.wakeSoundField(.devices, d.alarmDevices)
        rings = c.wakeSoundField(.rings, [])
        backupAt = c.wakeSoundOptional(.backupAt)
        isOverride = c.wakeSoundField(.isOverride, false)
        snoozeMinutes = c.wakeSoundField(.snoozeMinutes, d.snoozeMinutes)
        sound = c.wakeSoundField(.sound, d.alarmSound)
    }

    public var uuid: UUID { AlarmID.uuid(id) }
    public var ringIDs: [String] { rings.map(\.id) }

    /// The main ring of a device (watch session or phone alarm), its backup when that's all it has; nil when
    /// the device doesn't ring.
    public func ring(on device: AlarmDevice) -> AlarmRing? {
        rings.first { $0.device == device && $0.role != .backup } ?? rings.first { $0.device == device }
    }

    /// "Tomorrow 06:45 · smart from 06:20".
    public func text(now: Date, clock: DayClock) -> String {
        var text = AlarmPlanner.relativeDay(wakeDay, now: now, clock: clock) + " " + ClockMinutes.text(wakeMinutes)
        if let smart = smartWindowStart {
            text += " · smart from " + ClockMinutes.text(clock.minutesAfterMidnight(smart))
        }
        return text
    }
}

/// One morning in the alarm week: the plan, and the alarm if it rings.
public struct AlarmDay: Equatable, Sendable, Identifiable {
    public var wakeDay: String
    public var plan: NightPlan
    public var occurrence: AlarmOccurrence?
    /// The regular alarm is skipped for this morning.
    public var isSkipped: Bool
    /// The morning has a one-off change (time or skip).
    public var isOverride: Bool

    public init(wakeDay: String, plan: NightPlan, occurrence: AlarmOccurrence?, isSkipped: Bool, isOverride: Bool) {
        self.wakeDay = wakeDay
        self.plan = plan
        self.occurrence = occurrence
        self.isSkipped = isSkipped
        self.isOverride = isOverride
    }

    public var id: String { wakeDay }
}

/// A snoozed alarm.
public struct AlarmSnooze: Codable, Equatable, Sendable {
    public var until: Date
    /// 1 for the first snooze of the morning.
    public var count: Int
    /// The rings that replace the stopped ones (new ids per snooze, so a late cancel can't hit the next one).
    public var rings: [AlarmRing]
    /// "Snoozed until 06:59".
    public var text: String

    public init(until: Date, count: Int, rings: [AlarmRing], text: String) {
        self.until = until
        self.count = count
        self.rings = rings
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        until = c.wakeSoundField(.until, Date(timeIntervalSince1970: 0))
        count = c.wakeSoundField(.count, 1)
        rings = c.wakeSoundField(.rings, [])
        text = c.wakeSoundField(.text, "")
    }
}

/// What to change in the scheduled alarms of a device.
public struct AlarmRingDiff: Equatable, Sendable {
    /// Scheduled rings that are gone or changed: cancel them (by `uuid`).
    public var cancel: [AlarmRing]
    /// Wanted rings that aren't scheduled as they are: schedule them (after the cancels – a moved ring keeps
    /// its id).
    public var schedule: [AlarmRing]

    public init(cancel: [AlarmRing], schedule: [AlarmRing]) {
        self.cancel = cancel
        self.schedule = schedule
    }

    public var isEmpty: Bool { cancel.isEmpty && schedule.isEmpty }
}

public enum AlarmPlanner {
    /// A watch smart alarm session lasts 30 minutes from its start; the window stays ≤ 25 minutes so the haptic
    /// loop still has 5 minutes after the wake time before the session expires (watchOS WKExtendedRuntimeSession).
    public static let maxWatchWindowMinutes = 25
    /// The days `upcoming` and `week` look ahead by default.
    public static let horizonDays = 7

    /// The moment `minutes` after midnight of `day` on the wall clock – 06:45 stays 06:45 on the mornings the
    /// clocks change (adding 405 minutes to midnight would land on 07:45 or 05:45 there). Minutes outside
    /// 0..<1440 move to the days before/after (up to a year; nil beyond). A time that doesn't exist (02:30 when
    /// the clocks jump) comes out as the calendar resolves it (03:30).
    public static func wakeDate(day: String, minutes: Int, clock: DayClock) -> Date? {
        guard (-366 * 1440 ... 366 * 1440).contains(minutes) else { return nil }
        let dayOffset = Int((Double(minutes) / 1440).rounded(.down))
        let target = dayOffset == 0 ? day : clock.day(day, adding: dayOffset)
        let m = minutes - dayOffset * 1440
        let parts = target.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, clock.startOfDay(target) != nil else { return nil }
        return clock.calendar.date(from: DateComponents(timeZone: clock.timeZone, year: parts[0], month: parts[1],
                                                        day: parts[2], hour: m / 60, minute: m % 60))
    }

    // MARK: Plans

    /// The morning of `wakeDay`: plan, override and alarm.
    public static func day(_ wakeDay: String, settings: SerenaSettings, clock: DayClock) -> AlarmDay {
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        let override = settings.overrides.first { $0.wakeDay == wakeDay }
        let regular = settings.scheduleDay(weekday: clock.weekday(wakeDay)).alarmOn
        return AlarmDay(wakeDay: wakeDay, plan: plan, occurrence: occurrence(wakeDay, settings: settings, clock: clock),
                        isSkipped: regular && !plan.alarmOn && override?.skip == true, isOverride: override != nil)
    }

    /// The alarm of `wakeDay`, nil when it doesn't ring.
    ///
    /// - watch: one watch ring, smart window capped at `maxWatchWindowMinutes`.
    /// - phone: one iPhone ring; its smart window needs the night recording – AlarmKit itself rings at the
    ///   wake time.
    /// - both: watch (smart) and iPhone (at the wake time) together.
    /// - watchWithPhoneBackup: the watch, then the iPhone `phoneBackupDelayMinutes` after the wake time
    ///   (at least 1 – the watch can't cancel its own session from the background, so the phone must come
    ///   second to avoid a double alarm).
    public static func occurrence(_ wakeDay: String, settings: SerenaSettings, clock: DayClock) -> AlarmOccurrence? {
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        guard plan.alarmOn, let wakeAt = wakeDate(day: wakeDay, minutes: plan.wake, clock: clock) else { return nil }
        let id = "serena.alarm." + wakeDay
        let window = settings.smartWake ? max(0, settings.smartWindowMinutes) : 0
        func smartStart(_ minutes: Int) -> Date? {
            minutes > 0 ? wakeAt.addingTimeInterval(-Double(minutes) * 60) : nil
        }
        let watchSmart = smartStart(min(window, maxWatchWindowMinutes))
        var rings: [AlarmRing] = []
        var backupAt: Date?
        switch settings.alarmDevices {
        case .watch:
            rings = [AlarmRing(id: id + ".watch", device: .watch, role: .main, at: wakeAt, smartFrom: watchSmart)]
        case .phone:
            rings = [AlarmRing(id: id + ".phone", device: .phone, role: .main, at: wakeAt, smartFrom: smartStart(window))]
        case .both:
            rings = [AlarmRing(id: id + ".watch", device: .watch, role: .main, at: wakeAt, smartFrom: watchSmart),
                     AlarmRing(id: id + ".phone", device: .phone, role: .main, at: wakeAt)]
        case .watchWithPhoneBackup:
            let backup = wakeAt.addingTimeInterval(Double(max(1, settings.phoneBackupDelayMinutes)) * 60)
            backupAt = backup
            rings = [AlarmRing(id: id + ".watch", device: .watch, role: .main, at: wakeAt, smartFrom: watchSmart),
                     AlarmRing(id: id + ".phone-backup", device: .phone, role: .backup, at: backup)]
        }
        let override = settings.overrides.first { $0.wakeDay == wakeDay }
        return AlarmOccurrence(id: id, wakeDay: wakeDay, wakeMinutes: plan.wake, wakeAt: wakeAt,
                               smartWindowStart: rings.compactMap(\.smartFrom).min(), devices: settings.alarmDevices,
                               rings: rings, backupAt: backupAt, isOverride: override?.wake != nil,
                               snoozeMinutes: max(1, settings.snoozeMinutes), sound: settings.alarmSound)
    }

    /// The wake day of the coming morning: today until today's wake time has passed, then tomorrow.
    public static func comingWakeDay(settings: SerenaSettings, now: Date, clock: DayClock) -> String {
        let today = clock.day(now)
        let plan = settings.plan(wakeDay: today, clock: clock)
        if let wake = wakeDate(day: today, minutes: plan.wake, clock: clock), now < wake { return today }
        return clock.day(today, adding: 1)
    }

    /// The next alarm that hasn't reached its wake time yet (within `horizonDays + 1` days).
    public static func nextAlarm(settings: SerenaSettings, now: Date, clock: DayClock) -> AlarmOccurrence? {
        let today = clock.day(now)
        for offset in 0...(horizonDays + 1) {
            if let next = occurrence(clock.day(today, adding: offset), settings: settings, clock: clock), next.wakeAt > now {
                return next
            }
        }
        return nil
    }

    /// The mornings from the coming one on (`days` of them), alarm or not.
    public static func week(settings: SerenaSettings, now: Date, days: Int = horizonDays, clock: DayClock) -> [AlarmDay] {
        let first = comingWakeDay(settings: settings, now: now, clock: clock)
        return (0..<max(0, days)).map { day(clock.day(first, adding: $0), settings: settings, clock: clock) }
    }

    /// The alarms of the coming `days` mornings.
    public static func upcoming(settings: SerenaSettings, now: Date, days: Int = horizonDays,
                                clock: DayClock) -> [AlarmOccurrence] {
        week(settings: settings, now: now, days: days, clock: clock).compactMap(\.occurrence).filter { $0.wakeAt > now }
    }

    /// Every ring one device has to schedule for the coming mornings (the phone: AlarmKit alarms; the watch:
    /// the first one is the session to arm – watchOS allows one scheduled session at a time), in time order.
    ///
    /// Rings of a morning whose wake time has passed stay in while they are ahead – the iPhone backup minutes
    /// after the wake time must not be cancelled by a resync at 06:46. Pass the ids of rings already cancelled
    /// (`ringsToCancel`) or of occurrences already stopped in `excluding`, so they aren't scheduled again.
    public static func rings(on device: AlarmDevice, settings: SerenaSettings, now: Date, days: Int = horizonDays,
                             excluding: Set<String> = [], clock: DayClock) -> [AlarmRing] {
        guard days > 0 else { return [] }
        let first = comingWakeDay(settings: settings, now: now, clock: clock)
        return (-1..<days).compactMap { occurrence(clock.day(first, adding: $0), settings: settings, clock: clock) }
            .filter { !excluding.contains($0.id) }
            .flatMap(\.rings)
            .filter { $0.device == device && $0.at > now && !excluding.contains($0.id) }
            .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    /// What to cancel and schedule so the scheduled rings match the wanted ones (same id and time = untouched).
    public static func diff(scheduled: [AlarmRing], wanted: [AlarmRing]) -> AlarmRingDiff {
        let wantedByID = Dictionary(wanted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scheduledByID = Dictionary(scheduled.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return AlarmRingDiff(cancel: scheduled.filter { wantedByID[$0.id] != $0 },
                             schedule: wanted.filter { scheduledByID[$0.id] != $0 })
    }

    /// The rings to cancel once the alarm was stopped on `device`: the other device's rings of the morning
    /// (the iPhone backup after the watch was stopped, the partner ring of "both"), including those of a snooze.
    public static func ringsToCancel(_ occurrence: AlarmOccurrence, stoppedOn device: AlarmDevice,
                                     snooze: AlarmSnooze? = nil) -> [AlarmRing] {
        (occurrence.rings + (snooze?.rings ?? [])).filter { $0.device != device }
    }

    // MARK: Snooze

    /// Snoozing at `now`: the devices of the alarm ring again after `snoozeMinutes` (the iPhone backup follows the
    /// watch again). `count` is this snooze's number (1, 2, …) – it keeps the ids of repeated snoozes apart.
    public static func snooze(_ occurrence: AlarmOccurrence, at now: Date, count: Int = 1, clock: DayClock) -> AlarmSnooze {
        let until = now.addingTimeInterval(Double(max(1, occurrence.snoozeMinutes)) * 60)
        let id = occurrence.id + ".snooze\(max(1, count))"
        var rings: [AlarmRing] = []
        if occurrence.devices.usesWatch {
            rings.append(AlarmRing(id: id + ".watch", device: .watch, role: .snooze, at: until))
        }
        switch occurrence.devices {
        case .phone, .both:
            rings.append(AlarmRing(id: id + ".phone", device: .phone, role: .snooze, at: until))
        case .watchWithPhoneBackup:
            let delay = occurrence.backupAt.map { $0.timeIntervalSince(occurrence.wakeAt) } ?? 300
            rings.append(AlarmRing(id: id + ".phone-backup", device: .phone, role: .backup,
                                   at: until.addingTimeInterval(delay)))
        case .watch:
            break
        }
        return AlarmSnooze(until: until, count: max(1, count), rings: rings,
                           text: "Snoozed until " + ClockMinutes.text(clock.minutesAfterMidnight(until)))
    }

    // MARK: One-off changes (each returns new settings)

    /// No alarm on the morning of `wakeDay`.
    public static func skip(_ wakeDay: String, in settings: SerenaSettings, now: Date, clock: DayClock) -> SerenaSettings {
        var s = settings
        s.overrides.removeAll { $0.wakeDay == wakeDay }
        if s.plan(wakeDay: wakeDay, clock: clock).alarmOn {
            s.overrides.append(AlarmOverride(wakeDay: wakeDay, skip: true))
        }
        return finished(s, now: now, clock: clock)
    }

    /// Skips the next alarm (unchanged settings when there is none).
    public static func skipNext(in settings: SerenaSettings, now: Date, clock: DayClock) -> SerenaSettings {
        guard let next = nextAlarm(settings: settings, now: now, clock: clock) else { return settings }
        return skip(next.wakeDay, in: settings, now: now, clock: clock)
    }

    /// The alarm of `wakeDay` at `wake` (minutes after midnight) – also on a morning without a regular alarm.
    /// Setting the regular time again removes the one-off change.
    public static func setWake(_ wake: Int, for wakeDay: String, in settings: SerenaSettings, now: Date,
                               clock: DayClock) -> SerenaSettings {
        var s = settings
        s.overrides.removeAll { $0.wakeDay == wakeDay }
        let regular = s.scheduleDay(weekday: clock.weekday(wakeDay))
        let minutes = ((wake % 1440) + 1440) % 1440
        if !(regular.alarmOn && regular.wake == minutes) {
            s.overrides.append(AlarmOverride(wakeDay: wakeDay, wake: minutes))
        }
        return finished(s, now: now, clock: clock)
    }

    /// Back to the regular schedule for `wakeDay`.
    public static func clearOverride(_ wakeDay: String, in settings: SerenaSettings, now: Date,
                                     clock: DayClock) -> SerenaSettings {
        var s = settings
        s.overrides.removeAll { $0.wakeDay == wakeDay }
        return finished(s, now: now, clock: clock)
    }

    private static func finished(_ settings: SerenaSettings, now: Date, clock: DayClock) -> SerenaSettings {
        var s = settings
        s.pruneOverrides(today: clock.day(now))
        s.overrides.sort { $0.wakeDay < $1.wakeDay }
        s.modifiedAt = now
        return s
    }

    // MARK: Texts

    /// "Today", "Tomorrow", "Saturday" (within the coming 6 days), else "Mon 30 Nov"; a text that isn't a day
    /// comes back unchanged.
    public static func relativeDay(_ wakeDay: String, now: Date, clock: DayClock) -> String {
        guard BinisoftExchange.isDay(wakeDay) else { return wakeDay }
        let offset = clock.daysBetween(clock.day(now), wakeDay)
        let weekday = clock.weekday(wakeDay)
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case 2...6: return ScheduleDay.weekdayNames[weekday - 1]
        default:
            let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let parts = wakeDay.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, (1...12).contains(parts[1]) else { return wakeDay }
            return "\(days[weekday - 1]) \(parts[2]) \(months[parts[1] - 1])"
        }
    }

    /// One morning: "Tomorrow 06:45 · smart from 06:20", "No alarm tomorrow", "No alarm on Saturday – skipped".
    public static func text(_ day: AlarmDay, now: Date, clock: DayClock) -> String {
        if let occurrence = day.occurrence { return occurrence.text(now: now, clock: clock) }
        let offset = clock.daysBetween(clock.day(now), day.wakeDay)
        let relative = relativeDay(day.wakeDay, now: now, clock: clock)
        let phrase = offset == 0 || offset == 1 ? relative.lowercased() : "on " + relative
        return "No alarm " + phrase + (day.isSkipped ? " – skipped" : "")
    }

    /// The coming morning, for the home screen and widgets.
    public static func comingText(settings: SerenaSettings, now: Date, clock: DayClock) -> String {
        let wakeDay = comingWakeDay(settings: settings, now: now, clock: clock)
        return text(day(wakeDay, settings: settings, clock: clock), now: now, clock: clock)
    }

    /// The next alarm, whenever it is: "Monday 06:45 · smart from 06:20", or "No alarm in the next 7 days".
    public static func nextAlarmText(settings: SerenaSettings, now: Date, clock: DayClock) -> String {
        guard let next = nextAlarm(settings: settings, now: now, clock: clock),
              clock.daysBetween(clock.day(now), next.wakeDay) <= horizonDays else {
            return "No alarm in the next \(horizonDays) days"
        }
        return next.text(now: now, clock: clock)
    }
}

/// Deterministic UUIDs from ids, so the iPhone and the watch name the same alarm the same way without
/// exchanging anything: a version-8 UUID (RFC 9562, "custom") filled from two FNV-1a 64-bit hashes of the id
/// (Fowler–Noll–Vo; no CryptoKit needed, so it builds on Linux too). Not a security token – just a stable name.
public enum AlarmID {
    public static func uuid(_ key: String) -> UUID {
        func fnv1a(_ bytes: [UInt8]) -> UInt64 {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in bytes {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            return hash
        }
        let high = fnv1a(Array(key.utf8))
        let low = fnv1a(Array(("serena|" + key + "|uuid").utf8))
        var b = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            b[i] = UInt8(truncatingIfNeeded: high >> UInt64(56 - 8 * i))
            b[8 + i] = UInt8(truncatingIfNeeded: low >> UInt64(56 - 8 * i))
        }
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// The UUID of one ring: `AlarmID.uuid(wakeDay: "2026-11-23", kind: "watch")` = `AlarmRing.uuid` of the
    /// watch ring that morning. Kinds: "watch", "phone", "phone-backup", "snooze1.watch", …
    public static func uuid(wakeDay: String, kind: String) -> UUID {
        uuid("serena.alarm." + wakeDay + "." + kind)
    }
}
