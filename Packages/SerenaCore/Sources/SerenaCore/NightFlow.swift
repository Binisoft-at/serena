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

    /// The nights by wake day, copies merged.
    public static func byWakeDay(_ nights: [NightLog]) -> [String: NightLog] {
        Dictionary(grouping: nights, by: \.wakeDay).compactMapValues(merged)
    }
}
