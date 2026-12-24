import Foundation

// Editing one morning's alarm on purpose (R2): the Wecker tab's morning editor works on a draft and saves
// nothing until "Fertig". "Abbrechen" simply drops the draft. Applying touches only this morning's one-off
// change (`SerenaSettings.overrides`), on the settings as they are at "Fertig", so a change the watch made
// meanwhile to anything else survives. For the same morning the last writer wins, as everywhere in the
// settings sync.

/// One morning's alarm while the editor is open: on or off and the wake time. Starts from the morning's plan
/// (one-off changes included) and remembers it, so an untouched or reverted draft writes nothing.
public struct MorningAlarmDraft: Equatable, Sendable {
    /// The wake day being edited ("2026-11-28").
    public let wakeDay: String
    /// The alarm rings on this morning.
    public var alarmOn: Bool
    /// Wake time, minutes after midnight (kept in 0..<1440). Kept while the alarm is off, so switching it on
    /// again brings the same time back.
    public var wake: Int {
        didSet { wake = Self.normalized(wake) }
    }
    /// The morning as the editor opened it.
    public let openedAlarmOn: Bool
    public let openedWake: Int

    /// The draft of `wakeDay` as the settings plan it now (`SerenaSettings.plan`: schedule plus one-off change).
    public init(wakeDay: String, settings: SerenaSettings, clock: DayClock) {
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        self.wakeDay = wakeDay
        alarmOn = plan.alarmOn
        wake = Self.normalized(plan.wake)
        openedAlarmOn = plan.alarmOn
        openedWake = Self.normalized(plan.wake)
    }

    // MARK: State

    /// The draft differs from the morning as it was opened. The wake time only counts while the alarm is on:
    /// "off at 07:30" and "off at 06:45" are the same morning. Use it for "Fertig" and to block swipe-to-dismiss.
    public var hasChanges: Bool {
        !Self.same(alarmOn, wake, openedAlarmOn, openedWake)
    }

    /// The draft is what the weekly schedule says for this morning (no one-off change needed).
    public func isRegular(settings: SerenaSettings, clock: DayClock) -> Bool {
        let regular = settings.scheduleDay(weekday: clock.weekday(wakeDay))
        return Self.same(alarmOn, wake, regular.alarmOn, Self.normalized(regular.wake))
    }

    /// "Wie im Wochenplan": the weekday's regular alarm and wake time. Only the draft changes.
    public mutating func useRegular(settings: SerenaSettings, clock: DayClock) {
        let regular = settings.scheduleDay(weekday: clock.weekday(wakeDay))
        alarmOn = regular.alarmOn
        wake = regular.wake
    }

    /// The night plan of this morning with the draft applied (bedtime and smart window from `settings`), e.g.
    /// for a preview.
    public func plan(settings: SerenaSettings, clock: DayClock) -> NightPlan {
        previewSettings(settings).plan(wakeDay: wakeDay, clock: clock)
    }

    // MARK: Saving

    /// The settings with this morning set to the draft ("Fertig"). Unchanged – same value, `modifiedAt` not
    /// touched – when the draft has no changes, or when `settings` already plan the morning this way (another
    /// device made the same change meanwhile). Otherwise `AlarmPlanner.setWake` (it drops the one-off change at
    /// the regular time) or `AlarmPlanner.skip` (no skip is stored on a morning without a regular alarm).
    public func apply(to settings: SerenaSettings, now: Date, clock: DayClock) -> SerenaSettings {
        guard hasChanges else { return settings }
        let current = settings.plan(wakeDay: wakeDay, clock: clock)
        guard !Self.same(alarmOn, wake, current.alarmOn, Self.normalized(current.wake)) else { return settings }
        return alarmOn
            ? AlarmPlanner.setWake(wake, for: wakeDay, in: settings, now: now, clock: clock)
            : AlarmPlanner.skip(wakeDay, in: settings, now: now, clock: clock)
    }

    /// Undo for one morning (the toast after "Fertig" or after a swipe): puts back the one-off change `wakeDay`
    /// had in `previous`, or none. Only that morning changes; everything else stays as in `settings`.
    /// Unchanged when the morning already is as it was.
    public static func restore(_ wakeDay: String, from previous: SerenaSettings, in settings: SerenaSettings,
                               now: Date, clock: DayClock) -> SerenaSettings {
        let before = previous.overrides.filter { $0.wakeDay == wakeDay }
        guard settings.overrides.filter({ $0.wakeDay == wakeDay }) != before else { return settings }
        var s = settings
        s.overrides.removeAll { $0.wakeDay == wakeDay }
        s.overrides.append(contentsOf: before)
        s.pruneOverrides(today: clock.day(now))
        s.overrides.sort { $0.wakeDay < $1.wakeDay }
        s.modifiedAt = now
        return s
    }

    // MARK: Texts

    /// Footer under the wheel: "Wecker um 06:30 · Weckfenster ab 06:00" (the window as the alarm will open it,
    /// on the watch at most `AlarmPlanner.maxWatchWindowMinutes`), "Wecker um 06:30" without smart wake, or
    /// "An diesem Morgen klingelt kein Wecker."
    public func summary(settings: SerenaSettings, clock: DayClock) -> String {
        guard alarmOn else { return "An diesem Morgen klingelt kein Wecker." }
        var text = "Wecker um " + ClockMinutes.text(wake)
        if let smart = AlarmPlanner.occurrence(wakeDay, settings: previewSettings(settings), clock: clock)?.smartWindowStart {
            text += " · Weckfenster ab " + ClockMinutes.text(clock.minutesAfterMidnight(smart))
        }
        return text
    }

    /// Footer under "Wie im Wochenplan": "Normal: Montag um 06:45. Änderungen hier gelten nur für diesen
    /// Morgen." or "Normal: am Sonntag kein Wecker. Änderungen hier gelten nur für diesen Morgen."
    public func regularText(settings: SerenaSettings, clock: DayClock) -> String {
        let regular = settings.scheduleDay(weekday: clock.weekday(wakeDay))
        let normal = regular.alarmOn
            ? "Normal: \(regular.name) um \(SerenaFormat.clock(regular.wake))."
            : "Normal: am \(regular.name) kein Wecker."
        return normal + " Änderungen hier gelten nur für diesen Morgen."
    }

    /// The toast after saving: "Samstag: Wecker um 07:30", "Samstag: kein Wecker" or "Samstag: wie im
    /// Wochenplan" (the day as `AlarmPlanner.relativeDay` names it: "Heute", "Morgen", "Samstag",
    /// "Mo., 30. Nov.").
    public func confirmation(settings: SerenaSettings, now: Date, clock: DayClock) -> String {
        let day = AlarmPlanner.relativeDay(wakeDay, now: now, clock: clock) + ": "
        if isRegular(settings: settings, clock: clock) { return day + "wie im Wochenplan" }
        return day + (alarmOn ? "Wecker um " + ClockMinutes.text(wake) : "kein Wecker")
    }

    /// The same toast for a change made without the editor (a swipe in the week list): the morning as
    /// `settings` plan it after the change.
    public static func confirmation(wakeDay: String, settings: SerenaSettings, now: Date, clock: DayClock) -> String {
        MorningAlarmDraft(wakeDay: wakeDay, settings: settings, clock: clock).confirmation(settings: settings, now: now,
                                                                                          clock: clock)
    }

    // MARK: Helpers

    /// `settings` with only this morning's one-off change set to the draft (no pruning, `modifiedAt` untouched).
    private func previewSettings(_ settings: SerenaSettings) -> SerenaSettings {
        var s = settings
        s.overrides.removeAll { $0.wakeDay == wakeDay }
        s.overrides.append(alarmOn ? AlarmOverride(wakeDay: wakeDay, wake: wake) : AlarmOverride(wakeDay: wakeDay, skip: true))
        return s
    }

    /// Two mornings are the same when both are off, or both ring at the same time.
    private static func same(_ onA: Bool, _ wakeA: Int, _ onB: Bool, _ wakeB: Int) -> Bool {
        onA == onB && (!onA || wakeA == wakeB)
    }

    private static func normalized(_ minutes: Int) -> Int {
        ((minutes % 1440) + 1440) % 1440
    }
}
