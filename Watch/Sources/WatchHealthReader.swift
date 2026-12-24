import Foundation
import HealthKit
import BinisoftKit
import SerenaCore

/// Reads the watch's own Apple Health store: sleep only (`HKCategoryTypeIdentifier.sleepAnalysis`), read-only –
/// Serena writes nothing to Health. The watch is unlocked while it is worn, so it can read the night right after
/// the alarm while the iPhone on the nightstand is still locked. Everything becomes plain SerenaCore values (one
/// `HealthDayRecord` per wake day with the night, the naps and an in-bed-only night) and stays in memory: the
/// engine caches only its score (`WatchScoreEngine`).
///
/// The sleep part mirrors the iPhone's reader on purpose, so both build the same night from the same samples
/// (the score's parity, `ScoreBasisTests`): the time window, the stage mapping and the source classification
/// are copies of `App/Sources/Services/HealthKitSource.swift` (`records(from:to:clock:)` step 1 and 4,
/// `HealthKitTypes.stage`, `HealthKitTypes.sleepSource`, `HealthKitTypes.isLocked`, `HealthKitTypes.observer`).
/// HealthKit stays out of `Shared/` (APP_ARCHITECTURE.md), so the copy lives here: change both together.
///
/// Errors: a locked watch (`errorDatabaseInaccessible`, off the wrist or charging) throws; the engine keeps its
/// cache and the next opening or background refresh reads again. HealthKit never reports a denied read: it looks
/// like a night without samples.
@MainActor
final class WatchHealthReader {
    private let store = HKHealthStore()
    private var observer: HKObserverQuery?

    init() {}

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The only type Serena reads on the watch.
    nonisolated static var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }
    nonisolated static var readTypes: Set<HKObjectType> { [sleepType] }

    // MARK: Access

    /// Whether the permission form still has to be shown (`.shouldRequest`). `.unnecessary` means it was shown
    /// (here or for the iPhone app, if that covers the watch) – granted or not, HealthKit doesn't say.
    func requestStatus() async -> HKAuthorizationRequestStatus {
        guard isAvailable else { return .unnecessary }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: Self.readTypes) { status, error in
                if let error {
                    AppLog.notice("Watch Health request status unknown: \(error.localizedDescription)",
                                  category: "health")
                }
                continuation.resume(returning: status)
            }
        }
    }

    /// Shows the system's permission form on the watch (read only, nothing to share). False when it failed.
    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
            return true
        } catch {
            AppLog.error("Watch Health access request failed: \(error.localizedDescription)", category: "health")
            return false
        }
    }

    // MARK: Reading

    /// The records of the wake days `from` … `to` (normally yesterday and today): the window, the stage mapping,
    /// the source classification and the night building exactly as on the iPhone (`HealthKitSource.records`),
    /// with this watch's copy of the synced settings (source priority, ignored sources).
    func records(from: String, to: String, settings: SerenaSettings,
                 clock: DayClock) async throws -> [HealthDayRecord] {
        guard isAvailable else { throw WatchHealthReadError.unavailable }
        // Sleep: from noon of the day before the first wake day (its naps and evening) to 18:00 of the last.
        guard from <= to,
              let sleepStart = clock.date(day: from, minutes: -(24 - DayClock.nightEndHour) * 60),
              let sleepEnd = clock.date(day: to, minutes: DayClock.nightStartHour * 60)
        else { throw WatchHealthReadError.badRange(from: from, to: to) }

        // 1. Sleep from every source → nights (one per wake day), naps and nights with only time in bed.
        let samples = try await sleepSamples(from: sleepStart, to: sleepEnd)
        var sources: [String: SleepSource] = [:]
        var sleep: [SleepSample] = []
        sleep.reserveCapacity(samples.count)
        for sample in samples {
            guard let stage = Self.stage(sample.value) else { continue }
            let source = Self.sleepSource(sample.sourceRevision)
            sources[source.id] = source
            sleep.append(SleepSample(start: sample.startDate, end: sample.endDate, stage: stage, source: source.id))
        }
        let built = NightBuilder.build(sleep, sources: Array(sources.values), priority: settings.sourcePriority,
                                       ignored: Set(settings.ignoredSources), clock: clock)
        let nights = built.nights.filter { $0.wakeDay >= from && $0.wakeDay <= to }
        let nightByDay = Dictionary(nights.map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })
        let inBedOnlyByDay = Dictionary(built.inBedOnly.filter { $0.wakeDay >= from && $0.wakeDay <= to }
                                            .map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })

        // 2. One record per wake day. A nap of day D counts for the night that ends on D+1 (`Nap.day`); today's
        //    naps sit in today's record until tomorrow's is in range – as on the iPhone. (The score takes the naps
        //    from the iPhone's `ScoreBasis`; they are kept so the records look like the iPhone's.)
        var napsByRecord: [String: [Nap]] = [:]
        for nap in built.naps {
            let next = clock.day(nap.day, adding: 1)
            let target = next > to ? to : next
            guard target >= from else { continue }
            napsByRecord[target, default: []].append(nap)
        }
        let now = Date()
        var records: [HealthDayRecord] = []
        for offset in 0...max(0, clock.daysBetween(from, to)) {
            let wakeDay = clock.day(from, adding: offset)
            let night = nightByDay[wakeDay]
            let inBedOnly = night == nil ? inBedOnlyByDay[wakeDay] : nil
            let naps = napsByRecord[wakeDay] ?? []
            guard night != nil || inBedOnly != nil || !naps.isEmpty else { continue }
            records.append(HealthDayRecord(wakeDay: wakeDay, night: night, naps: naps, inBedOnly: inBedOnly,
                                           updatedAt: now))
        }
        // Counts only: no minutes, no scores, no source names (an Apple device's name carries its owner's).
        AppLog.info("Watch Health read: \(samples.count) samples, \(records.count) days, "
                    + "night for \(to) \(nightByDay[to] == nil ? "missing" : "found")", category: "health")
        return records
    }

    private func sleepSamples(from start: Date, to end: Date) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: Self.sleepType, predicate: predicate)],
            sortDescriptors: []
        )
        return try await descriptor.result(for: store)
    }

    // MARK: Observing

    /// Watches the sleep type: `onUpdate` runs for every change (at once while the app is in front; in the
    /// background through HealthKit's delivery, only with a Serena complication on the active face). It asks for
    /// `.immediate` like the iPhone (`HealthKitSource`), but watchOS caps sleep at hourly whatever is asked
    /// (only a few types, not sleep, are delivered at once): the morning's quick background reads are
    /// `WatchScoreSchedule`'s (+10, 25, 45 min after the wake sign) and the iPhone's complication push. Set up
    /// once per launch, before HealthKit can deliver in the background.
    ///
    /// Unlike the iPhone (which answers HealthKit at once and holds a background task instead), the watch answers
    /// once `onUpdate` has finished: HealthKit gives the app its background time until then. `onUpdate` always
    /// finishes (a locked watch throws at once), and an answer is sent after `answerWithin` at the latest, so
    /// HealthKit never retries or stops the deliveries.
    func observe(_ onUpdate: @escaping @MainActor @Sendable () async -> Void) {
        guard isAvailable, observer == nil else { return }
        let query = Self.observer(for: Self.sleepType, answerWithin: .seconds(10), onUpdate: onUpdate)
        observer = query
        store.execute(query)
        let identifier = Self.sleepType.identifier
        store.enableBackgroundDelivery(for: Self.sleepType, frequency: .immediate) { _, error in
            if let error {
                AppLog.notice("Watch Health background delivery \(identifier) not enabled: "
                              + error.localizedDescription, category: "health")
            }
        }
    }

    // MARK: Copies of HealthKitTypes (App/Sources/Services/HealthKitSource.swift)

    /// Apple Health's sleep values → Core's stages (nil: a value this version doesn't know). A copy of
    /// `HealthKitTypes.stage` – keep them equal.
    nonisolated static func stage(_ value: Int) -> SleepStage? {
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

    /// A sleep source from a sample's source: Core classifies it from the bundle id, the source's name and the
    /// device that saved the sample (`productType`). A copy of `HealthKitTypes.sleepSource` – keep them equal.
    nonisolated static func sleepSource(_ revision: HKSourceRevision) -> SleepSource {
        SleepSource.health(bundleID: revision.source.bundleIdentifier, name: revision.source.name,
                           productType: revision.productType)
    }

    /// The watch is locked (off the wrist, charging): Health's database can't be read until it is unlocked.
    nonisolated static func isLocked(_ error: Error) -> Bool {
        (error as? HKError)?.code == .errorDatabaseInaccessible
    }

    /// An observer query that always answers HealthKit's completion handler exactly once: after `onUpdate`, or
    /// after `answerWithin`, whichever comes first; at once on an error.
    nonisolated static func observer(for type: HKSampleType, answerWithin limit: Duration,
                                     onUpdate: @escaping @MainActor @Sendable () async -> Void) -> HKObserverQuery {
        let identifier = type.identifier
        return HKObserverQuery(sampleType: type, predicate: nil) { _, completionHandler, error in
            if let error {
                AppLog.notice("Watch Health observer \(identifier): \(error.localizedDescription)", category: "health")
                completionHandler()
                return
            }
            let answer = WatchOnce(completionHandler)
            Task { @MainActor in
                await onUpdate()
                answer.run()
            }
            Task {
                try? await Task.sleep(for: limit)
                answer.run()
            }
        }
    }
}

/// Runs a closure once, from whichever caller comes first (any thread): HealthKit's completion handler, a
/// background task's completion.
final class WatchOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var action: (() -> Void)?

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func run() {
        lock.lock()
        let pending = action
        action = nil
        lock.unlock()
        pending?()
    }
}

/// Why a watch Health read stopped (the engine logs it and keeps its cache).
enum WatchHealthReadError: LocalizedError {
    case unavailable
    case badRange(from: String, to: String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Health data is not available on this watch"
        case .badRange(let from, let to): "Invalid day range \(from) – \(to)"
        }
    }
}
