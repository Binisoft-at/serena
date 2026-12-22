import Foundation

/// Realistic, made-up sleep for demo launches (App Store screenshots), the tour and previews. The
/// numbers come from a fixed seed, so every run – and every screenshot – shows the same nights.
/// Nothing here is anyone's real data.
public enum DemoSleep {
    public static let watch = SleepSource(id: "demo.watch", name: "Apple Watch", kind: .appleWatch)

    /// Health records (stages, vitals, chart readings, training) for `nights` nights ending on `day`.
    public static func records(endingOn day: String, nights: Int = 45, clock: DayClock) -> [HealthDayRecord] {
        (0..<nights).map { index in
            let wakeDay = clock.day(day, adding: index - nights + 1)
            return record(wakeDay: wakeDay, index: index, isLast: index == nights - 1, clock: clock)
        }
    }

    /// Diary nights for the last `nights` nights: "Going to bed" taps a few minutes before falling asleep,
    /// "I'm up" taps, morning ratings and tags.
    public static func logs(endingOn day: String, nights: Int = 28, clock: DayClock) -> [NightLog] {
        let total = 45
        return (0..<nights).compactMap { offset in
            let index = total - nights + offset
            let wakeDay = clock.day(day, adding: index - total + 1)
            let plan = shape(index: index, isLast: index == total - 1, wakeDay: wakeDay, clock: clock)
            var random = Seeded(index &* 7919 &+ 17)
            let inBed = plan.onset.addingTimeInterval(-plan.latency * 60)
            let outOfBed = plan.wake.addingTimeInterval(Double(5 + random.int(10)) * 60)
            var tags: [String] = plan.tags
            if random.chance(0.3) { tags.append("reading") }
            let quality = max(1, min(5, Int((plan.asleepHours - 4.2).rounded()) - (tags.contains("alcohol") ? 1 : 0)))
            return NightLog(wakeDay: wakeDay, inBedAt: inBed, wokeAt: plan.wake, outOfBedAt: outOfBed,
                            quality: quality, energy: max(1, min(5, quality + random.int(3) - 1)), tags: tags,
                            note: "", origin: index == total - 1 ? .alarm : .tapped, modifiedAt: outOfBed)
        }
    }

    // MARK: Building one night

    struct Shape {
        var onset: Date
        var wake: Date
        var latency: Double
        var asleepHours: Double
        var tags: [String]
        var exercise: Double
    }

    static func shape(index: Int, isLast: Bool, wakeDay: String, clock: DayClock) -> Shape {
        var random = Seeded(index &* 104_729 &+ 31)
        let weekend = clock.isWeekend(wakeDay)
        var tags: [String] = []
        if random.chance(0.16) { tags.append("alcohol") }
        if random.chance(0.12) { tags.append("late_workout") }
        if random.chance(0.12) { tags.append("caffeine_late") }
        if random.chance(0.18) { tags.append("meditated") }
        if random.chance(0.1) { tags.append("stress") }
        var bedtime = 23 * 60 - 5 + (weekend ? 40 : 0) + random.int(50) - 25
        var hours = 7.0 + random.double() * 1.3 - 0.45 - (tags.contains("alcohol") ? 0.4 : 0) + (weekend ? 0.3 : 0)
        if !weekend && random.chance(0.2) {
            // A short night now and then (early start, late evening).
            hours = 5.4 + random.double() * 0.8
            bedtime += 50
        }
        if isLast {
            tags = ["meditated"]
            bedtime = 22 * 60 + 54
            hours = 7.95
        }
        let latency = isLast ? 9 : 6 + random.double() * 16 + (tags.contains("caffeine_late") ? 14 : 0)
        let evening = clock.day(wakeDay, adding: -1)
        let lightsOut = bedtime >= 24 * 60
            ? clock.date(day: wakeDay, minutes: bedtime - 24 * 60)!
            : clock.date(day: evening, minutes: bedtime)!
        let onset = lightsOut.addingTimeInterval(latency * 60)
        let exercise = tags.contains("late_workout") ? 60 : Double(random.int(70))
        return Shape(onset: onset, wake: onset.addingTimeInterval(hours * 3600 + 14 * 60), latency: latency,
                     asleepHours: hours, tags: tags, exercise: exercise)
    }

    static func record(wakeDay: String, index: Int, isLast: Bool, clock: DayClock) -> HealthDayRecord {
        let plan = shape(index: index, isLast: isLast, wakeDay: wakeDay, clock: clock)
        var random = Seeded(index &* 15_485_863 &+ 7)
        let alcohol = plan.tags.contains("alcohol")

        // Sleep cycles of about 90 minutes: deep early, REM late, short awakenings between some cycles.
        var segments: [StageSegment] = []
        var cursor = plan.onset
        var cycle = 0
        func add(_ stage: SleepStage, _ minutes: Double) {
            let end = min(plan.wake, cursor.addingTimeInterval(max(1, minutes) * 60))
            guard end > cursor else { return }
            segments.append(StageSegment(start: cursor, end: end, stage: stage))
            cursor = end
        }
        while cursor < plan.wake.addingTimeInterval(-5 * 60) {
            let early = cycle < 2
            add(.core, 14 + random.double() * 14)
            add(.deep, early ? (alcohol ? 18 : 30) + random.double() * 16 : 4 + random.double() * 10)
            add(.core, 10 + random.double() * 12)
            add(.rem, (early ? 9 : 22) + random.double() * (alcohol && early ? 2 : 14) + Double(cycle) * 2)
            if random.chance(alcohol ? 0.75 : 0.35) {
                add(.awake, 1.5 + random.double() * (isLast ? 2 : alcohol ? 14 : 6))
            }
            cycle += 1
        }
        if cursor < plan.wake { add(.core, plan.wake.timeIntervalSince(cursor) / 60) }
        let night = HealthNight(wakeDay: wakeDay, source: watch, segments: segments)

        // Vitals.
        let sleepingHR = 53.5 + random.double() * 4 + (alcohol ? 4 : 0) - (isLast ? 1.5 : 0)
        let dayHR = 69 + random.double() * 5
        let hrv = 44 + random.double() * 12 - (alcohol ? 11 : 0) + (isLast ? 6 : 0)
        let rr = 14.6 + random.double() * 0.9
        let vitals = NightVitals(heartRate: sleepingHR, heartRateMin: sleepingHR - 5, restingHeartRate: sleepingHR + 3,
                                 hrv: hrv, respiratoryRate: rr, oxygen: 0.955 + random.double() * 0.025,
                                 oxygenMin: 0.91 + random.double() * 0.03,
                                 wristTemperature: (random.double() - 0.5) * 0.5 + (alcohol ? 0.3 : 0),
                                 breathingDisturbances: 2 + random.double() * 3, daytimeHeartRate: dayHR)

        // Chart readings: heart rate settles over the first half, rises toward morning.
        let span = plan.wake.timeIntervalSince(plan.onset)
        var heart: [TimedValue] = []
        var t: TimeInterval = 0
        while t <= span {
            let progress = t / span
            let curve = 7 * pow(1 - min(1, progress * 1.6), 2) + 4 * max(0, progress - 0.75)
            let jitter = (random.double() - 0.5) * 5
            heart.append(TimedValue(start: plan.onset.addingTimeInterval(t), value: sleepingHR - 3 + curve + jitter))
            t += 300
        }
        var variability: [TimedValue] = []
        t = 900
        while t <= span {
            variability.append(TimedValue(start: plan.onset.addingTimeInterval(t), value: hrv + (random.double() - 0.5) * 18))
            t += 1800
        }
        var breathing: [TimedValue] = []
        t = 600
        while t <= span {
            breathing.append(TimedValue(start: plan.onset.addingTimeInterval(t), value: rr + (random.double() - 0.5) * 1.4))
            t += 900
        }
        var oxygen: [TimedValue] = []
        t = 1200
        while t <= span {
            oxygen.append(TimedValue(start: plan.onset.addingTimeInterval(t), value: 0.94 + random.double() * 0.05))
            t += 2400
        }
        let series = NightSeries(heartRate: heart, hrv: variability, respiratoryRate: breathing, oxygen: oxygen)
        let evening = clock.day(wakeDay, adding: -1)
        let strain = DayStrain(day: evening, exerciseMinutes: plan.exercise, activeEnergy: 300 + plan.exercise * 8)
        var naps: [Nap] = []
        if index % 9 == 4, let start = clock.date(day: evening, minutes: 14 * 60 + 20) {
            naps.append(Nap(day: evening, start: start, end: start.addingTimeInterval(26 * 60), asleepMinutes: 22,
                            source: watch.name))
        }
        let lateCaffeine = plan.tags.contains("caffeine_late")
        let factors = DayFactors(
            day: evening,
            caffeineMg: lateCaffeine ? 190 : 95,
            lastCaffeineAt: clock.date(day: evening, minutes: lateCaffeine ? 16 * 60 + 40 : 9 * 60 + 15),
            alcoholDrinks: alcohol ? 2 : 0,
            exerciseMinutes: plan.exercise,
            activeEnergyKcal: 300 + plan.exercise * 8,
            lastWorkoutEnd: plan.exercise > 0 ? clock.date(day: evening, minutes: plan.tags.contains("late_workout") ? 20 * 60 + 30 : 18 * 60) : nil,
            steps: Double(5200 + random.int(8000)),
            daylightMinutes: Double(15 + random.int(100)),
            mindfulMinutes: plan.tags.contains("meditated") ? 10 : 0,
            napMinutes: naps.isEmpty ? 0 : 22)
        return HealthDayRecord(wakeDay: wakeDay, night: night, naps: naps, vitals: vitals, strain: strain, series: series,
                               exerciseMinutes: plan.exercise, factors: factors, updatedAt: plan.wake)
    }
}

/// A tiny deterministic random generator (SplitMix64) – the same numbers on every platform.
struct Seeded {
    private var state: UInt64

    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< 1.
    mutating func double() -> Double { Double(next() >> 11) / Double(1 << 53) }

    /// 0 ..< upper.
    mutating func int(_ upper: Int) -> Int { upper <= 0 ? 0 : Int(next() % UInt64(upper)) }

    mutating func chance(_ probability: Double) -> Bool { double() < probability }
}
