import Foundation

/// One part of the Sleep Score that cost points in the recent nights, with one concrete step for tonight.
public struct ScoreLever: Equatable, Sendable, Identifiable {
    public var factor: SleepScore.Factor
    /// Points of the total this part cost per night, on average over the recent nights that had it:
    /// (100 − part score) × its weight, the measure `SleepScore.weakest` uses.
    public var averageLostPoints: Double
    /// Recent scored nights that had this part.
    public var nights: Int
    /// The step for tonight, daytime wording ("Licht aus ungefähr um 22:45 und aufwachen wie sonst um 06:55 …").
    public var actionText: String
    /// For the daytime card; names the points: "Schlafzeitpunkt: im Schnitt 6 Punkte pro Nacht. Licht aus …".
    public var dayText: String
    /// For the evening: one action with a time – no points, no sleep debt.
    public var eveningText: String
    /// The moment the step is about (lights out, start of the wind-down), when Serena knows it.
    public var time: Date?

    public var id: String { factor.rawValue }

    public init(factor: SleepScore.Factor, averageLostPoints: Double, nights: Int, actionText: String, dayText: String,
                eveningText: String, time: Date?) {
        self.factor = factor
        self.averageLostPoints = averageLostPoints
        self.nights = nights
        self.actionText = actionText
        self.dayText = dayText
        self.eveningText = eveningText
        self.time = time
    }
}

/// What the coach says: the biggest levers of the recent nights and tonight's step.
public struct ScoreCoaching: Equatable, Sendable {
    /// At most `ScoreCoach.maximumLevers`, the one that cost the most first; empty when no part cost much.
    public var levers: [ScoreLever]
    /// Scored nights looked at (3…7).
    public var nights: Int
    /// Daytime headline: "Größter Hebel der letzten 7 Nächte: Schlafzeitpunkt – im Schnitt 6 Punkte."
    public var dayHeadline: String
    /// The evening line: the top lever's evening text, or "Mach weiter wie bisher – Licht aus um 22:45."
    public var eveningText: String
    /// Always shown with the advice (`ScoreCoach.selfDetermination`).
    public var selfDetermination: String

    public init(levers: [ScoreLever], nights: Int, dayHeadline: String, eveningText: String,
                selfDetermination: String = ScoreCoach.selfDetermination) {
        self.levers = levers
        self.nights = nights
        self.dayHeadline = dayHeadline
        self.eveningText = eveningText
        self.selfDetermination = selfDetermination
    }
}

/// "Was deinen Schlafwert hebt": which parts of the Sleep Score cost the most points in the last scored
/// nights, and one concrete step for tonight with tonight's times.
///
/// Rules (docs/SCORE.md):
/// - the last `recentNights` scored nights, none older than `lookbackDays` before tonight;
/// - lost points per night = (100 − part score) × the part's weight, averaged over the nights that had it;
/// - a part needs at least `minimumNights` nights and `minimumPoints` on average; at most `maximumLevers`;
/// - never a projected score, and the evening texts carry no points and no sleep debt – one action with a
///   time. The app shows `dayText` in the daytime and `eveningText` in the evening.
public enum ScoreCoach {
    public static let recentNights = 7
    public static let lookbackDays = 14
    public static let minimumNights = 3
    public static let minimumPoints = 3.0
    public static let maximumLevers = 2
    /// A sleep value never overrides how you feel.
    public static let selfDetermination = "Wenn du noch nicht müde bist, darf es auch etwas später werden."

    /// The coach for the moment of `analysis` (its nights, tonight and rhythm).
    public static func coach(_ analysis: SleepAnalysis, clock: DayClock) -> ScoreCoaching? {
        coach(nights: Array(analysis.nights.values), tonight: analysis.tonight, regularity: analysis.regularity,
              clock: clock)
    }

    /// The coach from the analysed nights (any order), tonight's outlook and the recent rhythm; nil with
    /// fewer than `minimumNights` recent scored nights.
    public static func coach(nights: [NightAnalysis], tonight: TonightOutlook, regularity: SleepRegularity,
                             clock: DayClock) -> ScoreCoaching? {
        let recent = recentScored(nights, before: tonight.wakeDay, clock: clock)
        guard recent.count >= minimumNights else { return nil }
        let found = losses(recent)
        let times = Times(tonight: tonight, usual: regularity.usual, clock: clock)
        let sharedLightsOut = found.contains { $0.factor == .duration } && found.contains { $0.factor == .timing }
            ? [times.lightsOut, times.timingLightsOut].compactMap { $0 }.min()
            : nil
        let levers = found.map { loss -> ScoreLever in
            let action = action(for: loss.factor, recent: recent, times: times, sharedLightsOut: sharedLightsOut,
                                clock: clock)
            let points = Int(loss.average.rounded())
            return ScoreLever(factor: loss.factor, averageLostPoints: loss.average, nights: loss.nights,
                              actionText: action.day,
                              dayText: "\(loss.factor.title): im Schnitt \(points) Punkte pro Nacht. \(action.day)",
                              eveningText: action.evening, time: action.time)
        }
        let span = "der letzten \(recent.count) Nächte"
        if let top = levers.first {
            return ScoreCoaching(
                levers: levers, nights: recent.count,
                dayHeadline: "Größter Hebel \(span): \(top.factor.title) – im Schnitt \(Int(top.averageLostPoints.rounded())) Punkte.",
                eveningText: top.eveningText)
        }
        let keepGoing = times.lightsOut.map { "Mach weiter wie bisher – Licht aus um \(text($0, clock))." }
            ?? "Mach weiter wie bisher."
        return ScoreCoaching(
            levers: [], nights: recent.count,
            dayHeadline: "In den letzten \(recent.count) Nächten hat kein Teil deines Schlafwerts viele Punkte gekostet.",
            eveningText: keepGoing)
    }

    // MARK: Lost points

    /// One part's average loss over the recent nights.
    struct Loss: Equatable {
        var factor: SleepScore.Factor
        var average: Double
        var nights: Int
    }

    /// The last `recentNights` scored nights before `wakeDay`, at most `lookbackDays` back, newest first.
    static func recentScored(_ nights: [NightAnalysis], before wakeDay: String, clock: DayClock) -> [NightAnalysis] {
        let earliest = clock.day(wakeDay, adding: -lookbackDays)
        return nights.filter { $0.score != nil && $0.wakeDay < wakeDay && $0.wakeDay >= earliest }
            .sorted { $0.wakeDay > $1.wakeDay }
            .prefix(recentNights)
            .map { $0 }
    }

    /// The parts that cost at least `minimumPoints` on average in at least `minimumNights` nights, biggest
    /// first, at most `maximumLevers`.
    static func losses(_ nights: [NightAnalysis]) -> [Loss] {
        var lost: [SleepScore.Factor: [Double]] = [:]
        for night in nights {
            for contributor in night.score?.contributors ?? [] {
                guard let factor = SleepScore.Factor(rawValue: contributor.id) else { continue }
                lost[factor, default: []].append((100 - Double(contributor.score)) * contributor.weight)
            }
        }
        let order = SleepScore.Factor.allCases
        return order.compactMap { factor -> Loss? in
            guard let values = lost[factor], values.count >= minimumNights else { return nil }
            let average = values.reduce(0, +) / Double(values.count)
            return average >= minimumPoints ? Loss(factor: factor, average: average, nights: values.count) : nil
        }
        .sorted { a, b in
            a.average != b.average ? a.average > b.average
                : (order.firstIndex(of: a.factor) ?? 0) < (order.firstIndex(of: b.factor) ?? 0)
        }
        .prefix(maximumLevers)
        .map { $0 }
    }

    // MARK: Tonight's step

    /// Tonight's times the steps use.
    struct Times {
        /// Lights out for the need (`BedtimeRecommendation.lightsOut`).
        var lightsOut: Date?
        /// Tonight's sleep need (minutes).
        var needMinutes: Double
        var windDown: Date?
        /// The planned wake-up (minutes after midnight).
        var wake: Int?
        /// The usual wake-up of the recent nights.
        var usualWake: Int?
        /// Lights out for a regular rhythm: the earlier of the usual lights-out (usual sleep onset minus the
        /// time to fall asleep) and the target bedtime – going to bed earlier never costs points.
        var timingLightsOut: Date?

        init(tonight: TonightOutlook, usual: UsualSleepTiming?, clock: DayClock) {
            lightsOut = tonight.bedtime?.lightsOut
            needMinutes = Double(tonight.need.totalMinutes)
            windDown = tonight.bedtime?.windDownAt
            wake = tonight.bedtime.map { clock.minutesAfterMidnight($0.wake) } ?? tonight.plan.wake
            usualWake = usual?.wake
            let latency = Int((tonight.bedtime?.latencyMinutes ?? BedtimeAdvisor.defaultLatencyMinutes).rounded())
            let usualLightsOut = usual.flatMap { usual -> Date? in
                let minutes = Int((Double(usual.onset - latency) / 5).rounded(.down)) * 5
                return ScoreCoach.evening(minutes, wakeDay: tonight.wakeDay, clock: clock)
            }
            let target = tonight.plan.bedtimeDate(clock: clock)
            timingLightsOut = [usualLightsOut, target].compactMap { $0 }.min()
        }
    }

    /// The step for `factor`: daytime and evening wording and its time.
    static func action(for factor: SleepScore.Factor, recent: [NightAnalysis], times: Times, sharedLightsOut: Date?,
                       clock: DayClock) -> (day: String, evening: String, time: Date?) {
        switch factor {
        case .duration:
            guard let lightsOut = sharedLightsOut ?? times.lightsOut else {
                return ("Plane heute genug Zeit für deinen Schlaf ein, mit einer festen Zeit fürs Licht-aus.",
                        "Plane heute genug Zeit für deinen Schlaf ein.", nil)
            }
            let until = times.wake.map { " bis \(ClockMinutes.text($0))" } ?? ""
            let need = SerenaFormat.duration(times.needMinutes)
            return ("Licht aus um \(text(lightsOut, clock)) – dann bleibt\(until) Zeit für deinen Schlafbedarf von \(need).",
                    "Licht aus um \(text(lightsOut, clock)) – dann bleibt\(until) genug Zeit zum Schlafen.", lightsOut)
        case .timing:
            let wake = times.usualWake ?? times.wake
            let usually = times.usualWake != nil ? "wie sonst " : ""
            let wakePart = wake.map { " und aufwachen \(usually)um \(ClockMinutes.text($0))" } ?? ""
            guard let lightsOut = sharedLightsOut ?? times.timingLightsOut else {
                return ("Geh jeden Tag ungefähr zur gleichen Zeit ins Bett und steh zur gleichen Zeit auf.",
                        "Geh heute ungefähr zur gewohnten Zeit ins Bett.", nil)
            }
            return ("Licht aus ungefähr um \(text(lightsOut, clock))\(wakePart) – gleichmäßige Zeiten halten deinen Rhythmus stabil.",
                    "Licht aus ungefähr um \(text(lightsOut, clock))\(wakePart).", lightsOut)
        case .latency:
            guard let windDown = times.windDown else {
                return ("Eine Abendroutine mit gedämpftem Licht in der letzten Stunde erleichtert das Einschlafen.",
                        "Gedämpftes Licht und eine ruhige Abendroutine erleichtern das Einschlafen.", nil)
            }
            return ("Abendroutine ab \(text(windDown, clock)) – das erleichtert das Einschlafen.",
                    "Abendroutine ab \(text(windDown, clock)) – das erleichtert das Einschlafen.", windDown)
        case .continuity:
            if averageEfficiency(recent) < 0.85 {
                let bed = sharedLightsOut ?? times.lightsOut
                guard let bed else {
                    return ("Geh erst ins Bett, wenn du müde bist, und steh auf, wenn du länger als etwa 20 Minuten wach liegst.",
                            "Geh heute erst ins Bett, wenn du müde bist.", nil)
                }
                return ("Ab \(text(bed, clock)) ins Bett, sobald du müde bist – und steh auf, wenn du länger als etwa 20 Minuten wach liegst.",
                        "Ab \(text(bed, clock)) ins Bett, sobald du müde bist.", bed)
            }
            guard let windDown = times.windDown else {
                return ("Halte das Schlafzimmer dunkel, ruhig und kühl und trink abends wenig, vor allem keinen Alkohol.",
                        "Schlafzimmer dunkel, ruhig und kühl – und abends nur noch wenig trinken.", nil)
            }
            return ("Halte das Schlafzimmer dunkel, ruhig und kühl und trink ab \(text(windDown, clock)) nur noch wenig, vor allem keinen Alkohol.",
                    "Ab \(text(windDown, clock)) nur noch wenig trinken und das Schlafzimmer dunkel, ruhig und kühl machen.", windDown)
        case .depth:
            guard let lightsOut = sharedLightsOut ?? times.lightsOut else {
                return ("Bewegung am Tag, ein kühles, dunkles Zimmer und kein Alkohol am Abend vertiefen den Schlaf.",
                        "Heute Abend ohne Alkohol, in einem kühlen, dunklen Zimmer.", nil)
            }
            return ("Bewegung am Tag, ein kühles, dunkles Zimmer und kein Alkohol am Abend vertiefen den Schlaf – Licht aus um \(text(lightsOut, clock)).",
                    "Heute Abend ohne Alkohol, und um \(text(lightsOut, clock)) Licht aus in einem kühlen, dunklen Zimmer.", lightsOut)
        }
    }

    /// Mean measured efficiency of the nights (1 without any; a single asleep block with nothing around it
    /// reads 100 % by construction and is left out).
    static func averageEfficiency(_ nights: [NightAnalysis]) -> Double {
        let values = nights.compactMap(\.metrics).filter(\.efficiencyMeasured).map(\.efficiency)
        return values.isEmpty ? 1 : values.reduce(0, +) / Double(values.count)
    }

    /// Minutes after midnight as the evening before `wakeDay` (or that morning, for times after midnight).
    static func evening(_ minutes: Int, wakeDay: String, clock: DayClock) -> Date? {
        let m = ((minutes % 1440) + 1440) % 1440
        return clock.date(day: wakeDay, minutes: m >= 12 * 60 ? m - 1440 : m)
    }

    static func text(_ date: Date, _ clock: DayClock) -> String {
        ClockMinutes.text(clock.minutesAfterMidnight(date))
    }
}
