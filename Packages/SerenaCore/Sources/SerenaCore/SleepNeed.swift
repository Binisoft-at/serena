import Foundation

/// One day's physical load from Apple Health (filled in by the app).
public struct DayStrain: Codable, Equatable, Sendable {
    /// The calendar day of the activity.
    public var day: String
    /// Apple's exercise minutes (brisk activity and workouts).
    public var exerciseMinutes: Double?
    /// Active energy (kcal).
    public var activeEnergy: Double?

    public init(day: String, exerciseMinutes: Double? = nil, activeEnergy: Double? = nil) {
        self.day = day
        self.exerciseMinutes = exerciseMinutes
        self.activeEnergy = activeEnergy
    }
}

/// Tonight's sleep need, in parts the UI can explain: "8 h Grundbedarf + 20 min für dein Training heute +
/// 25 min zum Ausgleich der Schlafschuld − 20 min Nickerchen".
///
/// The structure is WHOOP's published one – need = baseline + strain + debt − naps – with every part
/// computed openly here:
/// - **Base**: the sleep goal from the settings; with ≥ 14 nights of data and ≥ 4 unrestricted nights
///   (free day, no alarm) it is blended with the median sleep of those nights, clamped to 6–10 h. Sleep
///   that ends on its own is the best everyday estimate of what someone needs (MCTQ free days,
///   Roenneberg et al. 2003); the blend keeps the chosen goal in the picture because free nights also
///   contain catch-up sleep (Kitamura et al. 2016).
/// - **Strain**: unusually active days add up to 45 min. Exercise deepens the following night (more
///   slow-wave sleep; Kredlow et al. 2015 meta-analysis); the size isn't published anywhere, so Serena
///   stays modest and only counts what goes beyond your usual day (your usual training is already in the
///   base).
/// - **Debt**: a seventh of the current sleep debt, at most 1 h – evening it out over about a week with slightly
///   earlier nights instead of one long lie-in, which would shift the body clock.
/// - **Naps**: today's naps lower tonight's need minute for minute (WHOOP), credited up to 90 min.
public struct SleepNeed: Codable, Equatable, Sendable {
    public enum PartKind: String, Codable, CaseIterable, Sendable {
        case base
        case strain
        case debt
        case naps
    }

    /// One line of the explanation. Minutes are signed (naps are negative).
    public struct Part: Codable, Equatable, Sendable, Identifiable {
        public var kind: PartKind
        public var minutes: Int
        /// "8 h Grundbedarf", "20 min für dein Training heute", "25 min zum Ausgleich der Schlafschuld",
        /// "20 min Nickerchen".
        public var text: String

        public init(kind: PartKind, minutes: Int, text: String) {
            self.kind = kind
            self.minutes = minutes
            self.text = text
        }

        public var id: String { kind.rawValue }
    }

    /// The base need and where it came from.
    public struct Base: Codable, Equatable, Sendable {
        /// The base (rounded to 5 minutes).
        public var minutes: Int
        public var goalMinutes: Int
        /// Median sleep of unrestricted nights, clamped to 6–10 h; nil until there is enough data.
        public var personalMinutes: Int?
        /// The personal estimate's share of the base (0…0.7).
        public var personalWeight: Double
        /// Unrestricted nights that went into the estimate.
        public var freeNights: Int
        /// Nights with data in the last 90 days.
        public var nightsOfData: Int

        public init(minutes: Int, goalMinutes: Int, personalMinutes: Int? = nil, personalWeight: Double = 0,
                    freeNights: Int = 0, nightsOfData: Int = 0) {
            self.minutes = minutes
            self.goalMinutes = goalMinutes
            self.personalMinutes = personalMinutes
            self.personalWeight = personalWeight
            self.freeNights = freeNights
            self.nightsOfData = nightsOfData
        }

        public var isPersonal: Bool { personalMinutes != nil && personalWeight > 0 }

        /// One sentence on the base.
        public var explanation: String {
            if let personal = personalMinutes, personalWeight > 0 {
                let days = ScoringFormat.plural(freeNights, "freien Tag", "freien Tagen")
                return "Dein Schlafziel von \(ScoringFormat.duration(Double(goalMinutes))), kombiniert mit dem, was du "
                    + "an \(days) ohne Wecker schläfst (\(ScoringFormat.duration(Double(personal))))."
            }
            if nightsOfData < SleepNeed.personalMinimumNights {
                return "Dein Schlafziel. Nach zwei Wochen mit Daten beginnt Serena, es an dich anzupassen."
            }
            return "Dein Schlafziel. Sobald ein paar freie Tage ohne Wecker dabei sind, passt Serena es an dich an."
        }
    }

    /// The night it is for (its wake-up day).
    public var wakeDay: String
    public var base: Base
    public var strainMinutes: Int
    public var debtPaybackMinutes: Int
    /// Nap credit (positive; subtracted).
    public var napMinutes: Int
    /// Whether the strain part came from exercise minutes (else from active energy).
    public var strainFromExercise: Bool

    public init(wakeDay: String, base: Base, strainMinutes: Int = 0, debtPaybackMinutes: Int = 0, napMinutes: Int = 0,
                strainFromExercise: Bool = true) {
        self.wakeDay = wakeDay
        self.base = base
        self.strainMinutes = strainMinutes
        self.debtPaybackMinutes = debtPaybackMinutes
        self.napMinutes = napMinutes
        self.strainFromExercise = strainFromExercise
    }

    // Constants (documented on the type).
    public static let personalMinimumNights = 14
    public static let personalMinimumFreeNights = 4
    public static let personalMaximumWeight = 0.7
    /// Free nights for full personal weight would be this many (weight = free / 20, capped).
    public static let personalFullWeightNights = 20
    public static let personalRangeMinutes: ClosedRange<Double> = 360...600
    public static let historyDays = 90
    public static let strainCapMinutes = 45
    /// Exercise minutes above the usual → extra sleep: ~20 min per extra hour.
    public static let strainPerExerciseMinute = 1.0 / 3
    /// Without a personal baseline: Apple's default daily exercise goal.
    public static let defaultExerciseMinutes = 30.0
    public static let paybackCapMinutes = 60
    public static let napCreditCapMinutes = 90

    public var totalMinutes: Int { base.minutes + strainMinutes + debtPaybackMinutes - napMinutes }

    /// The base and every non-zero adjustment, in order.
    public var parts: [Part] {
        var list = [Part(kind: .base, minutes: base.minutes,
                         text: "\(ScoringFormat.duration(Double(base.minutes))) Grundbedarf")]
        if strainMinutes > 0 {
            let reason = strainFromExercise ? "für dein Training heute" : "für einen aktiven Tag"
            list.append(Part(kind: .strain, minutes: strainMinutes,
                             text: "\(ScoringFormat.duration(Double(strainMinutes))) \(reason)"))
        }
        if debtPaybackMinutes > 0 {
            list.append(Part(kind: .debt, minutes: debtPaybackMinutes,
                             text: "\(ScoringFormat.duration(Double(debtPaybackMinutes))) zum Ausgleich der Schlafschuld"))
        }
        if napMinutes > 0 {
            list.append(Part(kind: .naps, minutes: -napMinutes,
                             text: "\(ScoringFormat.duration(Double(napMinutes))) Nickerchen"))
        }
        return list
    }

    /// "8 h Grundbedarf + 20 min für dein Training heute + 25 min zum Ausgleich der Schlafschuld − 20 min Nickerchen
    /// = 8 h 25 min".
    public var summary: String {
        let list = parts
        guard list.count > 1 else { return list.first?.text ?? "" }
        var text = list[0].text
        for part in list.dropFirst() {
            text += (part.minutes < 0 ? " − " : " + ") + part.text
        }
        return text + " = " + ScoringFormat.duration(Double(totalMinutes))
    }

    // MARK: Computing

    /// Tonight's need: the night that ends on `wakeDay`. "Today" (strain, naps) is the day before it.
    /// - Parameters:
    ///   - history: nights before `wakeDay` (for the personal base).
    ///   - strain: activity per day (today's and the weeks before it, for the baseline).
    ///   - debtMinutes: the current sleep debt (`SleepDebt.compute(…, needMinutes: base…)`).
    ///   - napMinutes: minutes napped today.
    public static func compute(wakeDay: String, settings: SerenaSettings, history: [SleepTotal],
                               strain: [DayStrain] = [], debtMinutes: Double = 0, napMinutes: Double = 0) -> SleepNeed {
        let base = base(goalMinutes: settings.sleepGoalMinutes, history: history, before: wakeDay)
        let today = BinisoftExchange.day(wakeDay, adding: -1) ?? wakeDay
        let load = strainAdjustment(for: today, strain: strain)
        let naps = Int(min(Double(napCreditCapMinutes), max(0, napMinutes)).rounded())
        return SleepNeed(wakeDay: wakeDay, base: base, strainMinutes: load.minutes,
                         debtPaybackMinutes: payback(debtMinutes: debtMinutes), napMinutes: naps,
                         strainFromExercise: load.fromExercise)
    }

    /// Need and debt together for the night that ends on `wakeDay`: the base from the history, the debt
    /// through last night (`wakeDay` − 1) measured against that base, then tonight's need with its payback.
    public static func forNight(_ wakeDay: String, settings: SerenaSettings, history: [SleepTotal],
                                strain: [DayStrain] = [], napMinutes: Double = 0) -> (need: SleepNeed, debt: SleepDebt) {
        let base = base(goalMinutes: settings.sleepGoalMinutes, history: history, before: wakeDay)
        let lastNight = BinisoftExchange.day(wakeDay, adding: -1) ?? wakeDay
        let debt = SleepDebt.compute(history, needMinutes: Double(base.minutes), through: lastNight)
        let need = compute(wakeDay: wakeDay, settings: settings, history: history, strain: strain,
                           debtMinutes: debt.minutes, napMinutes: napMinutes)
        return (need, debt)
    }

    /// The base need for the night of `wakeDay` from the goal and the nights before it.
    public static func base(goalMinutes: Int, history: [SleepTotal], before wakeDay: String) -> Base {
        let goal = goalMinutes > 0 ? goalMinutes : 480
        guard let today = BinisoftExchange.civilDays(wakeDay) else { return Base(minutes: goal, goalMinutes: goal) }
        var byAge: [Int: SleepTotal] = [:]
        for night in history where night.totalMinutes > 0 {
            guard let ordinal = BinisoftExchange.civilDays(night.wakeDay) else { continue }
            let age = today - ordinal
            guard age >= 1, age <= historyDays else { continue }
            byAge[age] = night
        }
        let count = byAge.count
        guard count >= personalMinimumNights else {
            return Base(minutes: goal, goalMinutes: goal, nightsOfData: count)
        }
        // Free nights, without rebound nights right after a night that was 90+ min short of the goal.
        let free = byAge.compactMap { age, night -> Double? in
            guard night.unrestricted, (240...720).contains(night.totalMinutes) else { return nil }
            if let before = byAge[age + 1], before.totalMinutes < Double(goal) - 90 { return nil }
            return night.totalMinutes
        }
        guard free.count >= personalMinimumFreeNights, let median = median(free) else {
            return Base(minutes: goal, goalMinutes: goal, freeNights: free.count, nightsOfData: count)
        }
        let personal = min(personalRangeMinutes.upperBound, max(personalRangeMinutes.lowerBound, median))
        let weight = min(personalMaximumWeight, Double(free.count) / Double(personalFullWeightNights))
        let blended = Double(goal) * (1 - weight) + personal * weight
        return Base(minutes: Int((blended / 5).rounded()) * 5, goalMinutes: goal, personalMinutes: Int(personal.rounded()),
                    personalWeight: weight, freeNights: free.count, nightsOfData: count)
    }

    /// Extra need for an unusually active `day`: exercise beyond your usual (28-day baseline, else 30 min)
    /// at ~20 min per extra hour, or active energy beyond 1.2× your usual at 1 min per 1 % – whichever is
    /// larger (they measure the same load), at most 45 min.
    public static func strainAdjustment(for day: String, strain: [DayStrain]) -> (minutes: Int, fromExercise: Bool) {
        let todays = strain.filter { $0.day == day }
        let exercise = todays.compactMap(\.exerciseMinutes).max()
        let energy = todays.compactMap(\.activeEnergy).max()
        var fromExercise = 0.0
        if let exercise {
            let samples = strain.compactMap { s in s.exerciseMinutes.map { BaselineSample(day: s.day, value: $0) } }
            let baseline = Baseline.compute(samples, before: day, windowDays: 28)
            let usual = baseline.flatMap { $0.isCalibrated ? $0.typical : nil } ?? defaultExerciseMinutes
            fromExercise = max(0, exercise - usual) * strainPerExerciseMinute
        }
        var fromEnergy = 0.0
        if let energy {
            let samples = strain.compactMap { s in s.activeEnergy.map { BaselineSample(day: s.day, value: $0) } }
            if let baseline = Baseline.compute(samples, before: day, windowDays: 28), baseline.isCalibrated,
               baseline.typical > 0 {
                fromEnergy = max(0, energy / baseline.typical - 1.2) * 100
            }
        }
        let minutes = Int(min(Double(strainCapMinutes), max(fromExercise, fromEnergy)).rounded())
        return (minutes, fromExercise >= fromEnergy)
    }

    /// A seventh of the debt, at most 1 h; under 5 min isn't worth a line.
    public static func payback(debtMinutes: Double) -> Int {
        let minutes = Int(min(Double(paybackCapMinutes), max(0, debtMinutes) / 7).rounded())
        return minutes < 5 ? 0 : minutes
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
