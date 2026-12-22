import Foundation
import Observation
import SwiftData
import WatchKit
import BinisoftKit
import SerenaCore

/// The ring the watch is armed for. Persisted, because the scheduled session outlives the app process: the system
/// relaunches the app for it (`WKApplicationDelegate.handle(_:)`).
struct WatchAlarmPlan: Codable, Equatable {
    /// The watch ring of the morning (`AlarmPlanner`), or a snoozed ring.
    var ring: AlarmRing
    var wakeDay: String
    /// The morning's alarm (for snoozing and the iPhone's backup); nil when it couldn't be planned.
    var occurrence: AlarmOccurrence?
    /// When the session starts: the smart window, or shortly before the ring.
    var startAt: Date
    /// 0 for the alarm itself, 1, 2, … for snoozed rings.
    var snoozeCount: Int
}

/// A snoozed alarm waiting to ring again.
struct WatchSnoozeRecord: Codable, Equatable {
    var occurrence: AlarmOccurrence
    var snooze: AlarmSnooze
}

/// Where the watch alarm stands (the home screen explains it).
enum WatchAlarmPhase: Equatable {
    /// Demo, preview: no real alarm.
    case off
    /// No watch alarm in the coming days.
    case none
    /// Alarms ring on the iPhone only.
    case phoneOnly
    /// The next ring is more than a day and a half away – the system can't schedule it yet.
    case waiting(Date)
    /// The plan changed while the app wasn't open; scheduling needs the app in front.
    case needsOpen(Date)
    /// The session is scheduled; the date is the wake time.
    case scheduled(Date)
    /// The session runs and watches for movement or a rising pulse; rings by the date at the latest.
    case watching(Date)
    case ringing
    /// Snoozed until the date.
    case snoozed(Date)
    /// The system refused the session (the text says why); the iPhone takes over.
    case failed(String)
}

/// One line about the alarm for the home screen.
struct WatchAlarmStatus: Equatable {
    let text: String
    let symbol: String
    let isWarning: Bool
}

/// The smart alarm on the wrist: one scheduled `WKExtendedRuntimeSession` (background mode "alarm") per ring.
///
/// - Plans the next watch ring from the synced settings (`AlarmPlanner.rings(on: .watch)`) and schedules the session
///   with `start(at:)` at the smart window's start. watchOS keeps one scheduled session at a time and only lets an
///   app schedule or cancel it while the app is in front – so a changed plan waits for the next time Serena is open
///   (`needsOpen`), and the iPhone is told (`alarmFailed`) so its own alarm stays.
/// - When the session runs: accelerometer → `ActivityCounter` → `SmartWakeEngine` (minimum sleep from the settings,
///   sleep start from the open diary night); when the watch notices movement or a rising pulse, or at the wake time,
///   it rings with the gentle haptic ramp (`GentleWakePlan`) through `notifyUser(hapticType:repeatHandler:)`. It
///   never claims a sleep stage: movement and pulse are hints, not a measurement.
/// - Stop ends the open night (origin `.alarm`) and offers the check-in; Schlummern schedules a new session for the
///   snooze. Every step is reported to the iPhone (`WatchEvent`), which cancels or keeps its backup.
@MainActor
@Observable
final class WatchAlarmSession {
    static let shared = WatchAlarmSession()

    private(set) var phase: WatchAlarmPhase = .off
    /// The ring the watch is armed for (scheduled or running).
    private(set) var plan: WatchAlarmPlan?
    /// Why it rang – Core's text ("Bewegung um 06:38 – 12 min vor 06:50 geweckt").
    private(set) var ringReason: String?
    private(set) var ringStartedAt: Date?
    /// The ring screen is up.
    var isRingScreenShown = false

    /// Called after the alarm was stopped, with the wake day of the night it ended (offers the check-in).
    @ObservationIgnored var onWokeUp: ((String) -> Void)?

    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var settings: SettingsStore?
    @ObservationIgnored private var link: WatchLink?
    @ObservationIgnored private var session: WKExtendedRuntimeSession?
    @ObservationIgnored private var startedSession: ObjectIdentifier?
    @ObservationIgnored private let sessionDelegate = WatchAlarmSessionDelegate()
    @ObservationIgnored private var engine: SmartWakeEngine?
    @ObservationIgnored private var motion: WatchMotionFeed?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var snoozeRecord: WatchSnoozeRecord?
    /// Mornings whose alarm already rang or was stopped (occurrence id → when), so they aren't armed again.
    @ObservationIgnored private var handled: [String: Date] = [:]
    @ObservationIgnored private var lastFailureReported: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// The smart wake of the ringing morning, reported once the alarm is stopped: the iPhone cancels its backup on
    /// `.smartWake`, so it must not hear of it while you might still sleep through the haptics.
    @ObservationIgnored private var pendingSmartWake: WatchEvent?

    /// The system schedules alarm sessions up to 36 hours ahead; a margin stays.
    static let horizon: TimeInterval = 35 * 3600
    /// A session for a ring without a smart window starts this long before it.
    static let leadSeconds: TimeInterval = 60

    private init() {}

    // MARK: Setup

    /// Call once at launch, before the system can hand over a running session. Demo launches and previews pass
    /// `isEnabled: false` – nothing is scheduled then.
    func configure(container: ModelContainer, settings: SettingsStore, link: WatchLink, isEnabled: Bool) {
        self.container = container
        self.settings = settings
        self.link = link
        self.isEnabled = isEnabled
        guard isEnabled else {
            phase = .off
            return
        }
        loadRecords()
        prune(now: Date())
        if let plan { phase = Self.armedPhase(plan) }
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: .serenaSettingsChanged, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { WatchAlarmSession.shared.refresh("settings changed") }
        })
    }

    /// Plans the next ring and (re)schedules the session when it changed. Scheduling needs the app in front;
    /// otherwise the status asks to open Serena and the iPhone keeps its alarm.
    func refresh(_ reason: String) {
        guard isEnabled, let settings else { return }
        switch phase {
        case .watching, .ringing: return
        default: break
        }
        let now = Date()
        prune(now: now)
        guard let wanted = nextPlan(now: now, settings: settings.value) else {
            cancelScheduled()
            phase = settings.value.alarmDevices.usesWatch ? .none : .phoneOnly
            return
        }
        if let plan, plan.ring == wanted.ring, plan.startAt == wanted.startAt {
            phase = Self.armedPhase(plan)
            return
        }
        guard wanted.startAt.timeIntervalSince(now) < Self.horizon else {
            cancelScheduled()
            phase = .waiting(wanted.ring.at)
            return
        }
        guard Self.isAppActive else {
            phase = .needsOpen(wanted.ring.at)
            reportFailure(wanted, detail: "Die Watch-App war nicht geöffnet, als sich der Wecker geändert hat.")
            return
        }
        AppLog.info("Planning watch alarm (\(reason))", category: "alarm")
        schedule(wanted, now: now)
    }

    /// The system relaunched the app for a scheduled session (`WKApplicationDelegate.handle(_:)`): take it over.
    func adopt(_ extendedSession: WKExtendedRuntimeSession) {
        extendedSession.delegate = sessionDelegate
        session = extendedSession
        AppLog.info("Alarm session handed over by the system", category: "alarm")
        if extendedSession.state == .running {
            sessionDidStart(ObjectIdentifier(extendedSession))
        }
    }

    // MARK: Actions

    /// Stopp: ends the ring (or a snooze), closes the open night and offers the check-in.
    func stop() {
        let now = Date()
        switch phase {
        case .ringing, .snoozed:
            session?.invalidate()
            session = nil
            startedSession = nil
            finishStopped(at: now)
        default:
            break
        }
    }

    /// Schlummern: rings again after the snooze length (`AlarmPlanner.snooze`).
    func snooze() {
        guard case .ringing = phase, let plan else { return }
        let now = Date()
        let clock = DayClock.current
        guard let occurrence = plan.occurrence
                ?? AlarmPlanner.occurrence(plan.wakeDay, settings: settings?.value ?? SerenaSettings(), clock: clock) else {
            stop()
            return
        }
        let snooze = AlarmPlanner.snooze(occurrence, at: now, count: plan.snoozeCount + 1, clock: clock)
        session?.invalidate()
        session = nil
        startedSession = nil
        markHandled(plan, at: now)
        snoozeRecord = WatchSnoozeRecord(occurrence: occurrence, snooze: snooze)
        self.plan = nil
        saveRecords()
        isRingScreenShown = false
        ringReason = nil
        link?.send(WatchEvent(kind: .alarmSnoozed, wakeDay: occurrence.wakeDay, at: now, detail: snooze.text))
        phase = .snoozed(snooze.until)
        refresh("snoozed")
    }

    /// The alarm is ringing or snoozed (the night button stops it instead of only ending the night).
    var isAlarmActive: Bool {
        switch phase {
        case .ringing, .snoozed: true
        default: false
        }
    }

    /// The minutes Schlummern adds.
    var snoozeMinutes: Int {
        plan?.occurrence?.snoozeMinutes ?? max(1, settings?.value.snoozeMinutes ?? 9)
    }

    // MARK: Status

    var status: WatchAlarmStatus {
        let clock = DayClock.current
        func time(_ date: Date) -> String { SerenaFormat.clock(date, clock: clock) }
        switch phase {
        case .off:
            return WatchAlarmStatus(text: "Vorschau – hier klingelt kein Wecker", symbol: "eye", isWarning: false)
        case .none:
            return WatchAlarmStatus(text: "Kein Watch-Wecker in den nächsten Tagen", symbol: "alarm", isWarning: false)
        case .phoneOnly:
            return WatchAlarmStatus(text: "Der Wecker klingelt auf deinem iPhone", symbol: "iphone", isWarning: false)
        case .waiting, .needsOpen:
            return WatchAlarmStatus(text: "Öffne Serena am Abend, damit der Wecker sicher geplant ist",
                                    symbol: "exclamationmark.circle", isWarning: true)
        case .scheduled(let at):
            var text = "Wecker bereit für \(time(at))"
            if let smart = plan?.ring.smartFrom { text += " · Weckfenster ab \(time(smart))" }
            return WatchAlarmStatus(text: text, symbol: "checkmark.circle.fill", isWarning: false)
        case .watching(let at):
            return WatchAlarmStatus(text: "Smartes Wecken läuft – spätestens um \(time(at))", symbol: "waveform.path.ecg",
                                    isWarning: false)
        case .ringing:
            return WatchAlarmStatus(text: "Dein Wecker klingelt", symbol: "alarm.waves.left.and.right", isWarning: false)
        case .snoozed(let until):
            return WatchAlarmStatus(text: "Schlummern bis \(time(until))", symbol: "zzz", isWarning: false)
        case .failed:
            return WatchAlarmStatus(text: "Der Watch-Wecker ließ sich nicht planen – dein iPhone weckt dich",
                                    symbol: "exclamationmark.triangle", isWarning: true)
        }
    }

    // MARK: Session events (from WatchAlarmSessionDelegate)

    fileprivate func sessionDidStart(_ id: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == id, startedSession != id else { return }
        startedSession = id
        let now = Date()
        let end = session.expirationDate ?? now.addingTimeInterval(30 * 60)
        guard let current = currentPlan(now: now, sessionEnd: end) else {
            // A session for a morning that is no longer wanted (skipped or moved on the iPhone while the watch app
            // wasn't open – watchOS only lets the app cancel it while in front). It stays silent: waking someone on
            // a morning they turned off is worse than the system's note about a session without an alarm.
            AppLog.notice("Alarm session started for a morning that no longer rings – staying silent", category: "alarm")
            plan = nil
            saveRecords()
            phase = .none
            return
        }
        plan = current
        saveRecords()
        let sleepStart = store?.openNight(now: now)?.log.sleepStart
        let minimum = settings?.value.smartMinimumSleepMinutes ?? 0
        let smart = SmartWakePlan(ring: current.ring, sleepStart: sleepStart, minimumSleepMinutes: minimum)
        engine = SmartWakeEngine(plan: smart)
        phase = .watching(current.ring.at)
        AppLog.info("Alarm session running for \(current.ring.id), smart: \(smart.isSmart)", category: "alarm")
        if smart.isSmart { startMotion() }
        startTicking()
        evaluate(now: now)
    }

    fileprivate func sessionWillExpire(_ id: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == id else { return }
        // The alarm must ring before the session ends.
        if case .watching = phase { ring(now: Date()) }
    }

    fileprivate func sessionDidInvalidate(_ id: ObjectIdentifier, reason: WKExtendedRuntimeSessionInvalidationReason,
                                          message: String?) {
        // Sessions this app replaced or ended itself are gone from `session` already.
        guard let session, ObjectIdentifier(session) == id else { return }
        self.session = nil
        startedSession = nil
        stopSensing()
        let now = Date()
        let why = Self.describe(reason, message: message)
        AppLog.info("Alarm session ended: \(why)", category: "alarm")
        switch phase {
        case .ringing:
            if reason == .none {
                // Stopped from the system's alarm alert.
                finishStopped(at: now)
            } else {
                // Ran out or was ended by the system while ringing: the iPhone backup takes over.
                if let plan { markHandled(plan, at: now) }
                pendingSmartWake = nil
                plan = nil
                saveRecords()
                isRingScreenShown = false
                phase = .none
            }
        case .watching:
            if let plan { reportFailure(plan, detail: why) }
            plan = nil
            saveRecords()
            phase = .failed(why)
        default:
            let lost = plan
            plan = nil
            saveRecords()
            if reason == .none {
                phase = .none
                refresh("session ended")
            } else {
                if let lost { reportFailure(lost, detail: why) }
                phase = .failed(why)
            }
        }
    }

    // MARK: Sensing and ringing

    fileprivate func receive(_ epochs: [ActivityEpoch]) {
        guard case .watching = phase else { return }
        engine?.add(epochs)
        evaluate(now: Date())
    }

    private func startMotion() {
        let feed = WatchMotionFeed { epochs in
            Task { @MainActor in WatchAlarmSession.shared.receive(epochs) }
        }
        if feed.start() {
            motion = feed
        } else {
            AppLog.notice("No accelerometer – the alarm rings at the wake time", category: "alarm")
        }
    }

    private func stopSensing() {
        motion?.stop()
        motion = nil
        ticker?.cancel()
        ticker = nil
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task { @MainActor in
            while !Task.isCancelled {
                guard let wait = WatchAlarmSession.shared.tick() else { return }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// Decides once; returns the seconds until the next look (nil once it stopped watching).
    fileprivate func tick() -> Double? {
        evaluate(now: Date())
        guard case .watching = phase, let latest = engine?.plan.latest else { return nil }
        return max(0.5, min(15, latest.timeIntervalSinceNow + 0.25))
    }

    private func evaluate(now: Date) {
        guard case .watching = phase, var engine else { return }
        let decision = engine.decide(at: now)
        self.engine = engine
        if decision.isWake { ring(now: now) }
    }

    private func ring(now: Date) {
        guard let plan else { return }
        stopSensing()
        let trigger = engine?.trigger
        phase = .ringing
        ringStartedAt = now
        ringReason = plan.snoozeCount > 0 ? "Schlummern vorbei" : trigger?.text(clock: .current)
        isRingScreenShown = true
        let gentle = GentleWakePlan(settings: settings?.value ?? SerenaSettings(), withSound: false,
                                    snoozeCount: plan.snoozeCount)
        let first = gentle.step(at: 0)
        session?.notifyUser(hapticType: Self.haptic(first.haptic),
                            repeatHandler: Self.repeatHandler(plan: gentle, start: now))
        markHandled(plan, at: now)
        AppLog.info("Ringing \(plan.ring.id) (\(trigger?.reason.rawValue ?? "snooze"))", category: "alarm")
        link?.send(WatchEvent(kind: .alarmFired, wakeDay: plan.wakeDay, at: now))
        // A snoozed ring keeps the smart wake of the first one (reported when the alarm is finally stopped).
        if plan.snoozeCount == 0 {
            if let trigger, trigger.reason.isSmart {
                pendingSmartWake = WatchEvent(kind: .smartWake, wakeDay: plan.wakeDay, at: now,
                                              reason: trigger.reason.rawValue,
                                              minutesEarly: Double(trigger.minutesBeforeTarget))
            } else {
                pendingSmartWake = nil
            }
        }
    }

    private func finishStopped(at now: Date) {
        let ended = plan
        let wakeDay = ended?.wakeDay ?? snoozeRecord?.occurrence.wakeDay
        if let ended { markHandled(ended, at: now) }
        plan = nil
        snoozeRecord = nil
        saveRecords()
        isRingScreenShown = false
        ringReason = nil
        phase = .none
        if let smartWake = pendingSmartWake {
            pendingSmartWake = nil
            link?.send(smartWake)
            store?.updateExtras(wakeDay: smartWake.wakeDay) { extras in
                extras.smartWakeAt = smartWake.at
                extras.smartWakeReason = smartWake.reason
                extras.smartWakeMinutesEarly = smartWake.minutesEarly
            }
        }
        if let wakeDay {
            link?.send(WatchEvent(kind: .alarmStopped, wakeDay: wakeDay, at: now))
        }
        let night = store?.wakeUp(at: now, origin: .alarm)
        if let day = night?.wakeDay ?? wakeDay { onWokeUp?(day) }
        refresh("stopped")
    }

    // MARK: Planning

    private var store: SerenaStore? { container.map { SerenaStore(context: $0.mainContext) } }

    private static var isAppActive: Bool { WKApplication.shared().applicationState == .active }

    private static func armedPhase(_ plan: WatchAlarmPlan) -> WatchAlarmPhase {
        plan.snoozeCount > 0 ? .snoozed(plan.ring.at) : .scheduled(plan.ring.at)
    }

    /// The next watch ring: a pending snooze first, else the coming alarm.
    private func nextPlan(now: Date, settings value: SerenaSettings) -> WatchAlarmPlan? {
        let clock = DayClock.current
        if let snoozeRecord, let ring = snoozeRecord.snooze.rings.first(where: { $0.device == .watch }),
           ring.at > now.addingTimeInterval(-60) {
            return WatchAlarmPlan(ring: ring, wakeDay: snoozeRecord.occurrence.wakeDay,
                                  occurrence: snoozeRecord.occurrence,
                                  startAt: ring.at.addingTimeInterval(-Self.leadSeconds),
                                  snoozeCount: snoozeRecord.snooze.count)
        }
        let rings = AlarmPlanner.rings(on: .watch, settings: value, now: now, excluding: Set(handled.keys), clock: clock)
        guard let ring = rings.first else { return nil }
        let wakeDay = Self.wakeDay(of: ring, clock: clock)
        let lead = ring.at.addingTimeInterval(-Self.leadSeconds)
        return WatchAlarmPlan(ring: ring, wakeDay: wakeDay,
                              occurrence: AlarmPlanner.occurrence(wakeDay, settings: value, clock: clock),
                              startAt: min(ring.smartFrom ?? lead, lead), snoozeCount: 0)
    }

    /// The plan for a session that just started: the stored one, moved to the current settings when the alarm of
    /// that morning changed but still falls inside the session; nil when the morning no longer rings.
    private func currentPlan(now: Date, sessionEnd: Date) -> WatchAlarmPlan? {
        guard let plan else { return nil }
        // The ring time has come (a session that started late): ring as planned.
        if plan.ring.at <= now.addingTimeInterval(90) { return plan }
        guard let value = settings?.value else { return plan }
        guard let wanted = nextPlan(now: now, settings: value) else { return nil }
        if wanted.ring == plan.ring { return plan }
        guard wanted.wakeDay == plan.wakeDay, wanted.ring.at <= sessionEnd.addingTimeInterval(-120) else { return nil }
        AppLog.info("Alarm moved to \(wanted.ring.id) inside the running session", category: "alarm")
        return wanted
    }

    private func schedule(_ wanted: WatchAlarmPlan, now: Date) {
        session?.invalidate()
        let next = WKExtendedRuntimeSession()
        next.delegate = sessionDelegate
        session = next
        startedSession = nil
        plan = wanted
        saveRecords()
        next.start(at: max(wanted.startAt, now))
        phase = Self.armedPhase(wanted)
        lastFailureReported = nil
        AppLog.info("Alarm session scheduled for \(wanted.ring.id), starts \(wanted.startAt)", category: "alarm")
        link?.send(WatchEvent(kind: .alarmScheduled, wakeDay: wanted.wakeDay, at: wanted.ring.at, detail: wanted.ring.id))
    }

    /// Cancels the scheduled session (only possible while the app is in front) and forgets the plan.
    private func cancelScheduled() {
        guard plan != nil || session != nil else { return }
        if Self.isAppActive {
            session?.invalidate()
            session = nil
            startedSession = nil
        }
        plan = nil
        saveRecords()
    }

    private func reportFailure(_ plan: WatchAlarmPlan, detail: String) {
        let key = plan.ring.id + "|" + detail
        guard lastFailureReported != key else { return }
        lastFailureReported = key
        AppLog.warning("Watch alarm \(plan.ring.id) not armed: \(detail)", category: "alarm")
        link?.send(WatchEvent(kind: .alarmFailed, wakeDay: plan.wakeDay, at: plan.ring.at, detail: detail))
    }

    private func markHandled(_ plan: WatchAlarmPlan, at now: Date) {
        handled["serena.alarm." + plan.wakeDay] = now
        saveRecords()
    }

    /// Drops records of mornings that are over.
    private func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-2 * 86_400)
        handled = handled.filter { $0.value > cutoff }
        if let snooze = snoozeRecord, snooze.snooze.until < now.addingTimeInterval(-40 * 60) { snoozeRecord = nil }
        if session == nil, let plan, plan.ring.at < now.addingTimeInterval(-40 * 60) { self.plan = nil }
        saveRecords()
    }

    /// The wake day in a ring id ("serena.alarm.2026-11-23.watch").
    static func wakeDay(of ring: AlarmRing, clock: DayClock) -> String {
        let prefix = "serena.alarm."
        guard ring.id.hasPrefix(prefix) else { return clock.day(ring.at) }
        let day = String(ring.id.dropFirst(prefix.count).prefix(10))
        return BinisoftExchange.isDay(day) ? day : clock.day(ring.at)
    }

    // MARK: Haptics

    /// `WKHapticType` for a `GentleWakeStep.haptic` name.
    nonisolated static func haptic(_ name: String) -> WKHapticType {
        switch name {
        case "click": return .click
        case "directionUp": return .directionUp
        case "start": return .start
        case "notification": return .notification
        case "retry": return .retry
        default: return .notification
        }
    }

    /// The repeat handler of `notifyUser`: the gentle ramp by elapsed time, then the full-strength loop. Built
    /// outside the main actor – the system calls it on its own queue.
    nonisolated static func repeatHandler(plan: GentleWakePlan,
                                          start: Date) -> (UnsafeMutablePointer<WKHapticType>) -> TimeInterval {
        { next in
            let step = plan.step(at: Date().timeIntervalSince(start))
            next.pointee = WatchAlarmSession.haptic(step.haptic)
            return min(60, max(0.5, step.interval))
        }
    }

    nonisolated static func describe(_ reason: WKExtendedRuntimeSessionInvalidationReason, message: String?) -> String {
        let text: String
        switch reason {
        case .none: text = "Beendet"
        case .sessionInProgress: text = "Es lief schon ein anderer Wecker-Durchgang"
        case .expired: text = "Die Zeit des Weckers ist abgelaufen"
        case .resignedFrontmost: text = "Serena war nicht mehr im Vordergrund"
        case .suppressedBySystem: text = "watchOS hat den Wecker unterdrückt"
        case .error: text = "watchOS hat den Wecker abgelehnt"
        @unknown default: text = "Der Wecker wurde beendet"
        }
        guard let message, !message.isEmpty, reason == .error else { return text }
        return text + " (" + message + ")"
    }

    // MARK: Records

    private enum Key {
        static let plan = "serena.watch.alarm.plan"
        static let snooze = "serena.watch.alarm.snooze"
        static let handled = "serena.watch.alarm.handled"
    }

    private func loadRecords() {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        plan = defaults.data(forKey: Key.plan).flatMap { try? decoder.decode(WatchAlarmPlan.self, from: $0) }
        snoozeRecord = defaults.data(forKey: Key.snooze).flatMap { try? decoder.decode(WatchSnoozeRecord.self, from: $0) }
        handled = defaults.data(forKey: Key.handled).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
    }

    private func saveRecords() {
        guard isEnabled else { return }
        let defaults = UserDefaults.standard
        let encoder = JSONEncoder()
        defaults.set(plan.flatMap { try? encoder.encode($0) }, forKey: Key.plan)
        defaults.set(snoozeRecord.flatMap { try? encoder.encode($0) }, forKey: Key.snooze)
        defaults.set(try? encoder.encode(handled), forKey: Key.handled)
    }
}

/// Receives the session's callbacks (on a queue of the system's choosing) and hands them to the main actor.
final class WatchAlarmSessionDelegate: NSObject, WKExtendedRuntimeSessionDelegate {
    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in WatchAlarmSession.shared.sessionDidStart(id) }
    }

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in WatchAlarmSession.shared.sessionWillExpire(id) }
    }

    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        let id = ObjectIdentifier(extendedRuntimeSession)
        let message = error?.localizedDescription
        Task { @MainActor in WatchAlarmSession.shared.sessionDidInvalidate(id, reason: reason, message: message) }
    }
}
