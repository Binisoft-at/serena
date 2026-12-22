import Foundation

/// A value from Apple Health with its time span (a heart-rate reading, an HRV sample, one night's wrist
/// temperature …). The app reads these on the device and hands them to Core as plain values.
public struct TimedValue: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var value: Double

    public init(start: Date, end: Date? = nil, value: Double) {
        self.start = start
        self.end = max(start, end ?? start)
        self.value = value
    }

    public var midpoint: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
}

/// The overnight signals Serena reads from Apple Health.
public enum VitalKind: String, Codable, CaseIterable, Sendable {
    /// bpm, readings while asleep.
    case heartRate
    /// SDNN in ms (Apple Watch writes a few per night on older models, more on newer ones).
    case hrv
    /// Breaths per minute (written by Apple Watch during sleep).
    case respiratoryRate
    /// Blood oxygen 0…1.
    case oxygen
    /// °C, one sample per night spanning the sleep (Series 8 and later with Sleep Focus).
    case wristTemperature
    /// Breathing disturbances per hour, one value per night (Apple's sleep apnea feature).
    case breathingDisturbances
    /// Apple's daily resting heart rate (estimated from the day's sedentary readings).
    case restingHeartRate
    /// Hourly average heart rate (statistics per hour) – gives the daytime reference for the dip.
    case heartRateHourly
}

/// Builds a night's `NightVitals` from raw readings.
///
/// Only readings taken while asleep count (Apple Watch also writes heart rate while you read in bed or
/// lie awake): the sleeping heart rate is the steadier signal for a morning score than Apple's resting
/// heart rate, which is estimated from daytime readings and may be replaced later in the day (Apple
/// HealthKit documentation; Plews et al. 2013 for the value of measuring at the same physiological
/// state every day). HRV is the median of the night's SDNN samples – medians resist the single noisy
/// reading a wrist sensor produces. Per-night values (wrist temperature, breathing disturbances) belong
/// to the night they overlap most.
public enum NightVitalsBuilder {
    /// A reading within this margin of an asleep segment still counts.
    public static let margin: TimeInterval = 60
    /// Per-night values must overlap the sleep window widened by this much.
    public static let nightValueSlack: TimeInterval = 3 * 3600

    /// Vitals for every night, by wake day. Nights without any reading are left out.
    public static func vitals(nights: [HealthNight], samples: [VitalKind: [TimedValue]],
                              clock: DayClock) -> [String: NightVitals] {
        var result: [String: NightVitals] = [:]
        let sorted = samples.mapValues { $0.sorted { $0.start < $1.start } }
        for night in nights {
            let vitals = vitals(for: night, sortedSamples: sorted, allNights: nights, clock: clock)
            if !vitals.isEmpty { result[night.wakeDay] = vitals }
        }
        return result
    }

    /// Vitals of one night.
    public static func vitals(for night: HealthNight, samples: [VitalKind: [TimedValue]], clock: DayClock) -> NightVitals {
        vitals(for: night, sortedSamples: samples.mapValues { $0.sorted { $0.start < $1.start } }, allNights: [night],
               clock: clock)
    }

    // MARK: Building

    private static func vitals(for night: HealthNight, sortedSamples: [VitalKind: [TimedValue]], allNights: [HealthNight],
                               clock: DayClock) -> NightVitals {
        let asleep = asleepIntervals(night)
        guard let first = asleep.first?.start, let last = asleep.last?.end else { return NightVitals() }
        let window = DateInterval(start: first.addingTimeInterval(-margin), end: last.addingTimeInterval(margin))

        func whileAsleep(_ kind: VitalKind) -> [Double] {
            guard let values = sortedSamples[kind], !values.isEmpty else { return [] }
            var result: [Double] = []
            var index = firstIndex(in: values, notBefore: window.start.addingTimeInterval(-86_400))
            while index < values.count {
                let sample = values[index]
                if sample.start > window.end { break }
                let mid = sample.midpoint
                if window.contains(mid), asleep.contains(where: { contains($0, mid) }), sample.value.isFinite {
                    result.append(sample.value)
                }
                index += 1
            }
            return result
        }

        var vitals = NightVitals()
        let heart = whileAsleep(.heartRate).filter { $0 > 20 && $0 < 250 }
        vitals.heartRate = mean(heart)
        vitals.heartRateMin = lowestSmoothed(heart)
        vitals.hrv = median(whileAsleep(.hrv).filter { $0 > 0 && $0 < 400 })
        vitals.respiratoryRate = mean(whileAsleep(.respiratoryRate).filter { $0 > 3 && $0 < 60 })
        let oxygen = whileAsleep(.oxygen).map { $0 > 1.5 ? $0 / 100 : $0 }.filter { $0 > 0.5 && $0 <= 1 }
        vitals.oxygen = mean(oxygen)
        vitals.oxygenMin = oxygen.min()
        vitals.wristTemperature = perNightValue(.wristTemperature, night: night, sleep: DateInterval(start: first, end: last),
                                                samples: sortedSamples, allNights: allNights)
        vitals.breathingDisturbances = perNightValue(.breathingDisturbances, night: night,
                                                     sleep: DateInterval(start: first, end: last),
                                                     samples: sortedSamples, allNights: allNights)
        vitals.restingHeartRate = sortedSamples[.restingHeartRate]?
            .last { clock.day($0.start) == night.wakeDay && $0.value > 20 && $0.value < 200 }?.value
        vitals.daytimeHeartRate = daytimeHeartRate(hourly: sortedSamples[.heartRateHourly] ?? [],
                                                   day: clock.day(night.wakeDay, adding: -1), clock: clock)
        return vitals
    }

    /// The day's typical heart rate: the median of the hourly averages between 10:00 and 20:00 (at least
    /// four hours) – the median keeps a workout hour from inflating it.
    public static func daytimeHeartRate(hourly: [TimedValue], day: String, clock: DayClock) -> Double? {
        guard let from = clock.date(day: day, minutes: 10 * 60), let to = clock.date(day: day, minutes: 20 * 60) else {
            return nil
        }
        let values = hourly.filter { $0.start >= from && $0.start < to && $0.value > 30 && $0.value < 220 }.map(\.value)
        guard values.count >= 4 else { return nil }
        return median(values)
    }

    /// The asleep segments of a night, touching ones joined.
    static func asleepIntervals(_ night: HealthNight) -> [DateInterval] {
        var result: [DateInterval] = []
        for segment in night.segments.sorted(by: { $0.start < $1.start }) where segment.stage.isAsleep && segment.end > segment.start {
            if let lastInterval = result.last, segment.start.timeIntervalSince(lastInterval.end) <= margin {
                result[result.count - 1] = DateInterval(start: lastInterval.start, end: max(lastInterval.end, segment.end))
            } else {
                result.append(DateInterval(start: segment.start, end: segment.end))
            }
        }
        return result
    }

    private static func contains(_ interval: DateInterval, _ date: Date) -> Bool {
        date >= interval.start.addingTimeInterval(-margin) && date <= interval.end.addingTimeInterval(margin)
    }

    /// A once-a-night value (temperature, breathing disturbances): the sample overlapping this night's sleep
    /// most – and overlapping it more than any other night's.
    private static func perNightValue(_ kind: VitalKind, night: HealthNight, sleep: DateInterval,
                                      samples: [VitalKind: [TimedValue]], allNights: [HealthNight]) -> Double? {
        guard let values = samples[kind], !values.isEmpty else { return nil }
        let widened = DateInterval(start: sleep.start.addingTimeInterval(-nightValueSlack),
                                   end: sleep.end.addingTimeInterval(nightValueSlack))
        var best: (value: Double, overlap: TimeInterval)?
        for sample in values where sample.value.isFinite {
            let span = DateInterval(start: sample.start, end: max(sample.end, sample.start.addingTimeInterval(1)))
            guard let overlap = span.intersection(with: widened)?.duration, overlap > 0 else { continue }
            if let current = best, current.overlap >= overlap { continue }
            best = (sample.value, overlap)
        }
        return best?.value
    }

    private static func firstIndex(in values: [TimedValue], notBefore date: Date) -> Int {
        var low = 0
        var high = values.count
        while low < high {
            let mid = (low + high) / 2
            if values[mid].start < date { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: Statistics

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// The lowest heart rate as the lowest mean of three readings in a row – one stray low reading isn't
    /// the night's lowest heart rate.
    static func lowestSmoothed(_ values: [Double]) -> Double? {
        guard values.count >= 3 else { return values.min() }
        var lowest = Double.infinity
        for index in 0...(values.count - 3) {
            lowest = min(lowest, (values[index] + values[index + 1] + values[index + 2]) / 3)
        }
        return lowest.isFinite ? lowest : nil
    }
}
