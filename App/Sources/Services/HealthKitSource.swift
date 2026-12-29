import Foundation
import HealthKit
import UIKit
import BinisoftKit
import SerenaCore

/// Reads Apple Health on this iPhone – read-only, nothing is written in 1.0: sleep from every source,
/// the overnight vitals (heart rate, HRV, breathing, oxygen, breathing disturbances, resting heart rate),
/// the hourly heart rate of the day before (for the dip) and the day's context (training, steps, daylight,
/// mindful minutes, caffeine, alcohol, workouts). Wrist temperature is not read (owner's decision, Dec.
/// 2026); older cached records keep theirs. Everything becomes plain SerenaCore values, one
/// `HealthDayRecord` per wake day, and stays on the device.
///
/// Errors: sleep is the backbone of a record, so a failed sleep read throws (AnalysisStore keeps its
/// cache). A locked iPhone (`errorDatabaseInaccessible`) throws from any read. Any other failure of an
/// optional type (no access, no such data on this device) counts as "no data" and is logged.
@MainActor
final class HealthKitSource: HealthSource {
    private let store = HKHealthStore()
    private var onChange: (@MainActor () -> Void)?
    private var isObserving = false
    private var pendingChange: Task<Void, Never>?
    /// Held from a background delivery's first callback until `onChange` has run: the second of quiet in
    /// `healthChanged` would otherwise let iOS suspend a HealthKit background launch before AnalysisStore
    /// takes its own task for the read (it does so inside `onChange`).
    private var observerTask: UIBackgroundTaskIdentifier = .invalid

    init() {}

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func needsAuthorizationRequest() async -> Bool {
        guard isAvailable else { return false }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: HealthKitTypes.readTypes) { status, error in
                if let error {
                    AppLog.notice("Health request status unknown: \(error.localizedDescription)", category: "health")
                }
                continuation.resume(returning: status == .shouldRequest)
            }
        }
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            // Read only: Serena writes nothing to Health in 1.0.
            try await store.requestAuthorization(toShare: [], read: HealthKitTypes.readTypes)
            return true
        } catch {
            AppLog.error("Health access request failed: \(error.localizedDescription)", category: "health")
            return false
        }
    }

    // MARK: Reading

    func records(from: String, to: String, clock: DayClock) async throws -> [HealthDayRecord] {
        guard isAvailable else { throw HealthKitReadError.unavailable }
        // Sleep: from noon of the day before the first wake day (its naps and evening) to 18:00 of the last
        // (today's naps). Day context: the calendar days before each wake day (factors of D act on D+1).
        guard from <= to,
              let sleepStart = clock.date(day: from, minutes: -(24 - DayClock.nightEndHour) * 60),
              let sleepEnd = clock.date(day: to, minutes: DayClock.nightStartHour * 60),
              let dayStart = clock.startOfDay(DayFactors.factorDay(forWakeDay: from, clock: clock)),
              let dayEnd = clock.startOfDay(to)
        else { throw HealthKitReadError.badRange(from: from, to: to) }

        // 1. Sleep from every source → nights (one per wake day), naps and nights with only time in bed.
        //    Each source is classified from its bundle id, name and device (`SleepSource.health`).
        let sleepSamples = try await categorySamples(.sleepAnalysis, from: sleepStart, to: sleepEnd)
        var sources: [String: SleepSource] = [:]
        var sleep: [SleepSample] = []
        // Kind and device type per source, for the log (no names: an Apple device's carries its owner's).
        var classified = Set<String>()
        sleep.reserveCapacity(sleepSamples.count)
        for sample in sleepSamples {
            guard let stage = HealthKitTypes.stage(sample.value) else { continue }
            let source = HealthKitTypes.sleepSource(sample.sourceRevision)
            sources[source.id] = source
            classified.insert("\(source.kind.rawValue) (\(sample.sourceRevision.productType ?? "?"))")
            sleep.append(SleepSample(start: sample.startDate, end: sample.endDate, stage: stage, source: source.id))
        }
        if !classified.isEmpty {
            AppLog.debug("Health sleep sources: " + classified.sorted().joined(separator: ", "), category: "health")
        }
        let settings = SettingsStore.shared.value
        let built = NightBuilder.build(sleep, sources: Array(sources.values), priority: settings.sourcePriority,
                                       ignored: Set(settings.ignoredSources), clock: clock)
        let nights = built.nights.filter { $0.wakeDay >= from && $0.wakeDay <= to }
        // Days without a night where a source (e.g. an app that only logs going to bed) wrote only "in bed":
        // kept as such – never scored, never copied into the diary.
        let inBedOnlyByDay = Dictionary(built.inBedOnly.filter { $0.wakeDay >= from && $0.wakeDay <= to }
                                            .map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })

        // 2. Overnight vitals – only around the nights (heart rate is dense: one query per night).
        var heart: [TimedValue] = []
        var hrv: [TimedValue] = []
        var breathing: [TimedValue] = []
        var oxygen: [TimedValue] = []
        var vitals: [String: NightVitals] = [:]
        if !nights.isEmpty {
            for night in nights {
                guard let window = HealthKitTypes.sleepSpan(night) else { continue }
                heart += try await values(.heartRate, unit: HealthKitTypes.perMinute,
                                          from: window.start.addingTimeInterval(-HealthKitTypes.margin),
                                          to: window.end.addingTimeInterval(HealthKitTypes.margin))
            }
            hrv = try await values(.heartRateVariabilitySDNN, unit: HealthKitTypes.milliseconds, from: sleepStart, to: sleepEnd)
            breathing = try await values(.respiratoryRate, unit: HealthKitTypes.perMinute, from: sleepStart, to: sleepEnd)
            oxygen = try await values(.oxygenSaturation, unit: HKUnit.percent(), from: sleepStart, to: sleepEnd)
            let disturbances = try await values(.appleSleepingBreathingDisturbances, unit: HKUnit.count(),
                                                from: sleepStart, to: sleepEnd)
            let resting = try await values(.restingHeartRate, unit: HealthKitTypes.perMinute, from: sleepStart, to: sleepEnd)
            let hourly = try await hourlyHeartRate(from: dayStart, to: dayEnd)
            let samples: [VitalKind: [TimedValue]] = [
                .heartRate: heart,
                .hrv: hrv,
                .respiratoryRate: breathing,
                .oxygen: oxygen,
                .breathingDisturbances: disturbances,
                .restingHeartRate: resting,
                .heartRateHourly: hourly,
            ]
            vitals = NightVitalsBuilder.vitals(nights: nights, samples: samples, clock: clock)
        }

        // 3. The days before the wake days: training, steps, daylight, alcohol, caffeine, mindfulness, workouts.
        let exercise = try await dailySums(.appleExerciseTime, unit: HKUnit.minute(), from: dayStart, to: dayEnd, clock: clock)
        let energy = try await dailySums(.activeEnergyBurned, unit: HKUnit.kilocalorie(), from: dayStart, to: dayEnd, clock: clock)
        let steps = try await dailySums(.stepCount, unit: HKUnit.count(), from: dayStart, to: dayEnd, clock: clock)
        let daylight = try await dailySums(.timeInDaylight, unit: HKUnit.minute(), from: dayStart, to: dayEnd, clock: clock)
        let alcohol = try await dailySums(.numberOfAlcoholicBeverages, unit: HKUnit.count(), from: dayStart, to: dayEnd,
                                          clock: clock)
        let caffeine = try await caffeineByDay(from: dayStart, to: dayEnd, clock: clock)
        let mindful = try await mindfulMinutesByDay(from: dayStart, to: dayEnd, clock: clock)
        let workoutEnds = try await lastWorkoutEndByDay(from: dayStart, to: dayEnd, clock: clock)

        // 4. One record per wake day. A nap of day D counts for the night that ends on D+1 (Core uses
        // `Nap.day`); today's naps sit in today's record until tomorrow's record is in range.
        var napsByRecord: [String: [Nap]] = [:]
        for nap in built.naps {
            let next = clock.day(nap.day, adding: 1)
            let target = next > to ? to : next
            guard target >= from else { continue }
            napsByRecord[target, default: []].append(nap)
        }
        let nightByDay = Dictionary(nights.map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date()
        var records: [HealthDayRecord] = []
        for offset in 0...max(0, clock.daysBetween(from, to)) {
            let wakeDay = clock.day(from, adding: offset)
            let factorDay = DayFactors.factorDay(forWakeDay: wakeDay, clock: clock)
            let night = nightByDay[wakeDay]
            let inBedOnly = night == nil ? inBedOnlyByDay[wakeDay] : nil
            let naps = napsByRecord[wakeDay] ?? []
            let nightVitals = vitals[wakeDay]

            var series: NightSeries?
            if let night, let span = HealthKitTypes.sleepSpan(night) {
                let made = NightSeries.make(heartRate: heart, hrv: hrv, respiratoryRate: breathing, oxygen: oxygen,
                                            from: span.start, to: span.end)
                series = made.isEmpty ? nil : made
            }

            let dayExercise = exercise[factorDay]
            let dayEnergy = energy[factorDay]
            let strain: DayStrain? = (dayExercise != nil || dayEnergy != nil)
                ? DayStrain(day: factorDay, exerciseMinutes: dayExercise, activeEnergy: dayEnergy)
                : nil
            let napMinutes = built.naps.filter { $0.day == factorDay }.map(\.asleepMinutes).reduce(0, +)
            let factors = DayFactors(
                day: factorDay,
                caffeineMg: caffeine[factorDay]?.milligrams,
                lastCaffeineAt: caffeine[factorDay]?.last,
                alcoholDrinks: alcohol[factorDay],
                exerciseMinutes: dayExercise,
                activeEnergyKcal: dayEnergy,
                lastWorkoutEnd: workoutEnds[factorDay],
                steps: steps[factorDay],
                daylightMinutes: daylight[factorDay],
                mindfulMinutes: mindful[factorDay],
                // Naps are known (0) once Health has any sleep in the range.
                napMinutes: sleep.isEmpty ? nil : napMinutes
            )
            let hasFactors = HealthKitTypes.hasMeasurements(factors) || napMinutes > 0

            guard night != nil || inBedOnly != nil || !naps.isEmpty || nightVitals != nil || strain != nil || hasFactors
            else { continue }
            records.append(HealthDayRecord(wakeDay: wakeDay, night: night, naps: naps, vitals: nightVitals, strain: strain,
                                           series: series, exerciseMinutes: dayExercise,
                                           factors: hasFactors ? factors : nil, inBedOnly: inBedOnly, updatedAt: now))
        }
        return records
    }

    // MARK: Observing

    func observeChanges(_ onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        guard isAvailable, !isObserving else { return }
        isObserving = true
        let sleepType: HKSampleType = HKCategoryType(.sleepAnalysis)
        let heartType: HKSampleType = HKQuantityType(.heartRate)
        let hrvType: HKSampleType = HKQuantityType(.heartRateVariabilitySDNN)
        // Sleep arrives once in the morning (immediate); heart values all day long (hourly is enough).
        let watched: [(HKSampleType, HKUpdateFrequency)] = [(sleepType, .immediate), (heartType, .hourly), (hrvType, .hourly)]
        for (type, frequency) in watched {
            let query = HealthKitTypes.observer(for: type) { [weak self] in
                Task { @MainActor in
                    self?.healthChanged()
                }
            }
            store.execute(query)
            HealthKitTypes.enableBackgroundDelivery(in: store, for: type, frequency: frequency)
        }
    }

    /// Observer callbacks come in bursts (three types, background delivery): one refresh for a burst. A
    /// cancelled wait leaves the task to the newer one, which ends it.
    private func healthChanged() {
        beginObserverTask()
        pendingChange?.cancel()
        pendingChange = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.onChange?()
            self?.endObserverTask()
        }
    }

    /// Only in the background (a HealthKit launch or wake-up); in the foreground nothing can suspend Serena.
    private func beginObserverTask() {
        guard observerTask == .invalid, UIApplication.shared.applicationState == .background else { return }
        observerTask = UIApplication.shared.beginBackgroundTask(withName: "Health observer") { [weak self] in
            MainActor.assumeIsolated { self?.endObserverTask() }
        }
    }

    private func endObserverTask() {
        guard observerTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(observerTask)
        observerTask = .invalid
    }

    // MARK: Queries

    private func categorySamples(_ identifier: HKCategoryTypeIdentifier, from start: Date,
                                 to end: Date) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(identifier), predicate: predicate)],
            sortDescriptors: []
        )
        return try await descriptor.result(for: store)
    }

    private func quantitySamples(_ identifier: HKQuantityTypeIdentifier, from start: Date,
                                 to end: Date) async throws -> [HKQuantitySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: predicate)],
            sortDescriptors: []
        )
        return try await descriptor.result(for: store)
    }

    private func workoutSamples(from start: Date, to end: Date) async throws -> [HKWorkout] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        return try await descriptor.result(for: store)
    }

    private func statistics(_ identifier: HKQuantityTypeIdentifier, options: HKStatisticsOptions,
                            interval: DateComponents, from start: Date, to end: Date) async throws -> [HKStatistics] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
            options: options,
            anchorDate: start,
            intervalComponents: interval
        )
        let collection = try await descriptor.result(for: store)
        return collection.statistics()
    }

    // MARK: Optional reads (no access or no data → empty; a locked iPhone throws)

    private func values(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date,
                        to end: Date) async throws -> [TimedValue] {
        do {
            let samples = try await quantitySamples(identifier, from: start, to: end)
            var result: [TimedValue] = []
            result.reserveCapacity(samples.count)
            for sample in samples where sample.quantity.is(compatibleWith: unit) {
                result.append(TimedValue(start: sample.startDate, end: sample.endDate,
                                         value: sample.quantity.doubleValue(for: unit)))
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: identifier.rawValue)
            return []
        }
    }

    /// Average heart rate per hour (statistics) – the daytime reference for the overnight dip.
    private func hourlyHeartRate(from start: Date, to end: Date) async throws -> [TimedValue] {
        let unit = HealthKitTypes.perMinute
        do {
            let buckets = try await statistics(.heartRate, options: .discreteAverage, interval: DateComponents(hour: 1),
                                               from: start, to: end)
            var result: [TimedValue] = []
            for bucket in buckets {
                guard let quantity = bucket.averageQuantity(), quantity.is(compatibleWith: unit) else { continue }
                result.append(TimedValue(start: bucket.startDate, end: bucket.endDate, value: quantity.doubleValue(for: unit)))
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: "hourly heart rate")
            return []
        }
    }

    /// Daily totals by calendar day (statistics merge overlapping sources, e.g. watch and iPhone steps).
    private func dailySums(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, to end: Date,
                           clock: DayClock) async throws -> [String: Double] {
        do {
            let buckets = try await statistics(identifier, options: .cumulativeSum, interval: DateComponents(day: 1),
                                               from: start, to: end)
            var result: [String: Double] = [:]
            for bucket in buckets {
                guard let quantity = bucket.sumQuantity(), quantity.is(compatibleWith: unit) else { continue }
                result[clock.day(bucket.startDate)] = quantity.doubleValue(for: unit)
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: identifier.rawValue)
            return [:]
        }
    }

    /// Caffeine per day: the total and when the last of it was taken (for "late caffeine").
    private func caffeineByDay(from start: Date, to end: Date,
                               clock: DayClock) async throws -> [String: HealthKitCaffeineDay] {
        let unit = HKUnit.gramUnit(with: .milli)
        do {
            let samples = try await quantitySamples(.dietaryCaffeine, from: start, to: end)
            var result: [String: HealthKitCaffeineDay] = [:]
            for sample in samples where sample.quantity.is(compatibleWith: unit) {
                let day = clock.day(sample.startDate)
                var entry = result[day] ?? HealthKitCaffeineDay(milligrams: 0, last: sample.startDate)
                entry.milligrams += sample.quantity.doubleValue(for: unit)
                entry.last = max(entry.last, sample.startDate)
                result[day] = entry
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: "caffeine")
            return [:]
        }
    }

    /// Mindful minutes per day (meditation and breathing sessions).
    private func mindfulMinutesByDay(from start: Date, to end: Date, clock: DayClock) async throws -> [String: Double] {
        do {
            let samples = try await categorySamples(.mindfulSession, from: start, to: end)
            var result: [String: Double] = [:]
            for sample in samples where sample.endDate > sample.startDate {
                result[clock.day(sample.startDate), default: 0] += sample.endDate.timeIntervalSince(sample.startDate) / 60
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: "mindful sessions")
            return [:]
        }
    }

    /// When each day's last workout ended (for "late workout").
    private func lastWorkoutEndByDay(from start: Date, to end: Date, clock: DayClock) async throws -> [String: Date] {
        do {
            let workouts = try await workoutSamples(from: start, to: end)
            var result: [String: Date] = [:]
            for workout in workouts {
                let day = clock.day(workout.endDate)
                result[day] = max(result[day] ?? workout.endDate, workout.endDate)
            }
            return result
        } catch {
            try HealthKitTypes.rethrowIfLocked(error, reading: "workouts")
            return [:]
        }
    }
}

/// One day's caffeine from Apple Health.
struct HealthKitCaffeineDay {
    var milligrams: Double
    var last: Date
}

/// Why a Health read stopped (logged by AnalysisStore; the cache stays as it is).
enum HealthKitReadError: LocalizedError {
    case unavailable
    case badRange(from: String, to: String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Health data is not available on this device"
        case .badRange(let from, let to): "Invalid day range \(from) – \(to)"
        }
    }
}

/// The HealthKit types, units and small conversions Serena uses. Not actor-isolated: the observer and
/// background-delivery callbacks run on HealthKit's own queues.
enum HealthKitTypes {
    /// Readings this close around a night still belong to it (Core trims to the asleep time itself).
    static let margin: TimeInterval = 20 * 60

    static var perMinute: HKUnit { HKUnit.count().unitDivided(by: HKUnit.minute()) }
    static var milliseconds: HKUnit { HKUnit.secondUnit(with: .milli) }

    static var quantityIdentifiers: [HKQuantityTypeIdentifier] {
        [
            .heartRate, .heartRateVariabilitySDNN, .respiratoryRate, .oxygenSaturation, .restingHeartRate,
            .appleSleepingBreathingDisturbances,
            .appleExerciseTime, .activeEnergyBurned, .stepCount, .timeInDaylight,
            .dietaryCaffeine, .numberOfAlcoholicBeverages,
        ]
    }

    /// Everything Serena reads (it shares – writes – nothing in 1.0). No wrist temperature.
    static var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis),
            HKCategoryType(.mindfulSession),
            HKObjectType.workoutType(),
        ]
        for identifier in quantityIdentifiers {
            types.insert(HKQuantityType(identifier))
        }
        return types
    }

    /// Apple Health's sleep values → Core's stages (nil: a value this version doesn't know).
    static func stage(_ value: Int) -> SleepStage? {
        guard let analysis = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        switch analysis {
        case .inBed: return .inBed
        case .asleepUnspecified: return .asleep
        case .awake: return .awake
        case .asleepCore: return .core
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        @unknown default: return nil
        }
    }

    /// A sleep source from a sample's source: Core classifies it from the bundle id, the source's name and
    /// the device that saved the sample (`productType`, "Watch7,1" / "iPhone17,1" – it only decides between
    /// watch and iPhone for Apple's own bundles). Apple devices carry their owner's name ("Anna's Apple
    /// Watch"), so they are shown by device type; apps, rings and bands keep their own name ("Sleep Cycle").
    static func sleepSource(_ revision: HKSourceRevision) -> SleepSource {
        SleepSource.health(bundleID: revision.source.bundleIdentifier, name: revision.source.name,
                           productType: revision.productType)
    }

    /// First to last segment of a night.
    static func sleepSpan(_ night: HealthNight) -> DateInterval? {
        guard let start = night.segments.map(\.start).min(), let end = night.segments.map(\.end).max(), end > start
        else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// Any measured value besides naps (naps alone don't make a day worth a record).
    static func hasMeasurements(_ factors: DayFactors) -> Bool {
        let numbers: [Double?] = [factors.caffeineMg, factors.alcoholDrinks, factors.exerciseMinutes,
                                  factors.activeEnergyKcal, factors.steps, factors.daylightMinutes,
                                  factors.mindfulMinutes]
        return numbers.contains { $0 != nil } || factors.lastWorkoutEnd != nil || factors.lastCaffeineAt != nil
    }

    /// The iPhone is locked: Health's database can't be read until it is unlocked.
    static func isLocked(_ error: Error) -> Bool {
        (error as? HKError)?.code == .errorDatabaseInaccessible
    }

    /// Throws again when the iPhone is locked (the whole refresh stops, the cache stays); logs anything else.
    static func rethrowIfLocked(_ error: Error, reading what: String) throws {
        if isLocked(error) { throw error }
        AppLog.notice("Health \(what) not read: \(error.localizedDescription)", category: "health")
    }

    /// An observer query that always calls HealthKit's completion handler – right away, before the read.
    /// HealthKit retries an unanswered callback with growing delays and stops background deliveries for the
    /// type after three of them; answering only after the read would tie that to a read that fails whenever
    /// the iPhone is locked. So HealthKit doesn't retry a failed read: the unlock, the next opening and the
    /// hourly heart-rate delivery catch up (`AnalysisStore`).
    static func observer(for type: HKSampleType, onUpdate: @escaping @Sendable () -> Void) -> HKObserverQuery {
        let identifier = type.identifier
        return HKObserverQuery(sampleType: type, predicate: nil) { _, completionHandler, error in
            if let error {
                AppLog.notice("Health observer \(identifier): \(error.localizedDescription)", category: "health")
            } else {
                onUpdate()
            }
            completionHandler()
        }
    }

    static func enableBackgroundDelivery(in store: HKHealthStore, for type: HKObjectType, frequency: HKUpdateFrequency) {
        let identifier = type.identifier
        store.enableBackgroundDelivery(for: type, frequency: frequency) { _, error in
            if let error {
                AppLog.notice("Health background delivery \(identifier) not enabled: \(error.localizedDescription)",
                              category: "health")
            }
        }
    }
}
