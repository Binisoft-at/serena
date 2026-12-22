import Foundation

/// A night's sleep as need and debt see it: minutes asleep, naps of the day before, and whether the night
/// could end on its own.
public struct SleepTotal: Codable, Equatable, Sendable {
    /// The night's wake-up day.
    public var wakeDay: String
    /// Minutes asleep in the night.
    public var asleepMinutes: Double
    /// Minutes napped on the day before this night (they lower that night's need, so they count with it).
    public var napMinutes: Double
    /// A free day without an alarm: the night ended on its own, so it says something about how much sleep
    /// the body takes when it can (the free-day idea of the MCTQ, Roenneberg et al. 2003).
    public var unrestricted: Bool

    public init(wakeDay: String, asleepMinutes: Double, napMinutes: Double = 0, unrestricted: Bool = false) {
        self.wakeDay = wakeDay
        self.asleepMinutes = asleepMinutes
        self.napMinutes = napMinutes
        self.unrestricted = unrestricted
    }

    /// Night plus naps.
    public var totalMinutes: Double { asleepMinutes + max(0, napMinutes) }

    /// Serena's view of an unrestricted night: the morning is not a workday (`settings.workdays`) and no
    /// alarm was planned for it.
    public static func isUnrestricted(wakeDay: String, settings: SerenaSettings, clock: DayClock) -> Bool {
        let free = !settings.workdays.contains(clock.weekday(wakeDay))
        return free && !settings.plan(wakeDay: wakeDay, clock: clock).alarmOn
    }

    /// Totals from minutes asleep per wake day plus naps. A nap on day D counts for the night that ends on
    /// D + 1 – the night whose need it lowered.
    public static func totals(asleepMinutes: [String: Double], naps: [Nap], settings: SerenaSettings,
                              clock: DayClock) -> [SleepTotal] {
        var napsByNight: [String: Double] = [:]
        for nap in naps {
            napsByNight[clock.day(nap.day, adding: 1), default: 0] += max(0, nap.asleepMinutes)
        }
        return asleepMinutes.keys.sorted().compactMap { day in
            guard let minutes = asleepMinutes[day], minutes > 0 else { return nil }
            return SleepTotal(wakeDay: day, asleepMinutes: minutes, napMinutes: napsByNight[day] ?? 0,
                              unrestricted: isUnrestricted(wakeDay: day, settings: settings, clock: clock))
        }
    }
}

/// Sleep debt over the last 14 nights, the most recent night weighing most.
///
/// Each night's balance (sleep incl. naps − need) is weighted linearly from 1.0 for last night to 0.25 for
/// the night two weeks ago: deficits add up and impair people without them noticing (Van Dongen et al.
/// 2003), but older ones fade as the body recovers part of them on its own, and the last few nights drive
/// how you feel today (Rise, which also uses 14 nights and recent-heavy weights; WHOOP's debt term).
///
/// The nights are walked oldest to newest and the debt never drops below zero, so sleep can't be banked in
/// advance: a long night a week ago doesn't cancel last night's short one. One long night repays at most
/// 2 h (beyond that it is illness or a data error more often than repayment). Nights without data are
/// skipped – they count neither as zero sleep nor as enough sleep.
///
/// Levels: low < 2 h, moderate 2–5 h, high > 5 h (Rise's "keep it under 5 h").
public struct SleepDebt: Codable, Equatable, Sendable {
    public enum Level: String, Codable, CaseIterable, Sendable {
        case low
        case moderate
        case high

        public init(minutes: Double) {
            if minutes < SleepDebt.lowLimitMinutes {
                self = .low
            } else if minutes > SleepDebt.highLimitMinutes {
                self = .high
            } else {
                self = .moderate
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

    /// One night of the window, as it entered the debt.
    public struct Night: Codable, Equatable, Sendable {
        public var wakeDay: String
        /// Sleep incl. naps.
        public var sleptMinutes: Double
        /// Slept − need: negative is a shortfall, positive a surplus (before the 2 h credit cap).
        public var balanceMinutes: Double
        /// 1.0 for the most recent night down to 0.25.
        public var weight: Double
        /// The debt after this night.
        public var debtAfterMinutes: Double

        public init(wakeDay: String, sleptMinutes: Double, balanceMinutes: Double, weight: Double,
                    debtAfterMinutes: Double) {
            self.wakeDay = wakeDay
            self.sleptMinutes = sleptMinutes
            self.balanceMinutes = balanceMinutes
            self.weight = weight
            self.debtAfterMinutes = debtAfterMinutes
        }
    }

    public static let windowNights = 14
    /// Below 2 h: low.
    public static let lowLimitMinutes: Double = 120
    /// Above 5 h: high.
    public static let highLimitMinutes: Double = 300
    /// A surplus night repays at most this much (before weighting).
    public static let maximumCreditMinutes: Double = 120

    public var minutes: Double
    public var level: Level
    /// The need every night was measured against (the base need, see `SleepNeed`).
    public var needMinutes: Double
    /// Nights with data in the window, oldest first.
    public var nights: [Night]

    public init(minutes: Double, level: Level, needMinutes: Double, nights: [Night]) {
        self.minutes = minutes
        self.level = level
        self.needMinutes = needMinutes
        self.nights = nights
    }

    public var hours: Double { minutes / 60 }
    public var hasData: Bool { !nights.isEmpty }
    public var nightsCounted: Int { nights.count }

    /// "Mittlere Schlafschuld (3 h 20 min): Ein paar etwas frühere Abende gleichen das nach und nach aus." Calm on
    /// purpose: a suggestion, no pressure, nothing to "pay back".
    public var text: String {
        guard hasData else { return "Noch keine Nächte: Serena braucht ein paar Nächte, um deine Schlafschuld zu messen." }
        let amount = ScoringFormat.duration(minutes)
        if minutes < 15 { return "Keine Schlafschuld: Du hast in den letzten zwei Wochen so viel geschlafen, wie du brauchst." }
        switch level {
        case .low:
            return "Etwas Schlafschuld (\(amount)): Ein etwas früherer Abend gleicht das aus."
        case .moderate:
            return "Mittlere Schlafschuld (\(amount)): Ein paar etwas frühere Abende gleichen das nach und nach aus."
        case .high:
            return "Höhere Schlafschuld (\(amount)): Du merkst sie vielleicht an Konzentration und Stimmung. "
                + "Etwas frühere Abende in den nächsten Tagen gleichen das nach und nach aus."
        }
    }

    /// Weight of the night `age` nights before the most recent one (0 = last night): linear 1.0 → 0.25.
    public static func weight(age: Int) -> Double {
        guard age >= 0, age < windowNights else { return 0 }
        return 1 - 0.75 * Double(age) / Double(windowNights - 1)
    }

    /// The debt after the night of `wakeDay` (normally this morning's), from the 14 nights ending with it.
    /// - Parameter needMinutes: the base need (`SleepNeed.base(…)`) – not each night's adjusted need, so a
    ///   hard training day doesn't create debt after the fact.
    public static func compute(_ totals: [SleepTotal], needMinutes: Double, through wakeDay: String) -> SleepDebt {
        let need = max(0, needMinutes)
        guard let last = BinisoftExchange.civilDays(wakeDay) else {
            return SleepDebt(minutes: 0, level: .low, needMinutes: need, nights: [])
        }
        var byAge: [Int: SleepTotal] = [:]
        for total in totals {
            guard let ordinal = BinisoftExchange.civilDays(total.wakeDay), total.totalMinutes > 0 else { continue }
            let age = last - ordinal
            guard age >= 0, age < windowNights else { continue }
            if let existing = byAge[age], existing.totalMinutes >= total.totalMinutes { continue }
            byAge[age] = total
        }
        var debt = 0.0
        var nights: [Night] = []
        for age in stride(from: windowNights - 1, through: 0, by: -1) {
            guard let total = byAge[age] else { continue }
            let balance = total.totalMinutes - need
            let w = weight(age: age)
            debt = max(0, debt - w * min(balance, maximumCreditMinutes))
            nights.append(Night(wakeDay: total.wakeDay, sleptMinutes: total.totalMinutes, balanceMinutes: balance,
                                weight: w, debtAfterMinutes: debt))
        }
        return SleepDebt(minutes: debt, level: Level(minutes: debt), needMinutes: need, nights: nights)
    }
}
