#if os(iOS)
import Foundation
import CoreData
import Observation
import SwiftData
import UIKit
import UIKit.UIGestureRecognizerSubclass
import BinisoftKit
import SerenaCore

// The iPhone's wake-up detection (docs/HERA.md): the morning's first sign of being up, for Hera's wake.json
// (HeraDelivery) and Serena's own night message (NightMessenger). SerenaCore decides what counts (`WakeRules`);
// this class feeds it the raw diary, the analysis and the alarm state, keeps the result and tells the others.
//
// The state stays on this device: UserDefaults.standard, never the synced settings, key-value storage or CloudKit
// (Shared/Models.swift stays as it is). It holds only times of signs Serena saw herself, never an Apple Health
// value. iPhone only, the contract with Hera; never in the demo, the tour, previews, tests or with an in-memory
// store. Logs go to category "wake" and name kinds and days, never times or values.

extension Notification.Name {
    /// The wake-up state changed (a sign, a clear) or the watch snooze changed (wake.json's `nextAlarm`): wake.json
    /// and the night message follow.
    static let serenaWakeChanged = Notification.Name("at.binisoft.serena.wakeChanged")
    /// The stop intent ran while no wake-up detection runs: a model from a launch before the first unlock checks
    /// whether Serena's data can be read now (`AppModel`).
    static let serenaCheckUnlocked = Notification.Name("at.binisoft.serena.checkUnlocked")
}

/// Records the morning's signs of being up and keeps `WakeState` (one wake day at a time).
///
/// Where signs come from:
/// - `record(_:)`: signs the app handled itself. That covers the watch's alarm stop and its "Ich bin wach" or
///   check-in events, the iPhone alarm seen through AlarmKit's updates (only rings without the stop intent),
///   "Ich bin wach" on the iPhone (only when it closed a night) and a saved check-in. The caller closes the diary.
/// - `drainInbox()`: iPhone alarm stops from `SerenaAlarmStopIntent`, which may run in a launch where nothing else
///   can be read. `onAlarmStop` lets the app end the open night at the stop.
/// - `appBecameActive(at:)` and `userInteracted(at:)`: Serena opened in the morning. It counts only at the first
///   touch in Serena (`TouchObserver`), never by time in front alone: the shortest Auto-Lock is 30 s and "Nie"
///   exists, so a phone put down with Serena open stays in front. Unlocking straight into Serena, Control Center
///   or Face ID don't count either (`onOpened`).
/// - CloudKit imports: a night closed on another device, the watch's own close or an iPad tap
///   (`WakeRules.syncedSign`). That covers lost watch events and older watch builds.
///
/// Clears: `clear(wakeDay:at:)` (watch snooze, undo), `wentToBed(at:)` ("Ins Bett" again within three hours), and
/// the diary itself: a part that is open again after a sync.
///
/// After every save and import the diary is compared with the state (`WakeRules.reconciled`). Nights of the wake
/// day that are still open since before the wake-up, such as another device's "Ins Bett" that arrived later, are
/// closed at the wake-up through `closeNight`. Otherwise Heute would stay in "Gute Nacht" for up to 18 hours.
@MainActor
@Observable
final class WakeService {
    static let stateKey = "serena.wake.state.v1"
    /// Keeps a background launch (the stop intent, a watch message) alive this long after a sign, until the Hera
    /// pass, the Health read and the night message that follow have taken their own background tasks.
    nonisolated static let backgroundHold: Duration = .seconds(25)
    /// Quiet time before the diary is compared again. Saves come in bursts, and an undo reopens a night and
    /// clears the state in one go: comparing in between would close the night again.
    nonisolated static let reconcileDelay: Duration = .milliseconds(500)
    /// After a CloudKit import ends, the main context needs a moment to show the imported records.
    nonisolated static let importDelay: Duration = .seconds(1)

    /// The service that runs: the stop intent hands its sign over through it. Nil before `start` and in launches
    /// that don't start it (demo, tour, iPad, before the first unlock after a restart). Then the sign waits in the
    /// inbox for the next start.
    static weak var current: WakeService?

    /// Whether this instance may record anything: an iPhone with the real store and settings.
    let isEnabled: Bool
    /// The device's wake-up state. The night message reads it (`NightMessenger`'s `wake` closure).
    private(set) var state = WakeState()
    /// The last moment in this run when the person touched Serena in front (window up, app active). The night
    /// message uses it as "the person saw the night".
    private(set) var lastInteractionAt: Date?

    /// Every sign that changed the state, from any source. The app reads Health once
    /// (`analysis.refreshForWake(at:)`).
    @ObservationIgnored var onAccepted: ((WakeSign) -> Void)?
    /// An iPhone alarm stop from the stop intent, whether it changed the state or not (AlarmKit's updates may have
    /// reported the same stop). The app ends the open night at `sign.at` with origin `.alarm`, stops the night
    /// sounds and offers the check-in. It must not fail on a night that is already closed (`store.wakeUp` returns
    /// nil). Not called for signs passed to `record(_:)`: their caller does that itself.
    @ObservationIgnored var onAlarmStop: ((WakeSign) -> Void)?
    /// Serena opened in the morning was accepted as a sign. The Bool says whether it may also close the open diary
    /// night: on an alarm morning not before the ring time (`WakeRules.openedClosesDiary`). The app closes the
    /// night at `sign.at` with an undo toast.
    @ObservationIgnored var onOpened: ((WakeSign, Bool) -> Void)?
    /// The person touched Serena for the first time since it came to the front; the moment of the touch. The app
    /// tells the night message (`NightMessenger.markSeen`).
    @ObservationIgnored var onInteracted: ((Date) -> Void)?
    /// Ends the open record with this id at the given time (origin `.alarm` after an alarm stop, nil keeps the
    /// record's origin). Returns false when the record is gone or already closed. AppModel sets it to
    /// `store.closeNight(id:at:origin:)`. Without it no night is closed.
    @ObservationIgnored var closeNight: ((UUID, Date, NightOrigin?) -> Bool)?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let analysis: AnalysisStore
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private weak var alarms: AlarmService?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var importTask: Task<Void, Never>?
    /// Wake-ups of the recent raw records as this device last saw them, by record id. A record whose wake-up
    /// differs after a CloudKit import was closed on another device. Own saves update it at once, so this
    /// iPhone's own closes never come back as signs.
    @ObservationIgnored private var seenWakeUps: [UUID: Date] = [:]
    /// When Serena last became active with the window up; nil while it isn't in front.
    @ObservationIgnored private var activeSince: Date?
    /// The person touched Serena since it came to the front (`userInteracted(at:)`): one opening per activation.
    @ObservationIgnored private var touchedSinceActive = false
    /// A touched opening that didn't count yet (no Apple Health night read yet). It is asked again on every
    /// recompute while Serena stays in front, for up to `WakeRules.openedCandidateWindow`.
    @ObservationIgnored private var candidate: WakeSign?
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var backgroundEnd: Task<Void, Never>?

    /// - Parameters:
    ///   - alarms: the alarm service, for a running watch snooze. Its end is wake.json's `nextAlarm`, and the
    ///     ring time before which "opened" doesn't close the diary.
    ///   - isEnabled: false for the demo, the tour and previews. The service also stays off on the iPad, in tests
    ///     and with an in-memory store.
    init(settings: SettingsStore, analysis: AnalysisStore, container: ModelContainer, alarms: AlarmService? = nil,
         isEnabled: Bool) {
        let real = !settings.isEphemeral && !analysis.isDemo && !ThaliaDelivery.isPreviewOrTest
            && !container.configurations.contains { $0.isStoredInMemoryOnly }
        self.settings = settings
        self.analysis = analysis
        self.container = container
        self.alarms = alarms
        self.isEnabled = isEnabled && real && UIDevice.current.userInterfaceIdiom == .phone
    }

    // MARK: Reading

    /// The wake-up Serena knows of: its day and time.
    var awake: (day: String, at: Date)? {
        guard let day = state.day, let at = state.awakeAt else { return nil }
        return (day, at)
    }

    /// wake.json at `now`, or nil when this device writes none (iPad, demo, not started): HeraDelivery then
    /// removes the file.
    func heraFile(now: Date = Date()) -> HeraWakeFile? {
        guard isRunning else { return nil }
        return WakeRules.file(state, context: context(now: now), clock: clock)
    }

    // MARK: Starting

    /// Loads the state, starts listening, then drains the inbox on the next main-actor turn. Call once, also from
    /// a background launch, and only when protected data can be read (`ProtectedData.isAvailable()`, checked here
    /// again). Before the first unlock UserDefaults and the store read empty, and a state saved from that would
    /// drop the real one.
    func start() {
        guard isEnabled, !started else { return }
        guard ProtectedData.isAvailable() else {
            AppLog.notice("Wake: protected data can't be read yet, not started", category: "wake")
            return
        }
        started = true
        loadState()
        WakeService.current = self
        let center = NotificationCenter.default
        // Own saves: SerenaStore posts `.serenaDataChanged`; Undo saves the main context directly.
        observers.append(center.addObserver(forName: .serenaDataChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.diaryChanged() }
        })
        observers.append(center.addObserver(forName: ModelContext.didSave, object: container.mainContext,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.diaryChanged() }
        })
        // Nights from the other devices: after the CloudKit import ends.
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { self?.importSoon() }
        })
        // A Health night read while Serena is in front may let a waiting opening count.
        observers.append(center.addObserver(forName: .serenaAnalysisChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkCandidate() }
        })
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.leftFront() }
            })
        }
        // Once the run loop is up: `start` may run before `UIApplication` exists (from the app's init).
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.remember(self.rawNights())
            self.drainInbox()
            self.reconcileSoon()
        }
        AppLog.info("Wake: started", category: "wake")
    }

    private var isRunning: Bool { isEnabled && started }

    // MARK: Signs and clears

    /// Records a sign the app handled itself (it closes the diary, if at all). Returns true when the state
    /// changed; calling it again with the same sign returns false. Signs that don't count are dropped quietly:
    /// stale, ahead, outside their kind's window, earlier than the day's last clear, or later than a wake-up
    /// that is older than five minutes.
    @discardableResult
    func record(_ sign: WakeSign) -> Bool {
        guard isRunning else { return false }
        return accept(sign, from: "app")
    }

    /// Clears the wake-up of `wakeDay` at `at`: the watch snooze, the undo of an automatic close. Ignored when it
    /// is earlier than the wake-up it would clear (a snooze delivered after the stop), stale or for an older day.
    /// Posts `.serenaWakeChanged` in every case, so wake.json's `nextAlarm` follows a snooze. When it reopens a
    /// night (undo), call this first: a comparison in between would close the night again.
    @discardableResult
    func clear(wakeDay: String, at: Date) -> Bool {
        guard isRunning else { return false }
        guard let next = WakeRules.cleared(state, wakeDay: wakeDay, at: at, now: Date()) else {
            NotificationCenter.default.post(name: .serenaWakeChanged, object: nil)
            return false
        }
        commit(next, reason: "cleared")
        return true
    }

    /// "Ins Bett" at `at`, on the iPhone or the watch. It clears the wake-up only when the diary continues the
    /// night that just ended (within three hours of the wake-up and before 12:00), so a 10:30 nap leaves it.
    /// Call it BEFORE the store saves "Ins Bett": the rule needs the diary as it was. A new night for the same
    /// wake day is cleared once it is saved, through the diary comparison.
    @discardableResult
    func wentToBed(at: Date) -> Bool {
        guard isRunning else { return false }
        guard let next = WakeRules.wentToBed(state, at: at, nights: rawNights(), now: Date(), clock: clock) else {
            return false
        }
        commit(next, reason: "cleared, back to bed")
        return true
    }

    /// Takes the signs the stop intent left in the inbox file, oldest first: every launch that starts the service,
    /// and the intent itself when the service runs. Each fresh alarm stop also goes to `onAlarmStop`.
    func drainInbox() {
        guard isRunning else { return }
        let signs = WakeInbox.drain()
        guard !signs.isEmpty else { return }
        holdBackgroundTime()
        let now = Date()
        for sign in signs.sorted(by: { $0.at < $1.at }) {
            accept(sign, from: "the stop intent", now: now)
            guard sign.kind.isAlarm, now.timeIntervalSince(sign.at) <= WakeRules.staleAfter else { continue }
            onAlarmStop?(sign)
        }
    }

    /// One sign through the rules; on a change it is saved and announced, and the diary is compared again.
    @discardableResult
    private func accept(_ sign: WakeSign, from source: String, now: Date = Date()) -> Bool {
        let day = WakeRules.signDay(sign, clock: clock)
        guard let next = WakeRules.accept(sign, state: state, context: context(now: now, day: day), clock: clock) else {
            return false
        }
        commit(next, reason: "\(sign.kind.rawValue) from \(source)")
        onAccepted?(sign)
        reconcileSoon()
        return true
    }

    /// Takes a new state: saves it, tells wake.json and the night message, and keeps a background launch alive for
    /// them.
    private func commit(_ next: WakeState, reason: String) {
        state = next
        saveState()
        AppLog.info("Wake: \(reason) (\(next.day ?? "no day"))", category: "wake")
        holdBackgroundTime()
        NotificationCenter.default.post(name: .serenaWakeChanged, object: nil)
    }

    // MARK: Opened in the morning

    /// Serena became active with the window up (AppModel, from `didBecomeActive` once the window is up). Nothing
    /// counts yet: the opening waits for the first touch (`userInteracted(at:)`). Leaving the front (lock, Control
    /// Center, the app switcher) drops it.
    func appBecameActive(at: Date = Date()) {
        guard isRunning else { return }
        candidate = nil
        activeSince = at
        touchedSinceActive = false
    }

    /// A touch in Serena (`TouchObserver` on the window, from AppModel): someone who taps or scrolls is up. The
    /// first touch since Serena came to the front is the opening, at the touch's own time – the activation may
    /// lie hours back when Auto-Lock is "Nie". Later touches of the same activation change nothing.
    func userInteracted(at: Date = Date()) {
        guard isRunning, activeSince != nil, !touchedSinceActive,
              UIApplication.shared.applicationState == .active else { return }
        touchedSinceActive = true
        lastInteractionAt = at
        onInteracted?(at)
        candidate = WakeSign(kind: .opened, at: at)
        checkCandidate()
    }

    /// The waiting opening, through the rules again (at the touch and on every recompute). Dropped once Serena
    /// left the front or the candidate window has passed.
    private func checkCandidate() {
        guard isRunning, let sign = candidate else { return }
        let now = Date()
        guard UIApplication.shared.applicationState == .active,
              now.timeIntervalSince(sign.at) <= WakeRules.openedCandidateWindow else {
            candidate = nil
            return
        }
        let context = context(now: now, day: WakeRules.signDay(sign, clock: clock))
        guard let next = WakeRules.accept(sign, state: state, context: context, clock: clock) else { return }
        candidate = nil
        commit(next, reason: "opened")
        onAccepted?(sign)
        onOpened?(sign, WakeRules.openedClosesDiary(sign, context: context, clock: clock))
        reconcileSoon()
    }

    private func leftFront() {
        activeSince = nil
        touchedSinceActive = false
        candidate = nil
    }

    // MARK: The diary

    /// An own save: the wake-ups seen so far follow at once (they are this iPhone's, not signs from another
    /// device), then the diary is compared after the quiet time.
    private func diaryChanged() {
        guard isRunning else { return }
        remember(rawNights())
        reconcileSoon()
    }

    /// Takes the import's closes after `importDelay`. A CloudKit push can launch Serena in the background: the
    /// background task keeps the process until then, else the next launch would note the imported closes as seen
    /// (`remember`) before they were taken as signs.
    private func importSoon() {
        guard isRunning else { return }
        holdBackgroundTime()
        importTask?.cancel()
        importTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: WakeService.importDelay)
            guard !Task.isCancelled, let self else { return }
            self.importTask = nil
            self.takeSyncedSigns()
        }
    }

    /// Records that came in closed through CloudKit: the watch's own close (origin "alarm"), an iPad's "Ich bin
    /// wach". Each is a sign at its wake-up when that lies in the morning window. Diary times are the person's
    /// own, never Apple Health values.
    private func takeSyncedSigns() {
        guard isRunning else { return }
        let nights = recent(rawNights())
        let value = settings.value
        let arrived = nights
            .filter { log in log.wokeAt.map { seenWakeUps[log.id] != $0 } ?? false }
            .sorted { ($0.wokeAt ?? .distantPast) < ($1.wokeAt ?? .distantPast) }
        for log in arrived {
            guard let sign = WakeRules.syncedSign(log, settings: value, clock: clock) else { continue }
            accept(sign, from: "sync")
        }
        remember(nights)
        reconcileSoon()
    }

    private func reconcileSoon() {
        guard isRunning else { return }
        reconcileTask?.cancel()
        reconcileTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: WakeService.reconcileDelay)
            guard !Task.isCancelled, let self else { return }
            self.reconcileTask = nil
            self.reconcile()
        }
    }

    /// The diary against the wake-up (raw records, never the analysis' merged nights). Back in bed within three
    /// hours clears it. Otherwise nights of the wake day still open since before the wake-up are closed where
    /// `WakeRules.closing` says. An "opened" before the alarm's ring time closes nothing until the alarm is
    /// stopped (`WakeState.alarmStopAt`): the person may go back to sleep, and the alarm's stop ends the night –
    /// also a night of another device that arrives later through iCloud.
    private func reconcile() {
        guard isRunning, let day = state.day, let awake = state.awakeAt else { return }
        let now = Date()
        let nights = rawNights()
        let result = WakeRules.reconciled(state, nights: nights, now: now, clock: clock)
        if let next = result.state {
            commit(next, reason: "cleared, the diary is open again")
            return
        }
        guard !result.closed.isEmpty, let closeNight, let close = WakeRules.closing(state) else { return }
        if state.by == .opened, state.alarmStopAt == nil {
            let sign = WakeSign(kind: .opened, at: awake, wakeDay: day)
            let context = context(now: now, day: day, nights: nights)
            guard WakeRules.openedClosesDiary(sign, context: context, clock: clock) else { return }
        }
        for log in result.closed {
            if closeNight(log.id, log.wokeAt ?? close.at, close.origin) {
                AppLog.info("Wake: a night that came in later was closed at the wake-up (\(day))", category: "wake")
            }
        }
    }

    /// Notes the wake-ups of the recent records as seen.
    private func remember(_ nights: [NightLog]) {
        var seen: [UUID: Date] = [:]
        for log in recent(nights) {
            if let woke = log.wokeAt { seen[log.id] = woke }
        }
        seenWakeUps = seen
    }

    /// Records of yesterday's wake day and later: older ones can't hold a sign (`WakeRules.staleAfter`).
    private func recent(_ nights: [NightLog]) -> [NightLog] {
        let yesterday = clock.day(clock.day(Date()), adding: -1)
        return nights.filter { $0.wakeDay >= yesterday }
    }

    // MARK: Inputs

    private var clock: DayClock { analysis.clock }

    /// The diary as raw records, open parts included (`WakeContext.nights`).
    private func rawNights() -> [NightLog] {
        SerenaStore(context: container.mainContext, clock: clock).nights().map(\.log)
    }

    /// What the rules need besides the state. `day`: the wake day a sign is about, for its snooze. Without one,
    /// the snooze that hasn't rung yet (wake.json's `nextAlarm`).
    private func context(now: Date, day: String? = nil, nights: [NightLog]? = nil) -> WakeContext {
        let snooze = day.flatMap { alarms?.snoozeUntil(wakeDay: $0) } ?? alarms?.runningSnoozeUntil(now: now)
        let healthNights = analysis.analysis?.nights.values.filter { $0.night != nil } ?? []
        let healthDays = Set(healthNights.map(\.wakeDay))
        return WakeContext(settings: settings.value, nights: nights ?? rawNights(), healthNightDays: healthDays,
                           now: now, snoozeUntil: snooze)
    }

    // MARK: Background launches

    /// Keeps a background launch alive for `backgroundHold` after the latest sign (no-op in the foreground).
    private func holdBackgroundTime() {
        guard UIApplication.shared.applicationState == .background else { return }
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Wake") { [weak self] in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
        }
        backgroundEnd?.cancel()
        backgroundEnd = Task { @MainActor [weak self] in
            try? await Task.sleep(for: WakeService.backgroundHold)
            guard !Task.isCancelled else { return }
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        backgroundEnd?.cancel()
        backgroundEnd = nil
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: State

    private func loadState() {
        guard let data = UserDefaults.standard.data(forKey: Self.stateKey) else { return }
        guard let saved = try? JSONDecoder().decode(WakeState.self, from: data) else {
            AppLog.warning("Wake: the saved state can't be read, starting without one", category: "wake")
            return
        }
        state = saved
    }

    private func saveState() {
        guard isRunning, let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: Self.stateKey)
    }
}

// MARK: - Protected data

/// Whether this launch can read what is protected "until the first unlock": the SwiftData store, UserDefaults, the
/// Hera folder. After a restart that is false until the iPhone has been unlocked once, and an alarm stopped on the
/// lock screen can launch Serena then. Such a launch must start no service: the store opens only in memory and
/// UserDefaults read empty, so a sync would cancel the person's alarms as orphans and save empty state over the
/// real one.
///
/// Checked with a tiny sentinel file of that protection class in Application Support, not with
/// `UIApplication.isProtectedDataAvailable`. That flag is about complete protection and is false whenever the
/// iPhone is locked, which is the usual case at an alarm stop. The file also works before `UIApplication` exists
/// (from the app's init) and off the main thread. Once true it stays true until the next restart, which ends the
/// process.
enum ProtectedData {
    static let sentinelName = "serena.protected-data"

    /// Reads the sentinel, writing it when it is missing or broken. True when either works.
    static func isAvailable() -> Bool {
        let manager = FileManager.default
        // No Application Support folder at all can't happen on iOS; this check must never keep the app from working.
        guard let folder = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return true }
        let url = folder.appendingPathComponent(sentinelName)
        if manager.fileExists(atPath: url.path), (try? Data(contentsOf: url)) != nil { return true }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            // Creating a file of this class fails before the first unlock as well.
            try Data([1]).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }
}

// MARK: - The stop intent's inbox

/// The signs `SerenaAlarmStopIntent` leaves for the WakeService. The intent may run before the first unlock, when
/// UserDefaults can't be read or written. So this is a small JSON file in Application Support (private to Serena,
/// not the App Group), written without file protection (`FileProtectionType.none`). It holds only kind, time and
/// wake day of each stop, never an Apple Health value. It is drained at the next start of the service; stale
/// signs are dropped, and it never grows past `maxSigns`.
enum WakeInbox {
    static let fileName = "serena.wake-inbox.json"
    static let maxSigns = 32

    /// Appends `sign`. Called from the stop intent.
    static func add(_ sign: WakeSign, now: Date = Date()) {
        guard let url = fileURL() else { return }
        var signs = read(url).filter { isFresh($0, now: now) }
        signs.append(sign)
        if signs.count > maxSigns { signs.removeFirst(signs.count - maxSigns) }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(signs).write(to: url, options: [.atomic, .noFileProtection])
        } catch {
            AppLog.warning("Wake: the alarm stop isn't kept for later: \(error.localizedDescription)", category: "wake")
        }
    }

    /// Takes every fresh sign and removes the file.
    static func drain(now: Date = Date()) -> [WakeSign] {
        guard let url = fileURL(), FileManager.default.fileExists(atPath: url.path) else { return [] }
        let signs = read(url)
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            // Read again at the next drain: the same signs then change nothing.
            AppLog.warning("Wake: the inbox isn't removed: \(error.localizedDescription)", category: "wake")
        }
        return signs.filter { isFresh($0, now: now) }
    }

    private static func fileURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(fileName)
    }

    private static func read(_ url: URL) -> [WakeSign] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WakeSign].self, from: data)) ?? []
    }

    private static func isFresh(_ sign: WakeSign, now: Date) -> Bool {
        now.timeIntervalSince(sign.at) <= WakeRules.staleAfter
    }
}

// MARK: - Touches

/// Tells about every touch in a window without taking part in it: it fails at once, never cancels or delays a
/// touch and never prevents another recognizer, so buttons, lists, sheets and scrolling work as before. The
/// morning opening counts only after a touch (`WakeService.userInteracted(at:)`): time in front alone isn't a
/// sign, the screen may just not have locked. It reports to the running service (`WakeService.current`), so an
/// observer added for an earlier model (the reopen after a launch before the first unlock) still reaches it.
final class TouchObserver: UIGestureRecognizer {
    /// Adds one observer to every window of the app's scenes that has none yet (sheets are presented in the
    /// same window, so they are covered). Cheap: call it at every activation.
    static func install() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows) {
            guard !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchObserver }) else { continue }
            let observer = TouchObserver(target: nil, action: nil)
            observer.cancelsTouchesInView = false
            observer.delaysTouchesBegan = false
            observer.delaysTouchesEnded = false
            window.addGestureRecognizer(observer)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        WakeService.current?.userInteracted()
        // Out of the way at once: it never recognizes anything.
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
#endif
