#if os(iOS)
import Foundation
import Observation
import SwiftData
import UIKit
import UserNotifications
import BinisoftKit
import SerenaCore

// Serena's own message about the night (docs/NIGHT-MESSAGE.md): one local notification on the iPhone a few
// minutes after waking – score, how long, when, the sleep bank. Hera sends the one morning message in the
// normal case; Serena sends hers only when Hera's morning.json says Hera won't (`HeraMorningReader`).
//
// SerenaCore decides everything (`NightMessagePlan.decide`, `NightMessageText.make`); this class only fills
// the input from the app and iOS and applies the decision with UNUserNotificationCenter. The text holds Apple
// Health values, so it lives only in the request iOS keeps on the device: Serena stores no copy and no hash,
// and the record in UserDefaults holds flags and a counter, never a time (`NightMessageRecord`). Every pass
// compares with the title and body iOS returns for the pending or delivered request.
//
// iPhone only (an iPad would post a second message next to the phone's), and never from the demo, the tour,
// previews, tests or an in-memory store: those don't touch the notification centre at all. The logs (category
// "notifications") name the day and the action, never a value or a time of the night.

/// Plans, replaces and withdraws Serena's message about the night.
///
/// There are no timers: whenever Serena runs – the alarm stop intent, a watch event, a HealthKit delivery, an
/// opening – a pass schedules the request `serena.night.<day>` ahead with the best content at that moment
/// (UNTimeIntervalNotificationTrigger, or a nil trigger when it is due), and every later pass decides again:
/// replace the pending request, replace the delivered one silently, withdraw, or leave it.
///
/// Triggers (after `debounce` of quiet): a wake sign or clear (`.serenaWakeChanged`), every recompute of the
/// analysis (Health, diary, settings), every settings change, the app coming to the front and the day change.
/// In the background a pass holds a background task ("Night message") until it is done.
@MainActor
@Observable
final class NightMessenger {
    /// The day's `NightMessageRecord`, device-only (UserDefaults.standard, never the synced settings).
    static let stateKey = "serena.nightMessage.state.v1"
    /// Quiet time after a trigger: a sign, the diary close and the recompute come within a second.
    nonisolated static let debounce: Duration = .milliseconds(500)
    nonisolated static let logCategory = "notifications"

    /// Whether this instance may touch the notification centre: an iPhone with the real store and settings
    /// (not the demo, the tour, a preview, a test or an in-memory store).
    let isEnabled: Bool
    /// Notification permission at the last pass; nil before the first.
    private(set) var authorization: UNAuthorizationStatus?
    /// What Hera's morning.json said at the last pass with the setting on; nil while it is off.
    private(set) var heraDecision: HeraMorningDecision?
    /// When the newest of Serena's night messages still in Notification Center was delivered (any day) – for
    /// "Zuletzt: heute, 06:54". Gone once the person clears it: Serena keeps no time of her own.
    private(set) var lastDelivered: Date?

    @ObservationIgnored private let analysis: AnalysisStore
    @ObservationIgnored private let settings: SettingsStore
    /// The device's wake state (WakeService), read at every pass.
    @ObservationIgnored private let wakeState: @MainActor () -> WakeState?
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Why `isEnabled` is false, for the status line: the demo or the tour …
    @ObservationIgnored private let isDemo: Bool
    /// … or an iPhone whose store fell back to memory (nothing is kept, so nothing is sent).
    @ObservationIgnored private let isMemoryStore: Bool
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var categoryTask: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var started = false
    /// The wake day `markSeen` was called for, while Serena has stayed in front since (cleared when it
    /// resigns active). Passes meanwhile count as "seen" once the day's scored night exists – it may only
    /// appear after the opening closed the diary night or Health was read.
    @ObservationIgnored private var inFront: String?
    /// The last time the person touched Serena (in front, window up) while the day's scored night existed.
    /// Memory only: once a pass has turned it into `NightMessageRecord.seen`, the record keeps it.
    @ObservationIgnored private var seen: (day: String, at: Date)?
    /// Held while a pass is due or running in the background.
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// - Parameters:
    ///   - isEnabled: false for the demo, the tour and previews; the class also checks the device and the
    ///     store itself.
    ///   - wake: the device's wake state as WakeService keeps it (one wake day at a time). A closure, so this
    ///     class only depends on Core's `WakeState`.
    init(analysis: AnalysisStore, settings: SettingsStore, container: ModelContainer, isEnabled: Bool,
         wake: @escaping @MainActor () -> WakeState?) {
        let demo = settings.isEphemeral || analysis.isDemo
        let inMemory = container.configurations.contains { $0.isStoredInMemoryOnly }
        let real = isEnabled && !demo && !ThaliaDelivery.isPreviewOrTest && !inMemory
        self.analysis = analysis
        self.settings = settings
        self.wakeState = wake
        self.isDemo = demo
        self.isMemoryStore = inMemory && !demo && !ThaliaDelivery.isPreviewOrTest
        // iPhone only: the contract with Hera and the wake signs are the phone's, and an iPad on the same
        // account would post a second message.
        self.isEnabled = real && UIDevice.current.userInterfaceIdiom == .phone
    }

    // MARK: Settings

    /// The line under "Mitteilung zur Nacht" in Settings (German); nil when there is nothing to say.
    var statusText: String? {
        guard isEnabled else {
            if isDemo { return "In der Demo kommt keine Mitteilung." }
            if isMemoryStore, UIDevice.current.userInterfaceIdiom == .phone {
                return "Ohne festen Speicher kommt keine Mitteilung."
            }
            return nil
        }
        guard settings.value.nightMessage, let authorization else { return nil }
        if heraDecision == .heraSends { return "Hera schickt dir die Mitteilung zu deiner Nacht." }
        switch authorization {
        case .denied:
            return "Mitteilungen für Serena sind in den iOS-Einstellungen ausgeschaltet."
        case .notDetermined, .provisional:
            // A background pass asks only for quiet delivery, which needs no prompt.
            return "Die Mitteilung kommt leise in die Mitteilungszentrale. Erlaube Mitteilungen, damit sie auch "
                + "auf dem Sperrbildschirm erscheint."
        default:
            guard let lastDelivered else { return nil }
            return "Zuletzt: " + NightMessenger.stampFormatter.string(from: lastDelivered)
        }
    }

    /// Whether Settings offers "Mitteilungen erlauben" under the status line: the setting is on and permission is
    /// undecided or only quiet (`requestFullPermission` then shows the system prompt).
    var mayAskForFullPermission: Bool {
        guard isEnabled, settings.value.nightMessage, heraDecision != .heraSends else { return false }
        return authorization == .notDetermined || authorization == .provisional
    }

    /// Asks for full notification permission ([.alert, .sound]) when it is undecided or only quiet – call it
    /// when the person turns "Mitteilung zur Nacht" on, or taps "Mitteilungen erlauben". True when Serena may
    /// then alert.
    @discardableResult
    func requestFullPermission() async -> Bool {
        guard isEnabled else { return false }
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined || status == .provisional {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                AppLog.warning("Notification permission not requested: \(ThaliaDelivery.logText(error))",
                               category: Self.logCategory)
            }
            status = await center.notificationSettings().authorizationStatus
        }
        authorization = status
        planSoon(after: .zero)
        return status == .authorized || status == .ephemeral
    }

    // MARK: Starting

    /// Registers the category and starts listening; the first pass follows on the next main-actor turn. Call
    /// once – also from a background launch, which may never show a window.
    func start() {
        guard isEnabled, !started else { return }
        started = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.serenaWakeChanged, .serenaAnalysisChanged, .serenaSettingsChanged,
                                          UIApplication.didBecomeActiveNotification, .NSCalendarDayChanged]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.planSoon() }
            })
        }
        // Control Center, the app switcher, locking: no longer in front.
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.inFront = nil }
        })
        categoryTask = Task { await NightMessenger.registerCategory() }
        // Once the run loop is up: `start` may run before `UIApplication` exists.
        pending = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            self?.planSoon()
        }
    }

    /// The person touched Serena in front with the window up (`WakeService.userInteracted`): they see the night
    /// in the app. Time in front alone never counts – the screen may just not have locked yet. Before the message
    /// went out that withdraws it and nothing more comes that day; after it, the silent replacements end.
    /// Counts only once the day's scored night exists – also when it appears later while Serena stays in front.
    /// - Parameter day: today's wake day, `NightMessagePlan.day(now:clock:)` (the calendar day).
    func markSeen(day: String, at: Date = Date()) {
        guard isEnabled else { return }
        inFront = day
        if hasScoredNight(day) { seen = (day, at) }
        planSoon(after: .zero)
    }

    /// A pass after `delay` of quiet (a newer trigger starts the wait again).
    func planSoon(after delay: Duration = NightMessenger.debounce) {
        guard isEnabled, started else { return }
        if UIApplication.shared.applicationState == .background { beginBackgroundTask() }
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            self.runPasses()
        }
    }

    // MARK: Passes

    /// One pass at a time; a trigger meanwhile runs another one right after it. Not tied to `pending`, so a
    /// newer trigger never cancels a pass halfway through applying its decision.
    private func runPasses() {
        guard !running else {
            again = true
            return
        }
        running = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            repeat {
                self.again = false
                await self.pass()
            } while self.again
            self.running = false
            // A trigger still waiting out its quiet time keeps the background task.
            if self.pending == nil { self.endBackgroundTask() }
        }
    }

    /// Reads what iOS and Hera's file say, takes the app's state, lets `NightMessagePlan.decide` choose and
    /// applies it.
    private func pass() async {
        let clock = analysis.clock
        let day = NightMessagePlan.day(now: Date(), clock: clock)
        let wanted = settings.value.nightMessage
        // Hera's file only matters while the setting is on (off withdraws either way).
        var hera = HeraMorningDecision.serenaSends
        if wanted { hera = await NightMessenger.readHera(now: Date()) }
        var snapshot = await NightMessenger.snapshot(day: day)
        if snapshot.status == .notDetermined, wanted, hera != .heraSends, hasScoredNight(day) {
            // Quiet delivery into Notification Center needs no prompt; the full permission is asked for in
            // Settings. Only once there is something to send, so a fresh install isn't registered for nothing.
            await NightMessenger.requestQuietPermission()
            snapshot = await NightMessenger.snapshot(day: day)
        }

        // Back on the main actor after the waits: the newest analysis, wake state and settings.
        let now = Date()
        let value = settings.value
        authorization = snapshot.status
        heraDecision = wanted ? hera : nil
        lastDelivered = snapshot.lastDelivered
        let allowed = snapshot.status == .authorized || snapshot.status == .provisional || snapshot.status == .ephemeral
        let input = NightMessageInput(
            now: now, day: day, isOn: value.nightMessage && allowed, hera: hera,
            wake: NightMessenger.wake(wakeState(), day: day), night: analysis.night(day),
            healthIsUsual: NightMessagePlan.healthIsUsual(analysis.analysis?.nights ?? [:], day: day, clock: clock),
            // Persisted across launches by the analysis: a stop-intent launch knows about the read before it.
            lastHealthReadAt: analysis.lastSuccessfulRead,
            morningStart: WakeRules.morningStart(wakeDay: day, settings: value, clock: clock),
            seenAt: seenAt(day: day, now: now), record: loadRecord(),
            pending: snapshot.pending, delivered: snapshot.delivered)
        let decision = NightMessagePlan.decide(input, clock: clock)
        if !snapshot.stalePending.isEmpty {
            // Left from another day (a clock or time-zone change): a message about an old night never comes late.
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: snapshot.stalePending)
        }
        await apply(decision, day: day, hadPending: snapshot.pending != nil)
    }

    /// Applies a decision. The record is saved after a successful add (a failed add keeps the old one, so the
    /// next pass tries again – a record saying "scheduled" with nothing pending would read as "went out"), and
    /// before a withdrawal (a crash in between leaves the request pending, which the next pass sees).
    /// - Parameter hadPending: the decision replaces a request that was pending at the snapshot. If it went out
    ///   during the waits since, adding it again would post it a second time with an elapsed time, so at once
    ///   and possibly `.active`: then nothing is added and another pass decides with what iOS shows now.
    private func apply(_ decision: NightMessageDecision, day: String, hadPending: Bool) async {
        switch decision.action {
        case .none:
            saveRecord(decision.record)
        case .withdrawPending:
            saveRecord(decision.record)
            let id = NightMessage.identifier(day: day)
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
            AppLog.info("Night message withdrawn (\(day))", category: Self.logCategory)
        case .schedule(let message, let at, let quiet):
            await categoryTask?.value
            if hadPending, !(await NightMessenger.isPending(day: day)) {
                AppLog.info("Night message went out during the pass (\(day)); deciding again", category: Self.logCategory)
                again = true
                return
            }
            guard await NightMessenger.add(message, deliverAt: at, quiet: quiet) else { return }
            saveRecord(decision.record)
            AppLog.info("Night message planned (\(day), \(quiet ? "passive" : "active"))", category: Self.logCategory)
        case .replaceDelivered(let message, let firstDeliveredAt):
            await categoryTask?.value
            guard await NightMessenger.add(message, deliverAt: nil, quiet: true, firstDeliveredAt: firstDeliveredAt)
            else { return }
            saveRecord(decision.record)
            AppLog.info("Night message replaced silently (\(day), \(decision.record.replaceCount))",
                        category: Self.logCategory)
        }
    }

    /// The day's wake sign as the plan sees it. A state without `by` (written by a newer build) counts as an
    /// alarm stop: the quiet side.
    nonisolated static func wake(_ state: WakeState?, day: String) -> NightMessageWake {
        guard let state, state.day == day else { return .noSign }
        if let at = state.awakeAt { return .awake(at: at, byAlarm: state.by?.isAlarm ?? true) }
        return state.clearedAt != nil ? .cleared : .noSign
    }

    /// `seenAt` for the pass: now, while Serena is still in front since `markSeen` and the day's scored night
    /// exists; else the last such moment.
    private func seenAt(day: String, now: Date) -> Date? {
        if inFront == day, UIApplication.shared.applicationState == .active, hasScoredNight(day) {
            seen = (day, now)
        }
        guard let seen, seen.day == day else { return nil }
        return seen.at
    }

    /// The day has a night Serena would write a message about (score, metrics and need).
    private func hasScoredNight(_ day: String) -> Bool {
        guard let night = analysis.night(day), night.wakeDay == day else { return false }
        return NightMessageText.make(night, clock: analysis.clock) != nil
    }

    // MARK: Record

    private func loadRecord() -> NightMessageRecord? {
        defaults.data(forKey: Self.stateKey).flatMap { try? JSONDecoder().decode(NightMessageRecord.self, from: $0) }
    }

    private func saveRecord(_ record: NightMessageRecord) {
        guard record != loadRecord(), let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: Self.stateKey)
    }

    // MARK: Background launches

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Night message") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: iOS (off the main actor, plain values only)

    /// What iOS holds for the night messages, as plain values, so nothing of UserNotifications crosses into
    /// the main actor.
    private struct Snapshot: Sendable {
        var status: UNAuthorizationStatus
        /// The day's request while it is pending.
        var pending: NightMessagePending?
        /// The day's notification while it is in Notification Center.
        var delivered: NightMessageDelivered?
        /// Pending night messages of other days.
        var stalePending: [String]
        /// The newest night message in Notification Center (any day).
        var lastDelivered: Date?
    }

    nonisolated private static func snapshot(day: String) async -> Snapshot {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let id = NightMessage.identifier(day: day)
        let requests = await center.pendingNotificationRequests()
        let shown = await center.deliveredNotifications()
        let pending = requests.first { $0.identifier == id }.map { request in
            NightMessagePending(title: request.content.title, body: request.content.body,
                                quiet: request.content.interruptionLevel == .passive,
                                deliverAt: plannedTime(request.content.userInfo))
        }
        let delivered = shown.first { $0.request.identifier == id }.map { notification in
            NightMessageDelivered(title: notification.request.content.title, body: notification.request.content.body,
                                  deliveredAt: notification.date,
                                  firstDeliveredAt: time(notification.request.content.userInfo, NightMessage.firstDeliveredAtKey))
        }
        let stale = requests.map(\.identifier).filter { $0 != id && $0.hasPrefix(NightMessage.identifierPrefix) }
        let last = shown.filter { NightMessage.day(fromIdentifier: $0.request.identifier) != nil }.map(\.date).max()
        return Snapshot(status: status, pending: pending, delivered: delivered, stalePending: stale,
                        lastDelivered: last)
    }

    /// The planned time a pass put into userInfo (seconds since 1970); it comes back as an NSNumber.
    nonisolated private static func plannedTime(_ userInfo: [AnyHashable: Any]) -> Date? {
        time(userInfo, NightMessage.deliverAtKey)
    }

    /// A time a pass put into userInfo under `key` (seconds since 1970).
    nonisolated private static func time(_ userInfo: [AnyHashable: Any], _ key: String) -> Date? {
        (userInfo[key] as? Double).map { Date(timeIntervalSince1970: $0) }
    }

    /// Whether the day's request is still pending, right before a pass replaces it.
    nonisolated private static func isPending(day: String) async -> Bool {
        let id = NightMessage.identifier(day: day)
        return await UNUserNotificationCenter.current().pendingNotificationRequests().contains { $0.identifier == id }
    }

    /// Adds (or, with the same identifier, replaces) the day's request. `deliverAt` nil: at once (a silent
    /// replacement of the delivered one, which carries the day's first delivery in `firstDeliveredAt`). No sound,
    /// no badge, never `.timeSensitive`: the message is calm.
    nonisolated private static func add(_ message: NightMessage, deliverAt: Date?, quiet: Bool,
                                        firstDeliveredAt: Date? = nil) async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = nil
        content.threadIdentifier = NightMessage.threadIdentifier
        content.categoryIdentifier = NightMessage.categoryIdentifier
        content.interruptionLevel = quiet ? .passive : .active
        var info: [AnyHashable: Any] = [NightMessage.wakeDayKey: message.wakeDay]
        if let firstDeliveredAt { info[NightMessage.firstDeliveredAtKey] = firstDeliveredAt.timeIntervalSince1970 }
        var trigger: UNNotificationTrigger?
        if let deliverAt {
            info[NightMessage.deliverAtKey] = deliverAt.timeIntervalSince1970
            // From the moment of adding, not of the pass: the waits before may have taken a second.
            trigger = NightMessagePlan.triggerDelay(at: deliverAt, now: Date())
                .map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        }
        content.userInfo = info
        let request = UNNotificationRequest(identifier: message.identifier, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            AppLog.warning("Night message not added: \(ThaliaDelivery.logText(error))", category: logCategory)
            return false
        }
    }

    /// Quiet delivery (provisional): no prompt, Notification Center only, until the person allows more.
    nonisolated private static func requestQuietPermission() async {
        do {
            let center = UNUserNotificationCenter.current()
            _ = try await center.requestAuthorization(options: [.alert, .sound, .provisional])
        } catch {
            AppLog.warning("Notification permission not requested: \(ThaliaDelivery.logText(error))",
                           category: logCategory)
        }
    }

    /// The category "serena.night": no actions; on a lock screen without previews iOS shows "Deine Nacht"
    /// instead of the score (and hides the title, which holds it). Joined to the categories already set, so
    /// another part of the app that registers one keeps it.
    nonisolated private static func registerCategory() async {
        let center = UNUserNotificationCenter.current()
        let category = UNNotificationCategory(identifier: NightMessage.categoryIdentifier, actions: [],
                                              intentIdentifiers: [],
                                              hiddenPreviewsBodyPlaceholder: NightMessage.hiddenPreviewsPlaceholder,
                                              options: [])
        var categories = await center.notificationCategories()
        categories = categories.filter { $0.identifier != category.identifier }
        categories.insert(category)
        center.setNotificationCategories(categories)
    }

    /// Hera's decision from `<group>/Hera/morning.json`. Blocking file access, so off the main actor. Without
    /// the App Group (unsigned builds) there is no Hera to send: Serena sends.
    nonisolated private static func readHera(now: Date) async -> HeraMorningDecision {
        await Task.detached(priority: .utility) { () -> HeraMorningDecision in
            guard let group = HeraDelivery.groupFolder() else { return .serenaSends }
            return HeraMorningReader.read(groupFolder: group, now: now)
        }.value
    }

    // MARK: Taps

    /// The wake day of one of Serena's night-message identifiers ("serena.night.2026-12-23"); nil otherwise.
    nonisolated static func wakeDay(fromIdentifier identifier: String) -> String? {
        NightMessage.day(fromIdentifier: identifier)
    }

    /// The wake day a tapped night message is about: userInfo's "wakeDay" when it is a day, else the
    /// identifier's. Nonisolated, so the router takes the plain String before it hops to the main actor.
    nonisolated static func wakeDay(of request: UNNotificationRequest) -> String? {
        if let day = request.content.userInfo[NightMessage.wakeDayKey] as? String, BinisoftExchange.isDay(day) {
            return day
        }
        return wakeDay(fromIdentifier: request.identifier)
    }

    /// "heute, 06:54" (de_AT, relative).
    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}
#endif
