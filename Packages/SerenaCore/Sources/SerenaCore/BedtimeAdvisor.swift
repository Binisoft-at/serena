import Foundation

/// Tonight's bedtime for a wake-up target.
public struct BedtimeRecommendation: Equatable, Sendable {
    public var wake: Date
    /// Lights out: wake-up − need − time to fall asleep, rounded down to 5 minutes.
    public var lightsOut: Date
    /// The wind-down reminder (`SerenaSettings.windDownMinutes` before lights out).
    public var windDownAt: Date
    public var needMinutes: Double
    public var latencyMinutes: Double
    /// Lights out to wake-up.
    public var inBedMinutes: Double
    /// "Mit Licht aus um 22:35 bekommst du 8 h Schlaf bis 06:50 …"
    public var summary: String

    public init(wake: Date, lightsOut: Date, windDownAt: Date, needMinutes: Double, latencyMinutes: Double,
                inBedMinutes: Double, summary: String) {
        self.wake = wake
        self.lightsOut = lightsOut
        self.windDownAt = windDownAt
        self.needMinutes = needMinutes
        self.latencyMinutes = latencyMinutes
        self.inBedMinutes = inBedMinutes
        self.summary = summary
    }
}

/// A sleep window to keep every day.
public struct BestSchedule: Equatable, Sendable {
    /// What the timing was built from.
    public enum Basis: String, Codable, Sendable {
        /// The chronotype (MSFsc): the body clock's own timing.
        case chronotype
        /// The usual mid-sleep of recent nights (no chronotype yet).
        case usualTiming
        /// The workday wake-up of the schedule (no nights yet).
        case plan
    }

    /// Minutes after midnight.
    public var lightsOut: Int
    public var wake: Int
    public var basis: Basis
    /// The body clock's preferred mid-sleep, when known.
    public var naturalMidSleep: Int?
    /// The body clock would wake later than workdays allow, so the schedule follows the workday wake-up.
    public var anchoredToWorkdays: Bool
    /// "Licht aus 23:10, aufstehen 07:10".
    public var summary: String
    public var explanation: String

    public init(lightsOut: Int, wake: Int, basis: Basis, naturalMidSleep: Int?, anchoredToWorkdays: Bool,
                summary: String, explanation: String) {
        self.lightsOut = lightsOut
        self.wake = wake
        self.basis = basis
        self.naturalMidSleep = naturalMidSleep
        self.anchoredToWorkdays = anchoredToWorkdays
        self.summary = summary
        self.explanation = explanation
    }
}

/// One weekday of the schedule checked against the sleep need.
public struct ScheduleCheck: Equatable, Sendable, Identifiable {
    public enum Status: String, Codable, Sendable {
        /// Covers the need (within the tolerance).
        case enough
        /// Less sleep than needed.
        case short
        /// More than an hour beyond the need: long hours in bed tend to make sleep lighter and broken.
        case generous
    }

    /// ISO weekday of the wake-up morning (1 = Monday).
    public var weekday: Int
    /// Minutes after midnight (bedtime the evening before).
    public var bedtime: Int
    public var wake: Int
    public var inBedMinutes: Int
    /// In bed minus the time to fall asleep.
    public var expectedSleepMinutes: Int
    public var needMinutes: Int
    /// Expected sleep − need (negative = short).
    public var balanceMinutes: Int
    /// Lights out that would cover the need for this wake-up.
    public var suggestedBedtime: Int
    public var status: Status
    /// "Dein Plan für Montag gibt dir 7 h 15 min im Bett bei einem Schlafbedarf von 8 h …"
    public var message: String

    public var id: Int { weekday }

    public init(weekday: Int, bedtime: Int, wake: Int, inBedMinutes: Int, expectedSleepMinutes: Int, needMinutes: Int,
                balanceMinutes: Int, suggestedBedtime: Int, status: Status, message: String) {
        self.weekday = weekday
        self.bedtime = bedtime
        self.wake = wake
        self.inBedMinutes = inBedMinutes
        self.expectedSleepMinutes = expectedSleepMinutes
        self.needMinutes = needMinutes
        self.balanceMinutes = balanceMinutes
        self.suggestedBedtime = suggestedBedtime
        self.status = status
        self.message = message
    }
}

/// When to go to bed: tonight's bedtime, the wind-down reminder, a schedule that fits the body clock, and a check
/// of the planned schedule against the need.
///
/// Lights out = wake-up − need − time to fall asleep. The time to fall asleep is the median of recent nights,
/// kept within 10–30 minutes: healthy sleepers take about 10–20 minutes, a few minutes usually means high sleep
/// pressure rather than a gift, and over 30 is the usual research criterion for insomnia (Lichstein et al. 2003),
/// where more time in bed lowers sleep efficiency instead of adding sleep (CBT-I, Spielman et al. 1987).
public enum BedtimeAdvisor {
    public static let defaultLatencyMinutes = 15.0
    public static let latencyRange = 10.0...30.0
    /// The median needs at least this many recent nights with a known latency.
    public static let minimumLatencyNights = 3
    public static let recentNights = 14
    /// A schedule within this much of the need counts as enough.
    public static let toleranceMinutes = 15
    /// More than this beyond the need counts as generous.
    public static let generousMinutes = 60
    /// The body clock may wake up to this much later than workdays before the schedule follows workdays.
    public static let workdaySlackMinutes = 30

    /// Typical time to fall asleep: the median of the last `recent` nights with a known latency, kept within
    /// 10–30 min; 15 min with fewer than 3 such nights.
    public static func typicalLatency(_ nights: [RhythmNight], recent: Int = recentNights) -> Double {
        let known = nights.sorted { $0.wakeDay < $1.wakeDay }.suffix(recent).compactMap(\.latencyMinutes)
        guard known.count >= minimumLatencyNights else { return defaultLatencyMinutes }
        let sorted = known.sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        return min(latencyRange.upperBound, max(latencyRange.lowerBound, median))
    }

    /// Tonight's bedtime to sleep `needMinutes` before `wake`.
    public static func recommend(wake: Date, needMinutes: Double, latencyMinutes: Double = defaultLatencyMinutes,
                                 windDownMinutes: Int, clock: DayClock) -> BedtimeRecommendation {
        let need = max(0, needMinutes)
        let latency = max(0, latencyMinutes)
        let lightsOut = floored(wake.addingTimeInterval(-(need + latency) * 60), stepMinutes: 5)
        let windDown = lightsOut.addingTimeInterval(-Double(max(0, windDownMinutes)) * 60)
        func time(_ date: Date) -> String { ClockMinutes.text(clock.minutesAfterMidnight(date)) }
        let summary = "Mit Licht aus um \(time(lightsOut)) bekommst du \(RhythmText.duration(need)) Schlaf bis "
            + "\(time(wake)), \(RhythmText.duration(latency)) zum Einschlafen eingerechnet. Abendroutine ab "
            + "\(time(windDown))."
        return BedtimeRecommendation(wake: wake, lightsOut: lightsOut, windDownAt: windDown, needMinutes: need,
                                     latencyMinutes: latency, inBedMinutes: wake.timeIntervalSince(lightsOut) / 60,
                                     summary: summary)
    }

    /// Tonight's bedtime for a night's plan (its wake time, one-off changes applied) with the settings' wind-down.
    public static func recommend(plan: NightPlan, needMinutes: Double, latencyMinutes: Double = defaultLatencyMinutes,
                                 settings: SerenaSettings, clock: DayClock) -> BedtimeRecommendation? {
        guard let wake = plan.wakeDate(clock: clock) else { return nil }
        return recommend(wake: wake, needMinutes: needMinutes, latencyMinutes: latencyMinutes,
                         windDownMinutes: settings.windDownMinutes, clock: clock)
    }

    /// A sleep window to keep every day, from the chronotype (else the usual mid-sleep, else the workday plan) and
    /// the need.
    ///
    /// Sleep is centred on the body clock's mid-sleep – MSFsc is where sleep lands when nothing pushes it
    /// (Roenneberg et al. 2004): up at mid-sleep + need / 2, lights out need + latency earlier. When that wake-up
    /// is more than 30 min after the workday wake-up, the schedule follows workdays instead – one wake-up every
    /// day keeps the rhythm steadier than sleeping in on free days (Phillips et al. 2017; social jet lag,
    /// Wittmann et al. 2006).
    public static func bestSchedule(chronotype: Chronotype?, usual: UsualSleepTiming?, needMinutes: Double,
                                    latencyMinutes: Double = defaultLatencyMinutes,
                                    settings: SerenaSettings) -> BestSchedule {
        let need = Int(max(0, needMinutes).rounded())
        let latency = Int(max(0, latencyMinutes).rounded())
        let workWake = workdayWake(settings)
        let natural: (mid: Int, basis: BestSchedule.Basis)? = chronotype.map { ($0.correctedFreeMidSleep, .chronotype) }
            ?? usual.map { ($0.midpoint, .usualTiming) }

        var wake: Int
        var anchored = false
        let basis: BestSchedule.Basis
        if let natural {
            basis = natural.basis
            wake = rounded(natural.mid + need / 2, stepMinutes: 5)
            if let workWake, ClockMinutes.signedDifference(wake, workWake) > workdaySlackMinutes {
                wake = workWake
                anchored = true
            }
        } else {
            basis = .plan
            wake = workWake ?? settings.scheduleDay(weekday: 1).wake
        }
        let lightsOut = floored(minutes: wake - need - latency, stepMinutes: 5)
        let summary = "Licht aus \(ClockMinutes.text(lightsOut)), aufstehen \(ClockMinutes.text(wake))"

        let needText = RhythmText.duration(need)
        let explanation: String
        switch (basis, anchored) {
        case (.plan, _):
            explanation = "Berechnet aus deiner Aufwachzeit an Arbeitstagen (\(ClockMinutes.text(wake))) und deinem "
                + "Schlafbedarf von \(needText), mit \(latency) min zum Einschlafen. Sobald Serena ein paar Nächte mehr "
                + "kennt, passt sich der Plan an deine innere Uhr an."
        case (_, true):
            let naturalWake = rounded((natural?.mid ?? wake) + need / 2, stepMinutes: 5)
            let naturalStart = naturalWake - need
            explanation = "Nach deiner inneren Uhr würdest du am besten von etwa \(ClockMinutes.text(naturalStart)) bis "
                + "\(ClockMinutes.text(naturalWake)) schlafen, aber an Arbeitstagen stehst du um "
                + "\(ClockMinutes.text(wake)) auf. Am beständigsten ist es, diesen Plan jeden Tag zu halten und an "
                + "freien Tagen höchstens eine Stunde davon abzuweichen. Tageslicht bald nach dem Aufwachen stellt eine "
                + "späte innere Uhr früher."
        case (_, false):
            let source = basis == .chronotype ? "die natürliche Schlafmitte deiner inneren Uhr"
                                              : "deine übliche Schlafmitte"
            let mid = ClockMinutes.text(natural?.mid ?? 0)
            explanation = "Ausgerichtet auf \(source) um \(mid), mit \(needText) Schlaf und \(latency) min zum "
                + "Einschlafen. Halte diesen Plan jeden Tag ein, auch am Wochenende – so bleibt dein Rhythmus am "
                + "regelmäßigsten."
        }
        return BestSchedule(lightsOut: lightsOut, wake: wake, basis: basis, naturalMidSleep: natural?.mid,
                            anchoredToWorkdays: anchored, summary: summary, explanation: explanation)
    }

    /// Each weekday of the settings' schedule against the need: in bed − time to fall asleep vs need.
    public static func checkSchedule(settings: SerenaSettings, needMinutes: Double,
                                     latencyMinutes: Double = defaultLatencyMinutes) -> [ScheduleCheck] {
        let need = Int(max(0, needMinutes).rounded())
        let latency = Int(max(0, latencyMinutes).rounded())
        return (1...7).map { weekday in
            let day = settings.scheduleDay(weekday: weekday)
            let plan = NightPlan(wakeDay: "", wake: day.wake, bedtime: day.bedtime, alarmOn: day.alarmOn, smartWindow: 0)
            let inBed = plan.plannedMinutesInBed
            let expected = max(0, inBed - latency)
            let balance = expected - need
            let suggested = floored(minutes: day.wake - need - latency, stepMinutes: 5)
            let status: ScheduleCheck.Status = balance < -toleranceMinutes ? .short
                : balance > generousMinutes ? .generous : .enough
            var message = "Dein Plan für \(day.name) gibt dir \(RhythmText.duration(inBed)) im Bett "
                + "bei einem Schlafbedarf von \(RhythmText.duration(need))"
            switch status {
            case .enough:
                message += " – das reicht, auch mit \(latency) min zum Einschlafen."
            case .short:
                message += ". Mit etwa \(latency) min zum Einschlafen bleiben \(RhythmText.duration(expected)) Schlaf, "
                    + "\(RhythmText.duration(-balance)) zu wenig. Licht aus um \(ClockMinutes.text(suggested)) würde "
                    + "reichen."
            case .generous:
                message += " – \(RhythmText.duration(balance)) mehr, als du brauchst. Lange Zeit im Bett macht den "
                    + "Schlaf oft leichter und unruhiger; Licht aus um \(ClockMinutes.text(suggested)) reicht auch."
            }
            return ScheduleCheck(weekday: weekday, bedtime: day.bedtime, wake: day.wake, inBedMinutes: inBed,
                                 expectedSleepMinutes: expected, needMinutes: need, balanceMinutes: balance,
                                 suggestedBedtime: suggested, status: status, message: message)
        }
    }

    /// The median wake-up of the workdays in the schedule; nil without workdays.
    static func workdayWake(_ settings: SerenaSettings) -> Int? {
        let wakes = Set(settings.workdays.filter { (1...7).contains($0) })
            .map { settings.scheduleDay(weekday: $0).wake }.sorted()
        guard !wakes.isEmpty else { return nil }
        return wakes[(wakes.count - 1) / 2]
    }

    /// `date` rounded down to a multiple of `stepMinutes` (time zone offsets are whole multiples of 5 minutes).
    static func floored(_ date: Date, stepMinutes: Int) -> Date {
        let step = Double(stepMinutes * 60)
        return Date(timeIntervalSince1970: (date.timeIntervalSince1970 / step).rounded(.down) * step)
    }

    /// Clock minutes rounded down to `stepMinutes`, wrapped to 0…1439.
    static func floored(minutes: Int, stepMinutes: Int) -> Int {
        let m = ((minutes % 1440) + 1440) % 1440
        return m - m % stepMinutes
    }

    /// Clock minutes rounded to the nearest `stepMinutes`, wrapped to 0…1439.
    static func rounded(_ minutes: Int, stepMinutes: Int) -> Int {
        let m = ((minutes % 1440) + 1440) % 1440
        let r = Int((Double(m) / Double(stepMinutes)).rounded()) * stepMinutes
        return r % 1440
    }
}
