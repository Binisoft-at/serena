import Foundation
import Observation
import SwiftUI
import UIKit
import AlarmKit
import UserNotifications
import BinisoftKit
import SerenaCore

/// What Serena attaches to its AlarmKit alarms: the morning and the ring's role.
struct SerenaAlarmMetadata: AlarmMetadata {
    var wakeDay: String
    var role: String
}

/// The iPhone side of Serena's alarm: rings with AlarmKit (through Silent and Focus), the wind-down
/// reminders as local notifications, and the hand-off with the watch's smart alarm.
///
/// The phone's rings come from `AlarmPlanner.rings(on: .phone, …)` with the same ids (and UUIDs) the watch
/// computes, so both devices agree without talking. Every sync diffs the wanted rings against the alarms
/// AlarmKit already holds and only cancels or adds what changed. When the watch reports that its alarm was
/// stopped, the iPhone backup of that morning is cancelled; when the watch couldn't arm, the iPhone rings.
///
/// Demo launches, the tour and previews (`isEnabled == false`) never call AlarmKit or the notification
/// center; `nextAlarm` still follows the settings.
///
/// Every iPhone ring carries `SerenaAlarmStopIntent` as its stop intent, so a stop on the lock screen reaches
/// Serena's wake-up detection even when Serena isn't running. Rings armed by a build without it are armed again
/// once in the foreground (`configVersion`).
///
/// Nothing is synced or saved while the saved state can't be read (`ensureState`): before the first unlock after
/// a restart UserDefaults read empty, and a sync from that would cancel the person's alarms as orphans and save the
/// empty state over the real one.
@MainActor
@Observable
final class AlarmService {
    static let stateKey = "serena.alarms.state.v1"
    static let reminderPrefix = "serena.winddown."
    /// The wind-down reminders' thread. Tapping one opens the evening routine (the app's notification
    /// router keys on it), so it stays "serena.winddown".
    static let reminderThread = "serena.winddown"
    /// Evenings ahead that get a wind-down reminder.
    static let reminderDays = 7
    /// Alarm tint: Serena's brand indigo (`Palette.brand`), as a fixed colour – AlarmKit stores it. The white
    /// "Stopp" label on it has a contrast of 7.7 : 1.
    static let tint = Color(hex: 0x4D46A6)
    /// How the alarms are built: 2 = with `SerenaAlarmStopIntent`. Rings armed with an older configuration are
    /// armed again once (`migrateConfiguration`).
    static let configVersion = 2
    /// Arming a ring again (cancel, then schedule) happens only this long before it rings at the earliest: a
    /// failed schedule close to the ring time would lose the alarm until the next sync.
    static let migrationLead: TimeInterval = 30 * 60

    let isEnabled: Bool
    /// AlarmKit may ring on this iPhone.
    private(set) var isAuthorized = false
    /// The person said no in the system prompt (only Settings can change it now).
    private(set) var isDenied = false
    /// The iPhone rings AlarmKit holds for the coming mornings, in time order.
    private(set) var phoneRings: [AlarmRing] = []
    /// Set when the watch reported that it couldn't arm its alarm (German, for the alarm screen).
    private(set) var watchProblem: String?

    /// Called with the wake day when an iPhone alarm that was ringing has gone, for rings without the stop intent
    /// (armed by an older build, or on the iPad, which records no wake signs). The app ends the open night there
    /// (`store.wakeUp(origin: .alarm)`). A ring with the stop intent reports a real Stop through it; one that just
    /// ends (unattended, dismissed otherwise) is no sign of being up.
    @ObservationIgnored var onAlarmStopped: ((String) -> Void)?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private weak var analysis: AnalysisStore?
    @ObservationIgnored private weak var watch: WatchLink?
    @ObservationIgnored private var state = AlarmServiceState()
    /// The saved state was read (or there was none). Until then nothing is synced or saved (`ensureState`).
    @ObservationIgnored private var stateLoaded = false
    /// Why the state isn't loaded was logged once.
    @ObservationIgnored private var refusalLogged = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var authorizationTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var needsResync = false
    @ObservationIgnored private var pendingAsk = false
    /// Alarms that were ringing at the last update.
    @ObservationIgnored private var alertingIDs = Set<UUID>()
    /// Alarms this service stopped or cancelled itself (not the person pressing Stop).
    @ObservationIgnored private var cancelledByService = Set<UUID>()
    /// Rings armed with the stop intent in this run – scheduled by this build or armed again
    /// (`migrateConfiguration`) – so a later foreground sync before the migration is done leaves them alone, and
    /// their end isn't taken for a stop (`process`).
    @ObservationIgnored private var rearmedIDs = Set<UUID>()

    init(settings: SettingsStore, isEnabled: Bool) {
        self.settings = settings
        self.isEnabled = isEnabled
        guard isEnabled else {
            // Demo, tour and previews: nothing to allow, nothing scheduled.
            isAuthorized = true
            return
        }
        _ = ensureState()
        applyAuthorization(AlarmManager.shared.authorizationState)
    }

    // MARK: Reading

    /// The next morning that rings (computed from the synced settings, also in demo launches).
    var nextAlarm: AlarmOccurrence? {
        AlarmPlanner.nextAlarm(settings: settings.value, now: Date(), clock: .current)
    }

    /// The iPhone should ring but AlarmKit isn't allowed yet.
    var needsPermission: Bool {
        isEnabled && !isAuthorized && settings.value.alarmDevices.usesPhone
    }

    /// The alarm should ring on the watch, but Serena isn't installed there.
    var watchAppMissing: Bool {
        guard isEnabled, let watch else { return false }
        return settings.value.alarmDevices.usesWatch && !watch.isWatchAppInstalled
    }

    /// The end of the watch snooze of `wakeDay`, also once it has rung (nil without one). The wake-up detection
    /// takes the alarm's ring time from it: "opened" before then doesn't close the diary.
    func snoozeUntil(wakeDay: String) -> Date? {
        state.snoozes[wakeDay]?.until
    }

    /// The end of the watch snooze that hasn't rung yet, the earliest if there are several; nil without one. While
    /// it runs it is wake.json's `nextAlarm`: the plan's next alarm is already tomorrow's.
    func runningSnoozeUntil(now: Date = Date()) -> Date? {
        state.snoozes.values.map(\.until).filter { $0 > now }.min()
    }

    // MARK: Starting

    /// Starts observing settings, day changes, the foreground and AlarmKit, then syncs once.
    func start(analysis: AnalysisStore, watch: WatchLink) {
        self.analysis = analysis
        self.watch = watch
        guard isEnabled, !started else { return }
        started = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.serenaSettingsChanged, .serenaAnalysisChanged, .NSCalendarDayChanged,
                                          UIApplication.willEnterForegroundNotification]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleSync(ask: false) }
            })
        }
        authorizationTask = Task { [weak self] in
            for await authorization in AlarmManager.shared.authorizationUpdates {
                self?.applyAuthorization(authorization)
            }
        }
        updatesTask = Task { [weak self] in
            for await alarms in AlarmManager.shared.alarmUpdates {
                self?.process(alarms)
            }
        }
        scheduleSync(ask: false, delay: .milliseconds(800))
    }

    // MARK: Actions

    /// Asks for AlarmKit (and, with the wind-down reminder or the night message on, notification) permission,
    /// then syncs.
    func requestAuthorization() async -> Bool {
        guard isEnabled else { return isAuthorized }
        do {
            let authorization = try await AlarmManager.shared.requestAuthorization()
            applyAuthorization(authorization)
        } catch {
            AppLog.warning("Alarm permission not requested: \(error.localizedDescription)", category: "alarms")
            applyAuthorization(AlarmManager.shared.authorizationState)
        }
        if settings.value.windDownReminder || settings.value.nightMessage {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            if status == .notDetermined || status == .provisional {
                do {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                } catch {
                    AppLog.warning("Notification permission not requested: \(error.localizedDescription)", category: "alarms")
                }
                state.reminderSignature = []
            }
        }
        AppLog.info("Alarm permission: \(isAuthorized ? "allowed" : "not allowed")", category: "alarms")
        scheduleSync(ask: false, delay: .zero)
        return isAuthorized
    }

    /// Brings the iPhone alarms and reminders in line with the settings. Called after "Ins Bett" and other
    /// things the person did, so it may show the AlarmKit permission prompt once.
    func reschedule() {
        scheduleSync(ask: true, delay: .milliseconds(100))
    }

    /// What the watch reported about its smart alarm.
    func handle(_ event: WatchEvent) {
        guard isEnabled else { return }
        guard ensureState() else {
            AppLog.notice("Watch event \(event.kind.rawValue) not handled: the alarm state can't be read yet", category: "alarms")
            return
        }
        let clock = DayClock.current
        let day = event.wakeDay
        let occurrence = AlarmPlanner.occurrence(day, settings: settings.value, clock: clock)
        let fallbackID = Self.fallbackRingID(wakeDay: day)
        switch event.kind {
        case .alarmStopped, .smartWake:
            // Stopped on the watch: the iPhone stays silent that morning. The stop's time is kept, so a snooze
            // that arrives after it (by `transferUserInfo`, the stop by `sendMessage`) re-arms nothing.
            if event.kind == .alarmStopped { state.stoppedAt[day] = max(state.stoppedAt[day] ?? event.at, event.at) }
            var rings: [AlarmRing] = []
            if let occurrence {
                rings = AlarmPlanner.ringsToCancel(occurrence, stoppedOn: .watch, snooze: state.snoozes[day])
            } else if let snooze = state.snoozes[day] {
                rings = snooze.rings
            }
            let ids = rings.filter { $0.device == .phone }.map(\.id) + [fallbackID]
            stopPhoneRings(ids, wakeDay: day)
            state.fallbackDays.removeAll { $0 == day }
            if event.kind == .alarmStopped { state.snoozes[day] = nil }
            clearWatchProblem(for: day)
            AppLog.info("Watch alarm \(event.kind.rawValue) (\(day)) – iPhone backup cancelled", category: "alarms")
        case .alarmSnoozed:
            if let stopped = state.stoppedAt[day], event.at < stopped {
                // Delivered after the later stop: the alarm is over, nothing rings again.
                AppLog.info("Watch snooze (\(day)) ignored: it came after the later stop", category: "alarms")
                return
            }
            guard let occurrence else { break }
            let previous = state.snoozes[day]
            let snooze = AlarmPlanner.snooze(occurrence, at: event.at, count: (previous?.count ?? 0) + 1, clock: clock)
            let previousRings: [AlarmRing] = previous?.rings ?? []
            var old = (occurrence.rings + previousRings).filter { $0.device == .phone }.map(\.id)
            old.append(fallbackID)
            stopPhoneRings(old, wakeDay: day)
            state.snoozes[day] = snooze
            AppLog.info("Watch alarm snoozed (\(day)) – \(snooze.text)", category: "alarms")
        case .alarmFailed:
            // The watch couldn't arm: make sure the iPhone rings that morning.
            if !state.fallbackDays.contains(day) { state.fallbackDays.append(day) }
            let message = "Die Apple Watch konnte den Wecker nicht stellen. Dein iPhone klingelt zur Sicherheit."
            watchProblem = message
            state.watchProblem = message
            state.watchProblemDay = day
            AppLog.warning("Watch alarm not armed (\(day)): \(event.detail ?? event.reason ?? "no reason")", category: "alarms")
        case .alarmScheduled:
            state.fallbackDays.removeAll { $0 == day }
            clearWatchProblem(for: day)
            AppLog.info("Watch alarm armed (\(day))", category: "alarms")
        case .alarmFired:
            AppLog.info("Watch alarm ringing (\(day))", category: "alarms")
        case .wokeUp, .wentToBed, .answered:
            // Wake-up signs for the wake-up detection and the Buddy's answers (AppModel); the alarms stay as they
            // are.
            return
        }
        saveState()
        scheduleSync(ask: false, delay: .zero)
        if event.kind == .alarmSnoozed || event.kind == .alarmStopped {
            // The snooze end is wake.json's `nextAlarm` while it runs.
            NotificationCenter.default.post(name: .serenaWakeChanged, object: nil)
        }
    }

    // MARK: Sync

    private func scheduleSync(ask: Bool, delay: Duration = .milliseconds(400)) {
        guard isEnabled else { return }
        if ask { pendingAsk = true }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            self?.syncTask = nil
            await self?.runSync()
        }
    }

    /// One sync at a time; a request during a sync runs another one right after it.
    private func runSync() async {
        guard !isSyncing else {
            needsResync = true
            return
        }
        isSyncing = true
        repeat {
            needsResync = false
            let ask = pendingAsk
            pendingAsk = false
            await performSync(ask: ask)
        } while needsResync
        isSyncing = false
    }

    private func performSync(ask: Bool) async {
        guard ensureState() else { return }
        let now = Date()
        let clock = DayClock.current
        prune(now: now, clock: clock)
        let wanted = wantedPhoneRings(now: now, clock: clock)
        await syncAlarms(wanted, ask: ask, now: now)
        await syncReminders(now: now, clock: clock)
        saveState()
    }

    /// The rings the iPhone should hold: the plan's, the snoozes' and the safety rings for mornings the
    /// watch couldn't arm – minus everything cancelled after the watch was stopped.
    private func wantedPhoneRings(now: Date, clock: DayClock) -> [AlarmRing] {
        let value = settings.value
        let excluded = Set(state.excluded.keys)
        var rings = AlarmPlanner.rings(on: .phone, settings: value, now: now, excluding: excluded, clock: clock)
        for snooze in state.snoozes.values {
            rings += snooze.rings.filter { $0.device == .phone && $0.at > now && !excluded.contains($0.id) }
        }
        for day in state.fallbackDays {
            guard let occurrence = AlarmPlanner.occurrence(day, settings: value, clock: clock),
                  occurrence.ring(on: .phone) == nil else { continue }
            let delay = Double(max(1, value.phoneBackupDelayMinutes)) * 60
            let ring = AlarmRing(id: Self.fallbackRingID(wakeDay: day), device: .phone, role: .backup,
                                 at: occurrence.wakeAt.addingTimeInterval(delay))
            if ring.at > now, !excluded.contains(ring.id) { rings.append(ring) }
        }
        var seen = Set<String>()
        return rings
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    private func syncAlarms(_ wanted: [AlarmRing], ask: Bool, now: Date) async {
        let manager = AlarmManager.shared
        if ask, !wanted.isEmpty, manager.authorizationState == .notDetermined {
            do {
                applyAuthorization(try await manager.requestAuthorization())
            } catch {
                AppLog.warning("Alarm permission not requested: \(error.localizedDescription)", category: "alarms")
            }
        }
        applyAuthorization(manager.authorizationState)
        // Scheduling without permission would show the prompt at a random moment – the alarm screen asks.
        guard isAuthorized else {
            phoneRings = []
            return
        }
        let existing: [Alarm]
        do {
            existing = try manager.alarms
        } catch {
            AppLog.warning("Alarms not read: \(error.localizedDescription)", category: "alarms")
            return
        }
        let wantedByUUID = Dictionary(wanted.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        var scheduled: [AlarmRing] = []
        var orphans: [UUID] = []
        // Only alarms waiting to ring – one that is ringing right now is never touched here.
        for alarm in existing where alarm.state == .scheduled {
            guard var ring = wantedByUUID[alarm.id] ?? state.scheduled.first(where: { $0.uuid == alarm.id }) else {
                orphans.append(alarm.id)
                continue
            }
            if case .fixed(let date)? = alarm.schedule {
                if abs(date.timeIntervalSince(ring.at)) >= 1 { ring.at = date }
            } else {
                ring.at = .distantPast
            }
            scheduled.append(ring)
        }
        let diff = AlarmPlanner.diff(scheduled: scheduled, wanted: wanted)
        for id in orphans + diff.cancel.map(\.uuid) {
            do {
                try manager.cancel(id: id)
            } catch {
                AppLog.warning("Alarm not cancelled: \(error.localizedDescription)", category: "alarms")
            }
        }
        var failed = Set<String>()
        for ring in diff.schedule {
            do {
                _ = try await manager.schedule(id: ring.uuid, configuration: configuration(for: ring))
                rearmedIDs.insert(ring.uuid)
            } catch {
                failed.insert(ring.id)
                AppLog.error("Alarm \(ring.id) not scheduled: \(error.localizedDescription)", category: "alarms")
            }
        }
        let lost = await migrateConfiguration(scheduled, diff: diff, wanted: wantedByUUID, now: now)
        if !diff.isEmpty || !orphans.isEmpty {
            AppLog.info("iPhone alarms: \(diff.cancel.count + orphans.count) cancelled, "
                        + "\(diff.schedule.count - failed.count) scheduled", category: "alarms")
        }
        let active = wanted.filter { !failed.contains($0.id) && !lost.contains($0.id) }
        remember(active, now: now)
        phoneRings = active
    }

    /// An AlarmKit alarm for one ring: a German title and a Stop button. No snooze on the iPhone in 1.0
    /// (that's the watch's), so no countdown and no Live Activity. The stop intent runs in Serena's process when
    /// the person stops it, also when Serena isn't running, and records the wake-up.
    private func configuration(for ring: AlarmRing) -> AlarmManager.AlarmConfiguration<SerenaAlarmMetadata> {
        let title: LocalizedStringResource
        switch ring.role {
        case .main:
            title = "Guten Morgen"
        case .backup, .snooze:
            title = "Zeit aufzustehen"
        }
        let stop = AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(title: title, stopButton: stop)
        let wakeDay = Self.wakeDay(ofRing: ring.id) ?? ""
        let metadata = SerenaAlarmMetadata(wakeDay: wakeDay, role: ring.role.rawValue)
        let attributes = AlarmAttributes<SerenaAlarmMetadata>(presentation: AlarmPresentation(alert: alert),
                                                              metadata: metadata, tintColor: Self.tint)
        let stopIntent = SerenaAlarmStopIntent(alarmID: ring.uuid, wakeDay: wakeDay)
        return AlarmManager.AlarmConfiguration<SerenaAlarmMetadata>.alarm(schedule: .fixed(ring.at), attributes: attributes,
                                                                          stopIntent: stopIntent)
    }

    /// Rings armed by a build before `configVersion` have no stop intent, so a stop on the lock screen would go
    /// unnoticed. They are armed again once with this build's configuration (same id, same time): only in the
    /// foreground, where a failed schedule is noticed and retried at the next sync, and only for rings more than
    /// `migrationLead` ahead. Closer ones ring as they are. Rings the diff just cancelled or scheduled already have
    /// the new configuration. Done once nothing was left out and nothing failed; else again at the next
    /// foreground sync. Returns the rings that were cancelled but couldn't be armed again.
    private func migrateConfiguration(_ scheduled: [AlarmRing], diff: AlarmRingDiff, wanted: [UUID: AlarmRing],
                                      now: Date) async -> Set<String> {
        guard state.configVersion != Self.configVersion,
              UIApplication.shared.applicationState == .active else { return [] }
        let manager = AlarmManager.shared
        let touched = Set((diff.cancel + diff.schedule).map(\.uuid)).union(rearmedIDs)
        let old = scheduled.filter { !touched.contains($0.uuid) }
        let due = old.filter { $0.at > now.addingTimeInterval(Self.migrationLead) }
        var rearmed = 0
        var problems = 0
        var lost = Set<String>()
        for ring in due {
            let target = wanted[ring.uuid] ?? ring
            do {
                try manager.cancel(id: ring.uuid)
            } catch {
                // Still armed the old way: it rings, only without the stop intent.
                problems += 1
                AppLog.warning("Alarm \(ring.id) not re-armed: \(error.localizedDescription)", category: "alarms")
                continue
            }
            do {
                _ = try await manager.schedule(id: ring.uuid, configuration: configuration(for: target))
                rearmedIDs.insert(ring.uuid)
                rearmed += 1
            } catch {
                problems += 1
                lost.insert(ring.id)
                AppLog.error("Alarm \(ring.id) not scheduled again: \(error.localizedDescription)", category: "alarms")
            }
        }
        let skipped = old.count - due.count
        if skipped == 0, problems == 0 { state.configVersion = Self.configVersion }
        AppLog.info("iPhone alarms with the stop intent: \(rearmed) armed again, \(skipped) left as they are "
                    + "(ringing within 30 min), \(problems) failed", category: "alarms")
        return lost
    }

    /// Stops (ringing) or cancels (waiting) the given rings and keeps them from coming back.
    private func stopPhoneRings(_ ids: [String], wakeDay: String) {
        for id in ids { state.excluded[id] = wakeDay }
        guard isAuthorized else { return }
        let uuids = Set(ids.map { AlarmID.uuid($0) })
        let manager = AlarmManager.shared
        let existing: [Alarm]
        do {
            existing = try manager.alarms
        } catch {
            AppLog.warning("Alarms not read: \(error.localizedDescription)", category: "alarms")
            return
        }
        for alarm in existing where uuids.contains(alarm.id) {
            do {
                if alarm.state == .alerting {
                    try manager.stop(id: alarm.id)
                    cancelledByService.insert(alarm.id)
                } else {
                    try manager.cancel(id: alarm.id)
                }
            } catch {
                AppLog.warning("Alarm not stopped: \(error.localizedDescription)", category: "alarms")
            }
        }
    }

    // MARK: AlarmKit updates

    /// Notices a ring that was ringing and is gone. For a ring without the stop intent that is the only way to
    /// hear of the person pressing Stop. A ring with it (`hasStopIntent`) reports a real Stop through the intent,
    /// so its end here is ignored: an alarm that ends on its own or is dismissed otherwise must not record a
    /// wake-up for someone who slept through it.
    private func process(_ alarms: [Alarm]) {
        let alerting = Set(alarms.filter { $0.state == .alerting }.map(\.id))
        let present = Set(alarms.map(\.id))
        let finished = alertingIDs.subtracting(alerting).subtracting(present)
        alertingIDs = alerting
        for id in finished {
            if cancelledByService.remove(id) != nil { continue }
            guard let ring = state.scheduled.first(where: { $0.uuid == id }),
                  let day = Self.wakeDay(ofRing: ring.id) else { continue }
            if hasStopIntent(id) {
                AppLog.info("iPhone alarm ended (\(day)); a stop comes through its stop intent", category: "alarms")
                continue
            }
            AppLog.info("iPhone alarm stopped (\(day))", category: "alarms")
            onAlarmStopped?(day)
        }
        let now = Date()
        phoneRings = state.scheduled
            .filter { present.contains($0.uuid) && $0.at > now }
            .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    /// The ring was armed with `SerenaAlarmStopIntent` and the stop intent records the sign: on the iPhone with the
    /// wake-up detection running (`WakeService.current`), once every ring was moved to `configVersion`, or for a
    /// ring armed in this run. The iPad records no wake signs, and without a running service (an in-memory store)
    /// the intent's sign reaches nobody, so their stops still come from here.
    private func hasStopIntent(_ id: UUID) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, WakeService.current != nil else { return false }
        return state.configVersion == Self.configVersion || rearmedIDs.contains(id)
    }

    private func applyAuthorization(_ authorization: AlarmManager.AuthorizationState) {
        isAuthorized = authorization == .authorized
        isDenied = authorization == .denied
    }

    // MARK: Wind-down reminders

    private struct Reminder {
        let id: String
        let at: Date
        let body: String
    }

    /// "Deine Abendroutine kann beginnen" at the wind-down time of the coming evenings, replaced on every
    /// sync. Calm on purpose: the plan's times, no promise and no pressure.
    private func syncReminders(now: Date, clock: DayClock) async {
        let wanted = settings.value.windDownReminder ? reminders(now: now, clock: clock) : []
        // The text is part of the signature, so a new wording or a changed wake time replaces pending ones.
        let signature = wanted.map { "\($0.id)@\(Int($0.at.timeIntervalSince1970))|\($0.body)" }
        guard signature != state.reminderSignature else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: state.reminderIDs)
        state.reminderIDs = []
        state.reminderSignature = []
        guard !wanted.isEmpty else { return }
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            // Quiet delivery without a prompt until the person allows more on the alarm screen.
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound, .provisional])
            } catch {
                AppLog.warning("Notification permission not requested: \(error.localizedDescription)", category: "alarms")
            }
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for reminder in wanted {
            let content = UNMutableNotificationContent()
            content.title = "Deine Abendroutine kann beginnen"
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = Self.reminderThread
            let parts = clock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
            do {
                try await center.add(request)
                state.reminderIDs.append(reminder.id)
            } catch {
                AppLog.warning("Wind-down reminder not added: \(error.localizedDescription)", category: "alarms")
            }
        }
        state.reminderSignature = signature
    }

    /// Tonight's wind-down from the analysis, the evenings after it from the plan and tonight's need.
    private func reminders(now: Date, clock: DayClock) -> [Reminder] {
        let value = settings.value
        let tonight = analysis?.tonight
        let latency = analysis?.analysis?.typicalLatencyMinutes ?? BedtimeAdvisor.defaultLatencyMinutes
        let need = Double(tonight?.need.totalMinutes ?? value.sleepGoalMinutes)
        let first = tonight?.wakeDay ?? AlarmPlanner.comingWakeDay(settings: value, now: now, clock: clock)
        let openNights = analysis?.logs.values.filter { $0.wokeAt == nil && $0.inBedAt != nil } ?? []
        let openDays = Set(openNights.map(\.wakeDay))
        var list: [Reminder] = []
        for offset in 0..<Self.reminderDays {
            let wakeDay = clock.day(first, adding: offset)
            guard !openDays.contains(wakeDay) else { continue }
            let plan: NightPlan
            let recommendation: BedtimeRecommendation?
            if offset == 0, let tonight, tonight.wakeDay == wakeDay, let planned = tonight.bedtime {
                plan = tonight.plan
                recommendation = planned
            } else {
                plan = value.plan(wakeDay: wakeDay, clock: clock)
                recommendation = BedtimeAdvisor.recommend(plan: plan, needMinutes: need, latencyMinutes: latency,
                                                          settings: value, clock: clock)
            }
            guard let recommendation, recommendation.windDownAt > now else { continue }
            list.append(Reminder(id: Self.reminderPrefix + wakeDay, at: recommendation.windDownAt,
                                 body: Self.reminderBody(recommendation, alarmOn: plan.alarmOn, clock: clock)))
        }
        return list
    }

    /// "Licht aus um 22:30, Wecker um 06:45." – without an alarm that morning "Aufwachen gegen 06:45".
    static func reminderBody(_ recommendation: BedtimeRecommendation, alarmOn: Bool, clock: DayClock) -> String {
        let lightsOut = SerenaFormat.clock(recommendation.lightsOut, clock: clock)
        let wake = SerenaFormat.clock(recommendation.wake, clock: clock)
        return alarmOn ? "Licht aus um \(lightsOut), Wecker um \(wake)." : "Licht aus um \(lightsOut), Aufwachen gegen \(wake)."
    }

    // MARK: State

    private func clearWatchProblem(for day: String) {
        guard state.watchProblemDay == nil || state.watchProblemDay == day else { return }
        state.watchProblem = nil
        state.watchProblemDay = nil
        watchProblem = nil
    }

    /// Drops what belongs to mornings before yesterday.
    private func prune(now: Date, clock: DayClock) {
        let yesterday = clock.day(clock.day(now), adding: -1)
        state.excluded = state.excluded.filter { $0.value >= yesterday }
        state.snoozes = state.snoozes.filter { $0.key >= yesterday }
        state.fallbackDays = state.fallbackDays.filter { $0 >= yesterday }
        state.stoppedAt = state.stoppedAt.filter { $0.key >= yesterday }
        state.scheduled = state.scheduled.filter { $0.at > now.addingTimeInterval(-36 * 3600) }
        if let day = state.watchProblemDay, day < yesterday {
            state.watchProblem = nil
            state.watchProblemDay = nil
            watchProblem = nil
        }
    }

    /// Keeps the rings scheduled now and the recent ones (to recognise a ringing alarm when it's stopped).
    private func remember(_ active: [AlarmRing], now: Date) {
        let activeIDs = Set(active.map(\.id))
        let recent = state.scheduled.filter { !activeIDs.contains($0.id) && $0.at <= now }
        state.scheduled = recent + active
    }

    /// Only once the saved state was read: never empty state over a real one.
    private func saveState() {
        guard isEnabled, stateLoaded, let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: Self.stateKey)
    }

    /// Reads the saved state once protected data can be read, and tells whether the service may sync and save.
    /// Before the first unlock after a restart UserDefaults read empty, so an empty state then would be a wrong
    /// one: wait. A state that is there but can't be read is never overwritten either; it is read again at every
    /// try. Each field decodes on its own, so that only happens to data that isn't a JSON object at all.
    private func ensureState() -> Bool {
        guard isEnabled else { return false }
        if stateLoaded { return true }
        guard ProtectedData.isAvailable() else {
            logRefusal("Alarm state not read: protected data isn't available yet (before the first unlock)")
            return false
        }
        switch Self.loadState() {
        case .missing:
            state = AlarmServiceState()
        case .loaded(let saved):
            state = saved
        case .unreadable:
            logRefusal("Alarm state can't be read: nothing is synced or saved")
            return false
        }
        stateLoaded = true
        watchProblem = state.watchProblem
        let now = Date()
        phoneRings = state.scheduled.filter { $0.at > now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        return true
    }

    private func logRefusal(_ message: String) {
        guard !refusalLogged else { return }
        refusalLogged = true
        AppLog.warning(message, category: "alarms")
    }

    private enum LoadedState {
        case missing
        case loaded(AlarmServiceState)
        case unreadable
    }

    private static func loadState() -> LoadedState {
        guard let data = UserDefaults.standard.data(forKey: stateKey) else { return .missing }
        guard let state = try? JSONDecoder().decode(AlarmServiceState.self, from: data) else { return .unreadable }
        return .loaded(state)
    }

    /// The safety ring for a morning the watch couldn't arm (only when the plan has no iPhone ring).
    /// `nonisolated`: pure text helpers, also used by `AlarmsText` (not main-actor-isolated).
    nonisolated static func fallbackRingID(wakeDay: String) -> String {
        "serena.alarm." + wakeDay + ".phone-fallback"
    }

    /// "serena.alarm.2026-11-23.phone-backup" → "2026-11-23".
    nonisolated static func wakeDay(ofRing id: String) -> String? {
        let prefix = "serena.alarm."
        guard id.hasPrefix(prefix) else { return nil }
        let day = String(id.dropFirst(prefix.count).prefix(10))
        return BinisoftExchange.isDay(day) ? day : nil
    }
}

/// What the alarm service keeps between launches (UserDefaults, this device only).
private struct AlarmServiceState: Codable {
    /// Rings handed to AlarmKit (recent ones too, to recognise a stop).
    var scheduled: [AlarmRing] = []
    /// Ring ids that must not ring again (watch stopped or snoozed), with their wake day.
    var excluded: [String: String] = [:]
    /// The current snooze per wake day.
    var snoozes: [String: AlarmSnooze] = [:]
    /// Mornings the watch couldn't arm.
    var fallbackDays: [String] = []
    var reminderIDs: [String] = []
    var reminderSignature: [String] = []
    var watchProblem: String?
    var watchProblemDay: String?
    /// The `AlarmService.configVersion` the armed rings were moved to; nil: armed by an older build. Optional, and
    /// every field decodes on its own: a state saved by an older build always reads.
    var configVersion: Int?
    /// When the watch alarm was stopped, per wake day: a snooze from before it (delivered late) is ignored.
    var stoppedAt: [String: Date] = [:]

    enum CodingKeys: String, CodingKey {
        case scheduled, excluded, snoozes, fallbackDays, reminderIDs, reminderSignature, watchProblem, watchProblemDay
        case configVersion, stoppedAt
    }
}

extension AlarmServiceState {
    /// Lenient: a field that is missing or can't be read keeps its default, so no field of a newer or older build
    /// throws the whole state away (that would cancel the alarms as orphans). Only data that isn't a JSON object
    /// fails.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func field<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        scheduled = field(.scheduled, [])
        excluded = field(.excluded, [:])
        snoozes = field(.snoozes, [:])
        fallbackDays = field(.fallbackDays, [])
        reminderIDs = field(.reminderIDs, [])
        reminderSignature = field(.reminderSignature, [])
        watchProblem = field(.watchProblem, nil as String?)
        watchProblemDay = field(.watchProblemDay, nil as String?)
        configVersion = field(.configVersion, nil as Int?)
        stoppedAt = field(.stoppedAt, [:])
    }
}
