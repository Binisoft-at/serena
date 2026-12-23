import Foundation
import Testing
@testable import SerenaCore

/// Wake-up signs, clears and the wake.json values. Default settings: Mon–Fri alarm 06:45 on the watch with the
/// iPhone as backup, smart window 25 min on the watch (from 06:20); weekends no alarm, plan 08:00.
/// Wed. 23 Dec. 2026 is a workday, Sat. 26 Dec. a weekend day.
private let wsClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

/// "06:49" or "06:49:25" on `day` in winter time, or a full ISO 8601 text with its offset.
private func wsAt(_ text: String, _ day: String = "2026-12-23") -> Date {
    if text.count > 8 { return ExchangeDate.parse(text)! }
    return ExchangeDate.parse(day + "T" + (text.count == 5 ? text + ":00" : text) + "+01:00")!
}

private func wsContext(_ now: Date, settings: SerenaSettings = SerenaSettings(), nights: [NightLog] = [],
                       health: Set<String> = [], snooze: Date? = nil) -> WakeContext {
    WakeContext(settings: settings, nights: nights, healthNightDays: health, now: now, snoozeUntil: snooze)
}

/// "Ins Bett" at `since`, not up yet.
private func wsOpen(since: Date, day: String = "2026-12-23") -> NightLog {
    NightLog(wakeDay: day, inBedAt: since, origin: .tapped, modifiedAt: since)
}

/// A night 22:50–`woke`, closed.
private func wsClosed(woke: Date, day: String = "2026-12-23", origin: NightOrigin = .tapped) -> NightLog {
    NightLog(wakeDay: day, inBedAt: wsAt("2026-12-22T22:50:00+01:00"), wokeAt: woke, origin: origin, modifiedAt: woke)
}

/// The default settings with a one-off alarm at `minutes` on `day`.
private func wsAlarm(_ minutes: Int, on day: String, _ base: SerenaSettings = SerenaSettings()) -> SerenaSettings {
    var settings = base
    settings.overrides.removeAll { $0.wakeDay == day }
    settings.overrides.append(AlarmOverride(wakeDay: day, wake: minutes))
    return settings
}

/// The default settings with every weekday's plan at `wake`, alarm off.
private func wsPlan(wake: Int) -> SerenaSettings {
    var settings = SerenaSettings()
    settings.schedule = settings.schedule.map { ScheduleDay(weekday: $0.weekday, wake: wake, bedtime: $0.bedtime, alarmOn: false) }
    return settings
}

/// Whether `sign` counts on an empty state at `now`.
private func wsCounts(_ sign: WakeSign, now: Date, settings: SerenaSettings = SerenaSettings(), nights: [NightLog] = [],
                      health: Set<String> = []) -> Bool {
    WakeRules.accept(sign, state: WakeState(), context: wsContext(now, settings: settings, nights: nights, health: health),
                     clock: wsClock) != nil
}

@Suite("Wake signs")
struct WakeSignTests {
    let day = "2026-12-23"

    @Test func firstSignStaysAndAnEarlierOneOnlyWithinFiveMinutes() throws {
        let stop = WakeSign(kind: .alarmPhone, at: wsAt("06:47"), wakeDay: day)
        let state = try #require(WakeRules.accept(stop, state: WakeState(), context: wsContext(wsAt("06:47")), clock: wsClock))
        #expect(state == WakeState(day: day, awakeAt: wsAt("06:47"), by: .alarmPhone))

        // Later signs never move it; the same sign again changes nothing.
        let tap = WakeSign(kind: .button, at: wsAt("07:10"))
        #expect(WakeRules.accept(tap, state: state, context: wsContext(wsAt("07:10")), clock: wsClock) == nil)
        #expect(WakeRules.accept(stop, state: state, context: wsContext(wsAt("06:48")), clock: wsClock) == nil)

        // The watch stop at 06:45 arrives at 06:50, before 06:47 + 5 min: the earliest sign wins.
        let watch = WakeSign(kind: .alarmWatch, at: wsAt("06:45"), wakeDay: day)
        let earlier = try #require(WakeRules.accept(watch, state: state, context: wsContext(wsAt("06:50")), clock: wsClock))
        #expect(earlier == WakeState(day: day, awakeAt: wsAt("06:45"), by: .alarmWatch))

        // Arriving at 06:52 (the wake-up is five minutes old): it stays as it is.
        #expect(WakeRules.accept(watch, state: state, context: wsContext(wsAt("06:52")), clock: wsClock) == nil)
        let older = WakeSign(kind: .alarmWatch, at: wsAt("06:44"), wakeDay: day)
        #expect(WakeRules.accept(older, state: earlier, context: wsContext(wsAt("06:51")), clock: wsClock) == nil)
    }

    @Test func aLateWatchStopReplacesOpened() throws {
        // Serena opened at 06:40 (night open since 23:00); the watch stop at 06:38 arrives at 06:43.
        let night = wsOpen(since: wsAt("2026-12-22T23:00:00+01:00"))
        let opened = WakeSign(kind: .opened, at: wsAt("06:40"))
        let state = try #require(WakeRules.accept(opened, state: WakeState(),
                                                  context: wsContext(wsAt("06:40:25"), nights: [night]), clock: wsClock))
        #expect(state.by == .opened)
        let watch = WakeSign(kind: .alarmWatch, at: wsAt("06:38"), wakeDay: day)
        #expect(WakeRules.accept(watch, state: state, context: wsContext(wsAt("06:43")), clock: wsClock)
            == WakeState(day: day, awakeAt: wsAt("06:38"), by: .alarmWatch))
        // Arriving at 06:46 the opening stays the wake-up; the stop is kept for the diary.
        let kept = WakeRules.accept(watch, state: state, context: wsContext(wsAt("06:46")), clock: wsClock)
        #expect(kept == WakeState(day: day, awakeAt: wsAt("06:40"), by: .opened, alarmStopAt: wsAt("06:38")))
    }

    /// I10: "opened" in the smart window leaves the diary night open; the alarm stop after it ends the nights
    /// still open, also one that arrives later through iCloud.
    @Test func anAlarmStopAfterOpenedEndsTheDiaryNight() throws {
        let night = wsOpen(since: wsAt("2026-12-22T23:00:00+01:00"))
        let opened = try #require(WakeRules.accept(WakeSign(kind: .opened, at: wsAt("06:25")), state: WakeState(),
                                                   context: wsContext(wsAt("06:25"), nights: [night]), clock: wsClock))
        #expect(WakeRules.closing(opened)?.at == wsAt("06:25"))
        #expect(WakeRules.closing(opened)?.origin == nil)
        let stop = WakeSign(kind: .alarmPhone, at: wsAt("06:45"), wakeDay: day)
        let stopped = try #require(WakeRules.accept(stop, state: opened, context: wsContext(wsAt("06:45")), clock: wsClock))
        #expect(stopped == WakeState(day: day, awakeAt: wsAt("06:25"), by: .opened, alarmStopAt: wsAt("06:45")))
        // Only the first stop; a second report of it changes nothing.
        #expect(WakeRules.accept(stop, state: stopped, context: wsContext(wsAt("06:46")), clock: wsClock) == nil)
        #expect(WakeRules.accept(WakeSign(kind: .button, at: wsAt("06:50")), state: opened,
                                 context: wsContext(wsAt("06:50")), clock: wsClock) == nil)
        // The watch's "Ins Bett" from 23:10 arrives later: closed at the stop, as "alarm".
        let late = wsOpen(since: wsAt("2026-12-22T23:10:00+01:00"))
        let closed = try #require(WakeRules.reconciled(stopped, nights: [late], now: wsAt("07:10"), clock: wsClock).closed.first)
        #expect(closed.wokeAt == wsAt("06:45"))
        #expect(closed.origin == .alarm)
        // Before the stop the comparison would close at the opening (the app waits for the ring time).
        #expect(WakeRules.reconciled(opened, nights: [late], now: wsAt("06:30"), clock: wsClock).closed.first?.wokeAt
            == wsAt("06:25"))
        // A clear drops it with the wake-up.
        #expect(WakeRules.cleared(stopped, wakeDay: day, at: wsAt("06:50"), now: wsAt("06:50"))
            == WakeState(day: day, clearedAt: wsAt("06:50")))
        // The saved state keeps it.
        let data = try JSONEncoder().encode(stopped)
        #expect(try JSONDecoder().decode(WakeState.self, from: data) == stopped)
    }

    @Test func alarmStopCountsAtAnyHourButNotStaleOrAhead() {
        // 04:30, no diary night at all.
        #expect(wsCounts(WakeSign(kind: .alarmPhone, at: wsAt("04:30"), wakeDay: day), now: wsAt("04:30")))
        #expect(wsCounts(WakeSign(kind: .alarmWatch, at: wsAt("04:30")), now: wsAt("04:31")))
        // More than 18 h old, or more than 5 min ahead: dropped; just inside: counts.
        let stop = WakeSign(kind: .alarmWatch, at: wsAt("06:45"), wakeDay: day)
        #expect(!wsCounts(stop, now: wsAt("00:46", "2026-12-24")))
        #expect(wsCounts(stop, now: wsAt("00:44", "2026-12-24")))
        #expect(!wsCounts(stop, now: wsAt("06:39")))
        #expect(wsCounts(stop, now: wsAt("06:41")))
        // A morning that isn't a day, or far from the stop: broken.
        #expect(!wsCounts(WakeSign(kind: .alarmWatch, at: wsAt("06:45"), wakeDay: "morgen"), now: wsAt("06:45")))
        #expect(!wsCounts(WakeSign(kind: .alarmWatch, at: wsAt("06:45"), wakeDay: "2026-12-26"), now: wsAt("06:45")))
        // A snooze ring past midnight still belongs to its morning.
        let late = WakeSign(kind: .alarmPhone, at: wsAt("00:04", "2026-12-24"), wakeDay: day)
        #expect(WakeRules.signDay(late, clock: wsClock) == day)
    }

    @Test func buttonFromFiveOrAnHourBeforeThePlan() {
        func tap(_ time: String) -> WakeSign { WakeSign(kind: .button, at: wsAt(time)) }
        #expect(!wsCounts(tap("03:00"), now: wsAt("03:00")))
        #expect(!wsCounts(tap("04:59"), now: wsAt("04:59")))
        #expect(wsCounts(tap("05:10"), now: wsAt("05:10")))
        #expect(wsCounts(tap("11:59"), now: wsAt("11:59")))
        #expect(!wsCounts(tap("12:00"), now: wsAt("12:00")))
        #expect(!wsCounts(tap("21:00"), now: wsAt("21:00")))

        // An alarm at 04:30 (window from 04:05): from 03:30 on.
        let early = wsAlarm(270, on: day)
        #expect(wsCounts(tap("04:10"), now: wsAt("04:10"), settings: early))
        #expect(wsCounts(tap("03:35"), now: wsAt("03:35"), settings: early))
        #expect(!wsCounts(tap("03:20"), now: wsAt("03:20"), settings: early))

        // No alarm, the plan says 05:15: from 04:15 on.
        let plan = wsPlan(wake: 315)
        #expect(wsCounts(tap("04:30"), now: wsAt("04:30"), settings: plan))
        #expect(!wsCounts(tap("04:10"), now: wsAt("04:10"), settings: plan))

        // The reserved watch answer has the same window.
        #expect(wsCounts(WakeSign(kind: .watchAnswer, at: wsAt("07:00")), now: wsAt("07:00")))
        #expect(!wsCounts(WakeSign(kind: .watchAnswer, at: wsAt("03:00")), now: wsAt("03:00")))
    }

    @Test func checkInOnlyForTheNightThatJustEnded() {
        #expect(wsCounts(WakeSign(kind: .checkIn, at: wsAt("07:30"), wakeDay: day), now: wsAt("07:30")))
        #expect(wsCounts(WakeSign(kind: .checkIn, at: wsAt("07:30")), now: wsAt("07:30")))
        // Yesterday's check-in, saved this morning; at 04:00; in the afternoon or the evening.
        #expect(!wsCounts(WakeSign(kind: .checkIn, at: wsAt("07:30"), wakeDay: "2026-12-22"), now: wsAt("07:30")))
        #expect(!wsCounts(WakeSign(kind: .checkIn, at: wsAt("04:00"), wakeDay: day), now: wsAt("04:00")))
        #expect(!wsCounts(WakeSign(kind: .checkIn, at: wsAt("13:00"), wakeDay: day), now: wsAt("13:00")))
        #expect(!wsCounts(WakeSign(kind: .checkIn, at: wsAt("21:00"), wakeDay: day), now: wsAt("21:00")))
    }

    @Test func openedOnAnAlarmMorningFromTheWindowStart() {
        // Alarm 07:00, watch window from 06:35, night open since 23:00.
        let settings = wsAlarm(420, on: day)
        let night = wsOpen(since: wsAt("2026-12-22T23:00:00+01:00"))
        func opened(_ time: String) -> Bool {
            wsCounts(WakeSign(kind: .opened, at: wsAt(time)), now: wsAt(time).addingTimeInterval(25),
                     settings: settings, nights: [night])
        }
        #expect(!opened("06:20"))
        #expect(opened("06:40"))
        #expect(opened("11:30"))
        #expect(!opened("13:00"))

        // It counts in the window, but the diary waits for the ring time (and for a snooze's end).
        let context = wsContext(wsAt("06:40:25"), settings: settings, nights: [night])
        #expect(!WakeRules.openedClosesDiary(WakeSign(kind: .opened, at: wsAt("06:40")), context: context, clock: wsClock))
        #expect(WakeRules.openedClosesDiary(WakeSign(kind: .opened, at: wsAt("07:05")), context: context, clock: wsClock))
        let snoozed = wsContext(wsAt("07:05:25"), settings: settings, nights: [night], snooze: wsAt("07:09"))
        #expect(!WakeRules.openedClosesDiary(WakeSign(kind: .opened, at: wsAt("07:05")), context: snoozed, clock: wsClock))
        // A morning without an alarm: it closes the diary.
        let saturday = wsContext(wsAt("07:10", "2026-12-26"))
        #expect(WakeRules.openedClosesDiary(WakeSign(kind: .opened, at: wsAt("07:10", "2026-12-26")), context: saturday,
                                            clock: wsClock))
    }

    @Test func openedOnAWeekendFollowsThePlan() {
        // Sat. 26 Dec., no alarm, plan 08:00: the morning starts at 07:00.
        let saturday = "2026-12-26"
        func opened(_ time: String, since: String?, settings: SerenaSettings = SerenaSettings(), health: Set<String> = []) -> Bool {
            let nights = since.map { [wsOpen(since: wsAt($0), day: saturday)] } ?? []
            return wsCounts(WakeSign(kind: .opened, at: wsAt(time, saturday)), now: wsAt(time, saturday).addingTimeInterval(25),
                            settings: settings, nights: nights, health: health)
        }
        let evening = "2026-12-25T23:00:00+01:00"
        #expect(!opened("06:00", since: evening))
        #expect(opened("07:10", since: evening))
        // A night open since 04:30: before the morning but less than three hours at 07:10; since 07:30: not before it.
        #expect(!opened("07:10", since: "2026-12-26T04:30:00+01:00"))
        #expect(opened("07:40", since: "2026-12-26T04:30:00+01:00"))
        #expect(!opened("11:00", since: "2026-12-26T07:30:00+01:00"))
        // No diary night: only with an Apple Health night for the day.
        #expect(!opened("07:10", since: nil))
        #expect(opened("07:10", since: nil, health: [saturday]))
        #expect(!opened("07:10", since: nil, health: ["2026-12-25"]))
        #expect(!opened("13:00", since: nil, health: [saturday]))
        // A plan at 06:00: from 05:00 on.
        #expect(opened("05:30", since: evening, settings: wsPlan(wake: 360)))
        #expect(!opened("04:50", since: evening, settings: wsPlan(wake: 360)))
        // A night open for more than 18 hours is no open night any more.
        #expect(!opened("07:10", since: "2026-12-25T12:30:00+01:00"))
    }

    @Test func morningAndExplicitStarts() {
        func start(_ settings: SerenaSettings, _ day: String = "2026-12-23") -> [Date?] {
            [WakeRules.morningStart(wakeDay: day, settings: settings, clock: wsClock),
             WakeRules.explicitStart(wakeDay: day, settings: settings, clock: wsClock)]
        }
        // Alarm 06:45, watch window 25 min.
        #expect(start(SerenaSettings()) == [wsAt("06:20"), wsAt("05:00")])
        // Smart wake off: the wake time.
        var plain = SerenaSettings()
        plain.smartWake = false
        #expect(start(plain) == [wsAt("06:45"), wsAt("05:00")])
        // iPhone only: its own 30 min window.
        var phone = SerenaSettings()
        phone.alarmDevices = .phone
        #expect(start(phone) == [wsAt("06:15"), wsAt("05:00")])
        // The alarm skipped: the plan's 06:45 − 60 min.
        var skipped = SerenaSettings()
        skipped.overrides = [AlarmOverride(wakeDay: "2026-12-23", skip: true)]
        #expect(start(skipped) == [wsAt("05:45"), wsAt("05:00")])
        // Weekend plan 08:00; an early plan of 05:30.
        #expect(start(SerenaSettings(), "2026-12-26") == [wsAt("07:00", "2026-12-26"), wsAt("05:00", "2026-12-26")])
        #expect(start(wsPlan(wake: 330)) == [wsAt("05:00"), wsAt("04:30")])
        #expect(WakeRules.morningEnd(wakeDay: "2026-12-23", clock: wsClock) == wsAt("12:00"))
        #expect(WakeRules.ringTime(wakeDay: "2026-12-23", settings: SerenaSettings(), clock: wsClock) == wsAt("06:45"))
        #expect(WakeRules.ringTime(wakeDay: "2026-12-26", settings: SerenaSettings(), clock: wsClock) == nil)
    }

    @Test func daysMoveOn() throws {
        // A sign for the next morning starts a new state (the clear of the old day goes with it).
        let old = WakeState(day: "2026-12-22", awakeAt: wsAt("06:45", "2026-12-22"), by: .alarmWatch,
                            clearedAt: wsAt("06:40", "2026-12-22"))
        let next = WakeSign(kind: .alarmWatch, at: wsAt("06:46"), wakeDay: day)
        #expect(WakeRules.accept(next, state: old, context: wsContext(wsAt("06:46")), clock: wsClock)
            == WakeState(day: day, awakeAt: wsAt("06:46"), by: .alarmWatch))
        // A late sign for a day older than the state's (yesterday's late alarm snoozed past midnight): dropped.
        let state = WakeState(day: day, awakeAt: wsAt("06:46"), by: .alarmWatch)
        let yesterday = WakeSign(kind: .alarmWatch, at: wsAt("00:04"), wakeDay: "2026-12-22")
        #expect(WakeRules.signDay(yesterday, clock: wsClock) == "2026-12-22")
        #expect(WakeRules.accept(yesterday, state: state, context: wsContext(wsAt("06:47")), clock: wsClock) == nil)
        #expect(WakeRules.accept(yesterday, state: WakeState(), context: wsContext(wsAt("06:47")), clock: wsClock) != nil)
    }

    @Test func stateDecodesWhateverItCan() throws {
        let decoder = JSONDecoder()
        #expect(try decoder.decode(WakeState.self, from: Data("{}".utf8)) == WakeState())
        let state = WakeState(day: "2026-12-23", awakeAt: wsAt("06:49"), by: .opened, clearedAt: wsAt("06:46"))
        let data = try JSONEncoder().encode(state)
        #expect(try decoder.decode(WakeState.self, from: data) == state)
        // A kind a newer build wrote, a broken date: left out, the rest stays.
        let newer = #"{"day":"2026-12-23","awakeAt":788161740,"by":"fromTheFuture","clearedAt":"gestern"}"#
        let read = try decoder.decode(WakeState.self, from: Data(newer.utf8))
        #expect(read == WakeState(day: "2026-12-23", awakeAt: Date(timeIntervalSinceReferenceDate: 788161740)))
        #expect(read.awake(on: "2026-12-23") != nil)
        #expect(read.awake(on: "2026-12-24") == nil)
        let sign = WakeSign(kind: .checkIn, at: wsAt("07:30"), wakeDay: "2026-12-23")
        #expect(try decoder.decode(WakeSign.self, from: JSONEncoder().encode(sign)) == sign)
        #expect(WakeSignalKind.allCases.map(\.rawValue)
            == ["alarmWatch", "alarmPhone", "button", "checkIn", "opened", "watchAnswer"])
        #expect(WakeSignalKind.allCases.filter(\.isAlarm) == [.alarmWatch, .alarmPhone])
    }
}

@Suite("Wake signs: clears and the diary")
struct WakeClearTests {
    let day = "2026-12-23"

    @Test func snoozeClearsAndOnlyLaterSignsCount() throws {
        let awake = WakeState(day: day, awakeAt: wsAt("06:45"), by: .alarmWatch)
        let snoozed = try #require(WakeRules.cleared(awake, wakeDay: day, at: wsAt("06:46"), now: wsAt("06:46")))
        #expect(snoozed == WakeState(day: day, clearedAt: wsAt("06:46")))

        // A sign from before the clear doesn't count; the stop after the snooze does, and the clear stays.
        let before = WakeSign(kind: .alarmPhone, at: wsAt("06:45"), wakeDay: day)
        #expect(WakeRules.accept(before, state: snoozed, context: wsContext(wsAt("06:47")), clock: wsClock) == nil)
        let stop = WakeSign(kind: .alarmWatch, at: wsAt("06:55"), wakeDay: day)
        let up = try #require(WakeRules.accept(stop, state: snoozed, context: wsContext(wsAt("06:55")), clock: wsClock))
        #expect(up == WakeState(day: day, awakeAt: wsAt("06:55"), by: .alarmWatch, clearedAt: wsAt("06:46")))

        // The snooze delivered once more after the stop (transferUserInfo after sendMessage): ignored.
        #expect(WakeRules.cleared(up, wakeDay: day, at: wsAt("06:46"), now: wsAt("06:58")) == nil)
        // The same clear twice, or an older one: nothing changes; a later one moves the clear.
        #expect(WakeRules.cleared(snoozed, wakeDay: day, at: wsAt("06:46"), now: wsAt("06:50")) == nil)
        #expect(WakeRules.cleared(snoozed, wakeDay: day, at: wsAt("06:40"), now: wsAt("06:50")) == nil)
        #expect(WakeRules.cleared(snoozed, wakeDay: day, at: wsAt("06:55"), now: wsAt("06:55"))
            == WakeState(day: day, clearedAt: wsAt("06:55")))
        // An older day, a broken day, a stale or a future clear: ignored.
        #expect(WakeRules.cleared(up, wakeDay: "2026-12-22", at: wsAt("07:00"), now: wsAt("07:00")) == nil)
        #expect(WakeRules.cleared(up, wakeDay: "Mittwoch", at: wsAt("07:00"), now: wsAt("07:00")) == nil)
        #expect(WakeRules.cleared(WakeState(), wakeDay: day, at: wsAt("06:46"), now: wsAt("06:46", "2026-12-24")) == nil)
        #expect(WakeRules.cleared(WakeState(), wakeDay: day, at: wsAt("07:00"), now: wsAt("06:50")) == nil)
        // A snooze before any sign: the clear alone, so late earlier signs don't count.
        let first = try #require(WakeRules.cleared(WakeState(), wakeDay: day, at: wsAt("06:46"), now: wsAt("06:46")))
        #expect(first == WakeState(day: day, clearedAt: wsAt("06:46")))
    }

    @Test func backToBedWithinThreeHoursClears() throws {
        // The alarm closed the diary night at 06:49.
        let closed = wsClosed(woke: wsAt("06:49"), origin: .alarm)
        let awake = WakeState(day: day, awakeAt: wsAt("06:49"), by: .alarmWatch)
        func bed(_ time: String, nights: [NightLog] = [closed], state: WakeState = awake) -> WakeState? {
            WakeRules.wentToBed(state, at: wsAt(time), nights: nights, now: wsAt(time), clock: wsClock)
        }
        #expect(bed("07:05") == WakeState(day: day, clearedAt: wsAt("07:05")))
        #expect(bed("09:40") == WakeState(day: day, clearedAt: wsAt("09:40")))
        // A 10:30 nap: a new night for the same wake day, the wake-up stays.
        #expect(bed("10:30") == nil)
        // No diary night was closed (the diary doesn't continue): left to `reconciled` once saved.
        #expect(bed("07:00", nights: []) == nil)
        // Before the wake-up (a late delivery), or without a wake-up.
        #expect(bed("06:40") == nil)
        #expect(bed("07:05", state: WakeState(day: day, clearedAt: wsAt("06:46"))) == nil)
        // The diary closed at 07:30 by a tap, the wake-up was the alarm at 06:45: "Ins Bett" at 10:00 continues
        // the diary night but comes more than three hours after the wake-up.
        let tapped = wsClosed(woke: wsAt("07:30"))
        let alarm = WakeState(day: day, awakeAt: wsAt("06:45"), by: .alarmPhone)
        #expect(bed("10:00", nights: [tapped], state: alarm) == nil)
        #expect(bed("09:30", nights: [tapped], state: alarm) == WakeState(day: day, clearedAt: wsAt("09:30")))
    }

    @Test func reconcileClearsBackInBedAndClosesLateNights() throws {
        let awake = WakeState(day: day, awakeAt: wsAt("06:49"), by: .alarmWatch)
        // Continued on another device: the second part from 07:00 is open.
        var continued = wsClosed(woke: wsAt("06:49"))
        continued = NightFlow.continueNight(continued, at: wsAt("07:00"))
        let back = WakeRules.reconciled(awake, nights: [continued], now: wsAt("07:02"), clock: wsClock)
        #expect(back == WakeReconciliation(state: WakeState(day: day, clearedAt: wsAt("07:00"))))
        // A new night for the same wake day at 07:00 (no diary night was closed): cleared as well.
        let fresh = wsOpen(since: wsAt("07:00"))
        #expect(WakeRules.reconciled(awake, nights: [fresh], now: wsAt("07:02"), clock: wsClock).state
            == WakeState(day: day, clearedAt: wsAt("07:00")))
        // A nap from 10:30: neither cleared nor closed.
        let nap = wsOpen(since: wsAt("10:30"))
        #expect(WakeRules.reconciled(awake, nights: [wsClosed(woke: wsAt("06:49")), nap], now: wsAt("10:31"), clock: wsClock)
            .isEmpty)

        // The watch's "Ins Bett" from 23:10 arrives after the iPhone alarm's stop: closed at the wake-up as "alarm".
        let late = wsOpen(since: wsAt("2026-12-22T23:10:00+01:00"))
        let phone = WakeState(day: day, awakeAt: wsAt("06:47"), by: .alarmPhone)
        let closing = WakeRules.reconciled(phone, nights: [late], now: wsAt("07:20"), clock: wsClock)
        #expect(closing.state == nil)
        let closed = try #require(closing.closed.first)
        #expect(closing.closed.count == 1)
        #expect(closed.id == late.id)
        #expect(closed.wokeAt == wsAt("06:47"))
        #expect(closed.origin == .alarm)
        #expect(closed.wakeDay == day)
        // After "Ich bin wach" or a check-in the origin stays as the diary has it.
        let tapped = WakeState(day: day, awakeAt: wsAt("07:15"), by: .button)
        #expect(WakeRules.reconciled(tapped, nights: [late], now: wsAt("07:20"), clock: wsClock).closed.first?.origin == .tapped)
        // A back-in-bed part wins over closing.
        let both = WakeRules.reconciled(awake, nights: [late, continued], now: wsAt("07:02"), clock: wsClock)
        #expect(both == WakeReconciliation(state: WakeState(day: day, clearedAt: wsAt("07:00"))))

        // Nothing without a wake-up, for another day's night, or once the wake-up is older than 18 hours.
        #expect(WakeRules.reconciled(WakeState(day: day, clearedAt: wsAt("06:46")), nights: [late, continued],
                                     now: wsAt("07:20"), clock: wsClock).isEmpty)
        let tomorrow = wsOpen(since: wsAt("22:30"), day: "2026-12-24")
        #expect(WakeRules.reconciled(phone, nights: [tomorrow], now: wsAt("22:31"), clock: wsClock).isEmpty)
        #expect(WakeRules.reconciled(phone, nights: [late], now: wsAt("01:00", "2026-12-24"), clock: wsClock).isEmpty)
        // A closed night or one without times: nothing to do.
        let ratingOnly = NightLog(wakeDay: day, quality: 4, origin: .manual)
        #expect(WakeRules.reconciled(phone, nights: [wsClosed(woke: wsAt("06:47")), ratingOnly], now: wsAt("07:20"),
                                     clock: wsClock).isEmpty)
    }

    @Test func aNightClosedElsewhereIsASign() throws {
        let settings = SerenaSettings()
        // The watch closed its night when its alarm was stopped; it arrives through iCloud.
        let watch = wsClosed(woke: wsAt("06:47"), origin: .alarm)
        let sign = try #require(WakeRules.syncedSign(watch, settings: settings, clock: wsClock))
        #expect(sign == WakeSign(kind: .alarmWatch, at: wsAt("06:47"), wakeDay: day))
        #expect(WakeRules.accept(sign, state: WakeState(), context: wsContext(wsAt("07:30")), clock: wsClock)
            == WakeState(day: day, awakeAt: wsAt("06:47"), by: .alarmWatch))
        // An iPad tap: "button".
        #expect(WakeRules.syncedSign(wsClosed(woke: wsAt("07:30")), settings: settings, clock: wsClock)
            == WakeSign(kind: .button, at: wsAt("07:30"), wakeDay: day))
        // At 03:00, from 12:00 on, still open, or not the night's own wake day: no sign.
        #expect(WakeRules.syncedSign(wsClosed(woke: wsAt("03:00")), settings: settings, clock: wsClock) == nil)
        #expect(WakeRules.syncedSign(wsClosed(woke: wsAt("12:30")), settings: settings, clock: wsClock) == nil)
        #expect(WakeRules.syncedSign(wsOpen(since: wsAt("2026-12-22T23:00:00+01:00")), settings: settings, clock: wsClock) == nil)
        #expect(WakeRules.syncedSign(wsClosed(woke: wsAt("06:47"), day: "2026-12-22"), settings: settings, clock: wsClock) == nil)
        // An early plan (05:15, no alarm): a close at 04:30 counts.
        #expect(WakeRules.syncedSign(wsClosed(woke: wsAt("04:30")), settings: wsPlan(wake: 315), clock: wsClock)?.kind == .button)
    }
}

@Suite("Wake signs: the file's day and the next alarm")
struct WakeFileDayTests {
    @Test func fileDaySwitchesAtSixAndFollowsTheOpenNight() {
        #expect(WakeRules.fileDay(now: wsAt("02:00"), openNight: nil, clock: wsClock) == "2026-12-23")
        #expect(WakeRules.fileDay(now: wsAt("17:59"), openNight: nil, clock: wsClock) == "2026-12-23")
        #expect(WakeRules.fileDay(now: wsAt("18:00"), openNight: nil, clock: wsClock) == "2026-12-24")
        // "Ins Bett" at 17:30 opens tomorrow's night; one open since the evening is this morning's.
        #expect(WakeRules.fileDay(now: wsAt("17:31"), openNight: wsOpen(since: wsAt("17:30"), day: "2026-12-24"), clock: wsClock)
            == "2026-12-24")
        #expect(WakeRules.fileDay(now: wsAt("06:30"), openNight: wsOpen(since: wsAt("2026-12-22T23:00:00+01:00")),
                                  clock: wsClock) == "2026-12-23")
    }

    @Test func awakeAtOnlyForTheFileDay() {
        let state = WakeState(day: "2026-12-23", awakeAt: wsAt("06:49"), by: .alarmWatch)
        let morning = WakeRules.file(state, context: wsContext(wsAt("10:00")), clock: wsClock)
        #expect(morning.day == "2026-12-23")
        #expect(morning.awakeAt == "2026-12-23T06:49:00+01:00")
        #expect(morning.by == "alarmWatch")
        // From 18:00 on, and after "Ins Bett" in the evening: tomorrow, without the wake-up.
        let evening = WakeRules.file(state, context: wsContext(wsAt("19:00")), clock: wsClock)
        #expect(evening.day == "2026-12-24")
        #expect(evening.awakeAt == nil)
        #expect(evening.by == nil)
        let bed = wsOpen(since: wsAt("17:40"), day: "2026-12-24")
        let early = WakeRules.file(state, context: wsContext(wsAt("17:45"), nights: [bed]), clock: wsClock)
        #expect(early.day == "2026-12-24")
        #expect(early.awakeAt == nil)
        // A 10:30 nap doesn't take the wake-up away.
        let nap = wsOpen(since: wsAt("10:30"))
        let napping = WakeRules.file(state, context: wsContext(wsAt("10:45"), nights: [nap]), clock: wsClock)
        #expect(napping.day == "2026-12-23")
        #expect(napping.awakeAt == "2026-12-23T06:49:00+01:00")
    }

    @Test func nextAlarmFromThePlanOrTheSnooze() {
        let settings = SerenaSettings()
        func next(_ now: Date, _ settings: SerenaSettings = SerenaSettings(), snooze: Date? = nil) -> String? {
            WakeRules.file(WakeState(), context: wsContext(now, settings: settings, snooze: snooze), clock: wsClock).nextAlarm
        }
        #expect(next(wsAt("21:00")) == "2026-12-24T06:45:00+01:00")
        #expect(next(wsAt("06:30")) == "2026-12-23T06:45:00+01:00")
        // Thursday skipped: Friday; Saturday and Sunday without one: Monday.
        var skipped = settings
        skipped.overrides = [AlarmOverride(wakeDay: "2026-12-24", skip: true)]
        #expect(next(wsAt("21:00"), skipped) == "2026-12-25T06:45:00+01:00")
        #expect(next(wsAt("07:00", "2026-12-25")) == "2026-12-28T06:45:00+01:00")
        // No alarm at all: left out.
        #expect(next(wsAt("21:00"), wsPlan(wake: 420)) == nil)
        // Snoozed on the watch at 06:46 until 06:55: the snooze end; once it is over, the plan again.
        #expect(next(wsAt("06:47"), snooze: wsAt("06:55")) == "2026-12-23T06:55:00+01:00")
        #expect(next(wsAt("06:56"), snooze: wsAt("06:55")) == "2026-12-24T06:45:00+01:00")
        #expect(WakeRules.nextAlarm(settings: wsPlan(wake: 420), now: wsAt("06:47"), snoozeUntil: wsAt("06:55"), clock: wsClock)
            == wsAt("06:55"))
    }

    @Test func aMorningWhoseAlarmWasStoppedIsOver() {
        // Alarm 06:45 with the watch's smart window: its smart ring at 06:35, stopped at 06:36.
        func next(_ state: WakeState, _ now: Date) -> String? {
            WakeRules.file(state, context: wsContext(now), clock: wsClock).nextAlarm
        }
        let stopped = WakeState(day: "2026-12-23", awakeAt: wsAt("06:36"), by: .alarmWatch)
        #expect(next(stopped, wsAt("06:37")) == "2026-12-24T06:45:00+01:00")
        #expect(next(WakeState(day: "2026-12-23", awakeAt: wsAt("06:36"), by: .alarmPhone), wsAt("06:37"))
            == "2026-12-24T06:45:00+01:00")
        // Not stopped yet: "Ich bin wach" at 06:30, "opened" without a stop, a snooze (cleared), no sign.
        #expect(next(WakeState(day: "2026-12-23", awakeAt: wsAt("06:30"), by: .button), wsAt("06:37"))
            == "2026-12-23T06:45:00+01:00")
        #expect(next(WakeState(day: "2026-12-23", awakeAt: wsAt("06:30"), by: .opened), wsAt("06:37"))
            == "2026-12-23T06:45:00+01:00")
        #expect(next(WakeState(day: "2026-12-23", clearedAt: wsAt("06:36")), wsAt("06:37")) == "2026-12-23T06:45:00+01:00")
        #expect(next(WakeState(), wsAt("06:37")) == "2026-12-23T06:45:00+01:00")
        // "opened" and then the stop: over as well.
        #expect(next(WakeState(day: "2026-12-23", awakeAt: wsAt("06:30"), by: .opened, alarmStopAt: wsAt("06:36")),
                     wsAt("06:37")) == "2026-12-24T06:45:00+01:00")
        // Yesterday's stop doesn't touch today's alarm; in the evening tomorrow's is next anyway.
        let yesterday = WakeState(day: "2026-12-22", awakeAt: wsAt("06:36", "2026-12-22"), by: .alarmWatch)
        #expect(next(yesterday, wsAt("06:00")) == "2026-12-23T06:45:00+01:00")
        #expect(next(stopped, wsAt("19:00")) == "2026-12-24T06:45:00+01:00")
        #expect(WakeRules.nextAlarm(settings: SerenaSettings(), now: wsAt("06:37"), stoppedDay: "2026-12-23", clock: wsClock)
            == wsAt("06:45", "2026-12-24"))
    }
}

/// Europe/Vienna changes its clocks on Sun. 29 Mar. 2026 (02:00 → 03:00) and Sun. 25 Oct. 2026 (03:00 → 02:00).
@Suite("Wake signs: clock changes")
struct WakeClockChangeTests {
    /// Sundays with a plan at 06:00, alarm off – and an alarm at 06:45 on both Sundays.
    let plan = wsPlan(wake: 360)

    @Test func nextAlarmOnTheDaysTheClocksChange() {
        var settings = wsAlarm(405, on: "2026-03-29")
        settings = wsAlarm(405, on: "2026-10-25", settings)
        let spring = WakeRules.file(WakeState(), context: wsContext(wsAt("2026-03-28T21:00:00+01:00"), settings: settings),
                                    clock: wsClock)
        #expect(spring.nextAlarm == "2026-03-29T06:45:00+02:00")
        #expect(spring.writtenAt == "2026-03-28T21:00:00+01:00")
        #expect(spring.day == "2026-03-29")
        let autumn = WakeRules.file(WakeState(), context: wsContext(wsAt("2026-10-24T21:00:00+02:00"), settings: settings),
                                    clock: wsClock)
        #expect(autumn.nextAlarm == "2026-10-25T06:45:00+01:00")
        #expect(autumn.writtenAt == "2026-10-24T21:00:00+02:00")
        // The morning's window starts 25 min before the wall-clock wake time.
        #expect(WakeRules.morningStart(wakeDay: "2026-03-29", settings: settings, clock: wsClock)
            == wsAt("2026-03-29T06:20:00+02:00"))
        #expect(WakeRules.morningStart(wakeDay: "2026-10-25", settings: settings, clock: wsClock)
            == wsAt("2026-10-25T06:20:00+01:00"))
    }

    @Test func startsOnTheWallClock() {
        #expect(WakeRules.morningStart(wakeDay: "2026-03-29", settings: plan, clock: wsClock) == wsAt("2026-03-29T05:00:00+02:00"))
        #expect(WakeRules.explicitStart(wakeDay: "2026-03-29", settings: plan, clock: wsClock) == wsAt("2026-03-29T05:00:00+02:00"))
        #expect(WakeRules.morningStart(wakeDay: "2026-10-25", settings: plan, clock: wsClock) == wsAt("2026-10-25T05:00:00+01:00"))
        #expect(WakeRules.morningEnd(wakeDay: "2026-10-25", clock: wsClock) == wsAt("2026-10-25T12:00:00+01:00"))
        let tooEarly = WakeSign(kind: .button, at: wsAt("2026-03-29T04:59:00+02:00"))
        let inTime = WakeSign(kind: .button, at: wsAt("2026-03-29T05:00:00+02:00"))
        #expect(!wsCounts(tooEarly, now: tooEarly.at, settings: plan))
        #expect(wsCounts(inTime, now: inTime.at, settings: plan))
    }

    @Test func threeHoursAreRealHours() {
        // Spring: "Ins Bett" 01:30 (+01:00), opened 05:10 (+02:00) – 3 h 40 on the clock, 2 h 40 slept.
        let spring = wsOpen(since: wsAt("2026-03-29T01:30:00+01:00"), day: "2026-03-29")
        func openedSpring(_ text: String) -> Bool {
            let at = wsAt(text)
            return wsCounts(WakeSign(kind: .opened, at: at), now: at.addingTimeInterval(25), settings: plan, nights: [spring])
        }
        #expect(!openedSpring("2026-03-29T05:10:00+02:00"))
        #expect(openedSpring("2026-03-29T05:40:00+02:00"))
        // Autumn: "Ins Bett" 02:20 (+02:00, the first 02:20), opened 05:00 (+01:00) – 2 h 40 on the clock, 3 h 40 slept.
        let autumn = wsOpen(since: wsAt("2026-10-25T02:20:00+02:00"), day: "2026-10-25")
        let opened = WakeSign(kind: .opened, at: wsAt("2026-10-25T05:00:00+01:00"))
        #expect(wsCounts(opened, now: opened.at.addingTimeInterval(25), settings: plan, nights: [autumn]))
    }

    @Test func eighteenHoursAreRealHours() {
        // Autumn: 12:20 (+02:00) to 05:30 (+01:00) is 18 h 10 – stale, though the clock shows 17 h 10.
        let autumn = WakeSign(kind: .alarmWatch, at: wsAt("2026-10-24T12:20:00+02:00"), wakeDay: "2026-10-24")
        #expect(!wsCounts(autumn, now: wsAt("2026-10-25T05:30:00+01:00")))
        // Spring: 11:20 (+01:00) to 05:30 (+02:00) is 17 h 10 – still counts, though the clock shows 18 h 10.
        let spring = WakeSign(kind: .alarmWatch, at: wsAt("2026-03-28T11:20:00+01:00"), wakeDay: "2026-03-28")
        #expect(wsCounts(spring, now: wsAt("2026-03-29T05:30:00+02:00")))
    }

    @Test func fileDaySwitchesAtSixOnTheWallClock() {
        #expect(WakeRules.fileDay(now: wsAt("2026-10-25T17:59:00+01:00"), openNight: nil, clock: wsClock) == "2026-10-25")
        #expect(WakeRules.fileDay(now: wsAt("2026-10-25T18:00:00+01:00"), openNight: nil, clock: wsClock) == "2026-10-26")
        #expect(WakeRules.fileDay(now: wsAt("2026-03-29T17:59:00+02:00"), openNight: nil, clock: wsClock) == "2026-03-29")
        #expect(WakeRules.fileDay(now: wsAt("2026-03-29T18:00:00+02:00"), openNight: nil, clock: wsClock) == "2026-03-30")
    }
}
