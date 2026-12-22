import Foundation

/// Early, intermediate or late, from the sleep-corrected mid-sleep on free days (MSFsc).
///
/// MSFsc is continuous; groups are a convenience and their limits depend on the population. Serena uses the
/// grouping of the Portuguese MCTQ validation (Frontiers in Physiology 2020, with Roenneberg): early ≤ 03:59,
/// intermediate 04:00–04:59, late ≥ 05:00.
public enum ChronotypeCategory: String, Codable, CaseIterable, Sendable {
    case early
    case intermediate
    case late

    /// Upper limits in minutes after midnight (exclusive): early before 04:00, intermediate before 05:00.
    public static let intermediateFrom = 4 * 60
    public static let lateFrom = 5 * 60

    /// From MSFsc in minutes after midnight. Read around midnight, so 23:30 is a very early type, not a late one.
    public init(correctedFreeMidSleep msfsc: Int) {
        let value = ClockMinutes.aroundMidnight(msfsc)
        if value < Self.intermediateFrom {
            self = .early
        } else if value < Self.lateFrom {
            self = .intermediate
        } else {
            self = .late
        }
    }

    public var title: String {
        switch self {
        case .early: "Frühtyp"
        case .intermediate: "Mischtyp"
        case .late: "Spättyp"
        }
    }

    /// "ein Frühtyp", "ein Spättyp" (all three are masculine).
    public var withArticle: String {
        switch self {
        case .early: "ein Frühtyp"
        case .intermediate: "ein Mischtyp"
        case .late: "ein Spättyp"
        }
    }

    /// One friendly sentence about the type.
    public var summary: String {
        switch self {
        case .early: "Deine innere Uhr tickt früh, wie bei einer „Lerche“: abends früh müde, morgens früh munter."
        case .intermediate: "Deine innere Uhr tickt im Mittelfeld, wie bei den meisten Erwachsenen: weder "
            + "ausgesprochene Lerche noch Eule."
        case .late: "Deine innere Uhr tickt spät, wie bei einer „Eule“: abends lange munter, morgens nur langsam "
            + "in Schwung."
        }
    }
}

/// How far the workday and free-day rhythms are apart.
///
/// Bands from the social jet lag literature (Wittmann et al. 2006; Roenneberg et al. 2012, Curr Biol 22:939):
/// under 1 h is small; about two thirds of people have ≥ 1 h and a third ≥ 2 h, where links to tiredness,
/// weight gain and smoking were clearest.
public enum SocialJetLagLevel: String, Codable, CaseIterable, Sendable {
    case low
    case moderate
    case high

    public init(minutes: Int) {
        switch abs(minutes) {
        case ..<60: self = .low
        case 60..<120: self = .moderate
        default: self = .high
        }
    }

    public var title: String {
        switch self {
        case .low: "Gering"
        case .moderate: "Mittel"
        case .high: "Hoch"
        }
    }
}

/// Chronotype after the Munich ChronoType Questionnaire (Roenneberg et al. 2003, 2004), read from recorded
/// nights instead of a questionnaire.
///
/// - Work nights end on a workday (`SerenaSettings.workdays`, by the wake-up day's weekday); the others are
///   free nights. Free nights that ended with Serena's alarm are left out when there are enough without – MCTQ
///   needs alarm-free free days.
/// - MS = sleep onset + sleep duration / 2, with duration = sleep end − onset. MSF and MSW are the circular means
///   of the nightly mid-sleeps on free and work nights.
/// - MSFsc corrects for catch-up sleep: when free nights are longer than work nights,
///   MSFsc = MSF − (SD_F − SD_week) / 2 with SD_week = (SD_W · workdays + SD_F · free days) / 7.
/// - Social jet lag = |MSF − MSW| (Wittmann et al. 2006).
public struct Chronotype: Equatable, Sendable {
    /// MSF: mid-sleep on free days, minutes after midnight.
    public var freeMidSleep: Int
    /// MSW: mid-sleep on workdays.
    public var workMidSleep: Int
    /// MSFsc: MSF corrected for catch-up sleep – the chronotype.
    public var correctedFreeMidSleep: Int
    /// Usual sleep onset on free and work nights (minutes after midnight).
    public var freeOnset: Int
    public var workOnset: Int
    /// Mean sleep duration (onset → final wake-up) on free nights, work nights and across a week (minutes).
    public var freeSleepMinutes: Double
    public var workSleepMinutes: Double
    public var weekSleepMinutes: Double
    /// |MSF − MSW| in minutes.
    public var socialJetLagMinutes: Int
    /// MSF − MSW: positive when free days run later.
    public var relativeSocialJetLagMinutes: Int
    public var freeNights: Int
    public var workNights: Int
    /// True when Serena had to use free nights that ended with an alarm (the estimate is then earlier than the truth).
    public var freeDaysUsedAlarm: Bool
    public var category: ChronotypeCategory
    public var jetLag: SocialJetLagLevel
    /// What it means, in plain words (German).
    public var explanation: String

    public static let minimumFreeNights = 2
    public static let minimumWorkNights = 3

    public init(freeMidSleep: Int, workMidSleep: Int, correctedFreeMidSleep: Int, freeOnset: Int, workOnset: Int,
                freeSleepMinutes: Double, workSleepMinutes: Double, weekSleepMinutes: Double, socialJetLagMinutes: Int,
                relativeSocialJetLagMinutes: Int, freeNights: Int, workNights: Int, freeDaysUsedAlarm: Bool,
                category: ChronotypeCategory, jetLag: SocialJetLagLevel, explanation: String) {
        self.freeMidSleep = freeMidSleep
        self.workMidSleep = workMidSleep
        self.correctedFreeMidSleep = correctedFreeMidSleep
        self.freeOnset = freeOnset
        self.workOnset = workOnset
        self.freeSleepMinutes = freeSleepMinutes
        self.workSleepMinutes = workSleepMinutes
        self.weekSleepMinutes = weekSleepMinutes
        self.socialJetLagMinutes = socialJetLagMinutes
        self.relativeSocialJetLagMinutes = relativeSocialJetLagMinutes
        self.freeNights = freeNights
        self.workNights = workNights
        self.freeDaysUsedAlarm = freeDaysUsedAlarm
        self.category = category
        self.jetLag = jetLag
        self.explanation = explanation
    }

    /// The chronotype from the nights of the `days` wake days ending with `lastDay` (default four weeks);
    /// nil with fewer than 2 free or 3 work nights.
    public static func estimate(nights: [RhythmNight], settings: SerenaSettings, endingOn lastDay: String,
                                days: Int = 28, clock: DayClock) -> Chronotype? {
        let split = Split(nights: RhythmNight.window(nights, endingOn: lastDay, days: days), settings: settings,
                          clock: clock)
        guard split.free.count >= minimumFreeNights, split.work.count >= minimumWorkNights,
              let msf = ClockMinutes.mean(split.free.map { clock.minutesAfterMidnight($0.midpoint) }),
              let msw = ClockMinutes.mean(split.work.map { clock.minutesAfterMidnight($0.midpoint) }),
              let freeOnset = ClockMinutes.mean(split.free.map { clock.minutesAfterMidnight($0.onset) }),
              let workOnset = ClockMinutes.mean(split.work.map { clock.minutesAfterMidnight($0.onset) })
        else { return nil }

        let sdF = split.free.map(\.spanMinutes).reduce(0, +) / Double(split.free.count)
        let sdW = split.work.map(\.spanMinutes).reduce(0, +) / Double(split.work.count)
        let workdays = Double(split.workdayCount)
        let sdWeek = (sdW * workdays + sdF * (7 - workdays)) / 7
        let msfsc: Int
        if sdF > sdW {
            msfsc = ClockMinutes.fromAroundMidnight(Double(ClockMinutes.aroundMidnight(msf)) - (sdF - sdWeek) / 2)
        } else {
            msfsc = msf
        }
        let relative = ClockMinutes.signedDifference(msf, msw)
        let category = ChronotypeCategory(correctedFreeMidSleep: msfsc)
        let level = SocialJetLagLevel(minutes: relative)
        return Chronotype(
            freeMidSleep: msf, workMidSleep: msw, correctedFreeMidSleep: msfsc, freeOnset: freeOnset,
            workOnset: workOnset, freeSleepMinutes: sdF, workSleepMinutes: sdW, weekSleepMinutes: sdWeek,
            socialJetLagMinutes: abs(relative), relativeSocialJetLagMinutes: relative, freeNights: split.free.count,
            workNights: split.work.count, freeDaysUsedAlarm: split.usedAlarm, category: category, jetLag: level,
            explanation: explain(msf: msf, msw: msw, msfsc: msfsc, relative: relative, category: category,
                                 level: level, usedAlarm: split.usedAlarm))
    }

    /// How many more free and work nights the estimate still needs (0, 0 when it is ready). With no workdays
    /// (or only workdays) set, the missing kind can never come; it stays at its minimum.
    public static func nightsStillNeeded(nights: [RhythmNight], settings: SerenaSettings, endingOn lastDay: String,
                                         days: Int = 28, clock: DayClock) -> (free: Int, work: Int) {
        let split = Split(nights: RhythmNight.window(nights, endingOn: lastDay, days: days), settings: settings,
                          clock: clock)
        return (max(0, minimumFreeNights - split.free.count), max(0, minimumWorkNights - split.work.count))
    }

    /// Nights sorted into free and work nights.
    struct Split {
        var free: [RhythmNight]
        var work: [RhythmNight]
        var usedAlarm: Bool
        var workdayCount: Int

        init(nights: [RhythmNight], settings: SerenaSettings, clock: DayClock) {
            let workdays = Set(settings.workdays.filter { (1...7).contains($0) })
            workdayCount = workdays.count
            work = nights.filter { workdays.contains(clock.weekday($0.wakeDay)) }
            let allFree = nights.filter { !workdays.contains(clock.weekday($0.wakeDay)) }
            let alarmFree = allFree.filter { !$0.wokeByAlarm }
            if alarmFree.count >= Chronotype.minimumFreeNights {
                free = alarmFree
                usedAlarm = false
            } else {
                free = allFree
                usedAlarm = alarmFree.count < allFree.count
            }
        }
    }

    static func explain(msf: Int, msw: Int, msfsc: Int, relative: Int, category: ChronotypeCategory,
                        level: SocialJetLagLevel, usedAlarm: Bool) -> String {
        var parts: [String] = []
        var first = "An freien Tagen liegt deine Schlafmitte bei \(ClockMinutes.text(msf))"
        if msfsc != msf {
            first += " (\(ClockMinutes.text(msfsc)), wenn man den nachgeholten Schlaf abzieht)"
        }
        parts.append(first + " – damit bist du \(category.withArticle). " + category.summary)
        let gap = RhythmText.duration(abs(relative))
        let workday = ClockMinutes.text(msw)
        switch level {
        case .low:
            parts.append((relative == 0
                ? "An Arbeitstagen liegt deine Schlafmitte ebenfalls bei \(workday). "
                : "An Arbeitstagen liegt deine Schlafmitte bei \(workday) – nur \(gap) Unterschied. ")
                + "Arbeitstage und freie Tage passen gut zusammen, du hast kaum sozialen Jetlag.")
        case .moderate, .high:
            let direction = relative >= 0 ? "später" : "früher"
            parts.append("An Arbeitstagen liegt deine Schlafmitte bei \(workday) – an freien Tagen schläfst du also "
                + "\(gap) \(direction). Dieser soziale Jetlag ist, als würdest du jedes Wochenende in eine andere "
                + "Zeitzone fliegen und am Montag wieder zurück.")
            parts.append(level == .high
                ? "Zwei Stunden und mehr gehen mit mehr Müdigkeit und schlechterer Gesundheit einher. Am meisten hilft "
                    + "es, an freien Tagen höchstens eine Stunde \(direction) aufzustehen als an Arbeitstagen und "
                    + "morgens bald ins Tageslicht zu gehen."
                : "Wenn du an freien Tagen höchstens eine Stunde \(direction) aufstehst als an Arbeitstagen, "
                    + "bleibt er klein.")
        }
        if usedAlarm {
            parts.append("An einigen freien Tagen hat ein Wecker deinen Schlaf beendet – dein tatsächlicher Chronotyp "
                + "liegt daher wohl etwas später.")
        }
        return parts.joined(separator: " ")
    }
}
