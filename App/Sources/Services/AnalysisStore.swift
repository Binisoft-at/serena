import Foundation
import Observation
import SwiftData
import CoreData
import UIKit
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
    /// merged) or, without one, a night with only time in bed; naps, vitals, training and overnight chart
    /// readings.
    func records(from: String, to: String, clock: DayClock) async throws -> [HealthDayRecord]
    /// Registers background delivery and observer queries; calls `onChange` when sleep or vitals arrive.
    func observeChanges(_ onChange: @escaping @MainActor () -> Void)
    /// Health still has to show its permission form for some of the types Serena reads (an update asked for
    /// more, or the form was cancelled). Whether reading was allowed iOS never tells.
    func needsAuthorizationRequest() async -> Bool
}

/// The analysis behind the Heute and Nächte screens, the Buddy, the widgets, the watch and the Hera file:
/// reads Apple Health into the device-only cache (`HealthDay`), combines it with the diary and runs
/// SerenaCore's `DayAnalysis`. Recomputes when the diary, the settings or Health change; reads Health again
/// when the app comes to the foreground and the last read is a while ago or failed, after every accepted wake
/// sign (`refreshForWake`), and when the iPhone is unlocked while Serena runs and the last read is behind.
@MainActor
@Observable
final class AnalysisStore {
    /// Days read again on every refresh (late watch syncs, edits in Health).
    static let refreshDays = 4
    /// History read on the first connection.
    static let historyDays = 90
    static let healthAskedKey = "serena.health.asked"
    /// When the last successful read began, kept across launches (device-only defaults). A time only, never
    /// a Health value: Health answers only while the iPhone is unlocked, so it says when the phone was in use.
    static let lastSuccessfulReadKey = "serena.health.lastRead"
    /// How the cached `HealthDay` payloads were built (night building and source classification in
    /// `NightBuilder` / `SleepSource.health`, the values read). When the stored value is older, the next
    /// refresh reads the whole history again once. 2 = per-episode sources, one in-bed window, in-bed-only
    /// nights, no wrist temperature.
    static let builderVersion = 2
    static let builderVersionKey = "serena.health.builderVersion"
    /// Coming to the foreground reads Health again when the last read is older than this.
    static let foregroundRefreshAfter: TimeInterval = 15 * 60

    private(set) var analysis: SleepAnalysis?
    private(set) var records: [String: HealthDayRecord] = [:]
    private(set) var logs: [String: NightLog] = [:]
    private(set) var isRefreshing = false
    /// The last successful Health read in this run of the app (nil: none yet – "unknown", never "stale").
    private(set) var lastRefresh: Date?
    /// When the last successful read began – on this device, across launches (`lastSuccessfulReadKey`), so a
    /// background launch still knows about the read of the one before. Its start, not its end: Health answered
    /// then, so the iPhone was unlocked at that moment. One after a wake sign shows the person is up
    /// (`NightMessageInput.lastHealthReadAt`). Nil in the demo and before the first successful read.
    private(set) var lastSuccessfulRead: Date?
    /// Why the last Health read failed (German, for the data status); nil after a successful read.
    private(set) var lastRefreshError: String?
    /// The newest wake sign in this run (`refreshForWake`), never later than when it was reported: a read
    /// older than it is behind (`isRefreshDue`).
    @ObservationIgnored private(set) var lastWakeAt: Date?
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
    /// Held while Health is read in the background (HealthKit woke the app), so the read, the recompute and
    /// what follows it (widgets, Hera's file) can finish.
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// A read was asked for while one ran (a sleep delivery during a heart-rate read, a wake sign): the
    /// running `refresh` reads once more afterwards, with the most days any of those calls asked for.
    @ObservationIgnored private var readAgain = false
    @ObservationIgnored private var readAgainDays: Int?
    /// Reads started by `refreshSoon` that haven't begun yet: the background task stays until they have.
    @ObservationIgnored private var queuedReads = 0
    /// Health's permission state was checked in this run (`checkHealthAccessOnce`).
    @ObservationIgnored private var accessChecked = false

    init(context: ModelContext, settings: SettingsStore, health: HealthSource?, isDemo: Bool, clock: DayClock = .current) {
        self.context = context
        self.settings = settings
        self.health = health
        self.isDemo = isDemo
        self.clock = clock
        healthAsked = isDemo || UserDefaults.standard.bool(forKey: Self.healthAskedKey)
        lastSuccessfulRead = isDemo ? nil : UserDefaults.standard.object(forKey: Self.lastSuccessfulReadKey) as? Date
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
        guard !isDemo else { return }
        // Health can't be read while the device is locked: catch up when the app is opened, and when the
        // iPhone is unlocked while Serena still runs (often seconds after an alarm stopped on the lock screen).
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkHealthAccessOnce()
                self?.refreshIfDue()
            }
        })
        observers.append(center.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAfterUnlock() }
        })
        guard let health, healthAsked else { return }
        health.observeChanges { [weak self] in
            self?.refreshSoon()
        }
        // A task, not `refreshSoon`: `start` may run before `UIApplication` exists (from the app's init).
        Task { await refresh() }
    }

    /// A read is due: none succeeded in this run yet, the last one failed (a locked iPhone), a wake sign came
    /// after it, or it is older than `foregroundRefreshAfter`.
    func isRefreshDue(now: Date = Date()) -> Bool {
        guard !readIsBehind, let lastRefresh else { return true }
        return now.timeIntervalSince(lastRefresh) >= Self.foregroundRefreshAfter
    }

    /// Reads Health again when a read is due (`isRefreshDue`). While one runs, that one reads once more
    /// afterwards: it may have started in the background before the watch synced (a read resumed on opening),
    /// and dropping the opening's read left a night without its heart rate until the next opening.
    func refreshIfDue(now: Date = Date()) {
        guard healthConnected, isRefreshDue(now: now) else { return }
        if isRefreshing {
            readAgain = true
        } else {
            refreshSoon()
        }
    }

    /// A wake sign was accepted (an alarm stopped, "Ich bin wach", the morning opening, a check-in): read
    /// Health once now, so the night, the score and what follows them (Hera's file, the widgets, Serena's
    /// message) catch up. While the iPhone is locked the read fails and the recompute runs on the diary and
    /// the cache; that failure and `lastWakeAt` make the unlock, the next opening or the next delivery read
    /// again. A read running now is followed by one more: it may have started before the wake-up.
    func refreshForWake(at time: Date) {
        let at = min(time, Date())
        lastWakeAt = max(lastWakeAt ?? at, at)
        guard healthConnected else { return }
        refreshSoon()
    }

    /// Once per run, when the app comes to the front: if Health still has to show its form for some of
    /// Serena's types, it is shown again and the history read (heart rate, HRV and breathing stay empty
    /// without it). All Serena can check – iOS hides whether reading was allowed.
    private func checkHealthAccessOnce() {
        guard !accessChecked, healthAsked, !isDemo, let health, health.isAvailable else { return }
        accessChecked = true
        Task {
            guard await health.needsAuthorizationRequest() else { return }
            AppLog.notice("Health form shown again: some types weren't asked for yet", category: "health")
            await connectHealth()
        }
    }

    /// Asks for Health access, then reads the last 90 days.
    func connectHealth() async {
        guard let health, !isDemo else { return }
        let granted = await health.requestAuthorization()
        healthAsked = true
        UserDefaults.standard.set(true, forKey: Self.healthAskedKey)
        AppLog.info("Health access requested (\(granted ? "sheet shown" : "not available"))", category: "health")
        health.observeChanges { [weak self] in
            self?.refreshSoon()
        }
        await refresh(days: Self.historyDays)
    }

    /// Reads the last `days` wake days from Health (default: a few, or the full history when the cache
    /// is empty or was built by an older `builderVersion`), saves them in the device-only cache and
    /// recomputes. Called while a read runs, it returns at once and the running call reads once more
    /// afterwards: a delivery that arrives during a read (sleep while heart rate is read) is never lost.
    func refresh(days: Int? = nil) async {
        guard let health, health.isAvailable, healthAsked, !isDemo else { return }
        guard !isRefreshing else {
            readAgain = true
            readAgainDays = [readAgainDays, days].compactMap { $0 }.max()
            return
        }
        isRefreshing = true
        beginBackgroundTask()
        defer {
            isRefreshing = false
            endBackgroundTaskIfIdle()
        }
        var request = days
        while true {
            readAgain = false
            readAgainDays = nil
            await read(from: health, days: request)
            guard readAgain else { break }
            request = readAgainDays
            AppLog.debug("Health read again (asked for during the read)", category: "health")
        }
    }

    /// One read into the cache, then a recompute (see `refresh`).
    private func read(from health: HealthSource, days: Int?) async {
        let started = Date()
        let today = clock.day(started)
        let rebuild = records.isEmpty || cacheIsOutdated
        let count = max(days ?? Self.refreshDays, rebuild ? Self.historyDays : 1)
        let from = clock.day(today, adding: -(count - 1))
        do {
            // Through tomorrow: today's training, caffeine and naps belong to tomorrow's wake day and feed
            // tonight's sleep need (the source creates no night for it).
            let through = clock.day(today, adding: 1)
            let fresh = try await health.records(from: from, to: through, clock: clock)
            store(fresh, from: from, to: through)
            lastRefresh = Date()
            lastRefreshError = nil
            lastSuccessfulRead = started
            UserDefaults.standard.set(started, forKey: Self.lastSuccessfulReadKey)
            if count >= Self.historyDays {
                UserDefaults.standard.set(Self.builderVersion, forKey: Self.builderVersionKey)
            }
            // Counts only, never values: how many nights came with their overnight heart rate, HRV and
            // breathing (a night without them while the watch measured them points at a read or access problem).
            let nights = fresh.filter { $0.night != nil }
            let kept = records.filter { $0.key >= from }.values.filter { $0.night != nil }
            AppLog.info("Health read: \(fresh.count) days from \(from); nights \(nights.count), heart rate "
                        + "\(kept.filter { $0.vitals?.heartRate != nil }.count), HRV \(kept.filter { $0.vitals?.hrv != nil }.count), "
                        + "breathing \(kept.filter { $0.vitals?.respiratoryRate != nil }.count)", category: "health")
        } catch {
            // Health is locked while the iPhone is locked; the unlock or the next foreground refresh catches up.
            lastRefreshError = Self.problemText(error)
            AppLog.notice("Health not read: \(error.localizedDescription)", category: "health")
        }
        recomputeNow()
    }

    /// The last read failed (or none succeeded in this run yet), or a wake sign came after it.
    private var readIsBehind: Bool {
        guard let lastRefresh, lastRefreshError == nil else { return true }
        return lastWakeAt.map { $0 > lastRefresh } ?? false
    }

    /// The iPhone was unlocked while Serena runs. A read running now may have started while it was locked,
    /// so it reads once more; otherwise a read follows only when the last one is behind – not on every
    /// unlock, a 3 am check reads nothing new.
    private func refreshAfterUnlock() {
        guard healthConnected else { return }
        if isRefreshing {
            readAgain = true
        } else if readIsBehind {
            refreshSoon()
        }
    }

    /// A read on the next turn of the main actor. In the background the task is taken right away, so iOS
    /// can't suspend a background launch (HealthKit's observer, a wake sign, the unlock) before the read
    /// holds it itself.
    private func refreshSoon() {
        queuedReads += 1
        beginBackgroundTask()
        Task {
            queuedReads -= 1
            await refresh()
            endBackgroundTaskIfIdle()
        }
    }

    /// In the background (a HealthKit launch or wake-up): keep running until the read is done.
    private func beginBackgroundTask() {
        guard backgroundTask == .invalid, UIApplication.shared.applicationState == .background else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Health") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    /// Ends the background task once no read runs or waits to start.
    private func endBackgroundTaskIfIdle() {
        guard !isRefreshing, queuedReads == 0 else { return }
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// The cache was built before the current `builderVersion` (or never fully): read the history again.
    private var cacheIsOutdated: Bool {
        UserDefaults.standard.integer(forKey: Self.builderVersionKey) < Self.builderVersion
    }

    /// A failed read in plain German (the data status shows it).
    private static func problemText(_ error: Error) -> String {
        HealthKitTypes.isLocked(error)
            ? "Apple Health lässt sich nur lesen, solange das Gerät entsperrt ist. Serena liest beim nächsten Öffnen nach."
            : "Apple Health konnte gerade nicht gelesen werden. Serena versucht es beim nächsten Öffnen wieder."
    }

    // MARK: Reading

    /// Wake days with a night, newest first.
    var days: [String] { analysis?.days ?? [] }
    var latest: NightAnalysis? { analysis?.latest }
    var hasNights: Bool { !(analysis?.days.isEmpty ?? true) }
    var tonight: TonightOutlook? { analysis?.tonight }
    /// Health is connected on this device (asked, available, not the demo) – with `lastRefresh` the Buddy's
    /// "stale" check (`BuddyContext.healthConnected`).
    var healthConnected: Bool { !isDemo && healthAsked && (health?.isAvailable ?? false) }
    /// The newest night with only time in bed when it is newer than every analysed night (no score; show
    /// `InBedOnlyNight.message`).
    var latestInBedOnly: InBedOnlyNight? { analysis?.latestInBedOnly }
    /// The diary's open night (in bed, not up yet), the newest one. For the brief only: it has no 18 h limit
    /// and comes from the merged nights, so the wake rules use `NightFlow.openNight` on the raw records.
    var openNight: NightLog? {
        logs.values.filter { $0.wokeAt == nil && $0.inBedAt != nil }
            .max { ($0.inBedAt ?? .distantPast) < ($1.inBedAt ?? .distantPast) }
    }

    func night(_ day: String) -> NightAnalysis? { analysis?.nights[day] }
    /// Whether `day`'s analysed night comes from Apple Health (`NightAnalysis.night`), not the diary alone.
    func hasHealthNight(_ day: String) -> Bool { analysis?.nights[day]?.night != nil }
    /// The wake days whose analysed night comes from Apple Health – `WakeContext.healthNightDays` ("opened"
    /// counts on a morning that has one).
    var healthNightDays: Set<String> {
        Set((analysis?.nights ?? [:]).compactMap { $0.value.night != nil ? $0.key : nil })
    }

    /// Whether Apple Health is the usual source of the nights: at least `minimum` of the `days` wake days
    /// before `day` (default: today) have a Health night. The defaults are `NightMessagePlan.healthIsUsual`'s
    /// 3 of 7, counted the same way. Then Serena's message waits for today's Health night rather than going
    /// out first with diary figures that Health replaces later.
    func usualSourceIsHealth(days: Int = NightMessagePlan.usualHealthWindow,
                             minimum: Int = NightMessagePlan.usualHealthNights, before day: String? = nil) -> Bool {
        guard days > 0 else { return minimum <= 0 }
        let nights = analysis?.nights ?? [:]
        let day = day ?? clock.day(Date())
        return (1...days).filter { nights[clock.day(day, adding: -$0)]?.night != nil }.count >= minimum
    }
    /// A wake day for which a source wrote only time in bed (never scored).
    func inBedOnly(_ day: String) -> InBedOnlyNight? { analysis?.inBedOnly[day] }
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
        SerenaBrief.make(analysis: analysis, story: latest.flatMap { story($0.wakeDay) },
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
        // Demo and tour practice data never reach the real widgets, the watch or Hera.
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

    /// Saves fresh records; days in the range Health no longer has are removed from the cache. A fresh night
    /// without overnight values keeps those the cache had for the same night (`keepingVitals(of:)`).
    private func store(_ fresh: [HealthDayRecord], from: String, to: String) {
        let byDay = Dictionary(fresh.map { ($0.wakeDay, $0.keepingVitals(of: records[$0.wakeDay])) },
                               uniquingKeysWith: { _, last in last })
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
    /// The analysis was recomputed (widgets, watch, notifications and the Hera file follow).
    static let serenaAnalysisChanged = Notification.Name("at.binisoft.serena.analysisChanged")
}
