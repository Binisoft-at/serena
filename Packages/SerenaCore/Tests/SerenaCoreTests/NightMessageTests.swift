import Foundation
import Testing
@testable import SerenaCore

/// Serena's own message about the night: text, timing and the plan. Invented example data only.
private let msgClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let msgWatch = SleepSource(id: "watch", name: "Apple Watch", kind: .appleWatch)
private let msgDay = "2026-12-23"

/// "06:49" on 23 Dec. (winter time).
private func msgAt(_ time: String, day: String = msgDay) -> Date { ExchangeDate.parse("\(day)T\(time):00+01:00")! }

private func msgDebt(_ minutes: Double, balances: [Double]? = nil) -> SleepDebt {
    let list = (balances ?? [-minutes]).enumerated().map { index, balance in
        SleepDebt.Night(wakeDay: msgClock.day(msgDay, adding: index - (balances?.count ?? 1) + 1), sleptMinutes: 480 + balance,
                        balanceMinutes: balance, weight: 1, debtAfterMinutes: minutes)
    }
    return SleepDebt(minutes: minutes, level: SleepDebt.Level(minutes: minutes), needMinutes: 480, nights: list)
}

private func msgNeed(_ day: String = msgDay) -> SleepNeed {
    SleepNeed(wakeDay: day, base: SleepNeed.Base(minutes: 480, goalMinutes: 480), debtPaybackMinutes: 15)
}

private func msgScore(_ score: Int, asleep: Double) -> SleepScore {
    SleepScore(score: score, label: ScoreLabel(score: score), contributors: [], asleepMinutes: asleep, needMinutes: 495,
               hasStages: true)
}

/// From Apple Health: 23:12 the evening before to `end` with 20 min awake (437 min asleep with the 06:49 end).
private func msgHealthNight(day: String = msgDay, end: String = "06:49", score: Int = 82,
                            debt: SleepDebt? = msgDebt(148)) -> NightAnalysis {
    let before = msgClock.day(day, adding: -1)
    let segments = [
        StageSegment(start: msgAt("23:12", day: before), end: msgAt("00:40", day: day), stage: .core),
        StageSegment(start: msgAt("00:40", day: day), end: msgAt("02:00", day: day), stage: .deep),
        StageSegment(start: msgAt("02:00", day: day), end: msgAt("02:20", day: day), stage: .awake),
        StageSegment(start: msgAt("02:20", day: day), end: msgAt("05:30", day: day), stage: .core),
        StageSegment(start: msgAt("05:30", day: day), end: msgAt(end, day: day), stage: .rem),
    ]
    let night = HealthNight(wakeDay: day, source: msgWatch, segments: segments)
    let metrics = NightMetrics(night: night)
    return NightAnalysis(wakeDay: day, night: night, metrics: metrics, score: msgScore(score, asleep: metrics.asleepMinutes),
                         need: msgNeed(day), debt: debt)
}

/// From the diary only: 23:40 to `end` as one block (435 min with the 06:55 end).
private func msgDiaryNight(day: String = msgDay, end: String = "06:55", score: Int = 79,
                           debt: SleepDebt? = msgDebt(148)) -> NightAnalysis {
    let metrics = NightMetrics(segments: [StageSegment(start: msgAt("23:40", day: msgClock.day(day, adding: -1)),
                                                       end: msgAt(end, day: day), stage: .asleep)])!
    return NightAnalysis(wakeDay: day, metrics: metrics, score: msgScore(score, asleep: metrics.asleepMinutes),
                         need: msgNeed(day), debt: debt, usesDiaryTimes: true)
}

private func message(_ night: NightAnalysis) -> NightMessage { NightMessageText.make(night, clock: msgClock)! }

@Suite("Night message text")
struct NightMessageTextTests {
    @Test func theFixtureNight() throws {
        let text = try #require(NightMessageText.make(msgHealthNight(), clock: msgClock))
        #expect(text.wakeDay == msgDay)
        #expect(text.title == "Schlafwert 82 \u{00B7} Gut")
        #expect(text.body == "7 h 17 min geschlafen, Bedarf 8 h 15 min\n23:12\u{2013}06:49 \u{00B7} Apple Watch\nSchlafkonto \u{2212}2 h 28 min")
        #expect(text.identifier == "serena.night.2026-12-23")
        // The same night always gives the same text, so a pass with nothing new changes nothing.
        #expect(NightMessageText.make(msgHealthNight(), clock: msgClock) == text)
    }

    @Test func variants() {
        let diary = message(msgDiaryNight())
        #expect(diary.title == "Schlafwert 79 \u{00B7} Gut")
        #expect(diary.body == "7 h 15 min geschlafen, Bedarf 8 h 15 min\n23:40\u{2013}06:55 \u{00B7} Schlaftagebuch\nSchlafkonto \u{2212}2 h 28 min")
        #expect(message(msgHealthNight(debt: msgDebt(0, balances: [20, 25, 30]))).body.hasSuffix("\nSchlafkonto +25 min"))
        #expect(message(msgHealthNight(debt: msgDebt(10, balances: [-10]))).body.hasSuffix("\nSchlafkonto ausgeglichen"))
        #expect(message(msgHealthNight(debt: msgDebt(0, balances: [10]))).body.hasSuffix("\nSchlafkonto ausgeglichen"))
        #expect(message(msgHealthNight(debt: msgDebt(15))).body.hasSuffix("\nSchlafkonto \u{2212}15 min"))
        let noBank = message(msgHealthNight(debt: nil))
        #expect(noBank.body == "7 h 17 min geschlafen, Bedarf 8 h 15 min\n23:12\u{2013}06:49 \u{00B7} Apple Watch")
        #expect(message(msgHealthNight(score: 90)).title == "Schlafwert 90 \u{00B7} Ausgezeichnet")
        #expect(message(msgHealthNight(score: 60)).title == "Schlafwert 60 \u{00B7} Mittel")
        #expect(message(msgHealthNight(score: 40)).title == "Schlafwert 40 \u{00B7} Schwach")
    }

    @Test func nothingWithoutScoreMetricsOrNeed() {
        var night = msgHealthNight()
        night.score = nil
        #expect(NightMessageText.make(night, clock: msgClock) == nil)
        night = msgHealthNight()
        night.need = nil
        #expect(NightMessageText.make(night, clock: msgClock) == nil)
        night = msgHealthNight()
        night.metrics = nil
        #expect(NightMessageText.make(night, clock: msgClock) == nil)
    }

    @Test func calm() {
        let nights = [msgHealthNight(), msgDiaryNight(), msgHealthNight(score: 30, debt: msgDebt(400)),
                      msgHealthNight(debt: msgDebt(0, balances: [120]))]
        for night in nights {
            let text = message(night)
            let all = (text.title + "\n" + text.body).lowercased()
            #expect(!all.contains("!"))
            for word in ["leichtschlaf", "tiefschlaf", "rem", "erholung", "schuld", "smart", "musst", "solltest"] {
                #expect(!all.contains(word), "\(word)")
            }
            #expect(!BuddyCopy.bannedPhrases.contains { all.contains($0.lowercased()) })
        }
    }

    @Test func identifiers() {
        #expect(NightMessage.identifier(day: msgDay) == "serena.night.2026-12-23")
        #expect(NightMessage.day(fromIdentifier: "serena.night.2026-12-23") == msgDay)
        #expect(NightMessage.day(fromIdentifier: "serena.night.2026-13-40") == nil)
        #expect(NightMessage.day(fromIdentifier: "serena.night.") == nil)
        #expect(NightMessage.day(fromIdentifier: "serena.winddown.2026-12-23") == nil)
        #expect(NightMessage.threadIdentifier == "serena.night")
        #expect(NightMessage.categoryIdentifier == "serena.night")
        #expect(NightMessage.hiddenPreviewsPlaceholder == "Deine Nacht")
    }
}

@Suite("Night message timing")
struct NightMessageTimingTests {
    let awake = NightMessageWake.awake(at: msgAt("06:49"), byAlarm: true)

    @Test func afterTheSign() {
        func at(_ health: String?, usual: Bool = false, read: String? = nil) -> Date? {
            NightMessagePlan.deliverAt(wake: awake, healthWake: health.map { msgAt($0) }, healthIsUsual: usual,
                                       lastHealthReadAt: read.map { msgAt($0) }, morningStart: msgAt("06:15"))
        }
        // Diary user, or Health read: +5.
        #expect(at(nil) == msgAt("06:54"))
        #expect(at("06:40") == msgAt("06:54"))
        #expect(at("07:10") == msgAt("06:54"))
        // Health ended more than 40 min before the sign: +20.
        #expect(at("06:09") == msgAt("06:54"))
        #expect(at("06:08") == msgAt("07:09"))
        // Health is the usual source but today's night isn't read: the +30 cap.
        #expect(at(nil, usual: true) == msgAt("07:19"))
        #expect(at(nil, usual: true, read: "06:58") == msgAt("07:19"))
        // A Health night read only before the sign (a glance at the phone in the night): still the cap.
        #expect(at("05:30", usual: true, read: "05:31") == msgAt("07:19"))
        #expect(at("06:45", usual: true) == msgAt("07:19"))
        // Read after the sign: at once, whatever +5 / +20 would say – also the +20 case read at +8.
        #expect(at("06:45", usual: true, read: "06:51") == msgAt("06:51"))
        #expect(at("05:30", usual: true, read: "06:57") == msgAt("06:57"))
    }

    @Test func withoutASign() {
        #expect(NightMessagePlan.deliverAt(wake: .noSign, healthWake: msgAt("07:30"), healthIsUsual: true,
                                           morningStart: msgAt("07:00")) == msgAt("07:50"))
        #expect(NightMessagePlan.deliverAt(wake: .noSign, healthWake: nil, healthIsUsual: true, morningStart: nil) == nil)
        #expect(NightMessagePlan.deliverAt(wake: .cleared, healthWake: msgAt("06:49"), healthIsUsual: false,
                                           morningStart: nil) == nil)
        // Only a Health night that ended in the morning: one that ends at 04:30 or 03:00 (a partial read at a
        // night-time unlock) gets no message without a sign.
        #expect(NightMessagePlan.deliverAt(wake: .noSign, healthWake: msgAt("04:30"), healthIsUsual: false,
                                           morningStart: msgAt("07:00")) == nil)
        #expect(NightMessagePlan.deliverAt(wake: .noSign, healthWake: msgAt("03:00"), healthIsUsual: true,
                                           morningStart: msgAt("05:00")) == nil)
        #expect(NightMessagePlan.deliverAt(wake: .noSign, healthWake: msgAt("07:00"), healthIsUsual: false,
                                           morningStart: msgAt("07:00")) == msgAt("07:20"))
        // Never before the morning starts.
        #expect(NightMessagePlan.deliverAt(wake: .awake(at: msgAt("04:40"), byAlarm: false), healthWake: nil,
                                           healthIsUsual: false, morningStart: msgAt("05:00")) == msgAt("05:00"))
    }

    @Test func activeOnlyWithEvidenceOfBeingUp() {
        #expect(NightMessagePlan.isQuiet(wake: awake, healthWake: nil, lastHealthReadAt: nil))
        #expect(NightMessagePlan.isQuiet(wake: awake, healthWake: nil, lastHealthReadAt: msgAt("06:30")))
        #expect(!NightMessagePlan.isQuiet(wake: awake, healthWake: nil, lastHealthReadAt: msgAt("06:51")))
        #expect(!NightMessagePlan.isQuiet(wake: awake, healthWake: msgAt("06:59"), lastHealthReadAt: nil))
        #expect(!NightMessagePlan.isQuiet(wake: awake, healthWake: msgAt("06:49"), lastHealthReadAt: nil))
        // A Health night that ended before the stop (read at a glance at 06:20) says nothing about after it.
        #expect(NightMessagePlan.isQuiet(wake: awake, healthWake: msgAt("06:20"), lastHealthReadAt: nil))
        #expect(NightMessagePlan.isQuiet(wake: awake, healthWake: msgAt("06:20"), lastHealthReadAt: msgAt("06:21")))
        // Health says the person slept on after stopping the alarm.
        #expect(NightMessagePlan.isQuiet(wake: awake, healthWake: msgAt("07:00"), lastHealthReadAt: nil))
        // "Ich bin wach", a check-in or opening Serena: the person is up.
        #expect(!NightMessagePlan.isQuiet(wake: .awake(at: msgAt("06:49"), byAlarm: false), healthWake: nil, lastHealthReadAt: nil))
        #expect(NightMessagePlan.isQuiet(wake: .noSign, healthWake: msgAt("06:49"), lastHealthReadAt: msgAt("07:30")))
        #expect(NightMessagePlan.isQuiet(wake: .cleared, healthWake: nil, lastHealthReadAt: msgAt("07:30")))
    }

    @Test func triggerDelay() {
        let now = msgAt("06:50")
        #expect(NightMessagePlan.triggerDelay(at: msgAt("06:54"), now: now) == 240)
        #expect(NightMessagePlan.triggerDelay(at: now, now: now) == nil)
        #expect(NightMessagePlan.triggerDelay(at: msgAt("06:40"), now: now) == nil)
        #expect(NightMessagePlan.triggerDelay(at: now.addingTimeInterval(0.2), now: now) == 1)
    }

    @Test func healthIsUsual() {
        func nights(_ offsets: [Int], diary: [Int] = []) -> [String: NightAnalysis] {
            var map: [String: NightAnalysis] = [:]
            for offset in offsets {
                let day = msgClock.day(msgDay, adding: offset)
                map[day] = msgHealthNight(day: day)
            }
            for offset in diary {
                let day = msgClock.day(msgDay, adding: offset)
                map[day] = msgDiaryNight(day: day)
            }
            return map
        }
        #expect(NightMessagePlan.healthIsUsual(nights([-1, -4, -7]), day: msgDay, clock: msgClock))
        #expect(!NightMessagePlan.healthIsUsual(nights([-1, -4], diary: [-2, -3, -5]), day: msgDay, clock: msgClock))
        // Today's own night and nights older than a week don't count.
        #expect(!NightMessagePlan.healthIsUsual(nights([0, -1, -8]), day: msgDay, clock: msgClock))
        #expect(!NightMessagePlan.healthIsUsual([:], day: msgDay, clock: msgClock))
    }
}

/// An input with everything a normal alarm morning has; each test changes what it is about.
private func plan(now: String = "06:50", isOn: Bool = true, hera: HeraMorningDecision = .serenaSends,
                  wake: NightMessageWake = .awake(at: msgAt("06:49"), byAlarm: true),
                  night: NightAnalysis? = msgDiaryNight(end: "06:49"), healthIsUsual: Bool = false,
                  lastHealthReadAt: Date? = nil, morningStart: String? = "06:15", seenAt: Date? = nil,
                  record: NightMessageRecord? = nil, pending: NightMessagePending? = nil,
                  delivered: NightMessageDelivered? = nil) -> NightMessageDecision {
    NightMessagePlan.decide(
        NightMessageInput(now: msgAt(now), day: msgDay, isOn: isOn, hera: hera, wake: wake, night: night,
                          healthIsUsual: healthIsUsual, lastHealthReadAt: lastHealthReadAt,
                          morningStart: morningStart.map { msgAt($0) }, seenAt: seenAt, record: record,
                          pending: pending, delivered: delivered),
        clock: msgClock)
}

private func pending(_ message: NightMessage, at: String, quiet: Bool = true) -> NightMessagePending {
    NightMessagePending(title: message.title, body: message.body, quiet: quiet, deliverAt: msgAt(at))
}

private func delivered(_ message: NightMessage, at: String) -> NightMessageDelivered {
    NightMessageDelivered(title: message.title, body: message.body, deliveredAt: msgAt(at))
}

private let scheduledRecord = NightMessageRecord(day: msgDay, scheduled: true)
private let deliveredRecord = NightMessageRecord(day: msgDay, delivered: true)

@Suite("Night message plan")
struct NightMessagePlanTests {
    let diary = message(msgDiaryNight(end: "06:49"))
    let health = message(msgHealthNight())

    @Test func schedulesAheadOrWhenDue() {
        let ahead = plan()
        #expect(ahead.action == .schedule(diary, at: msgAt("06:54"), quiet: true))
        #expect(ahead.record == scheduledRecord)
        // Already due: the planned time stays, the trigger is nil.
        let due = plan(now: "07:30")
        #expect(due.action == .schedule(diary, at: msgAt("06:54"), quiet: true))
        #expect(NightMessagePlan.triggerDelay(at: msgAt("06:54"), now: msgAt("07:30")) == nil)
        // A sign that proves the person is up: .active.
        #expect(plan(wake: .awake(at: msgAt("06:49"), byAlarm: false)).action == .schedule(diary, at: msgAt("06:54"), quiet: false))
        #expect(plan(lastHealthReadAt: msgAt("06:52")).action == .schedule(diary, at: msgAt("06:54"), quiet: false))
    }

    @Test func whoSends() {
        let waiting = pending(diary, at: "06:54")
        #expect(plan(hera: .heraSends).action == .none)
        let withdrawn = plan(hera: .heraSends, record: scheduledRecord, pending: waiting)
        #expect(withdrawn.action == .withdrawPending)
        #expect(!withdrawn.record.scheduled)
        // Unreadable: keep what is pending, even when the content changed; schedule nothing new.
        #expect(plan(hera: .unknown).action == .none)
        let kept = plan(hera: .unknown, night: msgHealthNight(), record: scheduledRecord, pending: waiting)
        #expect(kept.action == .none)
        #expect(kept.record == scheduledRecord)
        // Setting off (or not allowed, no iPhone): withdraw what is pending.
        #expect(plan(isOn: false).action == .none)
        #expect(plan(isOn: false, record: scheduledRecord, pending: waiting).action == .withdrawPending)
        // Hera now sends after Serena's message went out: it stays, no updates.
        #expect(plan(now: "07:10", hera: .heraSends, night: msgHealthNight(), record: deliveredRecord,
                     delivered: delivered(diary, at: "06:54")).action == .none)
    }

    @Test func onlyForTheDaysScoredNight() {
        #expect(plan(night: nil).action == .none)
        var unscored = msgDiaryNight(end: "06:49")
        unscored.score = nil
        #expect(plan(night: unscored).action == .none)
        #expect(plan(night: msgDiaryNight(day: "2026-12-22")).action == .none)
        // A pass for another day than today: withdraw, nothing new.
        let other = NightMessagePlan.decide(
            NightMessageInput(now: msgAt("06:50"), day: "2026-12-22", isOn: true, hera: .serenaSends,
                              wake: .awake(at: msgAt("06:49"), byAlarm: true), night: msgDiaryNight(day: "2026-12-22"),
                              pending: pending(diary, at: "06:54")),
            clock: msgClock)
        #expect(other.action == .withdrawPending)
    }

    @Test func noFirstDeliveryFrom14() {
        let late = NightMessageWake.awake(at: msgAt("11:30"), byAlarm: false)
        #expect(plan(now: "13:59", wake: late).action == .schedule(diary, at: msgAt("11:35"), quiet: false))
        #expect(plan(now: "14:00", wake: late).action == .none)
        #expect(plan(now: "16:00", wake: late).action == .none)
    }

    @Test func aPendingRequestIsReplacedOnlyWhenSomethingChanged() {
        let waiting = pending(diary, at: "06:54")
        let same = plan(now: "06:52", record: scheduledRecord, pending: waiting)
        #expect(same.action == .none)
        #expect(same.record == scheduledRecord)
        // The time back from userInfo a hair off is the same time.
        let roundTripped = NightMessagePending(title: diary.title, body: diary.body, quiet: true,
                                               deliverAt: msgAt("06:54").addingTimeInterval(0.3))
        #expect(plan(now: "06:52", record: scheduledRecord, pending: roundTripped).action == .none)
        // New figures, a new level, a new time: add again under the same identifier.
        #expect(plan(now: "06:52", night: msgDiaryNight(end: "06:49", score: 81), record: scheduledRecord,
                     pending: waiting).action == .schedule(message(msgDiaryNight(end: "06:49", score: 81)), at: msgAt("06:54"), quiet: true))
        #expect(plan(now: "06:52", lastHealthReadAt: msgAt("06:51"), record: scheduledRecord, pending: waiting).action
            == .schedule(diary, at: msgAt("06:54"), quiet: false))
        #expect(plan(now: "06:52", wake: .awake(at: msgAt("06:45"), byAlarm: true), record: scheduledRecord,
                     pending: waiting).action == .schedule(diary, at: msgAt("06:50"), quiet: true))
        // Without the planned time in userInfo it is added again (and then carries it).
        #expect(plan(now: "06:52", record: scheduledRecord,
                     pending: NightMessagePending(title: diary.title, body: diary.body, quiet: true, deliverAt: nil)).action
            == .schedule(diary, at: msgAt("06:54"), quiet: true))
    }

    /// I1: with Apple Health as the usual source the message waits for today's Health night (at most until the
    /// +30 cap) instead of going out with diary figures at +5.
    @Test func healthUsersWaitForTheirHealthNight() {
        let capped = plan(healthIsUsual: true)
        #expect(capped.action == .schedule(diary, at: msgAt("07:19"), quiet: true))
        // Unlocked at 06:58: the Health read works but the watch's night isn't there yet – same time, now .active.
        let unlocked = plan(now: "06:58", healthIsUsual: true, lastHealthReadAt: msgAt("06:58"), record: capped.record,
                            pending: pending(diary, at: "07:19"))
        #expect(unlocked.action == .schedule(diary, at: msgAt("07:19"), quiet: false))
        // The Health night arrives at 07:05: it goes out at once with its figures.
        let read = plan(now: "07:05", night: msgHealthNight(), healthIsUsual: true, lastHealthReadAt: msgAt("07:05"),
                        record: unlocked.record, pending: pending(diary, at: "07:19", quiet: false))
        #expect(read.action == .schedule(health, at: msgAt("07:05"), quiet: false))
        #expect(NightMessagePlan.triggerDelay(at: msgAt("07:05"), now: msgAt("07:05")) == nil)
        // Health ended long before the sign (+20 for a diary user): read at 06:57, it still goes out at once.
        let longBefore = msgHealthNight(end: "05:40")
        #expect(plan(now: "06:57", night: longBefore, healthIsUsual: true, lastHealthReadAt: msgAt("06:57")).action
            == .schedule(message(longBefore), at: msgAt("06:57"), quiet: false))
        // Never read: the request pending at the cap stays and goes out with the diary figures.
        #expect(plan(now: "07:19", healthIsUsual: true, record: capped.record, pending: pending(diary, at: "07:19")).action == .none)
        // Health, read right after the stop, says the person woke at the alarm: at once, and that is evidence enough.
        let early = msgHealthNight(end: "06:49")
        #expect(plan(night: early, healthIsUsual: true, lastHealthReadAt: msgAt("06:50")).action
            == .schedule(health, at: msgAt("06:50"), quiet: false))
    }

    /// D2: no sign at all, but today's Apple Health night: quietly 20 min after Health's wake-up.
    @Test func healthOnlyMorning() {
        let night = msgHealthNight(end: "07:40")
        let text = message(night)
        let first = plan(now: "08:10", wake: .noSign, night: night, healthIsUsual: true, lastHealthReadAt: msgAt("08:10"),
                         morningStart: "07:00")
        #expect(first.action == .schedule(text, at: msgAt("08:00"), quiet: true))
        #expect(plan(now: "07:45", wake: .noSign, night: night, morningStart: "07:00").action
            == .schedule(text, at: msgAt("08:00"), quiet: true))
        // Diary only and no sign: nothing.
        #expect(plan(wake: .noSign).action == .none)
        // Seen in Serena after Health's wake-up: no message without a sign that day …
        let seen = plan(now: "07:50", wake: .noSign, night: night, morningStart: "07:00", seenAt: msgAt("07:48"))
        #expect(seen.action == .none)
        #expect(seen.record.seenWithoutSign)
        #expect(!seen.record.seen)
        #expect(plan(now: "08:10", wake: .noSign, night: night, morningStart: "07:00", record: seen.record).action == .none)
        // … but the person may have gone back to sleep: a sign later still plans it.
        #expect(plan(now: "08:30", wake: .awake(at: msgAt("08:29"), byAlarm: true), night: night, morningStart: "07:00",
                     seenAt: msgAt("07:48"), record: seen.record).action == .schedule(text, at: msgAt("08:49"), quiet: true))
        // A Health night that ended at 05:40, before the morning (read at an early unlock): no message at the
        // morning's start.
        let partial = msgHealthNight(end: "05:40")
        #expect(plan(now: "07:05", wake: .noSign, night: partial, morningStart: "07:00").action == .none)
    }

    @Test func silentReplacementOfTheDeliveredMessage() {
        let shown = delivered(diary, at: "06:54")
        let first = msgAt("06:54")
        let replaced = plan(now: "07:20", night: msgHealthNight(), record: deliveredRecord, delivered: shown)
        #expect(replaced.action == .replaceDelivered(health, firstDeliveredAt: first))
        #expect(replaced.record.replaceCount == 1)
        // The same text: nothing.
        #expect(plan(now: "07:20", record: deliveredRecord, delivered: shown).action == .none)
        // Six replacements, 3 h after the delivery, or from 18:00: no more.
        var tired = deliveredRecord
        tired.replaceCount = 6
        #expect(plan(now: "07:20", night: msgHealthNight(), record: tired, delivered: shown).action == .none)
        tired.replaceCount = 5
        #expect(plan(now: "07:20", night: msgHealthNight(), record: tired, delivered: shown).action
            == .replaceDelivered(health, firstDeliveredAt: first))
        #expect(plan(now: "09:53", night: msgHealthNight(), record: deliveredRecord, delivered: shown).action
            == .replaceDelivered(health, firstDeliveredAt: first))
        #expect(plan(now: "09:54", night: msgHealthNight(), record: deliveredRecord, delivered: shown).action == .none)
        let afternoon = delivered(diary, at: "15:30")
        #expect(plan(now: "17:59", night: msgHealthNight(), record: deliveredRecord, delivered: afternoon).action
            == .replaceDelivered(health, firstDeliveredAt: msgAt("15:30")))
        #expect(plan(now: "18:00", night: msgHealthNight(), record: deliveredRecord, delivered: afternoon).action == .none)
    }

    /// I3: the 3 h count from the first delivery. iOS dates a silent replacement anew, so the first time travels
    /// in its userInfo.
    @Test func replacementsCountFromTheFirstDelivery() {
        let first = msgAt("06:54")
        // Replaced at 08:00: iOS now says 08:00, userInfo says 06:54.
        let shown = NightMessageDelivered(title: diary.title, body: diary.body, deliveredAt: msgAt("08:00"),
                                          firstDeliveredAt: first)
        #expect(shown.firstDelivery == first)
        let record = NightMessageRecord(day: msgDay, delivered: true, replaceCount: 1)
        #expect(plan(now: "09:50", night: msgHealthNight(), record: record, delivered: shown).action
            == .replaceDelivered(health, firstDeliveredAt: first))
        #expect(plan(now: "10:00", night: msgHealthNight(), record: record, delivered: shown).action == .none)
        // Being in Serena after the first delivery (before the replacement) ends them as well.
        let seen = plan(now: "09:00", night: msgHealthNight(), seenAt: msgAt("07:30"), record: record, delivered: shown)
        #expect(seen.action == .none)
        #expect(seen.record.seen)
        // A value later than iOS's own date is ignored.
        #expect(NightMessageDelivered(title: "", body: "", deliveredAt: first, firstDeliveredAt: msgAt("09:00")).firstDelivery
            == first)
    }

    @Test func goneFromNotificationCenterNeverComesAgain() {
        // It was pending at 06:54 and isn't any more: it went out (and was swiped away before this pass).
        let gone = plan(now: "07:30", night: msgHealthNight(), record: scheduledRecord)
        #expect(gone.action == .none)
        #expect(gone.record == deliveredRecord)
        #expect(plan(now: "08:00", night: msgHealthNight(), record: gone.record).action == .none)
        // Seen in Notification Center without a record (a fresh install keeps none): it went out.
        let found = plan(now: "07:30", record: nil, delivered: delivered(diary, at: "06:54"))
        #expect(found.record.delivered)
        #expect(found.action == .none)
    }

    /// I4: the person looked at the night in Serena before the message went out.
    @Test func seenInSerenaBeforeTheMessage() {
        let waiting = pending(diary, at: "06:54")
        let seen = plan(now: "06:53", seenAt: msgAt("06:52"), record: scheduledRecord, pending: waiting)
        #expect(seen.action == .withdrawPending)
        #expect(seen.record.seen)
        #expect(!seen.record.scheduled)
        // Nothing later that day, also with new figures.
        #expect(plan(now: "07:30", night: msgHealthNight(), record: seen.record).action == .none)
        // Opened before the sign (e.g. at 06:30 with a Health night that ended early) doesn't count.
        #expect(plan(seenAt: msgAt("06:30")).action == .schedule(diary, at: msgAt("06:54"), quiet: true))
        // Seen yesterday doesn't count either.
        #expect(plan(seenAt: msgAt("07:00", day: "2026-12-22")).action == .schedule(diary, at: msgAt("06:54"), quiet: true))
    }

    /// I4: a look at Serena before any sign never takes the day's message away.
    @Test func seenBeforeAnySignDoesNotCancelTheDay() {
        // A partial Health night (to 06:05) is read; Serena opened at 06:10, before the morning starts (06:15).
        let partial = msgHealthNight(end: "06:05")
        let early = plan(now: "06:11", wake: .noSign, night: partial, seenAt: msgAt("06:10"))
        #expect(early.action == .none)
        #expect(!early.record.seen)
        #expect(!early.record.seenWithoutSign)
        // From the morning's start it counts for the morning without a sign only.
        let inMorning = plan(now: "06:31", wake: .noSign, night: partial, seenAt: msgAt("06:30"))
        #expect(inMorning.record.seenWithoutSign)
        #expect(!inMorning.record.seen)
        // Then they sleep on until the 07:00 alarm: the message comes.
        let full = msgHealthNight(end: "07:00")
        #expect(plan(now: "07:01", wake: .awake(at: msgAt("07:00"), byAlarm: true), night: full, seenAt: msgAt("06:30"),
                     record: inMorning.record).action == .schedule(message(full), at: msgAt("07:05"), quiet: false))
    }

    /// I3: being in Serena after the delivery ends the replacements.
    @Test func seenAfterTheMessageEndsTheReplacements() {
        let shown = delivered(diary, at: "06:54")
        let seen = plan(now: "07:20", night: msgHealthNight(), seenAt: msgAt("07:10"), record: deliveredRecord, delivered: shown)
        #expect(seen.action == .none)
        #expect(seen.record.seen)
        #expect(plan(now: "07:40", night: msgHealthNight(), record: seen.record, delivered: shown).action == .none)
        // In Serena before the delivery (and the message still went out): replacements go on.
        #expect(plan(now: "07:20", night: msgHealthNight(), seenAt: msgAt("06:40"), record: deliveredRecord,
                     delivered: shown).action == .replaceDelivered(health, firstDeliveredAt: msgAt("06:54")))
    }

    @Test func clearedBeforeTheMessage() {
        let cleared = plan(now: "06:52", wake: .cleared, record: scheduledRecord, pending: pending(diary, at: "06:54"))
        #expect(cleared.action == .withdrawPending)
        #expect(cleared.record == NightMessageRecord(day: msgDay))
        // Cleared: no Health-only message either.
        #expect(plan(now: "07:30", wake: .cleared, night: msgHealthNight(), record: cleared.record).action == .none)
        // The next sign plans it again.
        #expect(plan(now: "07:35", wake: .awake(at: msgAt("07:34"), byAlarm: true), record: cleared.record).action
            == .schedule(diary, at: msgAt("07:39"), quiet: true))
    }

    /// I3: after the delivery a clear removes only what is pending; the delivered one stays and isn't updated.
    @Test func clearedAfterTheMessage() {
        let shown = delivered(diary, at: "06:54")
        let cleared = plan(now: "07:00", wake: .cleared, night: msgHealthNight(), record: deliveredRecord, delivered: shown)
        #expect(cleared.action == .none)
        #expect(cleared.record.delivered)
        #expect(cleared.record.seen)
        // Up again later: still nothing new that day.
        #expect(plan(now: "08:30", wake: .awake(at: msgAt("08:25"), byAlarm: false), night: msgHealthNight(end: "08:20"),
                     record: cleared.record, delivered: shown).action == .none)
    }

    @Test func aRecordOfAnotherDayCountsAsNone() {
        let old = NightMessageRecord(day: "2026-12-22", scheduled: false, delivered: true, replaceCount: 6, seen: true)
        let fresh = plan(record: old)
        #expect(fresh.action == .schedule(diary, at: msgAt("06:54"), quiet: true))
        #expect(fresh.record == scheduledRecord)
    }

    @Test func afterTheDeliveryNeverASecondOne() {
        // Whatever comes later – a new sign, Health, an earlier sign – nothing is scheduled again.
        for wake in [NightMessageWake.awake(at: msgAt("06:30"), byAlarm: false), .noSign,
                     .awake(at: msgAt("07:30"), byAlarm: true)] {
            let decision = plan(now: "07:40", wake: wake, night: msgHealthNight(), record: deliveredRecord)
            #expect(decision.action == .none)
        }
    }

    /// The record holds flags and a counter only: no text, no hash, no time.
    @Test func recordStoresNoTextAndNoTime() throws {
        let record = NightMessageRecord(day: msgDay, scheduled: true, delivered: true, replaceCount: 2, seen: true,
                                        seenWithoutSign: true)
        let data = try JSONEncoder().encode(record)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["day", "scheduled", "delivered", "replaceCount", "seen", "seenWithoutSign"])
        #expect(try JSONDecoder().decode(NightMessageRecord.self, from: data) == record)
        // Lenient: an empty or partly broken record still reads.
        #expect(try JSONDecoder().decode(NightMessageRecord.self, from: Data("{}".utf8)) == NightMessageRecord(day: ""))
        let odd = try JSONDecoder().decode(NightMessageRecord.self, from: Data(#"{"day":"2026-12-23","replaceCount":"x","seen":true}"#.utf8))
        #expect(odd == NightMessageRecord(day: msgDay, seen: true))
    }
}
