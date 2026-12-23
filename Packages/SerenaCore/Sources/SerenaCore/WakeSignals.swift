import Foundation

// Wake-up signs: how Serena knows that the person is up in the morning – for Hera's wake.json
// (HeraWakeFormat.swift) and Serena's own night message. Pure rules on plain values, so they run in the Linux
// tests; the iPhone's WakeService feeds them and keeps `WakeState` on the device (never synced, never in the
// settings, never an Apple Health value – only times of signs Serena saw herself).
//
// The rules in short:
// - Only signs from the morning count: an alarm stop always (the alarm defines the morning); "Ich bin wach" and
//   the check-in from `explicitStart`; Serena opened (and touched) from `morningStart`, and only with a night open
//   since before then (at least three hours) or an Apple Health night for the day. Nothing from 12:00 on (naps).
// - The earliest sign of a wake day wins, but only within the first five minutes: later it stays, so a message
//   built on it is never contradicted.
// - A snooze, or "Ins Bett" again within three hours of the wake-up, clears it; after a clear only signs that
//   happened later count. A clear older than the wake-up it would clear is ignored (late delivery).

/// What told Serena that the person is up. The raw values are wake.json's `by`.
public enum WakeSignalKind: String, Codable, CaseIterable, Sendable {
    /// The alarm was stopped on Apple Watch (Stopp, double tap, the system alert, "Ich bin wach" while ringing
    /// or snoozed).
    case alarmWatch
    /// The iPhone alarm (AlarmKit) was stopped.
    case alarmPhone
    /// "Ich bin wach" on the iPhone or the watch – recorded only when it closed a diary night.
    case button
    /// A morning check-in was saved.
    case checkIn
    /// Serena was opened in the morning and the person touched it (a tap, a scroll): time in front alone doesn't
    /// count, the screen may just not have locked yet.
    case opened
    /// Reserved for an answer to a watch question after the alarm (not built).
    case watchAnswer

    /// The alarm was stopped: it counts at any hour, because the alarm defines the morning.
    public var isAlarm: Bool { self == .alarmWatch || self == .alarmPhone }
}

/// One sign of being up.
public struct WakeSign: Codable, Equatable, Sendable {
    public var kind: WakeSignalKind
    /// When it happened – the stop, the tap, the opening – not when Serena heard of it.
    public var at: Date
    /// The wake day the sign names: the alarm's morning, the check-in's day. Nil: worked out from `at`.
    public var wakeDay: String?

    public init(kind: WakeSignalKind, at: Date, wakeDay: String? = nil) {
        self.kind = kind
        self.at = at
        self.wakeDay = wakeDay
    }
}

/// The device's wake-up state: one wake day at a time. Every field is optional and decoded on its own, so an
/// older or newer build's JSON always reads (a value it can't read is left out).
public struct WakeState: Codable, Equatable, Sendable {
    /// The wake day the state is about.
    public var day: String?
    /// The first sign of being up that day; nil before it or after a clear.
    public var awakeAt: Date?
    public var by: WakeSignalKind?
    /// The latest clear (snooze, back in bed): signs from before it no longer count.
    public var clearedAt: Date?
    /// The day's alarm stop after a wake-up by "opened" (in the smart window, before the ring time, which leaves
    /// the diary night open): the diary nights still open are closed at this stop (`WakeRules.closing`). A sign
    /// time, never a Health value.
    public var alarmStopAt: Date?

    public init(day: String? = nil, awakeAt: Date? = nil, by: WakeSignalKind? = nil, clearedAt: Date? = nil,
                alarmStopAt: Date? = nil) {
        self.day = day
        self.awakeAt = awakeAt
        self.by = by
        self.clearedAt = clearedAt
        self.alarmStopAt = alarmStopAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil
        awakeAt = (try? c.decodeIfPresent(Date.self, forKey: .awakeAt)) ?? nil
        by = (try? c.decodeIfPresent(WakeSignalKind.self, forKey: .by)) ?? nil
        clearedAt = (try? c.decodeIfPresent(Date.self, forKey: .clearedAt)) ?? nil
        alarmStopAt = (try? c.decodeIfPresent(Date.self, forKey: .alarmStopAt)) ?? nil
    }

    enum CodingKeys: String, CodingKey { case day, awakeAt, by, clearedAt, alarmStopAt }

    /// The wake-up of `day`, if Serena has one.
    public func awake(on day: String) -> Date? {
        self.day == day ? awakeAt : nil
    }
}

/// What the rules need to know besides the state – plain values from the app.
public struct WakeContext: Sendable {
    public var settings: SerenaSettings
    /// The diary as raw records (`store.nights().map(\.log)`), not the merged nights of the analysis: only the
    /// raw records still show a second part that is open (back in bed) and where it started.
    public var nights: [NightLog]
    /// Wake days with an Apple Health night in the analysis (`NightAnalysis.night != nil`).
    public var healthNightDays: Set<String>
    public var now: Date
    /// The end of a watch snooze that is running (`AlarmSnooze.until`); nil without one.
    public var snoozeUntil: Date?

    public init(settings: SerenaSettings, nights: [NightLog] = [], healthNightDays: Set<String> = [], now: Date,
                snoozeUntil: Date? = nil) {
        self.settings = settings
        self.nights = nights
        self.healthNightDays = healthNightDays
        self.now = now
        self.snoozeUntil = snoozeUntil
    }

    /// The diary night open at `now`, by the diary's own rule (`NightFlow.openNight`: started, not ended, less
    /// than 18 hours ago) – the same night "Ich bin wach" would close.
    public var openNight: NightLog? {
        NightFlow.openNight(at: now, nights: nights)
    }
}

/// What the diary says about the wake state after a save or a sync (`WakeRules.reconciled`). Never both.
public struct WakeReconciliation: Equatable, Sendable {
    /// The new state when the diary clears the wake-up (back in bed within three hours); nil when it stays.
    public var state: WakeState?
    /// Open nights of the wake day that started before the wake-up and arrived later (another device's
    /// "Ins Bett" through iCloud), closed at the wake-up. Apply each to the record with its id.
    public var closed: [NightLog]

    public init(state: WakeState? = nil, closed: [NightLog] = []) {
        self.state = state
        self.closed = closed
    }

    public var isEmpty: Bool { state == nil && closed.isEmpty }
}

public enum WakeRules {
    /// A sign or clear older than this is dropped (a late delivery from another day).
    public static let staleAfter: TimeInterval = 18 * 3600
    /// A sign or clear this far in the future still counts (another device's clock).
    public static let futureSlack: TimeInterval = 5 * 60
    /// An earlier sign replaces the wake-up only while it is less than this old – before any message about the
    /// morning could have gone out (Hera's comes at the wake-up + 5 min).
    public static let earlierSignWithin: TimeInterval = 5 * 60
    /// "opened" needs a diary night open at least this long.
    public static let openedMinimumNight: TimeInterval = 3 * 3600
    /// Without an Apple Health night yet, the app may keep an opening as a candidate this long and ask again
    /// when the analysis changed (with the moment of the touch as `at`). "opened" itself counts only once the
    /// person touched Serena with the window up: time in front alone doesn't (the shortest Auto-Lock is 30 s,
    /// and "Nie" exists), nor do unlocking straight into Serena, Control Center or Face ID. The app enforces it.
    public static let openedCandidateWindow: TimeInterval = 10 * 60
    /// The morning starts at 05:00 at the earliest without an alarm (`BuddyPhase.morningHour`).
    public static let earliestExplicitHour = BuddyPhase.morningHour
    /// No sign counts from 12:00 on (`DayClock.nightEndHour`): that's a nap.
    public static let morningEndHour = DayClock.nightEndHour
    /// From 18:00 on the file speaks of tomorrow (`DayClock.nightStartHour`).
    public static let fileDayHour = DayClock.nightStartHour
    /// The planned wake time minus this is where a morning without an alarm can start.
    public static let planLead: TimeInterval = 60 * 60

    // MARK: The morning

    /// Where the morning starts for "opened":
    /// - with an alarm that morning, the start of its smart window, else its wake time;
    /// - without one, the later of 05:00 and the planned wake time − 60 min (the plan has a wake time even with
    ///   the alarm off), so a weekend's 06:00 phone check doesn't count when the plan says 08:00.
    public static func morningStart(wakeDay: String, settings: SerenaSettings, clock: DayClock) -> Date? {
        if let occurrence = AlarmPlanner.occurrence(wakeDay, settings: settings, clock: clock) {
            return occurrence.smartWindowStart ?? occurrence.wakeAt
        }
        guard let five = clock.date(day: wakeDay, minutes: earliestExplicitHour * 60) else { return nil }
        guard let lead = planWake(wakeDay: wakeDay, settings: settings, clock: clock)?.addingTimeInterval(-planLead)
        else { return five }
        return max(five, lead)
    }

    /// From when an explicit sign ("Ich bin wach", the check-in) counts: the earliest of 05:00, the planned wake
    /// time − 60 min and `morningStart` – so an early tap before a 05:15 plan still counts, a 03:00 one doesn't.
    public static func explicitStart(wakeDay: String, settings: SerenaSettings, clock: DayClock) -> Date? {
        guard let five = clock.date(day: wakeDay, minutes: earliestExplicitHour * 60) else { return nil }
        var start = five
        if let lead = planWake(wakeDay: wakeDay, settings: settings, clock: clock)?.addingTimeInterval(-planLead) {
            start = min(start, lead)
        }
        if let morning = morningStart(wakeDay: wakeDay, settings: settings, clock: clock) {
            start = min(start, morning)
        }
        return start
    }

    /// 12:00 on the wake day: no sign counts from then on.
    public static func morningEnd(wakeDay: String, clock: DayClock) -> Date? {
        clock.date(day: wakeDay, minutes: morningEndHour * 60)
    }

    /// When the alarm of `wakeDay` rings at the latest – its wake time, or the end of a running snooze if that
    /// is later; nil on a morning without an alarm.
    public static func ringTime(wakeDay: String, settings: SerenaSettings, snoozeUntil: Date? = nil,
                                clock: DayClock) -> Date? {
        guard let occurrence = AlarmPlanner.occurrence(wakeDay, settings: settings, clock: clock) else { return nil }
        guard let snoozeUntil else { return occurrence.wakeAt }
        return max(occurrence.wakeAt, snoozeUntil)
    }

    /// Whether an accepted "opened" may also close the open diary night. On an alarm morning not before the
    /// ring time: opening Serena in the smart window still counts as a sign, but the person may go back to
    /// sleep, so the diary waits for the alarm's stop.
    public static func openedClosesDiary(_ sign: WakeSign, context: WakeContext, clock: DayClock) -> Bool {
        guard let day = signDay(sign, clock: clock) else { return false }
        guard let ring = ringTime(wakeDay: day, settings: context.settings, snoozeUntil: context.snoozeUntil,
                                  clock: clock) else { return true }
        return sign.at >= ring
    }

    /// The wake day a sign belongs to: an alarm stop names its morning (falling back to its time); every other
    /// sign the night that ends at its time – nil from 12:00 to 18:00 (a nap).
    public static func signDay(_ sign: WakeSign, clock: DayClock) -> String? {
        if sign.kind.isAlarm, let day = sign.wakeDay {
            // The alarm's morning, within a day of the stop (a snooze past midnight); anything else is broken.
            guard BinisoftExchange.isDay(day), abs(clock.daysBetween(clock.day(sign.at), day)) <= 1 else { return nil }
            return day
        }
        return clock.wakeDay(forNightEndingAt: sign.at)
    }

    // MARK: Signs and clears

    /// The state after `sign`, or nil when the sign doesn't count or changes nothing.
    ///
    /// - Dropped: older than `staleAfter`, more than `futureSlack` ahead, outside its kind's window, for a wake day
    ///   older than the state's, or from before the day's last clear.
    /// - The first sign of a day sets the wake-up. An earlier one replaces it only while the wake-up is less than
    ///   `earlierSignWithin` old (a watch stop that arrives after "opened"); after that it stays.
    /// - An alarm stop that doesn't replace a wake-up by "opened" is kept as `alarmStopAt`: the diary night ends
    ///   there (`closing`).
    public static func accept(_ sign: WakeSign, state: WakeState, context: WakeContext, clock: DayClock) -> WakeState? {
        let now = context.now
        guard now.timeIntervalSince(sign.at) <= staleAfter, sign.at.timeIntervalSince(now) <= futureSlack,
              let day = signDay(sign, clock: clock), counts(sign, day: day, context: context, clock: clock) else {
            return nil
        }
        if let current = state.day, current > day { return nil }
        guard state.day == day else { return WakeState(day: day, awakeAt: sign.at, by: sign.kind) }
        if let cleared = state.clearedAt, sign.at < cleared { return nil }
        if let awake = state.awakeAt {
            guard sign.at < awake, now < awake.addingTimeInterval(earlierSignWithin) else {
                guard sign.kind.isAlarm, state.by == .opened, state.alarmStopAt == nil else { return nil }
                var next = state
                next.alarmStopAt = sign.at
                return next
            }
        }
        var next = state
        next.awakeAt = sign.at
        next.by = sign.kind
        return next
    }

    /// The per-kind window of a sign of `day`.
    static func counts(_ sign: WakeSign, day: String, context: WakeContext, clock: DayClock) -> Bool {
        let settings = context.settings
        guard let end = morningEnd(wakeDay: day, clock: clock) else { return false }
        switch sign.kind {
        case .alarmWatch, .alarmPhone:
            return true
        case .button, .watchAnswer:
            guard let from = explicitStart(wakeDay: day, settings: settings, clock: clock) else { return false }
            return sign.at >= from && sign.at < end
        case .checkIn:
            // Only the check-in of the night that just ended, saved that morning.
            guard sign.wakeDay == nil || sign.wakeDay == day,
                  let from = explicitStart(wakeDay: day, settings: settings, clock: clock) else { return false }
            return sign.at >= from && sign.at < end
        case .opened:
            guard let from = morningStart(wakeDay: day, settings: settings, clock: clock),
                  sign.at >= from, sign.at < end else { return false }
            if context.healthNightDays.contains(day) { return true }
            // A diary night open since before the morning began, for at least three hours – not a nap, not
            // "Ins Bett" at 05:30.
            guard let night = context.openNight, night.wakeDay == day,
                  let since = night.inBedAt ?? night.sleepStart else { return false }
            return since < from && sign.at.timeIntervalSince(since) >= openedMinimumNight
        }
    }

    /// The state after a clear of `wakeDay` at `at` (a snooze, back in bed), or nil when it is ignored or changes
    /// nothing: stale or ahead like a sign, for a wake day older than the state's, earlier than the wake-up it
    /// would clear (a snooze delivered after the later stop), or not later than the day's last clear.
    public static func cleared(_ state: WakeState, wakeDay: String, at: Date, now: Date) -> WakeState? {
        guard BinisoftExchange.isDay(wakeDay), now.timeIntervalSince(at) <= staleAfter,
              at.timeIntervalSince(now) <= futureSlack else { return nil }
        if let current = state.day {
            if current > wakeDay { return nil }
            if current == wakeDay {
                if let awake = state.awakeAt {
                    guard at >= awake else { return nil }
                } else if let previous = state.clearedAt, at <= previous {
                    return nil
                }
            }
        }
        return WakeState(day: wakeDay, awakeAt: nil, by: nil, clearedAt: at)
    }

    /// "Ins Bett" at `at`: clears the wake-up only when the diary continues the night that just ended
    /// (`NightFlow.bedAction` is `.continueNight`), within `NightFlow.continueWithin` of the wake-up and before
    /// 12:00 – a 10:30 nap leaves it. Pass the raw records from before the tap. A new night for the same wake day
    /// (no diary night was closed) is cleared by `reconciled` once it is saved.
    public static func wentToBed(_ state: WakeState, at: Date, nights: [NightLog], now: Date,
                                 clock: DayClock) -> WakeState? {
        guard let day = state.day, let awake = state.awakeAt, isBackInBed(at, awakeAt: awake, clock: clock),
              case .continueNight = NightFlow.bedAction(at: at, nights: nights, clock: clock) else { return nil }
        return cleared(state, wakeDay: day, at: at, now: now)
    }

    /// The diary against the wake-up, after a save or a sync (raw records):
    /// - a night or part of the wake day that is open and started after the wake-up, within three hours and
    ///   before 12:00 (back in bed, also from another device) clears it at that start;
    /// - else, nights of the wake day still open since before the wake-up (another device's "Ins Bett" that
    ///   arrived later) are closed where `closing` says: at the wake-up, or at the alarm stop after an "opened"
    ///   wake-up; origin "alarm" after an alarm stop, else unchanged as with "Ich bin wach". `NightFlow.wakeUp`
    ///   sets `modifiedAt` to that time; the app's `apply(_:now:)` stamps the record with its own time.
    /// Nothing once the wake-up is older than `staleAfter`.
    public static func reconciled(_ state: WakeState, nights: [NightLog], now: Date, clock: DayClock) -> WakeReconciliation {
        guard let day = state.day, let awake = state.awakeAt, now.timeIntervalSince(awake) <= staleAfter else {
            return WakeReconciliation()
        }
        let open = nights.filter { $0.wakeDay == day }.compactMap { log in openSince(log).map { (log: log, since: $0) } }
        if let back = open.map(\.since).filter({ isBackInBed($0, awakeAt: awake, clock: clock) }).min(),
           let next = cleared(state, wakeDay: day, at: back, now: now) {
            return WakeReconciliation(state: next)
        }
        guard let close = closing(state) else { return WakeReconciliation() }
        let closed = open
            .filter { $0.since < close.at && close.at.timeIntervalSince($0.since) < staleAfter }
            .map { NightFlow.wakeUp($0.log, at: close.at, origin: close.origin, clock: clock) }
        return WakeReconciliation(closed: closed)
    }

    /// Where the diary night of the wake-up ends, and with which origin: at the alarm stop after a wake-up by
    /// "opened" (`alarmStopAt`), origin "alarm"; else at the wake-up – origin "alarm" after an alarm stop, else
    /// nil (the record keeps its own, as with "Ich bin wach"). Nil without a wake-up.
    public static func closing(_ state: WakeState) -> (at: Date, origin: NightOrigin?)? {
        guard let awake = state.awakeAt else { return nil }
        if state.by == .opened, let stop = state.alarmStopAt { return (stop, .alarm) }
        return (awake, state.by?.isAlarm == true ? .alarm : nil)
    }

    /// A closed diary night that came in through sync (the watch's own close, an iPad tap) as a sign: by
    /// `alarmWatch` when the alarm closed it, else `button`, at its wake-up – when that lies in
    /// [`explicitStart`, 12:00) of its wake day. Diary times are the person's own, never Apple Health values.
    /// The caller leaves out nights this iPhone closed itself.
    public static func syncedSign(_ night: NightLog, settings: SerenaSettings, clock: DayClock) -> WakeSign? {
        guard let woke = night.wokeAt, clock.wakeDay(forNightEndingAt: woke) == night.wakeDay,
              let from = explicitStart(wakeDay: night.wakeDay, settings: settings, clock: clock),
              let end = morningEnd(wakeDay: night.wakeDay, clock: clock), woke >= from, woke < end else { return nil }
        return WakeSign(kind: night.origin == .alarm ? .alarmWatch : .button, at: woke, wakeDay: night.wakeDay)
    }

    /// Back in bed at `start` after the wake-up: not before it, within `NightFlow.continueWithin` and before 12:00.
    static func isBackInBed(_ start: Date, awakeAt: Date, clock: DayClock) -> Bool {
        start >= awakeAt && start.timeIntervalSince(awakeAt) <= NightFlow.continueWithin
            && clock.hour(start) < DayClock.nightEndHour
    }

    /// Where the open piece of a record started: the last part of a night continued after getting up, else the
    /// night's start; nil when the record has ended or holds no time.
    static func openSince(_ log: NightLog) -> Date? {
        guard log.wokeAt == nil else { return nil }
        if let last = log.parts.last {
            return last.end <= last.start ? last.start : nil
        }
        return log.inBedAt ?? log.asleepAt
    }

    // MARK: The file

    /// The wake day wake.json speaks of: the open night's, else today until 18:00 and tomorrow from then on.
    public static func fileDay(now: Date, openNight: NightLog?, clock: DayClock) -> String {
        if let openNight { return openNight.wakeDay }
        let today = clock.day(now)
        return clock.hour(now) < fileDayHour ? today : clock.day(today, adding: 1)
    }

    /// The next alarm that hasn't rung yet: the end of a running watch snooze, else the plan's next alarm (the
    /// earlier of the two); nil without either. `stoppedDay`: a wake day whose alarm was stopped already – a
    /// smart ring stopped before the wake time is over, though its wake time is still ahead.
    public static func nextAlarm(settings: SerenaSettings, now: Date, snoozeUntil: Date? = nil, stoppedDay: String? = nil,
                                 clock: DayClock) -> Date? {
        var occurrence = AlarmPlanner.nextAlarm(settings: settings, now: now, clock: clock)
        if let stopped = occurrence, stopped.wakeDay == stoppedDay {
            occurrence = AlarmPlanner.nextAlarm(settings: settings, now: max(now, stopped.wakeAt), clock: clock)
        }
        let planned = occurrence?.wakeAt
        guard let snoozeUntil, snoozeUntil > now else { return planned }
        return min(snoozeUntil, planned ?? snoozeUntil)
    }

    /// The wake day whose alarm was stopped: the state's, when its wake-up is an alarm stop or an alarm stop
    /// followed "opened".
    static func stoppedDay(_ state: WakeState) -> String? {
        guard state.awakeAt != nil, state.by?.isAlarm == true || state.alarmStopAt != nil else { return nil }
        return state.day
    }

    /// wake.json for `state` at `context.now`: `awakeAt` and `by` only when the state is about the file's day;
    /// `nextAlarm` from the plan or the snooze, never the morning's own alarm once it was stopped. Its inputs are
    /// sign times and settings – never a Health value.
    public static func file(_ state: WakeState, context: WakeContext, clock: DayClock) -> HeraWakeFile {
        let day = fileDay(now: context.now, openNight: context.openNight, clock: clock)
        let awake = state.awake(on: day)
        let next = nextAlarm(settings: context.settings, now: context.now, snoozeUntil: context.snoozeUntil,
                             stoppedDay: stoppedDay(state), clock: clock)
        return HeraWakeFile(day: day, awakeAt: awake.map(clock.stamp), by: awake == nil ? nil : state.by?.rawValue,
                            writtenAt: clock.stamp(context.now), nextAlarm: next.map(clock.stamp))
    }

    /// The planned wake time of `wakeDay` (also with the alarm off), on the wall clock.
    static func planWake(wakeDay: String, settings: SerenaSettings, clock: DayClock) -> Date? {
        AlarmPlanner.wakeDate(day: wakeDay, minutes: settings.plan(wakeDay: wakeDay, clock: clock).wake, clock: clock)
    }
}
