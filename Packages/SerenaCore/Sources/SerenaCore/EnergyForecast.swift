import Foundation

/// One moment of the energy curve.
public struct EnergyPoint: Equatable, Sendable {
    public var date: Date
    /// Energy 0…100 (higher = more alert).
    public var level: Double
    /// Process S, the homeostatic sleep pressure (0…1).
    public var sleepPressure: Double
    /// Process C, the circadian drive for alertness (about −1.5…1.5, before weighting).
    public var circadian: Double

    public init(date: Date, level: Double, sleepPressure: Double, circadian: Double) {
        self.date = date
        self.level = level
        self.sleepPressure = sleepPressure
        self.circadian = circadian
    }
}

/// How alert the wake-up day will feel, hour by hour – Borbély's two-process model (Borbély 1982;
/// Daan, Beersma & Borbély 1984) with a sleep inertia term.
///
/// - **Process S** (homeostatic sleep pressure, 0…1) rises while awake, S = 1 − (1 − S₀)·e^(−t/18.2 h), and falls
///   while asleep, S = S₀·e^(−t/4.2 h) (Daan et al. 1984). Last night starts from the steady state of the person's
///   usual schedule, plus the pressure of the hours awake before it (staying up late raises it); last night's
///   sleep then lowers it, awake minutes inside the night raise it again. The one-day model forgets older nights,
///   so rolling sleep debt adds a small residual (0.012 per hour, at most 0.15) – a simplification of the
///   allostatic term in McCauley et al. 2009, after Van Dongen et al. 2003 showed that debt keeps costing.
/// - **Process C** (circadian, about −1.5…1.5): a 24 h cosine plus a 12 h harmonic at half its size, lagged 3 h,
///   which gives the post-lunch dip (the SAFTE form, Hursh et al. 2004). Its peak is anchored to the person's usual
///   mid-sleep + 13.8 h, which puts it at 16:48 for a 23:00–07:00 sleeper (Åkerstedt & Folkard's acrophase).
/// - **Sleep inertia** fades as e^(−t/0.66 h) (Åkerstedt & Folkard's −5.72·e^(−1.51 t)); stronger after a short
///   night or with debt, so grogginess lasts 30–90 minutes (Tassi & Muzet 2000).
///
/// Energy = 100 · clamp(1 − S + 0.2·C − inertia + 0.1, 0, 1). The circadian weight makes its swing about as large
/// as the rise of S over a normal day, as the two oppose each other to keep a rested day fairly level (Dijk &
/// Czeisler 1994); a rested 23:00–07:00 day then runs from about 45 at bedtime to the high 80s at its peaks.
/// Everything is deterministic: the same nights give the same curve.
public struct EnergyForecast: Equatable, Sendable {
    /// What the forecast needs: last night and the usual timing.
    public struct Inputs: Equatable, Sendable {
        /// Last night's sleep onset and final wake-up.
        public var lastOnset: Date
        public var lastWake: Date
        /// Last night's minutes asleep.
        public var asleepMinutes: Double
        /// Rolling sleep debt in hours (0 = none).
        public var debtHours: Double
        /// Usual sleep onset, wake-up and mid-sleep, minutes after midnight.
        public var usualOnset: Int
        public var usualWake: Int
        public var usualMidpoint: Int

        /// `usualMidpoint` defaults to halfway between the usual onset and wake-up.
        public init(lastOnset: Date, lastWake: Date, asleepMinutes: Double, debtHours: Double = 0, usualOnset: Int,
                    usualWake: Int, usualMidpoint: Int? = nil) {
            self.lastOnset = lastOnset
            self.lastWake = lastWake
            self.asleepMinutes = asleepMinutes
            self.debtHours = debtHours
            self.usualOnset = usualOnset
            self.usualWake = usualWake
            let span = ((usualWake - usualOnset) % 1440 + 1440) % 1440
            self.usualMidpoint = usualMidpoint ?? ((usualOnset + span / 2) % 1440)
        }

        /// From last night and the recent nights (the last 14 up to last night give the usual timing).
        public init(lastNight: RhythmNight, recent: [RhythmNight], debtHours: Double = 0, clock: DayClock) {
            let history = recent.filter { $0.wakeDay <= lastNight.wakeDay }.sorted { $0.wakeDay < $1.wakeDay }
                .suffix(EnergyForecast.usualNights)
            let usual = UsualSleepTiming.of(Array(history), clock: clock)
                ?? UsualSleepTiming.of([lastNight], clock: clock)
            self.init(lastOnset: lastNight.onset, lastWake: lastNight.wake, asleepMinutes: lastNight.asleepMinutes,
                      debtHours: debtHours,
                      usualOnset: usual?.onset ?? clock.minutesAfterMidnight(lastNight.onset),
                      usualWake: usual?.wake ?? clock.minutesAfterMidnight(lastNight.wake),
                      usualMidpoint: usual?.midpoint)
        }
    }

    public var wakeDay: String
    /// Last night's wake-up: the curve's first point.
    public var wake: Date
    /// Tonight's usual sleep onset: the curve's last point.
    public var bedtime: Date
    /// Energy from wake-up to bedtime: the wake-up, then every quarter hour, then bedtime.
    public var points: [EnergyPoint]
    /// Morning grogginess (sleep inertia) is over.
    public var grogginessEnds: Date
    /// The highs: morning peak and evening "second wind", or one peak when the day has no dip.
    public var peaks: [EnergyPoint]
    /// The afternoon dip between the peaks, if the day has one.
    public var dip: EnergyPoint?
    /// When sleepiness rises: from 1–2 h before the usual sleep onset until then.
    public var windDown: DateInterval
    /// Process S at the wake-up (≈ 0.09 after a full night on a regular schedule).
    public var wakeSleepPressure: Double

    public init(wakeDay: String, wake: Date, bedtime: Date, points: [EnergyPoint], grogginessEnds: Date,
                peaks: [EnergyPoint], dip: EnergyPoint?, windDown: DateInterval, wakeSleepPressure: Double) {
        self.wakeDay = wakeDay
        self.wake = wake
        self.bedtime = bedtime
        self.points = points
        self.grogginessEnds = grogginessEnds
        self.peaks = peaks
        self.dip = dip
        self.windDown = windDown
        self.wakeSleepPressure = wakeSleepPressure
    }

    // Model constants (see the type's documentation for the sources).
    public static let wakeTimeConstantHours = 18.2
    public static let sleepTimeConstantHours = 4.2
    public static let circadianWeight = 0.2
    public static let harmonicRatio = 0.5
    public static let harmonicLagHours = 3.0
    public static let peakAfterMidSleepHours = 13.8
    public static let inertiaTimeConstantHours = 0.66
    public static let debtResidualPerHour = 0.012
    public static let debtResidualMaximum = 0.15
    public static let levelOffset = 0.1
    public static let stepMinutes = 15
    public static let grogginessRange = 30.0...90.0
    /// Nights that make up the usual timing.
    public static let usualNights = 14
    /// Grogginess lasts while inertia costs more than this (10 energy points).
    static let inertiaThreshold = 0.1
    /// Inertia amplitude: 0.25 after a full night (≈ 35 min groggy), plus 2 per unit of S above a rested 0.08 –
    /// a rested 23:00–07:00 night gives ≈ 50 min, five hours with debt ≈ 75 min.
    static let inertiaBase = 0.25
    static let inertiaPerPressure = 2.0
    static let restedWakePressure = 0.08

    /// The energy level at `date` (linear between points); nil outside wake-up…bedtime.
    public func level(at date: Date) -> Double? {
        guard let first = points.first, let last = points.last, date >= first.date, date <= last.date else { return nil }
        guard let after = points.firstIndex(where: { $0.date >= date }) else { return last.level }
        if after == 0 || points[after].date == date { return points[after].level }
        let a = points[after - 1]
        let b = points[after]
        let f = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.level + (b.level - a.level) * f
    }

    /// "Morgenmüdigkeit bis 07:45 · Hoch 09:00 · Tief 13:30 · Zweites Hoch 18:00 · Abendroutine ab 21:45".
    public func summary(clock: DayClock) -> String {
        func time(_ date: Date) -> String { ClockMinutes.text(clock.minutesAfterMidnight(date)) }
        var parts = ["Morgenmüdigkeit bis " + time(grogginessEnds)]
        if let dip, peaks.count == 2 {
            parts += ["Hoch " + time(peaks[0].date), "Tief " + time(dip.date), "Zweites Hoch " + time(peaks[1].date)]
        } else if let peak = peaks.first {
            parts.append("Hoch " + time(peak.date))
        }
        parts.append("Abendroutine ab " + time(windDown.start))
        return parts.joined(separator: " · ")
    }

    /// The forecast for the day that starts with `inputs.lastWake`.
    public static func forecast(_ inputs: Inputs, clock: DayClock) -> EnergyForecast {
        let wake = inputs.lastWake
        let onset = min(inputs.lastOnset, wake)
        let wakeDay = clock.day(wake)
        // Usual hours from onset to wake-up (wrapping midnight), kept to a plausible 3–14 h.
        let usualSpanMinutes = ((inputs.usualWake - inputs.usualOnset) % 1440 + 1440) % 1440
        let usualSpan = min(14, max(3, Double(usualSpanMinutes) / 60))

        // Process S at last night's onset: the usual day's wake-up level plus the hours awake before last night.
        let steadyWake = steadyStateWakePressure(awakeHours: 24 - usualSpan, asleepHours: usualSpan)
        let previousWake = clock.date(day: clock.day(wakeDay, adding: -1), minutes: inputs.usualWake)
            ?? onset.addingTimeInterval(-(24 - usualSpan) * 3600)
        let awakeBefore = min(48, max(1, onset.timeIntervalSince(previousWake) / 3600))
        let atOnset = rise(from: steadyWake, hours: awakeBefore)

        // Last night: decay while asleep, rise while awake inside the night, then the debt residual.
        let spanHours = wake.timeIntervalSince(onset) / 3600
        let asleepHours = min(spanHours, max(0, inputs.asleepMinutes / 60))
        var pressure = atOnset * exp(-asleepHours / sleepTimeConstantHours)
        pressure = rise(from: pressure, hours: spanHours - asleepHours)
        pressure += min(debtResidualMaximum, max(0, inputs.debtHours) * debtResidualPerHour)
        let wakePressure = min(0.99, pressure)

        let inertia = inertiaBase + inertiaPerPressure * max(0, wakePressure - restedWakePressure)
        let groggyMinutes = min(grogginessRange.upperBound, max(grogginessRange.lowerBound,
            inertiaTimeConstantHours * log(inertia / inertiaThreshold) * 60))
        let grogginessEnds = wake.addingTimeInterval(groggyMinutes * 60)

        // Tonight's usual onset ends the curve; an odd pairing (shift work) falls back to the usual day length.
        var bedtime = clock.date(day: wakeDay, minutes: inputs.usualOnset >= 720 ? inputs.usualOnset
                                                                                 : inputs.usualOnset + 1440)
            ?? wake.addingTimeInterval((24 - usualSpan) * 3600)
        let dayHours = bedtime.timeIntervalSince(wake) / 3600
        if dayHours < 4 || dayHours > 22 { bedtime = wake.addingTimeInterval((24 - usualSpan) * 3600) }

        func point(_ date: Date) -> EnergyPoint {
            let hours = max(0, date.timeIntervalSince(wake) / 3600)
            let s = rise(from: wakePressure, hours: hours)
            let clockHours = Double(clock.minutesAfterMidnight(date)) / 60
            let c = circadian(clockHours: clockHours, midpoint: inputs.usualMidpoint)
            let raw = 1 - s + circadianWeight * c - inertia * exp(-hours / inertiaTimeConstantHours) + levelOffset
            return EnergyPoint(date: date, level: 100 * min(1, max(0, raw)), sleepPressure: s, circadian: c)
        }

        let step = TimeInterval(stepMinutes * 60)
        var dates = [wake]
        var next = Date(timeIntervalSince1970: (wake.timeIntervalSince1970 / step).rounded(.down) * step + step)
        while next < bedtime {
            dates.append(next)
            next = next.addingTimeInterval(step)
        }
        dates.append(bedtime)
        let points = dates.map(point)

        let shape = landmarks(points, grogginessEnds: grogginessEnds, bedtime: bedtime)
        return EnergyForecast(wakeDay: wakeDay, wake: wake, bedtime: bedtime, points: points,
                              grogginessEnds: grogginessEnds, peaks: shape.peaks, dip: shape.dip,
                              windDown: shape.windDown, wakeSleepPressure: wakePressure)
    }

    /// Process S after `hours` awake, starting from `level`.
    static func rise(from level: Double, hours: Double) -> Double {
        1 - (1 - level) * exp(-max(0, hours) / wakeTimeConstantHours)
    }

    /// The wake-up level of S on a schedule repeated every day (awake + asleep = 24 h): solve
    /// S_bed = 1 − (1 − S_wake)·a, S_wake = S_bed·s for S_wake. 16 h / 8 h gives ≈ 0.093.
    static func steadyStateWakePressure(awakeHours: Double, asleepHours: Double) -> Double {
        let a = exp(-awakeHours / wakeTimeConstantHours)
        let s = exp(-asleepHours / sleepTimeConstantHours)
        return (1 - a) / (1 - a * s) * s
    }

    /// Process C at a clock time (hours after midnight), peak anchored to the usual mid-sleep.
    static func circadian(clockHours t: Double, midpoint: Int) -> Double {
        let peak = Double(midpoint) / 60 + peakAfterMidSleepHours
        return cos(2 * .pi * (t - peak) / 24) + harmonicRatio * cos(4 * .pi * (t - peak - harmonicLagHours) / 24)
    }

    /// Peaks, the dip and the wind-down window of a curve.
    static func landmarks(_ points: [EnergyPoint], grogginessEnds: Date,
                          bedtime: Date) -> (peaks: [EnergyPoint], dip: EnergyPoint?, windDown: DateInterval) {
        let latest = bedtime.addingTimeInterval(-3600)
        let lo = points.firstIndex { $0.date >= grogginessEnds } ?? 0
        let hi = max(lo, points.lastIndex { $0.date <= latest } ?? (points.count - 1))
        let level = points.map(\.level)

        func argmax(_ range: ClosedRange<Int>) -> Int {
            var best = range.lowerBound
            for i in range where level[i] > level[best] { best = i }
            return best
        }

        // The dip: the deepest local minimum with a clearly higher point on both sides.
        var dipIndex: Int?
        if hi - lo >= 2 {
            for i in (lo + 1)...(hi - 1) where level[i] < level[i - 1] && level[i] <= level[i + 1] {
                let before = level[argmax(lo...(i - 1))]
                let after = level[argmax((i + 1)...hi)]
                guard before > level[i] + 1, after > level[i] + 1 else { continue }
                if dipIndex.map({ level[i] < level[$0] }) ?? true { dipIndex = i }
            }
        }
        var peakIndexes: [Int]
        if let d = dipIndex {
            peakIndexes = [argmax(lo...(d - 1)), argmax((d + 1)...hi)]
        } else {
            peakIndexes = [argmax(lo...hi)]
        }

        // Wind-down: once energy has fallen halfway from the last peak to bedtime, kept within 1–2 h before onset.
        let lastPeak = peakIndexes.last ?? lo
        let halfway = (level[lastPeak] + (level.last ?? 0)) / 2
        let falling = points.indices.first { $0 > lastPeak && level[$0] <= halfway }
        var start = falling.map { points[$0].date } ?? latest
        start = min(latest, max(bedtime.addingTimeInterval(-7200), start))
        start = max(points.first?.date ?? start, start)
        return (peakIndexes.map { points[$0] }, dipIndex.map { points[$0] }, DateInterval(start: start, end: bedtime))
    }
}
