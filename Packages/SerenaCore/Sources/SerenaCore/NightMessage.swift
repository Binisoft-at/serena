import Foundation

// Serena's own message about the night (a local notification on the iPhone).
//
// Hera sends the one morning message in the normal case. Serena sends hers only when Hera's morning.json says
// Hera won't (`HeraMorningReader`), and only about sleep: the score, how long, when, and the sleep bank. The
// app schedules it ahead (UNTimeIntervalNotificationTrigger) whenever it runs – an alarm stop, a watch event, a
// Health delivery, an opening – and every later pass decides again with `NightMessagePlan.decide`. The text
// holds Apple Health values, so it lives only in the request iOS keeps on the device: Serena stores no copy
// and no hash of it, and nothing that carries a Health time (`NightMessageRecord`).

/// One message about a night: what iOS shows.
public struct NightMessage: Equatable, Sendable {
    /// The wake day the night counts for ("2026-12-23").
    public var wakeDay: String
    /// "Schlafwert 82 · Gut"
    public var title: String
    /// Two or three lines, see `NightMessageText.make`.
    public var body: String

    public init(wakeDay: String, title: String, body: String) {
        self.wakeDay = wakeDay
        self.title = title
        self.body = body
    }

    /// The notifications' thread, so iOS groups the mornings.
    public static let threadIdentifier = "serena.night"
    /// The notification category: no actions; on a locked screen without previews iOS shows "Deine Nacht".
    public static let categoryIdentifier = "serena.night"
    /// `hiddenPreviewsBodyPlaceholder` of the category.
    public static let hiddenPreviewsPlaceholder = "Deine Nacht"
    /// The request identifier is this plus the wake day: one request per morning, so adding it again replaces
    /// the pending or delivered one instead of posting a second.
    public static let identifierPrefix = "serena.night."
    /// userInfo key of the wake day (a String).
    public static let wakeDayKey = "wakeDay"
    /// userInfo key of the planned delivery time (seconds since 1970, a Double), so the next pass can tell
    /// whether the pending request still goes out at the right time. iOS keeps it next to the text, which
    /// already holds the same night; Serena keeps no copy.
    public static let deliverAtKey = "deliverAt"
    /// userInfo key of the day's first delivery on a silent replacement (seconds since 1970, a Double). For iOS a
    /// replacement is a new delivery with a new date; the replacements end 3 h after the first one, so it travels
    /// along. iOS keeps it next to the text; Serena keeps no copy.
    public static let firstDeliveredAtKey = "firstDeliveredAt"

    /// "serena.night.2026-12-23"
    public static func identifier(day: String) -> String { identifierPrefix + day }

    /// The wake day of one of Serena's night-message identifiers; nil for any other identifier.
    public static func day(fromIdentifier identifier: String) -> String? {
        guard identifier.hasPrefix(identifierPrefix) else { return nil }
        let day = String(identifier.dropFirst(identifierPrefix.count))
        return BinisoftExchange.isDay(day) ? day : nil
    }

    public var identifier: String { Self.identifier(day: wakeDay) }
}

/// The text of the message, German as written in Austria, calm: no "!", no stages, no claims about light
/// sleep or smart wake, no recovery, no coaching. The need is the only target it names.
public enum NightMessageText {
    /// The message for a scored night; nil without score, metrics or need (a night Serena couldn't judge gets
    /// no message).
    ///
    ///     Schlafwert 82 · Gut
    ///     7 h 17 min geschlafen, Bedarf 8 h 15 min
    ///     23:12–06:49 · Apple Watch
    ///     Schlafkonto −2 h 28 min
    ///
    /// The source is "Schlaftagebuch" for a diary-only night. The sleep bank line says "+25 min" for a credit
    /// and "ausgeglichen" within ±15 min, as the trend card does; it is left out when the bank has no data. A
    /// negative bank is written as a plain signed amount, no "Schuld", no warning.
    public static func make(_ night: NightAnalysis, clock: DayClock) -> NightMessage? {
        guard let metrics = night.metrics, let score = night.score, let need = night.need else { return nil }
        let title = "Schlafwert \(score.score) \u{00B7} \(score.label.title)"
        var lines = [
            "\(SerenaFormat.duration(metrics.asleepMinutes)) geschlafen, Bedarf \(SerenaFormat.duration(Double(need.totalMinutes)))",
            "\(SerenaFormat.clock(metrics.sleepOnset, clock: clock))\u{2013}\(SerenaFormat.clock(metrics.finalWake, clock: clock))"
                + " \u{00B7} \(night.sourceName)",
        ]
        if let bank = SleepTrends.bank(night) { lines.append("Schlafkonto \(bankText(bank))") }
        return NightMessage(wakeDay: night.wakeDay, title: title, body: lines.joined(separator: "\n"))
    }

    /// "−2 h 28 min", "+25 min", "ausgeglichen" (less than `SleepTrends.balancedMinutes` either way).
    static func bankText(_ minutes: Double) -> String {
        guard minutes.isFinite, abs(minutes) >= SleepTrends.balancedMinutes else { return "ausgeglichen" }
        return SerenaFormat.signedDuration(minutes)
    }
}

/// The day's wake sign as the plan sees it (from the app's wake state for the day).
public enum NightMessageWake: Equatable, Sendable {
    /// No sign of being up for the day yet.
    case noSign
    /// The day's first sign: when, and whether it was an alarm stop (alarmWatch, alarmPhone). Stopping an
    /// alarm doesn't prove the person stayed up; any other sign (button, check-in, opened) does.
    case awake(at: Date, byAlarm: Bool)
    /// A sign was cleared again (watch snooze, back to bed within 3 h, undo) and no new sign came since.
    case cleared

    public var awakeAt: Date? {
        if case .awake(let at, _) = self { return at }
        return nil
    }
}

/// The day's request while iOS still holds it as pending (`pendingNotificationRequests`).
public struct NightMessagePending: Equatable, Sendable {
    public var title: String
    public var body: String
    /// Its interruption level is `.passive`.
    public var quiet: Bool
    /// The planned time from userInfo (`NightMessage.deliverAtKey`); nil when it isn't there.
    public var deliverAt: Date?

    public init(title: String, body: String, quiet: Bool, deliverAt: Date?) {
        self.title = title
        self.body = body
        self.quiet = quiet
        self.deliverAt = deliverAt
    }
}

/// The day's notification while it is still in Notification Center (`deliveredNotifications`).
public struct NightMessageDelivered: Equatable, Sendable {
    public var title: String
    public var body: String
    /// When iOS delivered what it shows now (`UNNotification.date`). A silent replacement is a new delivery, so
    /// after one this is the replacement's time.
    public var deliveredAt: Date
    /// The day's first delivery, from a replacement's userInfo (`NightMessage.firstDeliveredAtKey`); nil while
    /// the first one is shown.
    public var firstDeliveredAt: Date?

    public init(title: String, body: String, deliveredAt: Date, firstDeliveredAt: Date? = nil) {
        self.title = title
        self.body = body
        self.deliveredAt = deliveredAt
        self.firstDeliveredAt = firstDeliveredAt
    }

    /// When the day's message first went out: the silent replacements count from it, not from the latest one.
    public var firstDelivery: Date { min(firstDeliveredAt ?? deliveredAt, deliveredAt) }
}

/// What Serena keeps about the day's message, device-only (UserDefaults.standard). Flags and a counter only:
/// no text, no hash of it, and no time – a planned time can be Apple Health's wake-up plus 20 min, and the
/// device backup must not carry Health values. The times the plan needs come from iOS on each pass (the
/// pending request's userInfo, the delivered notification's date).
public struct NightMessageRecord: Codable, Equatable, Sendable {
    /// The wake day; a record of another day counts as none.
    public var day: String
    /// A request was added for the day and not withdrawn, and it hadn't gone out at the last pass. Once iOS no
    /// longer lists it as pending, it went out – also when the person has already swiped it away.
    public var scheduled: Bool
    /// It went out. There is at most one delivery per day: after it only silent replacements follow.
    public var delivered: Bool
    /// Silent replacements of the delivered notification (at most `NightMessagePlan.maxReplacements`).
    public var replaceCount: Int
    /// Nothing more for the day: the person saw the night in Serena after the wake sign (before the message
    /// went out, or after it, which ends the replacements), or the sign was cleared after the message had gone out.
    public var seen: Bool
    /// The person saw the night in Serena while there was no wake sign yet: no message without a sign that day.
    /// It doesn't count once a sign comes – the person may have gone back to sleep – so a sign later still plans
    /// the message.
    public var seenWithoutSign: Bool

    public init(day: String, scheduled: Bool = false, delivered: Bool = false, replaceCount: Int = 0, seen: Bool = false,
                seenWithoutSign: Bool = false) {
        self.day = day
        self.scheduled = scheduled
        self.delivered = delivered
        self.replaceCount = replaceCount
        self.seen = seen
        self.seenWithoutSign = seenWithoutSign
    }

    /// Lenient: a missing or broken field keeps its default, so a record of an older build still reads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        day = v(.day, "")
        scheduled = v(.scheduled, false)
        delivered = v(.delivered, false)
        replaceCount = v(.replaceCount, 0)
        seen = v(.seen, false)
        seenWithoutSign = v(.seenWithoutSign, false)
    }

    private enum CodingKeys: String, CodingKey { case day, scheduled, delivered, replaceCount, seen, seenWithoutSign }
}

/// Everything one pass of the plan looks at. The app fills it; `NightMessagePlan.decide` only reads it.
public struct NightMessageInput: Equatable, Sendable {
    public var now: Date
    /// The wake day the message is for: `NightMessagePlan.day(now:clock:)`. The pending and delivered request
    /// below are the ones with `NightMessage.identifier(day:)`.
    public var day: String
    /// Serena may post at all: the setting "Mitteilung zur Nacht" is on, the device is an iPhone, the store is
    /// real (no demo, tour, preview, test or in-memory store) and notifications are authorized, provisional or
    /// ephemeral.
    public var isOn: Bool
    /// `HeraMorningReader.read`; `.serenaSends` when there is no App Group folder.
    public var hera: HeraMorningDecision
    /// The day's wake sign.
    public var wake: NightMessageWake
    /// The analysed night of `day` (`SleepAnalysis.nights[day]`), scored or not; nil without one.
    public var night: NightAnalysis?
    /// `NightMessagePlan.healthIsUsual`: most recent nights came from Apple Health.
    public var healthIsUsual: Bool
    /// The last successful Apple Health read. One after the wake sign means the phone was unlocked since, so
    /// the person is up.
    public var lastHealthReadAt: Date?
    /// The start of the day's morning (`WakeRules.morningStart`): no first delivery before it.
    public var morningStart: Date?
    /// The last time Serena stayed in the foreground past the dwell time while the day's scored night existed.
    public var seenAt: Date?
    public var record: NightMessageRecord?
    public var pending: NightMessagePending?
    public var delivered: NightMessageDelivered?

    public init(now: Date, day: String, isOn: Bool, hera: HeraMorningDecision, wake: NightMessageWake,
                night: NightAnalysis?, healthIsUsual: Bool = false, lastHealthReadAt: Date? = nil,
                morningStart: Date? = nil, seenAt: Date? = nil, record: NightMessageRecord? = nil,
                pending: NightMessagePending? = nil, delivered: NightMessageDelivered? = nil) {
        self.now = now
        self.day = day
        self.isOn = isOn
        self.hera = hera
        self.wake = wake
        self.night = night
        self.healthIsUsual = healthIsUsual
        self.lastHealthReadAt = lastHealthReadAt
        self.morningStart = morningStart
        self.seenAt = seenAt
        self.record = record
        self.pending = pending
        self.delivered = delivered
    }
}

/// What the app does with iOS after a pass.
public enum NightMessageAction: Equatable, Sendable {
    /// Leave iOS as it is.
    case none
    /// Add the request `NightMessage.identifier(day:)`: new, or replacing the pending one. `at` is the planned
    /// time (put it into userInfo under `NightMessage.deliverAtKey`); the trigger is
    /// `NightMessagePlan.triggerDelay(at:now:)` – nil when it is already due. `quiet`: interruption level
    /// `.passive`, else `.active`. Never a sound, a badge or `.timeSensitive`.
    case schedule(NightMessage, at: Date, quiet: Bool)
    /// Replace the delivered notification silently: the same identifier, a nil trigger, `.passive`. Put
    /// `firstDeliveredAt` into userInfo under `NightMessage.firstDeliveredAtKey`: iOS dates the replacement anew.
    case replaceDelivered(NightMessage, firstDeliveredAt: Date)
    /// Remove the pending request. A delivered notification always stays: taking it back and sending again
    /// would make two.
    case withdrawPending
}

/// The result of a pass: what to do, and the record to keep.
/// - `.schedule`, `.replaceDelivered`: save the record only after the request was added; when adding fails keep
///   the old one, so the next pass tries again (a record that says "scheduled" with nothing pending reads as
///   "went out").
/// - `.withdrawPending`: save the record first, then remove. A crash in between leaves the request pending, and
///   the next pass sees it and decides again.
/// - `.none`: save it (it may have learned that the message went out, or that the night was seen).
public struct NightMessageDecision: Equatable, Sendable {
    public var action: NightMessageAction
    public var record: NightMessageRecord

    public init(action: NightMessageAction, record: NightMessageRecord) {
        self.action = action
        self.record = record
    }
}

/// When Serena's message goes out, and whether to schedule, replace or withdraw it. Pure: the same input always
/// gives the same decision, so every rule is tested on Linux.
public enum NightMessagePlan {
    /// Hera's timing: the message comes 5 min after the wake sign …
    public static let afterWake: TimeInterval = 5 * 60
    /// … or 20 min after it when Apple Health's night ended more than `healthGap` before the sign (the person
    /// was up long before; a few more minutes let late data arrive).
    public static let afterLateHealth: TimeInterval = 20 * 60
    public static let healthGap: TimeInterval = 40 * 60
    /// Without any sign: 20 min after the wake-up Apple Health recorded. Only Serena's own trigger, never
    /// written to wake.json.
    public static let afterHealthOnly: TimeInterval = 20 * 60
    /// When most nights come from Apple Health but today's isn't read yet (the iPhone is usually locked at the
    /// alarm stop), the message waits up to this long after the sign rather than going out with diary figures
    /// that a later silent update would change.
    public static let healthCap: TimeInterval = 30 * 60
    /// A Health wake-up at most this long after the sign means the person didn't fall asleep again.
    public static let upSlack: TimeInterval = 10 * 60
    /// The first delivery only before 14:00.
    public static let latestFirstHour = 14
    /// Silent replacements only before 18:00 …
    public static let latestReplaceHour = 18
    /// … at most this often …
    public static let maxReplacements = 6
    /// … and only this long after the delivery (hourly heart-rate deliveries would keep re-posting it).
    public static let replaceFor: TimeInterval = 3 * 3600
    /// Apple Health is the usual source with a Health night in at least 3 of the 7 nights before the day.
    public static let usualHealthNights = 3
    public static let usualHealthWindow = 7

    /// The wake day a pass plans for: the calendar day of `now`. A first delivery only happens before 14:00 and
    /// a replacement before 18:00, so it is always the morning's own day.
    public static func day(now: Date, clock: DayClock) -> String { clock.day(now) }

    /// Whether Apple Health is the usual source: at least `usualHealthNights` of the `usualHealthWindow` wake
    /// days before `day` have a night from Apple Health (`NightAnalysis.night`). A missing day counts as none.
    public static func healthIsUsual(_ nights: [String: NightAnalysis], day: String, clock: DayClock) -> Bool {
        let count = (1...usualHealthWindow).filter { nights[clock.day(day, adding: -$0)]?.night != nil }.count
        return count >= usualHealthNights
    }

    /// The trigger delay for a planned time: nil when it is due (nil trigger, delivered at once), else at least
    /// 1 s (UNTimeIntervalNotificationTrigger refuses 0).
    public static func triggerDelay(at: Date, now: Date) -> TimeInterval? {
        let delay = at.timeIntervalSince(now)
        return delay > 0 ? max(1, delay) : nil
    }

    /// The planned time of the first delivery, before "never earlier than now"; nil when nothing may be planned.
    /// - With a sign at `awakeAt`, when Apple Health is the usual source: `awakeAt + 30 min`, the cap, until a
    ///   Health read after the sign has found today's Health night – then the time of that read, so it goes out
    ///   at once with the new figures. A Health night read before the sign (a glance at the phone in the night)
    ///   doesn't count: it may end hours early.
    /// - With a sign otherwise (a diary user): `awakeAt + 5 min`, or `+ 20 min` when today's Health night ended
    ///   more than 40 min before the sign (Hera's timing).
    /// - Without a sign: Apple Health's wake-up + 20 min, only for a Health night that ended in the morning (from
    ///   `morningStart`): one that ends at 03:00 is a partial read at a night-time unlock. Nil without one.
    /// - Cleared: nil.
    /// Never before `morningStart`: no message in the night, also when a sign or Health says the night ended
    /// early.
    /// - Parameters:
    ///   - healthWake: the final wake-up of today's Apple Health night (`metrics.finalWake` when
    ///     `NightAnalysis.night` exists); nil while none is read.
    ///   - lastHealthReadAt: the last successful Apple Health read (`NightMessageInput.lastHealthReadAt`).
    public static func deliverAt(wake: NightMessageWake, healthWake: Date?, healthIsUsual: Bool,
                                 lastHealthReadAt: Date? = nil, morningStart: Date?) -> Date? {
        let planned: Date
        switch wake {
        case .cleared:
            return nil
        case .noSign:
            guard let healthWake, morningStart.map({ healthWake >= $0 }) ?? true else { return nil }
            planned = healthWake.addingTimeInterval(afterHealthOnly)
        case .awake(let at, _):
            if healthIsUsual {
                if healthWake != nil, let read = lastHealthReadAt, read > at {
                    planned = read
                } else {
                    planned = at.addingTimeInterval(healthCap)
                }
            } else if let healthWake {
                let late = healthWake < at.addingTimeInterval(-healthGap)
                planned = at.addingTimeInterval(late ? afterLateHealth : afterWake)
            } else {
                planned = at.addingTimeInterval(afterWake)
            }
        }
        guard let morningStart else { return planned }
        return max(planned, morningStart)
    }

    /// `.passive` unless there is evidence the person is up: a sign that isn't an alarm stop, a successful
    /// Health read after the sign (the phone was unlocked), or Apple Health's wake-up within 10 min after the
    /// sign (Health saw them awake after the stop). A Health night that ended before the sign says nothing about
    /// after it. Someone who stopped the alarm and dozed off again isn't woken by the screen lighting up and a
    /// tap on the wrist. Without a sign always `.passive`.
    public static func isQuiet(wake: NightMessageWake, healthWake: Date?, lastHealthReadAt: Date?) -> Bool {
        guard case .awake(let at, let byAlarm) = wake else { return true }
        if !byAlarm { return false }
        if let read = lastHealthReadAt, read > at { return false }
        if let healthWake, healthWake >= at, healthWake <= at.addingTimeInterval(upSlack) { return false }
        return true
    }

    /// One pass. The rules, in order (the first that applies decides):
    /// 1. A record of another day counts as none.
    /// 2. Learn what iOS did: a request that is no longer pending went out; one in Notification Center went out.
    /// 3. Not on (setting off, no iPhone, not a real store, notifications not allowed), Hera sends, or `day`
    ///    isn't today: withdraw what is pending, nothing new. Withdrawing is always safe.
    /// 4. Seen: the person was in Serena with the day's scored night after the sign and before the message went
    ///    out → withdraw it, nothing more that day. After it went out, being in Serena ends the silent
    ///    replacements. Without a sign (after Apple Health's wake-up and from `morningStart`): no message
    ///    without a sign that day, but a sign later still plans it (`seenWithoutSign`).
    /// 5. Cleared (snooze, back to bed): withdraw what is pending. Once the message has gone out it stays, and
    ///    there are no more updates that day.
    /// 6. Hera's file can't be read: leave everything as it is until a pass can read it.
    /// 7. No scored night for the day: nothing (the next pass with data plans at once).
    /// 8. Gone out: still in Notification Center with a different title or body → replace it silently, at
    ///    most 6 times, within 3 h of the first delivery and before 18:00. Swiped away or tapped → nothing; it
    ///    never comes again.
    /// 9. First delivery: at `deliverAt` (never before now), `.passive` unless `isQuiet` says the person is up,
    ///    and only before 14:00. A pending request with the same title, body, level and time stays; anything
    ///    else is added again with the same identifier, which replaces it.
    public static func decide(_ input: NightMessageInput, clock: DayClock) -> NightMessageDecision {
        // 1.
        var record = input.record.flatMap { $0.day == input.day ? $0 : nil } ?? NightMessageRecord(day: input.day)
        // 2.
        if input.delivered != nil || (record.scheduled && input.pending == nil) {
            record.delivered = true
            record.scheduled = false
        } else if input.pending != nil {
            record.scheduled = true
        }
        let hasPending = input.pending != nil
        func withdraw() -> NightMessageDecision {
            record.scheduled = false
            return NightMessageDecision(action: hasPending ? .withdrawPending : .none, record: record)
        }
        func keep() -> NightMessageDecision { NightMessageDecision(action: .none, record: record) }

        // 3.
        guard input.isOn, input.hera != .heraSends, input.day == day(now: input.now, clock: clock) else { return withdraw() }

        let health = input.night.flatMap { $0.wakeDay == input.day && $0.night != nil ? $0.metrics?.finalWake : nil }
        // 4.
        if let seen = input.seenAt, clock.day(seen) == input.day {
            if record.delivered {
                if let delivered = input.delivered, seen > delivered.firstDelivery { record.seen = true }
            } else if let awake = input.wake.awakeAt {
                if seen >= awake { record.seen = true }
            } else if input.wake == .noSign, let health, seen >= health,
                      input.morningStart.map({ seen >= $0 }) ?? true {
                record.seenWithoutSign = true
            }
        }
        if record.seen { return withdraw() }
        if input.wake == .noSign, record.seenWithoutSign, !record.delivered { return withdraw() }

        // 5.
        if input.wake == .cleared {
            if record.delivered { record.seen = true }
            return withdraw()
        }

        // 6.
        if input.hera == .unknown { return keep() }

        // 7.
        guard let night = input.night, night.wakeDay == input.day,
              let message = NightMessageText.make(night, clock: clock) else { return keep() }

        // 8.
        if record.delivered {
            guard let shown = input.delivered, shown.title != message.title || shown.body != message.body,
                  record.replaceCount < maxReplacements,
                  input.now < shown.firstDelivery.addingTimeInterval(replaceFor),
                  clock.hour(input.now) < latestReplaceHour else { return keep() }
            record.replaceCount += 1
            return NightMessageDecision(action: .replaceDelivered(message, firstDeliveredAt: shown.firstDelivery),
                                        record: record)
        }

        // 9.
        guard let at = deliverAt(wake: input.wake, healthWake: health, healthIsUsual: input.healthIsUsual,
                                 lastHealthReadAt: input.lastHealthReadAt, morningStart: input.morningStart)
        else { return keep() }
        let due = max(at, input.now)
        guard clock.day(due) == input.day, clock.hour(due) < latestFirstHour else { return keep() }
        let quiet = isQuiet(wake: input.wake, healthWake: health, lastHealthReadAt: input.lastHealthReadAt)
        // The planned time travels through userInfo as a Double, so it may come back a hair off.
        if let pending = input.pending, pending.title == message.title, pending.body == message.body,
           pending.quiet == quiet, let planned = pending.deliverAt, abs(planned.timeIntervalSince(at)) < 1 {
            return keep()
        }
        record.scheduled = true
        return NightMessageDecision(action: .schedule(message, at: at, quiet: quiet), record: record)
    }
}
