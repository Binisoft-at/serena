import Foundation

/// Vital signs during a night (from Apple Health on this device; filled in by the app).
public struct NightVitals: Codable, Equatable, Sendable {
    /// Mean heart rate while asleep (bpm).
    public var heartRate: Double?
    /// Lowest heart rate while asleep (bpm).
    public var heartRateMin: Double?
    /// Resting heart rate of the wake-up day (bpm), Apple's daily value.
    public var restingHeartRate: Double?
    /// Mean HRV (SDNN, ms) of the samples taken during the night.
    public var hrv: Double?
    /// Breaths per minute while asleep.
    public var respiratoryRate: Double?
    /// Mean / lowest blood oxygen while asleep (0…1).
    public var oxygen: Double?
    public var oxygenMin: Double?
    /// Sleeping wrist temperature (°C, absolute as Health stores it); deviation is computed against the baseline.
    public var wristTemperature: Double?
    /// Breathing disturbances per hour (Apple's sleep apnea feature).
    public var breathingDisturbances: Double?
    /// Typical daytime heart rate of the day before (median of hourly averages, 10:00–20:00) – the
    /// reference for the overnight heart-rate dip.
    public var daytimeHeartRate: Double?

    public init(heartRate: Double? = nil, heartRateMin: Double? = nil, restingHeartRate: Double? = nil, hrv: Double? = nil,
                respiratoryRate: Double? = nil, oxygen: Double? = nil, oxygenMin: Double? = nil,
                wristTemperature: Double? = nil, breathingDisturbances: Double? = nil, daytimeHeartRate: Double? = nil) {
        self.heartRate = heartRate
        self.heartRateMin = heartRateMin
        self.restingHeartRate = restingHeartRate
        self.hrv = hrv
        self.respiratoryRate = respiratoryRate
        self.oxygen = oxygen
        self.oxygenMin = oxygenMin
        self.wristTemperature = wristTemperature
        self.breathingDisturbances = breathingDisturbances
        self.daytimeHeartRate = daytimeHeartRate
    }

    public var isEmpty: Bool { self == NightVitals() }

    /// How far the heart rate drops while asleep compared with the day (0.18 = 18 %). A healthy night
    /// dips roughly 10–25 %; a small dip goes with late meals, alcohol, late training or illness
    /// (nocturnal heart-rate dipping, e.g. Cuspidi et al. 2008 for the blood-pressure analogue).
    public var heartRateDip: Double? {
        guard let night = heartRate, let day = daytimeHeartRate, day > 0, night > 0 else { return nil }
        return 1 - night / day
    }
}

/// The standard per-night figures.
public struct NightMetrics: Codable, Equatable, Sendable {
    /// Lights out / in bed (in-bed data if any, else the first segment).
    public var inBedStart: Date
    public var inBedEnd: Date
    public var sleepOnset: Date
    public var finalWake: Date
    /// Total sleep time (minutes asleep).
    public var asleepMinutes: Double
    /// Time in bed (minutes).
    public var inBedMinutes: Double
    /// Asleep / in bed (0…1).
    public var efficiency: Double
    /// Minutes from in bed to asleep; nil when Serena can't tell (no in-bed data and the night starts asleep).
    public var latencyMinutes: Double?
    /// Wake after sleep onset (minutes awake between falling asleep and the final wake-up).
    public var wasoMinutes: Double
    /// Awakenings of at least `NightMetrics.awakeningMinutes`.
    public var awakenings: Int
    public var deepMinutes: Double
    public var remMinutes: Double
    public var coreMinutes: Double
    /// Asleep without a known stage.
    public var unstagedMinutes: Double
    /// Minutes from falling asleep to the first REM.
    public var remLatencyMinutes: Double?
    /// The longest stretch asleep without an awakening (minutes).
    public var longestBoutMinutes: Double
    public var hasStages: Bool
    /// Serena could see wake-ups in this night: the source wrote awake time or sleep stages, more than one
    /// asleep stretch, or left a gap between falling asleep and the final wake-up. False for one unbroken
    /// "asleep" block (what some apps write, and a diary night without awake minutes): then 0 awakenings
    /// and 0 min awake mean "not measured", not "slept through".
    public var interruptionsMeasured: Bool

    /// Awake stretches shorter than this aren't counted as awakenings (Apple and most trackers ignore brief arousals).
    public static let awakeningMinutes: Double = 2

    public var midpoint: Date { sleepOnset.addingTimeInterval(finalWake.timeIntervalSince(sleepOnset) / 2) }
    public var stagedMinutes: Double { deepMinutes + remMinutes + coreMinutes }

    public func share(of stage: SleepStage) -> Double? {
        guard hasStages, stagedMinutes > 0 else { return nil }
        switch stage {
        case .deep: return deepMinutes / stagedMinutes
        case .rem: return remMinutes / stagedMinutes
        case .core: return coreMinutes / stagedMinutes
        default: return nil
        }
    }

    public init?(segments: [StageSegment], inBedStart: Date? = nil, inBedEnd: Date? = nil) {
        let asleep = segments.filter { $0.stage.isAsleep }
        guard let onset = asleep.map(\.start).min(), let wake = asleep.map(\.end).max() else { return nil }
        let first = segments.map(\.start).min() ?? onset
        let last = segments.map(\.end).max() ?? wake
        let bedStart = min(inBedStart ?? first, first)
        let bedEnd = max(inBedEnd ?? last, last)
        self.inBedStart = bedStart
        self.inBedEnd = bedEnd
        sleepOnset = onset
        finalWake = wake
        asleepMinutes = asleep.map(\.minutes).reduce(0, +)
        inBedMinutes = max(asleepMinutes, bedEnd.timeIntervalSince(bedStart) / 60)
        efficiency = inBedMinutes > 0 ? min(1, asleepMinutes / inBedMinutes) : 0
        let knowsBedtime = inBedStart != nil || segments.first.map { !$0.stage.isAsleep } == true
        latencyMinutes = knowsBedtime ? max(0, onset.timeIntervalSince(bedStart) / 60) : nil

        // Awake inside the night: awake segments plus uncovered gaps between onset and the final wake-up.
        // Touching awake pieces form one awakening; brief ones (< awakeningMinutes) don't break a bout.
        var cursor = onset
        var awakeRun = 0.0
        var awakeTotal = 0.0
        var awakeningCount = 0
        var bout = 0.0
        var longest = 0.0
        for seg in segments.sorted(by: { $0.start < $1.start }) where seg.end > onset && seg.start < wake {
            let start = max(seg.start, onset)
            let end = min(seg.end, wake)
            if start > cursor { awakeRun += start.timeIntervalSince(cursor) / 60 }
            let minutes = max(0, end.timeIntervalSince(start) / 60)
            if seg.stage.isAsleep {
                if awakeRun > 0 {
                    awakeTotal += awakeRun
                    if awakeRun >= Self.awakeningMinutes {
                        awakeningCount += 1
                        bout = 0
                    }
                    awakeRun = 0
                }
                bout += minutes
                longest = max(longest, bout)
            } else {
                awakeRun += minutes
            }
            cursor = max(cursor, end)
        }
        wasoMinutes = awakeTotal
        awakenings = awakeningCount
        longestBoutMinutes = longest

        func total(_ stage: SleepStage) -> Double { segments.filter { $0.stage == stage }.map(\.minutes).reduce(0, +) }
        deepMinutes = total(.deep)
        remMinutes = total(.rem)
        coreMinutes = total(.core)
        unstagedMinutes = total(.asleep)
        hasStages = deepMinutes + remMinutes + coreMinutes > 0
        remLatencyMinutes = segments.first { $0.stage == .rem }.map { $0.start.timeIntervalSince(onset) / 60 }
        interruptionsMeasured = segments.contains { $0.stage == .awake || $0.stage.isStaged }
            || asleep.count > 1 || awakeTotal > 0
    }

    public init(night: HealthNight) {
        // A HealthNight always has asleep segments (NightBuilder drops nights without).
        self = NightMetrics(segments: night.segments, inBedStart: night.inBedStart, inBedEnd: night.inBedEnd)
            ?? NightMetrics(segments: [StageSegment(start: night.segments.first?.start ?? Date(),
                                                    end: night.segments.first?.end ?? Date(), stage: .asleep)])!
    }
}
