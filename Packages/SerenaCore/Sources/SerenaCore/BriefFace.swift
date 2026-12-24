import Foundation

/// What a glanceable surface – the watch's home, its complications – shows of a brief at a moment. One table for
/// all of them, so an old night is never shown as last night and no number shows from the evening start
/// (DESIGN.md: no score, rating word or points before sleep).
///
/// The phase is `BuddyPhase.phase` with the brief's open night (`inBedSince`, unless this morning's measured night
/// ended it: `endsOpenNight`), tonight's wind-down and lights-out (while `tonight` is current), and this morning's
/// wake-up (`lastNight.wakeTime` when it is today's):
///
/// | Phase | This morning's night | Face |
/// |---|---|---|
/// | evening | – | `.evening`: lights-out and the alarm |
/// | night | – | `.night`: "Gute Nacht", the alarm while it is ahead |
/// | morning | yes | `.score` – but `.pending` while a diary-only night waits for Health (below) |
/// | morning | no | `.pending` ("Wird ausgewertet …") |
/// | day | yes | `.score` |
/// | day | no | `.missing(previous:)`: a night of the last 7 days, always shown with its day |
/// | morning or day, no night at all | – | `.empty` |
///
/// Waiting for Health: when Apple Health is the usual source (`SerenaBrief.healthIsUsual`), a diary-only night of
/// this morning (from the alarm stop) shows as `.pending` until 12:00, so the number doesn't jump minutes later
/// when the watch has saved its night. From 12:00 the diary value shows.
public enum BriefFace: Equatable, Sendable {
    /// This morning's night, with its number.
    case score(SerenaBrief.LastNight)
    /// The morning, before this morning's night is there.
    case pending
    /// The day without this morning's night; `previous` is a night of the last `previousReachDays` days, to show
    /// with its day ("Zuletzt: Mo., 21. Dez. · 78"), never as last night.
    case missing(previous: SerenaBrief.LastNight?)
    /// From the evening start until lights-out: tonight's lights-out and the alarm (nil when it is off).
    case evening(lightsOutAt: Date?, alarmAt: Date?)
    /// In bed, after lights-out, or before 05:00: the alarm while it is ahead, the open night's start.
    case night(alarmAt: Date?, inBedSince: Date?)
    /// No night at all yet (outside the evening and the night).
    case empty

    /// A night older than this many days is not shown as the previous one.
    public static let previousReachDays = 7
    /// Until this hour a diary-only night of this morning waits for Health (when Health is the usual source).
    public static let diaryHoldHour = DayClock.nightEndHour
    /// An open night counts this long (the same 18 h `NightFlow.openNight` uses).
    public static let openNightReach: TimeInterval = 18 * 3600
    /// Changes at lights-out and the alarm are taken this long after the moment, so the entry lands after it.
    public static let changeDelay: TimeInterval = 60
    /// Timeline entries are at least this far apart (WidgetKit's guidance: about 5 minutes).
    public static let minimumSpacing: TimeInterval = 5 * 60

    /// The night with the number (only `.score`).
    public var lastNight: SerenaBrief.LastNight? {
        if case .score(let night) = self { return night }
        return nil
    }

    /// The number to show; nil on every face but `.score`.
    public var score: Int? { lastNight?.score }
}

extension SerenaBrief {
    /// The face at `now` (see `BriefFace`).
    public func face(at now: Date, clock: DayClock) -> BriefFace {
        let today = clock.day(now)
        let todays = lastNight.flatMap { $0.wakeDay == today && $0.score != nil ? $0 : nil }
        let plan = currentTonight(at: now, clock: clock)
        let open = inBedSince.flatMap { since -> Date? in
            guard since <= now, now.timeIntervalSince(since) < BriefFace.openNightReach else { return nil }
            return endsOpenNight(since: since, at: now, clock: clock) ? nil : since
        }
        let alarmAt = plan.flatMap { $0.alarmOn ? $0.wakeAt : nil }.flatMap { $0 > now ? $0 : nil }
        let phase = BuddyPhase.phase(now: now, openNightSince: open, windDownAt: plan?.windDownAt,
                                     lightsOutAt: plan?.lightsOutAt, wokeAt: todays?.wakeTime, clock: clock)
        switch phase {
        case .evening:
            return .evening(lightsOutAt: plan?.lightsOutAt, alarmAt: alarmAt)
        case .night:
            return .night(alarmAt: alarmAt, inBedSince: open)
        case .morning:
            if let todays, !waitsForHealth(todays, at: now, clock: clock) { return .score(todays) }
            return lastNight == nil ? .empty : .pending
        case .day:
            if let todays { return .score(todays) }
            return lastNight == nil ? .empty : .missing(previous: previousNight(before: today, clock: clock))
        }
    }

    /// The moments in `(now, now + within]` at which the face changes, sorted and at least
    /// `BriefFace.minimumSpacing` apart (from `now` too; a change that comes sooner is taken that much later).
    /// For the complications' timeline: one entry at `now` plus one at each of these. Checked: midnight, 05:00,
    /// 12:00 and 18:00 of every day, tonight's evening start, lights-out and alarm (+ `changeDelay`), and the
    /// moments the open night, lights-out, the evening and this morning's wake-up stop counting.
    public func faceChanges(after now: Date, within span: TimeInterval = 86_400, clock: DayClock) -> [Date] {
        let end = now.addingTimeInterval(span)
        var candidates: [Date] = []
        var day = clock.day(now)
        let lastDay = clock.day(end)
        var guardDays = 0
        while day <= lastDay, guardDays < 32 {
            for hour in [0, BuddyPhase.morningHour, DayClock.nightEndHour, BuddyPhase.eveningHour] {
                if let moment = clock.date(day: day, minutes: hour * 60) { candidates.append(moment) }
            }
            day = clock.day(day, adding: 1)
            guardDays += 1
        }
        if let tonight {
            if let windDown = tonight.windDownAt {
                let start = windDown.addingTimeInterval(-BuddyPhase.eveningLead)
                candidates += [start, start.addingTimeInterval(BuddyPhase.reach)]
            }
            if let lightsOut = tonight.lightsOutAt {
                candidates += [lightsOut.addingTimeInterval(BriefFace.changeDelay),
                               lightsOut.addingTimeInterval(BuddyPhase.reach)]
            }
            if let wakeAt = tonight.wakeAt { candidates.append(wakeAt.addingTimeInterval(BriefFace.changeDelay)) }
        }
        if let wake = lastNight?.wakeTime { candidates.append(wake.addingTimeInterval(BuddyPhase.reach)) }
        if let since = inBedSince { candidates.append(since.addingTimeInterval(BriefFace.openNightReach)) }

        var moments: [Date] = []
        var last = now
        var shown = face(at: now, clock: clock)
        for moment in candidates.sorted() where moment > last && moment <= end {
            guard face(at: moment, clock: clock) != shown else { continue }
            let at = max(moment, last.addingTimeInterval(BriefFace.minimumSpacing))
            guard at <= end else { break }
            let next = face(at: at, clock: clock)
            guard next != shown else { continue }
            moments.append(at)
            last = at
            shown = next
        }
        return moments
    }

    /// This morning's night ended an open night that began at `since`: a scored night of today whose wake-up came
    /// after it began – "Ins Bett" was tapped and the night measured, but "Ich bin wach" never came (no alarm
    /// stopped on the watch, a weekend morning). Nothing on the watch closes such a night, so without this rule
    /// "Gute Nacht" would hide the morning's number for up to `BriefFace.openNightReach`. A night begun after that
    /// wake-up (back to bed, a nap) stays open, and so does every open night before 05:00, so a night saved in the
    /// middle of it doesn't end it. `face(at:clock:)` applies it; the watch's home too, to a night it has just
    /// started.
    public func endsOpenNight(since: Date, at now: Date, clock: DayClock) -> Bool {
        guard clock.hour(now) >= BuddyPhase.morningHour, let night = lastNight, night.wakeDay == clock.day(now),
              night.score != nil, let wake = night.wakeTime else { return false }
        return wake > since && wake <= now
    }

    /// `tonight` while it is still ahead or running: until its wake time (12:00 of its wake day without one). A
    /// brief nobody refreshed since yesterday evening must not move this evening's start.
    func currentTonight(at now: Date, clock: DayClock) -> Tonight? {
        guard let tonight else { return nil }
        guard let until = tonight.wakeAt ?? clock.date(day: tonight.wakeDay, minutes: DayClock.nightEndHour * 60) else {
            return nil
        }
        return until > now ? tonight : nil
    }

    /// A diary-only night (or one from an older build) of this morning while Health is the usual source, before
    /// `BriefFace.diaryHoldHour`.
    func waitsForHealth(_ night: LastNight, at now: Date, clock: DayClock) -> Bool {
        healthIsUsual == true && night.basis != .health && clock.hour(now) < BriefFace.diaryHoldHour
    }

    /// `lastNight` when it is of the `previousReachDays` days before `today`.
    func previousNight(before today: String, clock: DayClock) -> LastNight? {
        guard let night = lastNight, BinisoftExchange.isDay(night.wakeDay) else { return nil }
        let age = clock.daysBetween(night.wakeDay, today)
        return age >= 1 && age <= BriefFace.previousReachDays ? night : nil
    }
}

// MARK: - What the faces say about a night

extension SerenaBrief.LastNight {
    /// A part below this score is named in `whyLine` (the same cut-off as `SleepScore.summary`).
    public static let weakPartBelow = 70

    /// The part that cost the most points (nil when every part is full, or without parts) – `SleepScore.weakest`.
    public var weakest: ScoreContributor? {
        (contributors ?? []).filter { $0.score < 100 }
            .max { (100 - Double($0.score)) * $0.weight < (100 - Double($1.score)) * $1.weight }
    }

    /// The parts for "Was den Wert ausmacht": most points lost first, full ones last (in factor order).
    public var contributorsByLoss: [ScoreContributor] {
        (contributors ?? []).enumerated()
            .sorted { a, b in
                let lostA = (100 - Double(a.element.score)) * a.element.weight
                let lostB = (100 - Double(b.element.score)) * b.element.weight
                return lostA != lostB ? lostA > lostB : a.offset < b.offset
            }
            .map(\.element)
    }

    /// One line under the number: "Am meisten gekostet: Schlafzeitpunkt" when the weakest part scored under
    /// `weakPartBelow`, else the night story's headline (the iPhone's), else nil.
    public var whyLine: String? {
        if let weak = weakest, weak.score < Self.weakPartBelow { return "Am meisten gekostet: \(weak.title)" }
        return headline
    }
}

extension ScoreContributor {
    /// The points this part cost of 100: (100 − score) × weight, rounded ("hat 9 Punkte gekostet"; 0 = full).
    public var lostPoints: Int { Int(((100 - Double(score)) * weight).rounded()) }
}
