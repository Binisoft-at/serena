import Foundation
import Observation
import SwiftData
import CoreData
import BinisoftKit
import SerenaCore

/// Where Serena reads Apple Health from. `HealthKitSource` is the real one; demo launches, the tour and
/// previews use none and work from the device-only cache that `DemoData` seeds.
@MainActor
protocol HealthSource: AnyObject {
    /// Health data is available on this device (not on iPad without Health, not in the simulator's
    /// first run).
    var isAvailable: Bool { get }
    /// Shows the Health permission sheet (iOS shows it only once; afterwards this returns at once).
    /// Returns false when Health is unavailable or the request failed – read access itself can't be checked.
    func requestAuthorization() async -> Bool
    /// What Health has for the wake-up days `from`…`to` (inclusive): the main night per day (sources
    /// merged), naps, vitals, training and overnight chart readings.
    func records(from: String, to: String, clock: DayClock) async throws -> [HealthDayRecord]
    /// Registers background delivery and observer queries; calls `onChange` when sleep or vitals arrive.
    func observeChanges(_ onChange: @escaping @MainActor () -> Void)
}

/// The analysis behind the Sleep, Tonight and Recovery screens: reads Apple Health into the device-only
/// cache (`HealthDay`), combines it with the diary and runs SerenaCore's `DayAnalysis`. Recomputes when
/// the diary, the settings or Health change.
@MainActor
@Observable
final class AnalysisStore {
    /// Days read again on every refresh (late watch syncs, edits in Health).
    static let refreshDays = 4
    /// History read on the first connection.
    static let historyDays = 90
    static let healthAskedKey = "serena.health.asked"

    private(set) var analysis: SleepAnalysis?
    private(set) var records: [String: HealthDayRecord] = [:]
    private(set) var logs: [String: NightLog] = [:]
    private(set) var isRefreshing = false
    private(set) var lastRefresh: Date?
    /// The person was asked for Health access on this device.
    private(set) var healthAsked: Bool
    /// Bumped on every recompute – views that cache derived values can watch it.
    private(set) var revision = 0

    let clock: DayClock
    let isDemo: Bool
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let health: HealthSource?
    @ObservationIgnored private var stories: [String: NightStory] = [:]
    @ObservationIgnored private var ratingCache: [String: [RatedFactor]] = [:]
    @ObservationIgnored private var boardCache: ImpactBoard?
    @ObservationIgnored private var reportCache: InsightReport?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var recomputeTask: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init(context: ModelContext, settings: SettingsStore, health: HealthSource?, isDemo: Bool, clock: DayClock = .current) {
        self.context = context
        self.settings = settings
        self.health = health
        self.isDemo = isDemo
        self.clock = clock
        healthAsked = isDemo || UserDefaults.standard.bool(forKey: Self.healthAskedKey)
        loadCache()
        recomputeNow()
    }

    /// Starts observing and reads Health once. Call once at launch.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        for name in [Notification.Name.serenaDataChanged, .serenaSettingsChanged, .NSCalendarDayChanged] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleRecompute() }
            })
        }
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { self?.scheduleRecompute() }
        })
        guard !isDemo, let health, healthAsked else { return }
        health.observeChanges { [weak self] in
            Task { await self?.refresh() }
        }
        Task { await refresh() }
    }

    /// Asks for Health access, then reads the last 90 days.
    func connectHealth() async {
        guard let health, !isDemo else { return }
        let granted = await health.requestAuthorization()
        healthAsked = true
        UserDefaults.standard.set(true, forKey: Self.healthAskedKey)
        AppLog.info("Health access requested (\(granted ? "sheet shown" : "not available"))", category: "health")
        health.observeChanges { [weak self] in
            Task { await self?.refresh() }
        }
        await refresh(days: Self.historyDays)
    }

    /// Reads the last `days` wake days from Health (default: a few, or the full history when the cache
    /// is empty), saves them in the device-only cache and recomputes.
    func refresh(days: Int? = nil) async {
        guard let health, health.isAvailable, healthAsked, !isDemo, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let today = clock.day(Date())
        let count = days ?? (records.isEmpty ? Self.historyDays : Self.refreshDays)
        let from = clock.day(today, adding: -(count - 1))
        do {
            // Through tomorrow: today's training, caffeine and naps belong to tomorrow's wake day and feed
            // tonight's sleep need (the source creates no night for it).
            let through = clock.day(today, adding: 1)
            let fresh = try await health.records(from: from, to: through, clock: clock)
            store(fresh, from: from, to: through)
            lastRefresh = Date()
            AppLog.info("Health read: \(fresh.count) days from \(from)", category: "health")
        } catch {
            // Health is locked while the iPhone is locked; the next foreground refresh catches up.
            AppLog.notice("Health not read: \(error.localizedDescription)", category: "health")
        }
        recomputeNow()
    }

    // MARK: Reading

    /// Wake days with a night, newest first.
    var days: [String] { analysis?.days ?? [] }
    var latest: NightAnalysis? { analysis?.latest }
    var hasNights: Bool { !(analysis?.days.isEmpty ?? true) }
    var tonight: TonightOutlook? { analysis?.tonight }

    func night(_ day: String) -> NightAnalysis? { analysis?.nights[day] }
    func record(_ day: String) -> HealthDayRecord? { records[day] }
    func log(_ day: String) -> NightLog? { logs[day] }

    /// The written story of a night (cached until the next recompute).
    func story(_ day: String) -> NightStory? {
        if let cached = stories[day] { return cached }
        guard let night = night(day), let analysis else { return nil }
        let context = NightStory.Context(log: logs[day], exerciseMinutes: records[day]?.exerciseMinutes,
                                         tonightLightsOut: day == analysis.latest?.wakeDay ? analysis.tonight.bedtime?.lightsOut : nil)
        let story = NightStory.write(for: night, history: Array(analysis.nights.values), context: context, clock: clock)
        stories[day] = story
        return story
    }

    /// The contributor grid of a night.
    func ratings(_ day: String) -> [RatedFactor] {
        if let cached = ratingCache[day] { return cached }
        guard let night = night(day), let analysis else { return [] }
        let value = NightRatings.rate(night, history: Array(analysis.nights.values), age: age)
        ratingCache[day] = value
        return value
    }

    /// The trend cards for a night (default: the latest).
    func trendCards(_ day: String? = nil, metrics: [TrendMetric] = TrendMetric.allCases) -> [TrendCard] {
        guard let analysis else { return [] }
        return SleepTrends.cards(analysis, day: day, metrics: metrics, clock: clock)
    }

    func trendSummary(_ metric: TrendMetric, from: String, to: String) -> TrendSummary? {
        guard let analysis else { return nil }
        return SleepTrends.summary(metric, analysis: analysis, from: from, to: to, clock: clock)
    }

    /// "Was deinen Schlaf beeinflusst" (insights): confirmed effects, early hints and locked behaviours.
    var impactBoard: ImpactBoard? {
        if let boardCache { return boardCache }
        guard let analysis else { return nil }
        let board = SleepInsights.board(analysis, records: Array(records.values), logs: Array(logs.values),
                                        settings: settings.value, clock: clock)
        boardCache = board
        return board
    }

    /// The full insights report (weekday pattern, streaks, best nights, factor effects).
    var insightReport: InsightReport? {
        if let reportCache { return reportCache }
        guard let analysis else { return nil }
        let report = SleepInsights.report(analysis, records: Array(records.values), logs: Array(logs.values),
                                          settings: settings.value, clock: clock, today: clock.day(Date()))
        reportCache = report
        return report
    }

    /// The brief for widgets and the watch.
    var brief: SerenaBrief {
        let openNight = logs.values.first { $0.wokeAt == nil && $0.inBedAt != nil }
        return SerenaBrief.make(analysis: analysis, story: latest.flatMap { story($0.wakeDay) },
                                settings: settings.value, openNight: openNight, clock: clock)
    }

    var age: Int? {
        settings.value.birthYear.map { Calendar.current.component(.year, from: Date()) - $0 }
    }

    // MARK: Recomputing

    func scheduleRecompute() {
        recomputeTask?.cancel()
        recomputeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.recomputeNow()
        }
    }

    func recomputeNow() {
        let diary = SerenaStore(context: context, clock: clock).logs()
        logs = Dictionary(diary.map { ($0.wakeDay, $0) }, uniquingKeysWith: { first, _ in first })
        let input = HealthDayRecord.input(Array(records.values), logs: diary, settings: settings.value,
                                          clock: clock, now: Date())
        analysis = DayAnalysis.run(input)
        stories = [:]
        ratingCache = [:]
        boardCache = nil
        reportCache = nil
        revision += 1
        // Demo and tour practice data never reach the real widgets or the watch.
        if !isDemo { WidgetBridge.publish(brief) }
        NotificationCenter.default.post(name: .serenaAnalysisChanged, object: nil)
    }

    // MARK: Cache

    private func loadCache() {
        let descriptor = FetchDescriptor<HealthDay>()
        for day in (try? context.fetch(descriptor)) ?? [] {
            if let record = HealthDayRecord.decoded(day.payload) { records[record.wakeDay] = record }
        }
    }

    /// Saves fresh records; days in the range Health no longer has are removed from the cache.
    private func store(_ fresh: [HealthDayRecord], from: String, to: String) {
        let byDay = Dictionary(fresh.map { ($0.wakeDay, $0) }, uniquingKeysWith: { _, last in last })
        let descriptor = FetchDescriptor<HealthDay>()
        let existing = (try? context.fetch(descriptor)) ?? []
        var seen = Set<String>()
        for row in existing where row.wakeDay >= from && row.wakeDay <= to {
            if let record = byDay[row.wakeDay] {
                row.payload = record.encoded()
                row.updatedAt = Date()
                seen.insert(row.wakeDay)
            } else {
                context.delete(row)
                records[row.wakeDay] = nil
            }
        }
        for (day, record) in byDay where !seen.contains(day) {
            let row = HealthDay(wakeDay: day)
            row.payload = record.encoded()
            context.insert(row)
        }
        for (day, record) in byDay { records[day] = record }
        // Keep about a year on the device.
        let cutoff = clock.day(to, adding: -400)
        for row in existing where row.wakeDay < cutoff {
            context.delete(row)
            records[row.wakeDay] = nil
        }
        do {
            try context.save()
        } catch {
            AppLog.error("Health cache not saved: \(error.localizedDescription)", category: "health")
        }
    }
}

extension Notification.Name {
    /// The analysis was recomputed (widgets, watch and notifications follow).
    static let serenaAnalysisChanged = Notification.Name("at.binisoft.serena.analysisChanged")
}
