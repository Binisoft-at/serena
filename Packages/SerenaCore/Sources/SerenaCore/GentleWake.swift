import Foundation

/// One moment of a gentle alarm: a haptic tap and the sound volume from then on.
public struct GentleWakeStep: Codable, Equatable, Sendable {
    /// Seconds after the alarm started ringing.
    public var offset: Double
    /// Haptic strength 0…1 (Core Haptics intensity on the iPhone; the watch has fixed haptics and escalates
    /// through `haptic` and the shorter `interval` instead).
    public var intensity: Double
    /// `WKHapticType` case name: "click", "directionUp", "start", "notification", "retry".
    public var haptic: String
    /// Sound volume 0…1 relative to the device volume (0 = silent).
    public var volume: Double
    /// Seconds until the next step (the watch's `notifyUser` repeat handler returns it; must be in (0, 60]).
    public var interval: Double

    public init(offset: Double, intensity: Double, haptic: String, volume: Double, interval: Double) {
        self.offset = offset
        self.intensity = intensity
        self.haptic = haptic
        self.volume = volume
        self.interval = interval
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        offset = c.wakeSoundField(.offset, 0)
        intensity = min(1, max(0, c.wakeSoundField(.intensity, 1)))
        haptic = c.wakeSoundField(.haptic, GentleWakePlan.hapticLadder[4])
        volume = min(1, max(0, c.wakeSoundField(.volume, 1)))
        // The watch's repeat handler needs (0, 60] – a broken value must not stall the alarm.
        let interval = c.wakeSoundField(.interval, GentleWakePlan.intervals[4])
        self.interval = interval > 0 && interval <= 60 ? interval : GentleWakePlan.intervals[4]
    }
}

/// How the alarm swells: haptics and sound start barely noticeable and grow over `rampSeconds`
/// (`SerenaSettings.gentleRampSeconds`), then repeat at full strength until stopped or snoozed.
///
/// Why: sleep inertia – the grogginess right after waking – is worst after an abrupt awakening, especially out
/// of deep sleep (Tassi & Muzet 2000, Sleep Med Rev). A gradual signal lets a light sleeper surface on the first
/// soft taps and only escalates for someone deeper asleep; melodic, gradually rising alarm sounds were linked
/// to less reported grogginess than harsh tones (McFarlane et al. 2020, PLoS ONE), and gradual dawn-like
/// waking reduced subjective sleep inertia (van de Werken et al. 2010, J Sleep Res). A haptic-first start on the
/// wrist also spares a partner.
///
/// The ramp, in quarters of `rampSeconds` (after the watch haptic ladder of the smart-wake research; the felt
/// order of the haptic types is a starting point to tune on hardware):
///
/// | Quarter | Haptic        | Every |
/// |---------|---------------|-------|
/// | 1       | click         | 8 s   |
/// | 2       | directionUp   | 5 s   |
/// | 3       | start         | 3 s   |
/// | 4       | notification  | 2 s   |
/// | loop    | retry         | 1.5 s |
///
/// Intensity rises linearly from 0.2 to 1. The volume follows loudness perception (roughly logarithmic):
/// 3 % → 10 % at a fifth of the ramp → 35 % at three fifths → 100 % at the end, interpolated in decibels.
/// After a snooze the ramp starts halfway (quarter 3) – the sleeper is already half awake.
public struct GentleWakePlan: Codable, Equatable, Sendable {
    /// Seconds from the first step to full strength (shorter after a snooze).
    public var rampSeconds: Double
    /// The swell, in time order (offsets 0 ..< rampSeconds).
    public var ramp: [GentleWakeStep]
    /// Full strength, repeated every `loop.interval` from `rampSeconds` on until stopped.
    public var loop: GentleWakeStep
    public var snoozeCount: Int

    /// Haptic types from the softest to the strongest.
    public static let hapticLadder = ["click", "directionUp", "start", "notification", "retry"]
    /// Seconds between taps per quarter of the ramp, and in the loop.
    public static let intervals: [Double] = [8, 5, 3, 2, 1.5]
    /// Volume keyframes over the ramp fraction (fraction, volume).
    public static let volumeKeyframes: [(Double, Double)] = [(0, 0.03), (0.2, 0.10), (0.6, 0.35), (1, 1)]
    /// Longer ramps are cut to this (s): the watch session lasts 30 minutes, and a full-strength alarm after
    /// more than 10 minutes of swelling helps nobody.
    public static let maxRampSeconds = 600

    public init(rampSeconds: Int, withSound: Bool = true, snoozeCount: Int = 0) {
        let full = Double(min(Self.maxRampSeconds, max(0, rampSeconds)))
        // After a snooze: start at the third quarter, so the remaining half of the ramp plays.
        let startFraction = snoozeCount > 0 ? 0.5 : 0
        let loopStart = full * (1 - startFraction)
        var steps: [GentleWakeStep] = []
        var t = full * startFraction
        while full > 0, t < full - 1e-9 {
            let fraction = t / full
            let quarter = min(3, Int(fraction * 4))
            let offset = t - full * startFraction
            let interval = min(Self.intervals[quarter], loopStart - offset)
            steps.append(GentleWakeStep(offset: offset, intensity: Self.intensity(fraction),
                                        haptic: Self.hapticLadder[quarter],
                                        volume: withSound ? Self.volume(fraction) : 0, interval: interval))
            t += Self.intervals[quarter]
        }
        self.rampSeconds = loopStart
        self.ramp = steps
        self.loop = GentleWakeStep(offset: loopStart, intensity: 1, haptic: Self.hapticLadder[4],
                                   volume: withSound ? 1 : 0, interval: Self.intervals[4])
        self.snoozeCount = snoozeCount
    }

    /// The plan with the user's ramp length.
    public init(settings: SerenaSettings, withSound: Bool = true, snoozeCount: Int = 0) {
        self.init(rampSeconds: settings.gentleRampSeconds, withSound: withSound, snoozeCount: snoozeCount)
    }

    /// Haptic strength at a fraction of the ramp: 0.2 → 1.
    public static func intensity(_ fraction: Double) -> Double {
        let f = min(1, max(0, fraction))
        return ((0.2 + 0.8 * f) * 1000).rounded() / 1000
    }

    /// Volume at a fraction of the ramp, interpolated in decibels between the keyframes.
    public static func volume(_ fraction: Double) -> Double {
        let f = min(1, max(0, fraction))
        let keys = volumeKeyframes
        for i in 1..<keys.count where f <= keys[i].0 {
            let (f0, v0) = keys[i - 1]
            let (f1, v1) = keys[i]
            let along = (f - f0) / (f1 - f0)
            let db = 20 * log10(v0) + along * (20 * log10(v1) - 20 * log10(v0))
            return (pow(10, db / 20) * 1000).rounded() / 1000
        }
        return 1
    }

    /// The step in effect `elapsed` seconds after the alarm started (the loop repeats forever).
    public func step(at elapsed: Double) -> GentleWakeStep {
        if elapsed >= rampSeconds || ramp.isEmpty {
            let interval = max(0.1, loop.interval)
            let repeats = max(0, ((elapsed - rampSeconds) / interval).rounded(.down))
            var step = loop
            step.offset = rampSeconds + (repeats.isFinite ? repeats : 0) * interval
            return step
        }
        return ramp.last { $0.offset <= elapsed } ?? ramp[0]
    }

    /// Every step up to `seconds` after the start – the ramp, then the loop repeating (at most a day of it).
    public func steps(through seconds: Double) -> [GentleWakeStep] {
        var result = ramp.filter { $0.offset <= seconds }
        let until = min(seconds, rampSeconds + 86_400)
        let interval = max(0.1, loop.interval)
        var repeats = 0.0
        while rampSeconds + repeats * interval <= until {
            var step = loop
            step.offset = rampSeconds + repeats * interval
            result.append(step)
            repeats += 1
        }
        return result
    }

    /// The plan for the next ring after a snooze.
    public func snoozed(settings: SerenaSettings, withSound: Bool = true) -> GentleWakePlan {
        GentleWakePlan(rampSeconds: settings.gentleRampSeconds, withSound: withSound,
                       snoozeCount: max(0, snoozeCount) + 1)
    }

    /// Lenient: a missing ramp is no ramp (full strength from the start), a missing loop the standard one.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ramp = c.wakeSoundField(.ramp, [GentleWakeStep]()).filter { $0.offset.isFinite }.sorted { $0.offset < $1.offset }
        rampSeconds = max(0, c.wakeSoundField(.rampSeconds, ramp.last.map { $0.offset + $0.interval } ?? 0))
        loop = c.wakeSoundField(.loop, GentleWakePlan(rampSeconds: 0).loop)
        snoozeCount = c.wakeSoundField(.snoozeCount, 0)
    }
}
