import Foundation
import Observation
import SwiftData
import HealthKit
import WatchKit
import BinisoftKit
import SerenaCore

/// The watch's own Schlafwert: this morning's night read from the watch's Apple Health store
/// (`WatchHealthReader`), scored with the iPhone's `ScoreBasis` (`WatchScore`, the same number as the iPhone's),
/// so the score is on the wrist and on the face right after waking up – with the iPhone locked on the nightstand
/// or not around at all. The iPhone's own value takes over once it has read the same night
/// (`SerenaBrief.merged`).
///
/// - Cache: the result (`ownBrief`) is kept in the watch's UserDefaults ("serena.watch.ownBrief", device-only,
///   never the synced store) and loaded synchronously at launch, so the first frame and the complications show
///   the cached face at once. The Health records stay in memory only.
/// - When it reads Health: at launch, when the app comes to the front (unless this morning's Health night is
///   there and the last read is recent), right after the alarm was stopped or "Ich bin wach", in the background
///   refresh scheduled by `WatchScoreSchedule` (shortly after the morning's wake time, then a chain until the
///   night is in) and on HealthKit's sleep observer (at once in the front, at most hourly in the background:
///   watchOS caps sleep deliveries there).
///   A new brief from the iPhone (a new basis), a diary or a settings change only recompute.
/// - After a new value `onChange` publishes the complications at once and, with the app in the background, asks
///   for a fresh snapshot when the home's face changed (`WatchModel.publishInBackground`).
/// - Never in demo launches and previews (`isEnabled: false`), and never awaited at launch: the system's
///   hand-over of an alarm session (`SerenaWatchDelegate`) must not wait for Health.
@MainActor
@Observable
final class WatchScoreEngine {
    static let shared = WatchScoreEngine()

    /// Why the engine runs; decides whether it reads Health or only recomputes.
    enum Reason: String {
        case launch, foreground, wokeUp, background, delivery, access, brief, dataChanged
    }

    /// The night the watch scored itself (`device == .watch`); nil until there is one. A night that can't be
    /// scored (no basis, nothing read) keeps the cached one.
    private(set) var ownBrief: SerenaBrief?
    /// The permission form hasn't been shown yet: the home offers it. Never in demo launches and previews.
    private(set) var needsHealthAccess = false
    /// A Health read is running.
    private(set) var isReading = false
    /// The last successful Health read in this process.
    private(set) var lastRead: Date?
    /// The watch has this morning's night from Health but no basis from the iPhone that serves it (the iPhone app
    /// not opened for more than `ScoreBasis.reachDays` days, or not on the new build yet): no number of its own, so
    /// the home says the night is in and the iPhone is needed once – not "Keine Messung".
    private(set) var waitsForBasis = false

    /// Called on the main actor after `ownBrief` changed.
    @ObservationIgnored var onChange: (() -> Void)?
    /// The home's face with its alarm and open night (`WatchModel.face(at:)`); nil = the face the system's picture
    /// of the app shows or is about to show (the snapshot asked for, else the last one taken, else the face last
    /// published). A background refresh asks for a new snapshot when the face now differs from it, a change of
    /// the clock alone included.
    @ObservationIgnored var homeFace: ((Date?) -> BriefFace?)?

    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var settings: SettingsStore?
    @ObservationIgnored private var link: WatchLink?
    @ObservationIgnored private var reader: WatchHealthReader?
    /// The last read's records (yesterday and today), in memory only.
    @ObservationIgnored private var records: [HealthDayRecord]?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var wantsRun = false
    @ObservationIgnored private var wantsRead = false
    @ObservationIgnored private var readStartedAt: Date?
    /// The running read has asked Health for its samples: samples saved from now on may be missing from it.
    @ObservationIgnored private var isQuerying = false
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var scheduledFor: Date?

    /// Coming to the front reads again after this long even when this morning's Health night is there.
    static let foregroundReadAge: TimeInterval = 15 * 60
    /// A read asked for this soon after another one started sees the same data: it isn't repeated.
    static let rereadGap: TimeInterval = 10
    /// Without records in memory (a launch in the background), a recompute tries a read at most this often.
    static let retryGap: TimeInterval = 60
    /// The background refresh's tag (`WKApplicationRefreshBackgroundTask.userInfo`).
    static let refreshTag = "serena.score"

    private init() {}

    // MARK: Setup

    /// Call once at launch, before the first frame: loads the cached night (synchronously, it is small). Demo
    /// launches and previews pass `isEnabled: false` – nothing is read, cached or scheduled then.
    func configure(container: ModelContainer, settings: SettingsStore, link: WatchLink, isEnabled: Bool) {
        self.container = container
        self.settings = settings
        self.link = link
        self.isEnabled = isEnabled
        guard isEnabled else {
            ownBrief = nil
            needsHealthAccess = false
            return
        }
        if ownBrief == nil { ownBrief = Self.cachedOwnBrief() }
    }

    /// The first read, started from the launch and never awaited there.
    func start() {
        guard isEnabled, !started else { return }
        started = true
        let reader = WatchHealthReader()
        guard reader.isAvailable else {
            AppLog.notice("Watch Health not available: the watch scores only diary nights", category: "health")
            return
        }
        self.reader = reader
        refresh(.launch)
    }

    /// Shows the system's permission form on the watch, then reads at once.
    func requestHealthAccess() async {
        guard isEnabled, let reader else { return }
        _ = await reader.requestAuthorization()
        await refresh(.access).value
    }

    // MARK: Running

    /// Recomputes, reading Health first when `reason` asks for it (see the type's notes). Runs are serial: a
    /// request while one runs is folded into one more run after it. The task ends once everything asked so far is
    /// done (a background task waits for it).
    @discardableResult
    func refresh(_ reason: Reason) -> Task<Void, Never> {
        guard isEnabled else { return Task {} }
        wantsRun = true
        if wantsToRead(reason, now: Date()) { wantsRead = true }
        if let running { return running }
        // Typed on purpose: `await self?.drain()` alone would make this a `Task<()?, Never>`.
        let task: Task<Void, Never> = Task { [weak self] in
            await self?.drain()
        }
        running = task
        return task
    }

    /// Waits at most `timeout` for the runs asked so far (the WatchConnectivity background task).
    func settle(within timeout: Duration) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while running != nil, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func wantsToRead(_ reason: Reason, now: Date) -> Bool {
        guard reader != nil else { return false }
        if isReading, let started = readStartedAt, now.timeIntervalSince(started) < Self.rereadGap {
            // Same data for every other request; but HealthKit's delivery (new samples were just saved) or a new
            // permission after the running read queried Health may bring what it missed: read once more after it.
            return isQuerying && (reason == .delivery || reason == .access)
        }
        switch reason {
        case .launch, .wokeUp, .background, .delivery, .access:
            return true
        case .foreground:
            guard records != nil, let lastRead else { return true }
            return now.timeIntervalSince(lastRead) > Self.foregroundReadAge
                || !hasHealthNight(on: DayClock.current.day(now))
        case .brief, .dataChanged:
            guard records == nil else { return false }
            return lastAttempt.map { now.timeIntervalSince($0) > Self.retryGap } ?? true
        }
    }

    private func drain() async {
        while wantsRun {
            let read = wantsRead
            wantsRun = false
            wantsRead = false
            if read { await readHealth() }
            compute(now: Date())
            scheduleNext()
        }
        running = nil
    }

    /// Reads yesterday and today. Only once the permission form was shown; a failure keeps the last records (and
    /// the cache): a locked watch reads again at the next try.
    private func readHealth() async {
        // Counts as reading from here, so requests during the permission check don't ask for a second read.
        isReading = true
        readStartedAt = Date()
        defer { isReading = false }
        guard let reader, let settings, await updateAccess(reader) else { return }
        let clock = DayClock.current
        let today = clock.day(Date())
        lastAttempt = Date()
        isQuerying = true
        defer { isQuerying = false }
        do {
            records = try await reader.records(from: clock.day(today, adding: -1), to: today, settings: settings.value,
                                               clock: clock)
            lastRead = Date()
        } catch {
            if WatchHealthReader.isLocked(error) {
                AppLog.info("Watch Health locked; keeping the cached score", category: "health")
            } else {
                AppLog.notice("Watch Health not read: \(error.localizedDescription)", category: "health")
            }
        }
    }

    /// Asks HealthKit whether the permission form is still due (the home's card), and once it isn't, starts the
    /// sleep observer with its background delivery (once per launch). True when reading makes sense.
    private func updateAccess(_ reader: WatchHealthReader) async -> Bool {
        let status = await reader.requestStatus()
        let needsAccess = status == .shouldRequest
        if needsHealthAccess != needsAccess { needsHealthAccess = needsAccess }
        guard !needsAccess else { return false }
        reader.observe { [weak self] in
            await self?.refresh(.delivery).value
        }
        return true
    }

    /// This morning's night from the last records, the diary and the iPhone's bases. Replaces the cached night
    /// when it is newer, or of the same day and not a diary-only value standing in for a Health one (a recompute
    /// without records in memory, a locked watch).
    private func compute(now: Date) {
        guard let container, let settings, let link else { return }
        let clock = DayClock.current
        let today = clock.day(now)
        let bases = link.scoreBases
        // Only this morning's diary night: `WatchScore.lastNight` reads no other day (no whole-diary fetch here).
        let logs = SerenaStore(context: container.mainContext).diaryNight(wakeDay: today).map { [$0] } ?? []
        let night = WatchScore.lastNight(wakeDay: today, records: records ?? [], logs: logs, bases: bases,
                                         settings: settings.value, clock: clock, now: now)
        let hasHealthNight = records?.contains { $0.wakeDay == today && $0.night != nil } ?? false
        let waits = hasHealthNight && ScoreBasis.best(for: today, in: bases) == nil
        if waitsForBasis != waits { waitsForBasis = waits }
        guard let night, Self.replaces(ownBrief?.lastNight, with: night) else { return }
        let brief = SerenaBrief(generatedAt: now, lastNight: night)
        guard !brief.hasSameContent(as: ownBrief) else { return }
        ownBrief = brief
        Self.cache(brief)
        // Day, basis and kind only – no minutes, no score.
        AppLog.info("Watch score for \(today) from \(night.basis?.rawValue ?? "?"), "
                    + (night.isApproximate == true ? "approximate basis" : "exact basis"), category: "health")
        onChange?()
    }

    /// Whether `new` replaces the cached night: a newer wake day, or the same one unless a Health night would give
    /// way to a diary-only one.
    static func replaces(_ old: SerenaBrief.LastNight?, with new: SerenaBrief.LastNight) -> Bool {
        guard let old else { return true }
        guard new.wakeDay == old.wakeDay else { return new.wakeDay > old.wakeDay }
        return new.basis == .health || old.basis != .health
    }

    /// The iPhone's brief with the better night of the two (`SerenaBrief.merged`), before the watch's own alarm
    /// and open night are patched in (`WatchBriefPatch`).
    func merged(now: Date) -> SerenaBrief? {
        SerenaBrief.merged(phone: link?.brief, watch: ownBrief, today: DayClock.current.day(now))
    }

    private func hasHealthNight(on day: String) -> Bool {
        merged(now: Date())?.lastNight.map { $0.wakeDay == day && $0.basis == .health } ?? false
    }

    // MARK: Background refresh

    /// Asks watchOS for the next background refresh (`WatchScoreSchedule`): shortly after this morning's anchor
    /// while its night is missing, else tomorrow's. Only one is scheduled at a time; a new one replaces it.
    func scheduleNext() {
        guard isEnabled, let container, let settings else { return }
        let now = Date()
        let clock = DayClock.current
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        // The anchors read only today's and tomorrow's diary nights.
        let store = SerenaStore(context: container.mainContext)
        let logs = [today, tomorrow].compactMap { store.diaryNight(wakeDay: $0) }
        let value = settings.value
        let next = WatchScoreSchedule.nextRefresh(
            now: now, todayHasScore: merged(now: now)?.hasSettledNight(on: today) ?? false,
            anchor: WatchScoreSchedule.anchor(wakeDay: today, logs: logs, settings: value, clock: clock),
            tomorrowAnchor: WatchScoreSchedule.anchor(wakeDay: tomorrow, logs: logs, settings: value, clock: clock),
            clock: clock)
        if let scheduledFor, scheduledFor == next, scheduledFor > now { return }
        scheduledFor = next
        let minutes = Int(next.timeIntervalSince(now) / 60)
        let tag = Self.refreshTag as NSString
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: next, userInfo: tag) { error in
            if let error {
                AppLog.notice("Watch score refresh not scheduled: \(error.localizedDescription)", category: "health")
            } else {
                AppLog.debug("Watch score refresh in \(minutes) min", category: "health")
            }
        }
    }

    /// The scheduled background refresh: schedules the next one first (so the chain survives a task that runs
    /// out of time), reads, and completes with a new snapshot when the face now differs from the picture's – read
    /// after the work, so a new night that already asked for its snapshot (`onChange`) doesn't ask twice.
    func handleBackgroundRefresh(_ task: WKApplicationRefreshBackgroundTask) {
        let completion = WatchTaskCompletion(task)
        task.expirationHandler = { completion.complete(snapshot: false) }
        guard isEnabled else {
            completion.complete(snapshot: false)
            return
        }
        let started = Date()
        let launchFace = merged(now: started)?.face(at: started, clock: .current)
        scheduleNext()
        let work = refresh(.background)
        Task { @MainActor [weak self] in
            await work.value
            let now = Date()
            let drawn = self?.homeFace?(nil) ?? launchFace
            let after = self?.homeFace?(now) ?? self?.merged(now: now)?.face(at: now, clock: .current)
            completion.complete(snapshot: drawn != after)
        }
    }

    // MARK: Cache (device-only)

    private static let ownBriefKey = "serena.watch.ownBrief"

    private static func cache(_ brief: SerenaBrief) {
        guard let data = try? JSONEncoder().encode(brief) else { return }
        UserDefaults.standard.set(data, forKey: ownBriefKey)
    }

    private static func cachedOwnBrief() -> SerenaBrief? {
        guard let data = UserDefaults.standard.data(forKey: ownBriefKey) else { return nil }
        return try? JSONDecoder().decode(SerenaBrief.self, from: data)
    }
}

/// Completes a background task exactly once, from whichever comes first: the work or the system's expiration
/// handler (any thread).
final class WatchTaskCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var task: WKRefreshBackgroundTask?

    init(_ task: WKRefreshBackgroundTask) {
        self.task = task
    }

    func complete(snapshot: Bool) {
        take()?.setTaskCompletedWithSnapshot(snapshot)
    }

    /// A snapshot task: whether the app is back at its default state (the home) and until when its picture holds
    /// (nil: no known change).
    func completeSnapshot(restoredDefaultState: Bool, expiration: Date?) {
        guard let pending = take() else { return }
        if let snapshot = pending as? WKSnapshotRefreshBackgroundTask {
            snapshot.setTaskCompleted(restoredDefaultState: restoredDefaultState,
                                      estimatedSnapshotExpiration: expiration ?? .distantFuture, userInfo: nil)
        } else {
            pending.setTaskCompletedWithSnapshot(false)
        }
    }

    private func take() -> WKRefreshBackgroundTask? {
        lock.lock()
        defer { lock.unlock() }
        let pending = task
        task = nil
        return pending
    }
}
