import Foundation

// Actigraphy activity counts from raw accelerometer samples (Apple Watch on the wrist, or an iPhone on the
// mattress). Counts per 30-s epoch are the input of the smart wake (`SmartWakeEngine`) and of Serena's own
// night timeline. The sensor input types of the smart wake (acceleration, heart rate) live here too.

/// One accelerometer reading in g (1 g = 9.81 m/s²), as Core Motion delivers it (`CMAccelerometerData`,
/// `CMSensorRecorder`): about 10–50 Hz, timestamps converted to `Date` by the app.
public struct AccelerationSample: Codable, Equatable, Sendable {
    public var time: Date
    public var x: Double
    public var y: Double
    public var z: Double

    public init(time: Date, x: Double, y: Double, z: Double) {
        self.time = time
        self.x = x
        self.y = y
        self.z = z
    }

    /// |a| in g – about 1 at rest (gravity).
    public var magnitude: Double { (x * x + y * y + z * z).squareRoot() }
}

/// One heart-rate reading (HealthKit, while the smart alarm session runs; no fixed cadence without a workout).
public struct HeartRateReading: Codable, Equatable, Hashable, Sendable {
    public var time: Date
    public var bpm: Double

    public init(time: Date, bpm: Double) {
        self.time = time
        self.bpm = bpm
    }
}

/// The movement in one epoch (30 s by default).
public struct ActivityEpoch: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Start on the absolute epoch grid (multiples of the epoch length since 1970 – the same on every device).
    public var start: Date
    /// Epoch length in seconds.
    public var seconds: Double
    /// Activity count (see `ActivityCounter`): 0 for a still wrist.
    public var count: Double
    /// Samples that fell into the epoch.
    public var samples: Int
    /// Share of the epoch covered by samples (0…1); low coverage means a gap (watch off, delivery delayed).
    public var coverage: Double

    public init(start: Date, count: Double, seconds: Double = 30, samples: Int = 0, coverage: Double = 1) {
        self.start = start
        self.count = count
        self.seconds = seconds
        self.samples = samples
        self.coverage = coverage
    }

    public var end: Date { start.addingTimeInterval(seconds) }
    /// The start (unique per epoch on the grid).
    public var id: Date { start }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.wakeSoundField(.start, Date(timeIntervalSince1970: 0))
        seconds = c.wakeSoundField(.seconds, 30)
        count = c.wakeSoundField(.count, 0)
        samples = c.wakeSoundField(.samples, 0)
        coverage = c.wakeSoundField(.coverage, 1)
    }
}

/// The constants of the count definition. Change them only together with the thresholds that use counts
/// (`SmartWakeTuning`): counts of different definitions aren't comparable.
public struct ActivityCountSettings: Codable, Equatable, Sendable {
    /// Epoch length (s). 30 s is the classic actigraphy epoch that the Cole–Kripke weights are applied to.
    public var epochSeconds: Double
    /// Time constant (s) of the high-pass that removes gravity and slow drift per axis: a cut-off of about
    /// 1/(2π·τ) ≈ 0.16 Hz keeps the 0.3–3 Hz band in which the wrist of a person in bed moves.
    public var highPassSeconds: Double
    /// Dynamic acceleration below this (g) counts as zero – sensor noise and the pulse/breathing tremor of a
    /// resting arm (an Apple Watch reads about 0.002–0.005 g of noise at rest).
    public var deadBand: Double
    /// Counts per g·s of movement above the dead-band.
    public var countsPerGSecond: Double
    /// A pause between samples longer than this (s) restarts the filter instead of integrating across the gap.
    public var maxGapSeconds: Double

    public init(epochSeconds: Double = 30, highPassSeconds: Double = 1, deadBand: Double = 0.01,
                countsPerGSecond: Double = 100, maxGapSeconds: Double = 1) {
        self.epochSeconds = epochSeconds
        self.highPassSeconds = highPassSeconds
        self.deadBand = deadBand
        self.countsPerGSecond = countsPerGSecond
        self.maxGapSeconds = maxGapSeconds
    }

    public static let standard = ActivityCountSettings()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ActivityCountSettings.standard
        epochSeconds = max(1, c.wakeSoundField(.epochSeconds, d.epochSeconds))
        highPassSeconds = c.wakeSoundField(.highPassSeconds, d.highPassSeconds)
        deadBand = c.wakeSoundField(.deadBand, d.deadBand)
        countsPerGSecond = c.wakeSoundField(.countsPerGSecond, d.countsPerGSecond)
        maxGapSeconds = c.wakeSoundField(.maxGapSeconds, d.maxGapSeconds)
    }
}

/// Turns raw accelerometer samples into activity counts per epoch – streaming: feed samples in chunks as they
/// arrive, get each epoch back once it is complete. Deterministic, so the watch, the iPhone and tests agree.
///
/// The method is a simplified relative of the open ActiGraph counts (Neishabouri et al. 2022, Sci Rep) and the
/// Actiwatch-style counts of te Lindert & Van Someren 2013 (Sleep) that Walch et al. 2019 used on Apple Watch
/// data – cheap enough for a 30-minute watch session without a band-pass filter bank:
///
/// 1. **Remove gravity per axis** with a first-order high-pass (exponential running mean, τ = 1 s, subtracted).
///    Doing it per axis rather than on |a| like ENMO (max(0, |a| − 1 g), van Hees et al. 2013) keeps slow wrist
///    rotations – turning over in bed – which barely change |a| but move gravity between the axes; ENMO reads
///    them as zero.
/// 2. **Magnitude** of the remaining dynamic acceleration, √(hx² + hy² + hz²) – orientation-free, so it doesn't
///    matter which wrist or which way the watch is worn.
/// 3. **Dead-band**: values below 0.01 g are set to 0, so a still wrist reads 0 (ActiGraph does the same with
///    its threshold of 4 raw units).
/// 4. **Integrate** |dynamic| over time (each sample weighs its interval, so 10, 25 and 50 Hz give the same
///    count) and scale: 1 count = 0.01 g·s.
///
/// Rough scale: still sleep 0–2 per 30 s, a twitch 2–6, turning over 20–150, fidgeting awake in bed 60–150,
/// walking several hundred. The same order of magnitude as Actiwatch counts, so Oakley-style scoring
/// (Oakley 1997: weighted counts around the epoch against a threshold of 20/40/80) carries over in spirit –
/// but the counts aren't interchangeable with any device's, and the thresholds on them are Serena's own.
public struct ActivityCounter: Sendable {
    public let settings: ActivityCountSettings

    private var lastTime: Date?
    private var baseline: (x: Double, y: Double, z: Double)?
    private var epochIndex: Int64?
    private var sum = 0.0
    private var sampleCount = 0
    private var covered = 0.0

    public init(settings: ActivityCountSettings = .standard) {
        self.settings = settings
    }

    /// Adds samples (in time order; older or duplicate timestamps are ignored, and so are samples with a value
    /// that isn't a finite number – a glitch must not poison the filter) and returns the epochs completed by
    /// them. Epochs without any sample are not returned – a gap stays a gap.
    public mutating func add(_ samples: [AccelerationSample]) -> [ActivityEpoch] {
        var done: [ActivityEpoch] = []
        for sample in samples {
            if let epoch = add(sample) { done.append(epoch) }
        }
        return done
    }

    /// Adds one sample; returns the previous epoch when this sample starts a new one.
    public mutating func add(_ sample: AccelerationSample) -> ActivityEpoch? {
        let seconds = sample.time.timeIntervalSince1970
        guard sample.x.isFinite, sample.y.isFinite, sample.z.isFinite, seconds.isFinite,
              abs(seconds) < Self.maxSeconds else { return nil }
        if let lastTime, sample.time <= lastTime { return nil }
        let epochSeconds = max(1, settings.epochSeconds)
        let index = Int64((seconds / epochSeconds).rounded(.down))
        var finished: ActivityEpoch?
        if let current = epochIndex, index != current {
            finished = makeEpoch(current)
            sum = 0
            sampleCount = 0
            covered = 0
        }
        epochIndex = index

        let dt = lastTime.map { sample.time.timeIntervalSince($0) } ?? 0
        if let b = baseline, dt > 0, dt <= settings.maxGapSeconds {
            // High-pass: the sample minus the running mean before it, then update the mean.
            let hx = sample.x - b.x, hy = sample.y - b.y, hz = sample.z - b.z
            let dynamic = (hx * hx + hy * hy + hz * hz).squareRoot()
            if dynamic >= settings.deadBand { sum += dynamic * dt }
            covered += dt
            let alpha = 1 - exp(-dt / max(settings.highPassSeconds, 1e-3))
            baseline = (b.x + alpha * hx, b.y + alpha * hy, b.z + alpha * hz)
        } else {
            // First sample or after a gap: start the running mean here (no movement can be measured yet).
            baseline = (sample.x, sample.y, sample.z)
        }
        sampleCount += 1
        lastTime = sample.time
        return finished
    }

    /// The epoch in progress so far (partial), e.g. when the session ends or to show the latest movement. The
    /// counter keeps it: samples of the same epoch added later extend it, and the complete epoch (same `start`)
    /// comes back from `add` once the next epoch begins – it replaces the partial one in `SmartWakeEngine`.
    public func flush() -> ActivityEpoch? {
        guard let current = epochIndex, sampleCount > 0 else { return nil }
        return makeEpoch(current)
    }

    /// All epochs of a recording in one go (the last, possibly partial epoch included).
    public static func epochs(_ samples: [AccelerationSample],
                              settings: ActivityCountSettings = .standard) -> [ActivityEpoch] {
        var counter = ActivityCounter(settings: settings)
        // NaN times would scramble the sort (and are ignored anyway).
        let usable = samples.filter { $0.time.timeIntervalSince1970.isFinite }
        var result = counter.add(usable.sorted { $0.time < $1.time })
        if let last = counter.flush() { result.append(last) }
        return result
    }

    /// Timestamps beyond this (s from 1970, about ±31 700 years) are ignored – they don't fit the epoch grid.
    private static let maxSeconds = 1e12

    private func makeEpoch(_ index: Int64) -> ActivityEpoch {
        let seconds = max(1, settings.epochSeconds)
        return ActivityEpoch(start: Date(timeIntervalSince1970: Double(index) * seconds),
                             count: (sum * settings.countsPerGSecond * 100).rounded() / 100,
                             seconds: seconds, samples: sampleCount, coverage: min(1, covered / seconds))
    }
}

extension KeyedDecodingContainer {
    /// Lenient decoding for the wake and night-sound records: a missing, null or unreadable field keeps
    /// `fallback`, so older and newer builds read each other's data.
    func wakeSoundField<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }

    /// The optional variant: nil when missing or unreadable.
    func wakeSoundOptional<T: Decodable>(_ key: Key, _ type: T.Type = T.self) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}
