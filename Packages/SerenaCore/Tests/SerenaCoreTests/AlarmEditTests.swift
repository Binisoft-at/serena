import Foundation
import Testing
@testable import SerenaCore

private let editClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

@Suite("Morning alarm draft")
struct AlarmEditTests {
    let clock = editClock
    /// Sunday evening, 2026-11-22 21:00. Monday 2026-11-23 rings at 06:45 (default schedule); Saturday
    /// 2026-11-28 and Sunday 2026-11-29 are free mornings (08:00, no alarm).
    let sundayEvening = ExchangeDate.parse("2026-11-22T21:00:00+01:00")!
    let later = ExchangeDate.parse("2026-11-22T21:05:00+01:00")!
    let monday = "2026-11-23"
    let tuesday = "2026-11-24"
    let saturday = "2026-11-28"

    /// Default settings with a modification date that a write would visibly change.
    var base: SerenaSettings {
        var s = SerenaSettings()
        s.modifiedAt = ExchangeDate.parse("2026-11-20T10:00:00+01:00")!
        return s
    }

    // MARK: Opening

    @Test func opensARegularMorning() {
        let draft = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        #expect(draft.wakeDay == monday)
        #expect(draft.alarmOn)
        #expect(draft.wake == 6 * 60 + 45)
        #expect(!draft.hasChanges)
        #expect(draft.isRegular(settings: base, clock: clock))
        // The watch window is capped at 25 minutes (watch with iPhone backup by default).
        #expect(draft.summary(settings: base, clock: clock) == "Wecker um 06:45 · Weckfenster ab 06:20")
        #expect(draft.regularText(settings: base, clock: clock)
            == "Normal: Montag um 06:45. Änderungen hier gelten nur für diesen Morgen.")
        #expect(draft.confirmation(settings: base, now: sundayEvening, clock: clock) == "Morgen: wie im Wochenplan")
    }

    @Test func opensAnOverride() {
        let settings = AlarmPlanner.setWake(7 * 60 + 30, for: monday, in: base, now: sundayEvening, clock: clock)
        let draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        #expect(draft.alarmOn)
        #expect(draft.wake == 7 * 60 + 30)
        #expect(!draft.hasChanges)
        #expect(!draft.isRegular(settings: settings, clock: clock))
        #expect(draft.summary(settings: settings, clock: clock) == "Wecker um 07:30 · Weckfenster ab 07:05")
        #expect(draft.confirmation(settings: settings, now: sundayEvening, clock: clock) == "Morgen: Wecker um 07:30")
    }

    @Test func opensASkippedMorning() {
        let settings = AlarmPlanner.skip(monday, in: base, now: sundayEvening, clock: clock)
        let draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        #expect(!draft.alarmOn)
        // The time stays, so switching the alarm on again brings 06:45 back.
        #expect(draft.wake == 6 * 60 + 45)
        #expect(!draft.isRegular(settings: settings, clock: clock))
        #expect(draft.summary(settings: settings, clock: clock) == "An diesem Morgen klingelt kein Wecker.")
        #expect(draft.confirmation(settings: settings, now: sundayEvening, clock: clock) == "Morgen: kein Wecker")
    }

    @Test func opensAFreeMorning() {
        let draft = MorningAlarmDraft(wakeDay: saturday, settings: base, clock: clock)
        #expect(!draft.alarmOn)
        #expect(draft.wake == 8 * 60)
        #expect(draft.isRegular(settings: base, clock: clock))
        #expect(draft.summary(settings: base, clock: clock) == "An diesem Morgen klingelt kein Wecker.")
        #expect(draft.regularText(settings: base, clock: clock)
            == "Normal: am Samstag kein Wecker. Änderungen hier gelten nur für diesen Morgen.")
        #expect(draft.confirmation(settings: base, now: sundayEvening, clock: clock) == "Samstag: wie im Wochenplan")
    }

    // MARK: Unchanged drafts write nothing

    @Test func unchangedDraftKeepsTheSettings() {
        let settings = base
        var draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        #expect(draft.apply(to: settings, now: later, clock: clock) == settings)

        // Changed and changed back: nothing to save.
        draft.wake = 7 * 60
        #expect(draft.hasChanges)
        draft.wake = 6 * 60 + 45
        #expect(!draft.hasChanges)
        let applied = draft.apply(to: settings, now: later, clock: clock)
        #expect(applied == settings)
        #expect(applied.modifiedAt == settings.modifiedAt)
    }

    @Test func wakeTimeDoesNotCountWhileOff() {
        let settings = AlarmPlanner.skip(monday, in: base, now: sundayEvening, clock: clock)
        var draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        draft.alarmOn = true
        draft.wake = 7 * 60 + 30
        draft.alarmOn = false
        // Off at 07:30 is the same morning as off at 06:45.
        #expect(!draft.hasChanges)
        #expect(draft.apply(to: settings, now: later, clock: clock) == settings)
    }

    @Test func unchangedDraftDoesNotUndoAChangeFromElsewhere() {
        let opened = base
        let draft = MorningAlarmDraft(wakeDay: monday, settings: opened, clock: clock)
        // Meanwhile the watch skipped Monday.
        let synced = AlarmPlanner.skip(monday, in: opened, now: sundayEvening, clock: clock)
        #expect(draft.apply(to: synced, now: later, clock: clock) == synced)
    }

    @Test func sameChangeFromElsewhereWritesNothing() {
        var draft = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        draft.wake = 7 * 60 + 30
        let synced = AlarmPlanner.setWake(7 * 60 + 30, for: monday, in: base, now: sundayEvening, clock: clock)
        let applied = draft.apply(to: synced, now: later, clock: clock)
        #expect(applied == synced)
        #expect(applied.modifiedAt == sundayEvening)
    }

    // MARK: Saving

    @Test func switchingOffStoresASkip() {
        var draft = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        draft.alarmOn = false
        #expect(draft.hasChanges)
        #expect(draft.summary(settings: base, clock: clock) == "An diesem Morgen klingelt kein Wecker.")
        let applied = draft.apply(to: base, now: later, clock: clock)
        #expect(applied.overrides == [AlarmOverride(wakeDay: monday, skip: true)])
        #expect(applied.modifiedAt == later)
        #expect(AlarmPlanner.day(monday, settings: applied, clock: clock).isSkipped)
        #expect(draft.confirmation(settings: applied, now: later, clock: clock) == "Morgen: kein Wecker")
    }

    @Test func newTimeStoresAnOverride() throws {
        var draft = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        draft.wake = 6 * 60
        let applied = draft.apply(to: base, now: later, clock: clock)
        #expect(applied.overrides == [AlarmOverride(wakeDay: monday, wake: 6 * 60)])
        let occurrence = try #require(AlarmPlanner.occurrence(monday, settings: applied, clock: clock))
        #expect(occurrence.wakeAt == ExchangeDate.parse("2026-11-23T06:00:00+01:00")!)
        #expect(draft.confirmation(settings: applied, now: later, clock: clock) == "Morgen: Wecker um 06:00")
    }

    @Test func regularTimeRemovesTheOverride() {
        let settings = AlarmPlanner.setWake(7 * 60 + 30, for: monday, in: base, now: sundayEvening, clock: clock)
        var draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        draft.wake = 6 * 60 + 45
        #expect(draft.isRegular(settings: settings, clock: clock))
        let applied = draft.apply(to: settings, now: later, clock: clock)
        #expect(applied.overrides.isEmpty)
        #expect(applied.modifiedAt == later)
        #expect(draft.confirmation(settings: applied, now: later, clock: clock) == "Morgen: wie im Wochenplan")
    }

    @Test func switchingOnAFreeMorningStoresAWakeOverride() throws {
        var draft = MorningAlarmDraft(wakeDay: saturday, settings: base, clock: clock)
        draft.alarmOn = true
        draft.wake = 9 * 60 + 30
        #expect(draft.summary(settings: base, clock: clock) == "Wecker um 09:30 · Weckfenster ab 09:05")
        let applied = draft.apply(to: base, now: later, clock: clock)
        #expect(applied.overrides == [AlarmOverride(wakeDay: saturday, wake: 9 * 60 + 30)])
        let occurrence = try #require(AlarmPlanner.occurrence(saturday, settings: applied, clock: clock))
        #expect(occurrence.isOverride)
        #expect(occurrence.wakeAt == ExchangeDate.parse("2026-11-28T09:30:00+01:00")!)
        #expect(draft.confirmation(settings: applied, now: later, clock: clock) == "Samstag: Wecker um 09:30")
    }

    @Test func switchingOnAFreeMorningKeepsItsPlannedTime() {
        var draft = MorningAlarmDraft(wakeDay: saturday, settings: base, clock: clock)
        draft.alarmOn = true
        let applied = draft.apply(to: base, now: later, clock: clock)
        #expect(applied.overrides == [AlarmOverride(wakeDay: saturday, wake: 8 * 60)])
    }

    @Test func useRegularRoundTrips() {
        // From a one-off time.
        let moved = AlarmPlanner.setWake(7 * 60 + 30, for: monday, in: base, now: sundayEvening, clock: clock)
        var fromMoved = MorningAlarmDraft(wakeDay: monday, settings: moved, clock: clock)
        fromMoved.useRegular(settings: moved, clock: clock)
        #expect(fromMoved.alarmOn)
        #expect(fromMoved.wake == 6 * 60 + 45)
        #expect(fromMoved.hasChanges)
        #expect(fromMoved.isRegular(settings: moved, clock: clock))
        #expect(fromMoved.apply(to: moved, now: later, clock: clock).overrides.isEmpty)

        // From a skip.
        let skipped = AlarmPlanner.skip(monday, in: base, now: sundayEvening, clock: clock)
        var fromSkip = MorningAlarmDraft(wakeDay: monday, settings: skipped, clock: clock)
        fromSkip.useRegular(settings: skipped, clock: clock)
        #expect(fromSkip.alarmOn)
        #expect(fromSkip.apply(to: skipped, now: later, clock: clock).overrides.isEmpty)

        // From an alarm on a free morning: back to no alarm, and no skip is stored.
        let saturdayAlarm = AlarmPlanner.setWake(9 * 60, for: saturday, in: base, now: sundayEvening, clock: clock)
        var fromFree = MorningAlarmDraft(wakeDay: saturday, settings: saturdayAlarm, clock: clock)
        fromFree.useRegular(settings: saturdayAlarm, clock: clock)
        #expect(!fromFree.alarmOn)
        #expect(fromFree.wake == 8 * 60)
        let applied = fromFree.apply(to: saturdayAlarm, now: later, clock: clock)
        #expect(applied.overrides.isEmpty)
        #expect(fromFree.confirmation(settings: applied, now: later, clock: clock) == "Samstag: wie im Wochenplan")

        // Already regular: using it again changes nothing.
        var regular = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        regular.useRegular(settings: base, clock: clock)
        #expect(!regular.hasChanges)
        #expect(regular.apply(to: base, now: later, clock: clock) == base)
    }

    @Test func applyTouchesOnlyThisMorning() {
        var opened = AlarmPlanner.skip(tuesday, in: base, now: sundayEvening, clock: clock)
        opened.overrides.append(AlarmOverride(wakeDay: "2026-11-20", wake: 300))
        var draft = MorningAlarmDraft(wakeDay: monday, settings: opened, clock: clock)
        draft.wake = 6 * 60 + 15
        // Meanwhile the watch changed other fields.
        var synced = opened
        synced.smartWake = false
        synced.sleepGoalMinutes = 450
        synced.alarmSound = "birds"
        let applied = draft.apply(to: synced, now: later, clock: clock)
        #expect(applied.smartWake == false)
        #expect(applied.sleepGoalMinutes == 450)
        #expect(applied.alarmSound == "birds")
        #expect(applied.schedule == synced.schedule)
        // Sorted, the past one pruned, Tuesday's skip kept.
        #expect(applied.overrides == [AlarmOverride(wakeDay: monday, wake: 6 * 60 + 15),
                                      AlarmOverride(wakeDay: tuesday, skip: true)])
    }

    // MARK: Texts and preview

    @Test func summaryFollowsDevicesAndSmartWake() {
        var settings = base
        settings.alarmDevices = .phone
        var draft = MorningAlarmDraft(wakeDay: monday, settings: settings, clock: clock)
        draft.wake = 6 * 60 + 30
        // The iPhone keeps the whole 30-minute window.
        #expect(draft.summary(settings: settings, clock: clock) == "Wecker um 06:30 · Weckfenster ab 06:00")
        settings.smartWake = false
        #expect(draft.summary(settings: settings, clock: clock) == "Wecker um 06:30")
    }

    @Test func previewPlanUsesTheDraft() {
        var draft = MorningAlarmDraft(wakeDay: saturday, settings: base, clock: clock)
        draft.alarmOn = true
        draft.wake = 9 * 60
        let plan = draft.plan(settings: base, clock: clock)
        #expect(plan == NightPlan(wakeDay: saturday, wake: 9 * 60, bedtime: 23 * 60 + 30, alarmOn: true, smartWindow: 30))
        draft.alarmOn = false
        #expect(draft.plan(settings: base, clock: clock).alarmOn == false)
    }

    @Test func wakeStaysOnTheClock() {
        var draft = MorningAlarmDraft(wakeDay: monday, settings: base, clock: clock)
        draft.wake = 1440 + 30
        #expect(draft.wake == 30)
        draft.wake = -15
        #expect(draft.wake == 1425)
    }

    @Test func confirmationNamesTheDay() {
        let today = "2026-11-22"
        let nextMonday = "2026-11-30"
        let todayDraft = MorningAlarmDraft(wakeDay: today, settings: base, clock: clock)
        #expect(todayDraft.confirmation(settings: base, now: sundayEvening, clock: clock) == "Heute: wie im Wochenplan")
        var far = MorningAlarmDraft(wakeDay: nextMonday, settings: base, clock: clock)
        far.wake = 7 * 60
        #expect(far.confirmation(settings: base, now: sundayEvening, clock: clock) == "Mo., 30. Nov.: Wecker um 07:00")
    }

    // MARK: Changes without the editor and undo

    @Test func staticConfirmationReadsTheSettings() {
        let skipped = AlarmPlanner.skip(monday, in: base, now: sundayEvening, clock: clock)
        #expect(MorningAlarmDraft.confirmation(wakeDay: monday, settings: skipped, now: sundayEvening, clock: clock)
            == "Morgen: kein Wecker")
        let cleared = AlarmPlanner.clearOverride(monday, in: skipped, now: sundayEvening, clock: clock)
        #expect(MorningAlarmDraft.confirmation(wakeDay: monday, settings: cleared, now: sundayEvening, clock: clock)
            == "Morgen: wie im Wochenplan")
        let moved = AlarmPlanner.setWake(5 * 60 + 50, for: saturday, in: base, now: sundayEvening, clock: clock)
        #expect(MorningAlarmDraft.confirmation(wakeDay: saturday, settings: moved, now: sundayEvening, clock: clock)
            == "Samstag: Wecker um 05:50")
    }

    @Test func restorePutsBackOneMorning() {
        let previous = AlarmPlanner.setWake(7 * 60, for: monday, in: base, now: sundayEvening, clock: clock)
        // A swipe skipped Monday; then the watch skipped Tuesday.
        let swiped = AlarmPlanner.skip(monday, in: previous, now: sundayEvening, clock: clock)
        let synced = AlarmPlanner.skip(tuesday, in: swiped, now: sundayEvening, clock: clock)
        let undone = MorningAlarmDraft.restore(monday, from: previous, in: synced, now: later, clock: clock)
        #expect(undone.overrides == [AlarmOverride(wakeDay: monday, wake: 7 * 60), AlarmOverride(wakeDay: tuesday, skip: true)])
        #expect(undone.modifiedAt == later)

        // No one-off change before: the morning goes back to the schedule.
        let skipped = AlarmPlanner.skip(monday, in: base, now: sundayEvening, clock: clock)
        let back = MorningAlarmDraft.restore(monday, from: base, in: skipped, now: later, clock: clock)
        #expect(back.overrides.isEmpty)

        // Already as it was: unchanged.
        #expect(MorningAlarmDraft.restore(monday, from: previous, in: previous, now: later, clock: clock) == previous)
    }

    @Test func aSecondTapOnTheSkipButtonBringsTheMorningBack() throws {
        // Monday had a one-off 07:00. The next-alarm button skips it, so the next alarm moves on to Tuesday.
        let previous = AlarmPlanner.setWake(7 * 60, for: monday, in: base, now: sundayEvening, clock: clock)
        let skipped = AlarmPlanner.skip(monday, in: previous, now: sundayEvening, clock: clock)
        #expect(AlarmPlanner.nextAlarm(settings: skipped, now: sundayEvening, clock: clock)?.wakeDay == tuesday)
        // While the toast shows, the same button stays on Monday and runs the toast's undo: Monday rings again at
        // its one-off time, and Tuesday was never touched – a double tap leaves both mornings as they were.
        let back = MorningAlarmDraft.restore(monday, from: previous, in: skipped, now: later, clock: clock)
        #expect(back.overrides == previous.overrides)
        let next = try #require(AlarmPlanner.nextAlarm(settings: back, now: later, clock: clock))
        #expect(next.wakeDay == monday)
        #expect(next.wakeAt == ExchangeDate.parse("2026-11-23T07:00:00+01:00")!)
        #expect(AlarmPlanner.day(tuesday, settings: back, clock: clock).isSkipped == false)
        #expect(AlarmPlanner.occurrence(tuesday, settings: back, clock: clock) != nil)
    }

    @Test func undoAfterFertigRestoresTheMorning() {
        let previous = base
        var draft = MorningAlarmDraft(wakeDay: saturday, settings: previous, clock: clock)
        draft.alarmOn = true
        draft.wake = 7 * 60 + 30
        let saved = draft.apply(to: previous, now: sundayEvening, clock: clock)
        #expect(saved.overrides.count == 1)
        let undone = MorningAlarmDraft.restore(saturday, from: previous, in: saved, now: later, clock: clock)
        #expect(undone.overrides.isEmpty)
        #expect(AlarmPlanner.occurrence(saturday, settings: undone, clock: clock) == nil)
    }
}
