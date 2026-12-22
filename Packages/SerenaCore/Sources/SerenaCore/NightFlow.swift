import Foundation

/// The "Going to bed" / "I'm up" flow and merging copies of one night.
public enum NightFlow {
    /// Back in bed within this long after "I'm up" continues the same night as a second part.
    public static let continueWithin: TimeInterval = 3 * 3600

    /// What "Going to bed" at `now` does, given the nights Serena already has.
    public enum BedAction: Equatable, Sendable {
        /// A new night for `wakeDay`.
        case start(wakeDay: String)
        /// The night with this id continues: its first part ends at its wake-up, a new part starts now.
        case continueNight(UUID)
    }

    public static func bedAction(at now: Date, nights: [NightLog], clock: DayClock) -> BedAction {
        if let recent = nights
            .filter({ $0.wokeAt != nil })
            .max(by: { ($0.wokeAt ?? .distantPast) < ($1.wokeAt ?? .distantPast) }),
           let woke = recent.wokeAt, now >= woke, now.timeIntervalSince(woke) <= continueWithin,
           clock.hour(now) < DayClock.nightEndHour || clock.hour(now) >= DayClock.nightStartHour {
            return .continueNight(recent.id)
        }
        // Lights out before noon belongs to the night that ends this morning; from noon on, to tomorrow.
        return .start(wakeDay: clock.nightDay(for: now))
    }

    /// A new night started by "Going to bed".
    public static func startNight(at now: Date, wakeDay: String, origin: NightOrigin = .tapped) -> NightLog {
        NightLog(wakeDay: wakeDay, inBedAt: now, origin: origin, modifiedAt: now)
    }

    /// "Going to bed" again after getting up in the night: the night gets parts.
    public static func continueNight(_ night: NightLog, at now: Date) -> NightLog {
        var n = night
        if n.parts.isEmpty, let start = n.sleepStart, let woke = n.wokeAt, woke > start {
            n.parts = [NightPart(start: start, end: woke)]
        }
        n.parts.append(NightPart(start: now, end: now))
        n.wokeAt = nil
        n.modifiedAt = now
        return n
    }

    /// "I'm up" (or the alarm was stopped) at `now`: the night that is open, if any.
    public static func openNight(at now: Date, nights: [NightLog]) -> NightLog? {
        nights
            .filter { night in
                guard night.wokeAt == nil, let start = night.inBedAt ?? night.parts.last?.start else { return false }
                return now > start && now.timeIntervalSince(start) < 18 * 3600
            }
            .max { ($0.inBedAt ?? .distantPast) < ($1.inBedAt ?? .distantPast) }
    }

    /// Ends the night at `now`. With parts, the last part ends now.
    public static func wakeUp(_ night: NightLog, at now: Date, origin: NightOrigin? = nil, clock: DayClock) -> NightLog {
        var n = night
        n.wokeAt = now
        if !n.parts.isEmpty {
            n.parts[n.parts.count - 1].end = now
        }
        if let day = clock.wakeDay(forNightEndingAt: now) { n.wakeDay = day }
        if let origin, n.origin == .tapped || n.origin == .manual { n.origin = origin }
        n.modifiedAt = now
        return n
    }

    /// One night per wake day from several copies (two devices that both started it before they synced):
    /// each field comes from the newest copy that has it.
    public static func merged(_ copies: [NightLog]) -> NightLog? {
        let newestFirst = copies.sorted { $0.modifiedAt > $1.modifiedAt }
        guard var result = newestFirst.first else { return nil }
        for other in newestFirst.dropFirst() {
            if result.inBedAt == nil { result.inBedAt = other.inBedAt }
            if result.asleepAt == nil { result.asleepAt = other.asleepAt }
            if result.wokeAt == nil { result.wokeAt = other.wokeAt }
            if result.outOfBedAt == nil { result.outOfBedAt = other.outOfBedAt }
            if result.parts.isEmpty { result.parts = other.parts }
            if result.awakeMinutes == nil { result.awakeMinutes = other.awakeMinutes }
            if result.qualityValue == nil { result.quality = other.quality }
            if (result.energy ?? 0) == 0 { result.energy = other.energy }
            if result.tags.isEmpty { result.tags = other.tags }
            if result.note.isEmpty { result.note = other.note }
        }
        return result
    }

    /// Copies of one night by wake day, merged field by field (`merged`). Only for records that are already
    /// one night per wake day; Serena's nights from raw records: `nights(_:clock:)`.
    public static func byWakeDay(_ nights: [NightLog]) -> [String: NightLog] {
        Dictionary(grouping: nights, by: \.wakeDay).compactMapValues(merged)
    }

    // MARK: Serena's nights

    /// Serena's nights by wake day – the one rule for the diary, the analysis and Thalia. Only what Serena
    /// knows for sure:
    ///
    /// - A nap (a sleep that ended between 12:00 and 18:00) is no night: its times never count and never
    ///   stand in for the night. Its rating, tags and note stay – the day's check-in may sit on it.
    /// - Back in bed and not up yet (a second part still open): the end of the night and its hours are not
    ///   known yet, only its start.
    /// - Copies of one sleep (two devices that both started it before they synced – their times overlap)
    ///   are merged field by field (`merged`).
    /// - Separate sleeps of one wake day that don't overlap (up for more than three hours in between, a nap
    ///   that ended before 12:00) are parts of the one night: their hours add up, it starts with the first
    ///   and ends with the last. A sleep still going on after one that ended counts once it has ended.
    ///
    /// The night keeps the id of the record that holds its times (the newest of them), so an edit lands in
    /// that record – not in a nap or a rating-only record of the same day. The same records give the same
    /// nights on every device (fixed order, no dependence on fetch order), and the nights of nights are the
    /// same nights.
    public static func nights(_ logs: [NightLog], clock: DayClock) -> [String: NightLog] {
        Dictionary(grouping: logs, by: \.wakeDay).compactMapValues { night(of: $0, clock: clock) }
    }

    /// The one night of a wake day from all its records (see `nights`).
    public static func night(of records: [NightLog], clock: DayClock) -> NightLog? {
        let records = records.map { known($0, clock: clock) }
        var untimed = records.filter { $0.sleepStart == nil }
        var sleeps = self.sleeps(records.filter { $0.sleepStart != nil })
        if sleeps.count > 1, let open = sleeps.last, let last = merged(newestFirst(open)), !isOver(last) {
            sleeps.removeLast()
            untimed += open.map(withoutTimes)
        }
        let owner = newestFirst(sleeps.flatMap { $0 }).first?.id
        guard sleeps.count > 1 else {
            var night = merged(newestFirst((sleeps.first ?? []) + untimed))
            if let owner { night?.id = owner }
            return night
        }

        let parts = sleeps.compactMap { merged(newestFirst($0)) }
        guard let first = parts.first, let last = parts.last,
              var night = merged(newestFirst(untimed + parts)) else { return nil }
        night.inBedAt = first.inBedAt
        night.asleepAt = first.asleepAt
        night.wokeAt = last.wokeAt
        night.outOfBedAt = last.outOfBedAt
        night.parts = parts.flatMap { sleep -> [NightPart] in
            if !sleep.parts.isEmpty { return sleep.parts }
            guard let start = sleep.sleepStart, let end = sleep.wokeAt, end > start else { return [] }
            return [NightPart(start: start, end: end)]
        }
        if night.inBedAt == nil, night.asleepAt == nil { night.inBedAt = night.parts.map(\.start).min() }
        let awake = parts.compactMap(\.awakeMinutes)
        night.awakeMinutes = awake.isEmpty ? nil : awake.reduce(0, +)
        if let owner { night.id = owner }
        return night
    }

    /// One record with only what may count: a nap loses its times, an open second part (back in bed, not up
    /// yet) its end.
    static func known(_ log: NightLog, clock: DayClock) -> NightLog {
        var log = log
        if log.wokeAt == nil, let last = log.parts.last, last.end <= last.start {
            if log.inBedAt == nil, log.asleepAt == nil { log.inBedAt = log.parts.map(\.start).min() }
            log.parts = []
        }
        if let end = log.sleepEnd, clock.wakeDay(forNightEndingAt: end) == nil {
            log = withoutTimes(log)
        }
        return log
    }

    /// The night has ended: Serena knows the wake-up (or the end of its last part).
    static func isOver(_ log: NightLog) -> Bool {
        if log.wokeAt != nil { return true }
        guard let last = log.parts.last else { return false }
        return last.end > last.start
    }

    /// A record's rating, tags and note without any time.
    static func withoutTimes(_ log: NightLog) -> NightLog {
        var log = log
        log.inBedAt = nil
        log.asleepAt = nil
        log.wokeAt = nil
        log.outOfBedAt = nil
        log.parts = []
        log.awakeMinutes = nil
        return log
    }

    /// Records with times grouped into sleeps, in time order: records whose times overlap are copies of
    /// one sleep. A sleep not over yet reaches into the future, so it can only be the last.
    static func sleeps(_ records: [NightLog]) -> [[NightLog]] {
        let spans = records.compactMap { log -> (start: Date, end: Date, log: NightLog)? in
            guard let start = log.sleepStart else { return nil }
            let end = isOver(log) ? max(start, log.sleepEnd ?? start) : Date.distantFuture
            return (start, end, log)
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.log.id.uuidString < $1.log.id.uuidString }
        var groups: [[NightLog]] = []
        var groupEnd = Date.distantPast
        for span in spans {
            if !groups.isEmpty, span.start < groupEnd {
                groups[groups.count - 1].append(span.log)
                groupEnd = max(groupEnd, span.end)
            } else {
                groups.append([span.log])
                groupEnd = span.end
            }
        }
        return groups
    }

    /// Newest first, equal dates by id – `merged` sorts stably, so every device merges alike.
    static func newestFirst(_ logs: [NightLog]) -> [NightLog] {
        logs.sorted { $0.modifiedAt != $1.modifiedAt ? $0.modifiedAt > $1.modifiedAt : $0.id.uuidString < $1.id.uuidString }
    }
}
