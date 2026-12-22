import Foundation

// Smart wake: within the window before the latest wake time, ring at a light moment instead of out of deep
// sleep. Waking from slow-wave sleep gives the strongest sleep inertia, from N1/N2 the least (Tassi & Muzet
// 2000, Sleep Med Rev); deep sleep is rare in the last third of the night, so the realistic win is catching a
// spontaneous arousal – movement or a heart-rate rise – shortly before the alarm. Apple writes no live sleep
// stages, so this engine works from wrist (or mattress) motion and, when it comes, heart rate.

/// When the alarm may ring: the smart window, the latest moment, and the night's start for the minimum sleep.
public struct SmartWakePlan: Codable, Equatable, Sendable {
    /// Start of the smart window (latest − window).
    public var windowStart: Date
    /// The wake time: the alarm rings here at the latest.
    public var latest: Date
    /// When the night began (asleep, else in bed); nil when unknown.
    public var sleepStart: Date?
    /// No smart wake before this much sleep (`SerenaSettings.smartMinimumSleepMinutes`).
    public var minimumSleepMinutes: Int

    public init(windowStart: Date, latest: Date, sleepStart: Date? = nil, minimumSleepMinutes: Int = 0) {
        self.windowStart = min(windowStart, latest)
        self.latest = latest
        self.sleepStart = sleepStart
        self.minimumSleepMinutes = minimumSleepMinutes
    }

    /// The plan for the morning of `plan.wakeDay`; nil when the alarm is off. `windowMinutes` overrides the
    /// plan's window (the watch caps it at `AlarmPlanner.maxWatchWindowMinutes`).
    public init?(plan: NightPlan, settings: SerenaSettings, sleepStart: Date?, clock: DayClock,
                 windowMinutes: Int? = nil) {
        guard plan.alarmOn, let latest = AlarmPlanner.wakeDate(day: plan.wakeDay, minutes: plan.wake, clock: clock)
        else { return nil }
        let window = max(0, windowMinutes ?? plan.smartWindow)
        self.init(windowStart: latest.addingTimeInterval(-Double(window) * 60), latest: latest,
                  sleepStart: sleepStart, minimumSleepMinutes: settings.smartMinimumSleepMinutes)
    }

    /// The plan of one ring of an alarm (from its smart start, or no window when it has none).
    public init(ring: AlarmRing, sleepStart: Date?, minimumSleepMinutes: Int) {
        self.init(windowStart: ring.smartFrom ?? ring.at, latest: ring.at, sleepStart: sleepStart,
                  minimumSleepMinutes: minimumSleepMinutes)
    }

    /// The first moment a smart trigger may ring: the window start, or later when the minimum sleep isn't
    /// reached by then.
    public var earliest: Date {
        guard let sleepStart else { return windowStart }
        return min(latest, max(windowStart, sleepStart.addingTimeInterval(Double(minimumSleepMinutes) * 60)))
    }

    /// Smart wake can happen at all (a window, and the minimum sleep reached before the latest moment).
    public var isSmart: Bool { earliest < latest }

    /// The minimum sleep moves or removes the window.
    public var isHeldBackByMinimumSleep: Bool { earliest > windowStart }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let latest = c.wakeSoundField(.latest, Date(timeIntervalSince1970: 0))
        self.init(windowStart: c.wakeSoundField(.windowStart, latest), latest: latest,
                  sleepStart: c.wakeSoundOptional(.sleepStart),
                  minimumSleepMinutes: c.wakeSoundField(.minimumSleepMinutes, 0))
    }
}

/// Why the alarm rang.
public enum SmartWakeReason: String, Codable, CaseIterable, Sendable {
    /// A movement burst out of stillness: an arousal or light sleep.
    case movement
    /// Heart rate up against the window's baseline for at least a minute: an arousal, REM or waking.
    case heartRate
    /// Sustained movement: already awake.
    case alreadyAwake
    /// The latest moment (the wake time) – no light moment found, or smart wake not possible.
    case latest

    public var title: String {
        switch self {
        case .movement: "Bewegung"
        case .heartRate: "Puls gestiegen"
        case .alreadyAwake: "Schon wach"
        case .latest: "Aufwachzeit"
        }
    }

    /// Rang before the wake time because of what the sensors said.
    public var isSmart: Bool { self != .latest }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SmartWakeReason(rawValue: raw) ?? .latest
    }
}

/// The moment the alarm rang and why.
public struct SmartWakeTrigger: Codable, Equatable, Sendable {
    public var reason: SmartWakeReason
    /// When the alarm rang.
    public var at: Date
    /// The evidence: the movement epoch's start, the start of the heart-rate rise, the start of the sustained
    /// movement; nil for the latest moment.
    public var evidenceAt: Date?
    public var windowStart: Date
    public var latest: Date
    /// Heart rate above the baseline (0.09 = +9 %) for `.heartRate`.
    public var heartRateRise: Double?
    /// Smart wake was possible this morning (false: no window, or the minimum sleep came too late).
    public var wasSmart: Bool
    public var heldBackByMinimumSleep: Bool

    public init(reason: SmartWakeReason, at: Date, evidenceAt: Date? = nil, windowStart: Date, latest: Date,
                heartRateRise: Double? = nil, wasSmart: Bool = true, heldBackByMinimumSleep: Bool = false) {
        self.reason = reason
        self.at = at
        self.evidenceAt = evidenceAt
        self.windowStart = windowStart
        self.latest = latest
        self.heartRateRise = heartRateRise
        self.wasSmart = wasSmart
        self.heldBackByMinimumSleep = heldBackByMinimumSleep
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let zero = Date(timeIntervalSince1970: 0)
        reason = c.wakeSoundField(.reason, .latest)
        latest = c.wakeSoundField(.latest, zero)
        at = c.wakeSoundField(.at, latest)
        evidenceAt = c.wakeSoundOptional(.evidenceAt)
        windowStart = c.wakeSoundField(.windowStart, latest)
        heartRateRise = c.wakeSoundOptional(.heartRateRise)
        wasSmart = c.wakeSoundField(.wasSmart, true)
        heldBackByMinimumSleep = c.wakeSoundField(.heldBackByMinimumSleep, false)
    }

    /// Minutes between ringing and the wake time on the clock (06:38:30 → 06:50 is 12; 0 at or after it) – the
    /// same minutes the texts show.
    public var minutesBeforeTarget: Int {
        let ring = (at.timeIntervalSince1970 / 60).rounded(.down)
        let target = (latest.timeIntervalSince1970 / 60).rounded(.down)
        let minutes = target - ring
        guard minutes.isFinite, minutes > 0 else { return 0 }
        return Int(min(minutes, 1_000_000))
    }

    /// "Bewegung um 06:38 – 12 min vor 06:50 geweckt"; at the wake time "Um 06:50 geweckt – im Weckfenster keine
    /// Bewegung bemerkt". Says what the watch noticed, never a sleep stage: movement and a rising pulse are more
    /// common in lighter sleep, but they don't prove it.
    public func text(clock: DayClock) -> String {
        func time(_ date: Date) -> String { ClockMinutes.text(clock.minutesAfterMidnight(date)) }
        let target = time(latest)
        let woken = minutesBeforeTarget > 0 ? "\(minutesBeforeTarget) min vor \(target) geweckt" : "kurz vor \(target) geweckt"
        switch reason {
        case .movement:
            return "Bewegung um \(time(evidenceAt ?? at)) – \(woken)"
        case .heartRate:
            let percent = Int(((heartRateRise ?? 0) * 100).rounded())
            return "Puls ab \(time(evidenceAt ?? at)) um \(percent) % gestiegen – \(woken)"
        case .alreadyAwake:
            return "Schon wach – seit \(time(evidenceAt ?? at)) in Bewegung, \(woken)"
        case .latest:
            if heldBackByMinimumSleep && !wasSmart { return "Um \(time(at)) geweckt – kurze Nacht, kein Smartes Wecken" }
            if !wasSmart { return "Wie geplant um \(time(at)) geweckt" }
            return "Um \(time(at)) geweckt – im Weckfenster keine Bewegung bemerkt"
        }
    }
}

/// What the engine says at a moment.
public enum SmartWakeDecision: Equatable, Sendable {
    case wait
    case wake(reason: SmartWakeReason, at: Date)

    public var isWake: Bool { if case .wake = self { true } else { false } }
}

/// How one epoch of the window looks to the engine (for a small chart and the night log).
public enum SmartWakeEpochState: String, Codable, Sendable {
    case still
    /// A movement above the personal threshold.
    case moving
    /// The Cole–Kripke-style window says wake.
    case awake

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SmartWakeEpochState(rawValue: raw) ?? .still
    }
}

public struct SmartWakeEpoch: Codable, Equatable, Sendable, Identifiable {
    public var start: Date
    public var count: Double
    /// Cole–Kripke-style weighted score (see `SmartWakeEngine`).
    public var score: Double
    public var state: SmartWakeEpochState

    public init(start: Date, count: Double, score: Double, state: SmartWakeEpochState) {
        self.start = start
        self.count = count
        self.score = score
        self.state = state
    }

    public var id: Date { start }
}

/// The night's smart wake, for the night log and the morning card.
public struct SmartWakeSummary: Codable, Equatable, Sendable {
    public var wakeDay: String?
    public var trigger: SmartWakeTrigger
    /// Epochs (30 s) the engine saw inside the window until it rang, and how many were movements.
    public var windowEpochs: Int
    public var movementEpochs: Int
    public var heartRateSamples: Int
    public var heartRateBaseline: Double?
    public var movementThreshold: Double

    public init(wakeDay: String?, trigger: SmartWakeTrigger, windowEpochs: Int, movementEpochs: Int,
                heartRateSamples: Int, heartRateBaseline: Double?, movementThreshold: Double) {
        self.wakeDay = wakeDay
        self.trigger = trigger
        self.windowEpochs = windowEpochs
        self.movementEpochs = movementEpochs
        self.heartRateSamples = heartRateSamples
        self.heartRateBaseline = heartRateBaseline
        self.movementThreshold = movementThreshold
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let zero = Date(timeIntervalSince1970: 0)
        wakeDay = c.wakeSoundOptional(.wakeDay)
        trigger = c.wakeSoundField(.trigger, SmartWakeTrigger(reason: .latest, at: zero, windowStart: zero, latest: zero))
        windowEpochs = c.wakeSoundField(.windowEpochs, 0)
        movementEpochs = c.wakeSoundField(.movementEpochs, 0)
        heartRateSamples = c.wakeSoundField(.heartRateSamples, 0)
        heartRateBaseline = c.wakeSoundOptional(.heartRateBaseline)
        movementThreshold = c.wakeSoundField(.movementThreshold, SmartWakeTuning.standard.minimumBurstCount)
    }

    public var wokeAt: Date { trigger.at }
    public var reason: SmartWakeReason { trigger.reason }
    public var minutesBeforeTarget: Int { trigger.minutesBeforeTarget }
    public func text(clock: DayClock) -> String { trigger.text(clock: clock) }
}

/// The engine's constants. Starting points to tune from TestFlight nights; counts are `ActivityCounter` counts
/// per 30-s epoch.
public struct SmartWakeTuning: Codable, Equatable, Sendable {
    /// Data older than this before the window start is ignored (pre-window context from `CMSensorRecorder`).
    public var lookbackMinutes: Double = 30
    /// The personal baseline: the first this many epochs of data (5 min).
    public var baselineEpochs: Int = 10
    /// Movement triggers need at least this much baseline (2 min of "settling"); only "already awake" fires before.
    public var minimumBaselineEpochs: Int = 4
    /// Burst threshold = median + k × 1.4826 × MAD of the baseline (a robust "k standard deviations").
    public var madFactor: Double = 3
    /// The threshold never goes below this – a twitch or sensor noise must not ring the alarm (≈ 0.08 g·s).
    public var minimumBurstCount: Double = 8
    /// Cole–Kripke-style score at or above which an epoch counts as wake (≈ 22 counts in every epoch).
    public var awakeScore: Double = 100
    /// "Already awake": at least `awakeEpochs` of the last `awakeSpanEpochs` epochs score wake (3 min).
    public var awakeSpanEpochs: Int = 6
    public var awakeEpochs: Int = 5
    /// Epochs covered less than this (gaps, watch off) don't trigger.
    public var minimumCoverage: Double = 0.5
    /// Heart rate at least this much above the baseline (+8 %) …
    public var heartRateRise: Double = 0.08
    /// … for at least this long (s) …
    public var heartRateRiseSeconds: Double = 60
    /// … with readings no further apart than this (s).
    public var heartRateMaxGapSeconds: Double = 90
    /// Heart-rate baseline: the median of the first this many seconds of readings, extended to at least this
    /// many readings when they come sparsely (without a workout session watchOS may deliver only a few an hour).
    public var heartRateBaselineSeconds: Double = 300
    public var minimumHeartRateBaselineSamples: Int = 3

    public init() {}

    public static let standard = SmartWakeTuning()

    /// Cole et al. 1992 (Sleep 15:461) weights for the four previous minutes – the causal half of the published
    /// window (the future minutes A+1, A+2 aren't known live). Oldest first.
    public static let coleKripkePastWeights: [Double] = [106, 54, 58, 76]
    /// Cole et al. 1992 weight of the current minute.
    public static let coleKripkeCurrentWeight: Double = 230

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SmartWakeTuning()
        lookbackMinutes = c.wakeSoundField(.lookbackMinutes, d.lookbackMinutes)
        baselineEpochs = c.wakeSoundField(.baselineEpochs, d.baselineEpochs)
        minimumBaselineEpochs = c.wakeSoundField(.minimumBaselineEpochs, d.minimumBaselineEpochs)
        madFactor = c.wakeSoundField(.madFactor, d.madFactor)
        minimumBurstCount = c.wakeSoundField(.minimumBurstCount, d.minimumBurstCount)
        awakeScore = c.wakeSoundField(.awakeScore, d.awakeScore)
        awakeSpanEpochs = c.wakeSoundField(.awakeSpanEpochs, d.awakeSpanEpochs)
        awakeEpochs = c.wakeSoundField(.awakeEpochs, d.awakeEpochs)
        minimumCoverage = c.wakeSoundField(.minimumCoverage, d.minimumCoverage)
        heartRateRise = c.wakeSoundField(.heartRateRise, d.heartRateRise)
        heartRateRiseSeconds = c.wakeSoundField(.heartRateRiseSeconds, d.heartRateRiseSeconds)
        heartRateMaxGapSeconds = c.wakeSoundField(.heartRateMaxGapSeconds, d.heartRateMaxGapSeconds)
        heartRateBaselineSeconds = c.wakeSoundField(.heartRateBaselineSeconds, d.heartRateBaselineSeconds)
        minimumHeartRateBaselineSamples = c.wakeSoundField(.minimumHeartRateBaselineSamples,
                                                           d.minimumHeartRateBaselineSamples)
    }
}

/// The smart-alarm decision engine. Deterministic: the same data gives the same decision on the watch, the
/// iPhone and in tests. Feed it epochs (`ActivityCounter`) and heart-rate readings as they come, and ask
/// `decide(at:)` every 30 s or whenever data arrives.
///
/// - **Classification** (Cole–Kripke-style, Cole et al. 1992): each 30-s epoch gets a weighted score over the
///   current minute and the four before it, S = (230·M₀ + 76·M₋₁ + 58·M₋₂ + 54·M₋₃ + 106·M₋₄) / 230, with M the
///   counts of a minute (the epoch and those of the 60 s up to it – two 30-s epochs). S ≥ `awakeScore` means
///   wake; below, sleep. Normalised by the current weight, so a single minute of movement scores its own
///   count. Only the causal half of the published window is used – the future isn't known live.
/// - **Light sleep** (`.movement`): an epoch whose count reaches the personal threshold (median + 3·1.4826·MAD
///   of the first 5 minutes of data, at least 8) while the minutes before it scored sleep – a burst out of
///   stillness: body movements cluster at arousals and light-sleep transitions (Wilde-Frenz & Schulz 1983).
///   The median/MAD threshold adapts to restless sleepers without being pulled up by one burst.
/// - **Heart rate** (`.heartRate`): ≥ 8 % above the median of the first 5 minutes of readings (at least 3
///   readings) for ≥ 1 minute;
///   arousals raise heart rate within a few beats (Sforza et al. 2000, Clin Neurophysiol). Optional – without a
///   workout session watchOS gives no guaranteed heart-rate cadence, so motion alone must work.
/// - **Already awake** (`.alreadyAwake`): 5 of the last 6 epochs score wake – there is nothing left to protect.
/// - **Gates**: nothing before the window start or before the minimum sleep (`SmartWakePlan.earliest`); only
///   evidence from after that moment counts. At the latest moment it always rings (`.latest`).
public struct SmartWakeEngine: Sendable {
    public let plan: SmartWakePlan
    public let tuning: SmartWakeTuning
    public private(set) var epochs: [ActivityEpoch] = []
    public private(set) var heartRates: [HeartRateReading] = []
    /// Set once the engine decided to wake; every later `decide` returns it.
    public private(set) var trigger: SmartWakeTrigger?

    private struct Candidate: Sendable {
        var completedAt: Date
        var reason: SmartWakeReason
        var evidenceAt: Date
        var rise: Double?
    }

    private var evaluatedEpochs = 0
    private var evaluatedHeartRates = 0
    private var movementCandidate: Candidate?
    private var heartCandidate: Candidate?
    private var runStart: Date?
    private var runLast: Date?
    private var runSum = 0.0
    private var runCount = 0

    public init(plan: SmartWakePlan, tuning: SmartWakeTuning = .standard) {
        self.plan = plan
        self.tuning = tuning
    }

    private var oldestAccepted: Date { plan.windowStart.addingTimeInterval(-tuning.lookbackMinutes * 60) }

    // MARK: Input

    /// Adds an epoch. Out-of-order epochs are sorted in while they haven't been evaluated yet; a repeated epoch
    /// (same start) replaces the earlier copy. Epochs older than the lookback or from the latest moment on are
    /// ignored, and so are broken ones (a count or length that isn't a finite number, a negative count).
    public mutating func add(_ epoch: ActivityEpoch) {
        guard epoch.start >= oldestAccepted, epoch.start < plan.latest, epoch.count.isFinite, epoch.count >= 0,
              epoch.seconds.isFinite, epoch.seconds > 0, !epoch.coverage.isNaN else { return }
        let index = epochs.firstIndex { $0.start >= epoch.start } ?? epochs.count
        guard index >= evaluatedEpochs else { return }
        if index < epochs.count, epochs[index].start == epoch.start {
            epochs[index] = epoch
        } else {
            epochs.insert(epoch, at: index)
        }
    }

    public mutating func add(_ epochs: [ActivityEpoch]) {
        for epoch in epochs { add(epoch) }
    }

    /// Adds a heart-rate reading (implausible values below 20 or above 250 bpm are ignored).
    public mutating func add(heartRate sample: HeartRateReading) {
        guard sample.time >= oldestAccepted, sample.time <= plan.latest, sample.bpm > 20, sample.bpm < 250 else { return }
        let index = heartRates.firstIndex { $0.time >= sample.time } ?? heartRates.count
        guard index >= evaluatedHeartRates else { return }
        if index < heartRates.count, heartRates[index].time == sample.time {
            heartRates[index] = sample
        } else {
            heartRates.insert(sample, at: index)
        }
    }

    public mutating func add(heartRates samples: [HeartRateReading]) {
        for sample in samples { add(heartRate: sample) }
    }

    // MARK: Decision

    /// Wait, or wake now. Latches: once it says wake, it keeps saying so.
    public mutating func decide(at now: Date) -> SmartWakeDecision {
        if let trigger { return .wake(reason: trigger.reason, at: trigger.at) }
        if now >= plan.latest {
            return fire(reason: .latest, at: now, evidence: nil, rise: nil)
        }
        evaluateEpochs(upTo: now)
        evaluateHeartRates(upTo: now)
        guard now >= plan.earliest else { return .wait }
        let candidates = [movementCandidate, heartCandidate].compactMap { $0 }
        guard let first = candidates.min(by: { $0.completedAt < $1.completedAt }) else { return .wait }
        return fire(reason: first.reason, at: now, evidence: first.evidenceAt, rise: first.rise)
    }

    private mutating func fire(reason: SmartWakeReason, at: Date, evidence: Date?, rise: Double?) -> SmartWakeDecision {
        let trigger = SmartWakeTrigger(reason: reason, at: at, evidenceAt: evidence, windowStart: plan.windowStart,
                                       latest: plan.latest, heartRateRise: rise, wasSmart: plan.isSmart,
                                       heldBackByMinimumSleep: plan.isHeldBackByMinimumSleep)
        self.trigger = trigger
        return .wake(reason: reason, at: at)
    }

    private mutating func evaluateEpochs(upTo now: Date) {
        while evaluatedEpochs < epochs.count, epochs[evaluatedEpochs].end <= now {
            let i = evaluatedEpochs
            evaluatedEpochs += 1
            guard movementCandidate == nil else { continue }
            let epoch = epochs[i]
            guard epoch.start >= plan.earliest, epoch.coverage >= tuning.minimumCoverage else { continue }
            if let since = awakeSince(at: i) {
                movementCandidate = Candidate(completedAt: epoch.end, reason: .alreadyAwake, evidenceAt: since)
            } else if i >= tuning.minimumBaselineEpochs, epoch.count >= threshold(before: i),
                      previousScore(at: i) < tuning.awakeScore {
                movementCandidate = Candidate(completedAt: epoch.end, reason: .movement, evidenceAt: epoch.start)
            }
        }
    }

    private mutating func evaluateHeartRates(upTo now: Date) {
        while evaluatedHeartRates < heartRates.count, heartRates[evaluatedHeartRates].time <= now {
            let index = evaluatedHeartRates
            let sample = heartRates[index]
            evaluatedHeartRates += 1
            guard heartCandidate == nil else { continue }
            // Only readings after the baseline's own count.
            guard let baseline = heartRateBaseline(), index >= baseline.readings,
                  sample.time >= plan.earliest, sample.bpm >= baseline.bpm * (1 + tuning.heartRateRise) else {
                runStart = nil
                continue
            }
            if runStart == nil || sample.time.timeIntervalSince(runLast ?? sample.time) > tuning.heartRateMaxGapSeconds {
                runStart = sample.time
                runSum = 0
                runCount = 0
            }
            runLast = sample.time
            runSum += sample.bpm
            runCount += 1
            if let start = runStart, sample.time.timeIntervalSince(start) >= tuning.heartRateRiseSeconds {
                // The rise of the run's mean over the baseline, to 0.1 %.
                let rise = ((runSum / Double(runCount) / baseline.bpm - 1) * 1000).rounded() / 1000
                heartCandidate = Candidate(completedAt: sample.time, reason: .heartRate, evidenceAt: start, rise: rise)
            }
        }
    }

    // MARK: Features

    /// The personal burst threshold for epoch `index`: from the baseline epochs before it (well-covered ones
    /// only – a gap reads as stillness and would pull the threshold down).
    func threshold(before index: Int) -> Double {
        let baseline = epochs.prefix(max(0, min(index, tuning.baselineEpochs)))
            .filter { $0.coverage >= tuning.minimumCoverage }.map(\.count)
        guard baseline.count >= tuning.minimumBaselineEpochs, let median = Self.median(baseline) else {
            return tuning.minimumBurstCount
        }
        let mad = Self.median(baseline.map { abs($0 - median) }) ?? 0
        return max(tuning.minimumBurstCount, median + tuning.madFactor * 1.4826 * mad)
    }

    /// The burst threshold as it stands now.
    public var movementThreshold: Double { threshold(before: epochs.count) }

    /// Median of the first `heartRateBaselineSeconds` of readings (more when fewer than
    /// `minimumHeartRateBaselineSamples` came in that time); nil until there are enough.
    public func baselineHeartRate() -> Double? { heartRateBaseline()?.bpm }

    /// The baseline and how many of the first readings form it.
    private func heartRateBaseline() -> (bpm: Double, readings: Int)? {
        guard let first = heartRates.first else { return nil }
        let end = first.time.addingTimeInterval(tuning.heartRateBaselineSeconds)
        let minimum = max(1, tuning.minimumHeartRateBaselineSamples)
        let inTime = heartRates.prefix { $0.time < end }.count
        let count = max(inTime, minimum)
        guard heartRates.count >= count, let bpm = Self.median(heartRates.prefix(count).map(\.bpm)) else { return nil }
        return (bpm, count)
    }

    /// Cole–Kripke-style causal score of epoch `index` (missing epochs count as still). Minute k holds the
    /// epochs starting 60·k … 60·k + 59 s before this one – two 30-s epochs, four 15-s ones.
    public func score(at index: Int) -> Double {
        guard epochs.indices.contains(index) else { return 0 }
        let epoch = epochs[index]
        var minutes = [Double](repeating: 0, count: 5)
        var j = index
        while j >= 0 {
            let minute = Int((epoch.start.timeIntervalSince(epochs[j].start) / 60 + 1e-6).rounded(.down))
            if minute >= minutes.count { break }
            if minute >= 0 { minutes[minute] += epochs[j].count }
            j -= 1
        }
        let past = SmartWakeTuning.coleKripkePastWeights
        let current = SmartWakeTuning.coleKripkeCurrentWeight
        let weighted = current * minutes[0] + past[3] * minutes[1] + past[2] * minutes[2] + past[1] * minutes[3]
            + past[0] * minutes[4]
        return weighted / current
    }

    /// The score of the epoch right before `index` (by time: 0 when that epoch is missing).
    private func previousScore(at index: Int) -> Double {
        guard index > 0 else { return 0 }
        let gap = epochs[index].start.timeIntervalSince(epochs[index - 1].start)
        return gap <= epochs[index].seconds + 1 ? score(at: index - 1) : 0
    }

    /// The start of sustained movement when the last `awakeSpanEpochs` epochs say "awake", else nil.
    private func awakeSince(at index: Int) -> Date? {
        let span = max(1, tuning.awakeSpanEpochs)
        guard index + 1 >= span else { return nil }
        let first = index - span + 1
        let seconds = epochs[index].seconds
        // The span must be contiguous: 3 minutes of data, not 6 scattered epochs.
        guard epochs[index].start.timeIntervalSince(epochs[first].start) <= Double(span - 1) * seconds + 1 else { return nil }
        let awake = (first...index).filter { score(at: $0) >= tuning.awakeScore }.count
        guard awake >= tuning.awakeEpochs else { return nil }
        // "Moving since": walk back while the epochs keep moving.
        var since = first
        while since > 0, epochs[since - 1].count >= tuning.minimumBurstCount,
              epochs[since].start.timeIntervalSince(epochs[since - 1].start) <= seconds + 1 {
            since -= 1
        }
        while since < index, epochs[since].count < tuning.minimumBurstCount { since += 1 }
        return epochs[since].start
    }

    // MARK: Output

    /// The window's epochs as the engine sees them now.
    public func timeline() -> [SmartWakeEpoch] {
        let threshold = movementThreshold
        return epochs.indices.filter { epochs[$0].start >= plan.windowStart }.map { i in
            let s = score(at: i)
            let state: SmartWakeEpochState = s >= tuning.awakeScore ? .awake : epochs[i].count >= threshold ? .moving : .still
            return SmartWakeEpoch(start: epochs[i].start, count: epochs[i].count, score: s, state: state)
        }
    }

    /// The night's record once the engine has decided; nil before.
    public func summary(wakeDay: String? = nil) -> SmartWakeSummary? {
        guard let trigger else { return nil }
        let threshold = movementThreshold
        let inWindow = epochs.filter { $0.start >= plan.windowStart && $0.end <= trigger.at }
        return SmartWakeSummary(
            wakeDay: wakeDay, trigger: trigger, windowEpochs: inWindow.count,
            movementEpochs: inWindow.filter { $0.count >= threshold }.count,
            heartRateSamples: heartRates.filter { $0.time >= plan.windowStart && $0.time <= trigger.at }.count,
            heartRateBaseline: baselineHeartRate(), movementThreshold: threshold)
    }

    /// Replays a recorded window (tests, the phone's night recording, diagnostics, a watch app relaunched
    /// mid-window): decisions at every epoch end and heart-rate reading, as the live engine would make them.
    public static func replay(plan: SmartWakePlan, epochs: [ActivityEpoch], heartRates: [HeartRateReading] = [],
                              tuning: SmartWakeTuning = .standard) -> SmartWakeTrigger {
        var engine = SmartWakeEngine(plan: plan, tuning: tuning)
        engine.add(epochs.sorted { $0.start < $1.start })
        engine.add(heartRates: heartRates.sorted { $0.time < $1.time })
        let moments = (engine.epochs.map(\.end) + engine.heartRates.map(\.time) + [plan.earliest])
            .filter { $0 < plan.latest }
        for moment in Set(moments).sorted() {
            if engine.decide(at: moment).isWake { break }
        }
        if engine.trigger == nil { _ = engine.decide(at: plan.latest) }
        return engine.trigger ?? SmartWakeTrigger(reason: .latest, at: plan.latest, windowStart: plan.windowStart,
                                                  latest: plan.latest, wasSmart: plan.isSmart,
                                                  heldBackByMinimumSleep: plan.isHeldBackByMinimumSleep)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
