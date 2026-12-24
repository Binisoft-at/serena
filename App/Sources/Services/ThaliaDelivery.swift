#if !os(watchOS)
import Foundation
import CoreData
import SwiftData
import Observation
import BinisoftKit
import SerenaCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if os(macOS)
import Security
#endif

// Serena → Thalia (Binisoft exchange, format v1; docs/THALIA.md). On each iPhone and iPad Serena writes the
// facts of today and the 62 wake days before – sleep_h, bedtime, wake_time, sleep_quality, the sleep habits
// that are met, the extras (sleep_latency_min, awake_min, morning_energy, sleep_debt_h, bedtime_spread_min)
// and the days done of a started program – from its own synced diary into the shared App Group:
// `<group>/Serena/exchange/source.json` and `days/<YYYY-MM-DD>.json`. SerenaCore builds the facts
// (`ThaliaFeed`) and writes the files (`ThaliaExchangeWriter`); this class only gathers the records, runs the
// passes and tells Thalia.
//
// Only nights recorded in Serena itself (`Night` records – taps, alarm, own recording, typed, imported) and
// Serena's own `Program` records, never anything from Apple Health (`HealthDay` is not read here; the
// Health-derived values go only to Hera's device-only file, `HeraDelivery`). Never on the watch, never from
// the demo, the tour's practice store, previews, tests or an in-memory store. Errors go to the app log only.

/// Runs Serena's passes for Thalia. A pass reads the window from the store on the main actor into plain
/// values and does everything else off the main thread: the facts, the changed day files, `source.json`,
/// the Darwin notification `at.binisoft.exchange.changed`.
///
/// Triggers: own saves (`.serenaDataChanged` and `ModelContext.didSave`, after 2 s of quiet – nights, ticks,
/// program starts and ticks), the end of the own CloudKit import, the app coming to the foreground, the day
/// change and every settings change (the switch, habits, schedule, sleep goal). In the background (a diary
/// night closed by an alarm stop or a watch event, a CloudKit import) a pass skips the launch delay and keeps
/// a background task until it is done, so the change reaches the exchange before iOS suspends Serena.
///
/// The switch "An Thalia liefern" (`SerenaSettings.thaliaDeliver`) syncs to every device. Off: Core's
/// feed has no facts, so one pass writes `"facts":[]` into this device's existing day files (Thalia then
/// drops Serena's values; no file is deleted, none is created), after that nothing is written until it
/// is on again – only day files older than 62 days are still removed, once a day. `source.json` stays.
@MainActor
@Observable
final class ThaliaDelivery {
    /// When a pass last wrote a file on this device.
    static let lastWrittenKey = "serena.thalia.lastWritten"
    /// Off, and this device's day files are emptied: nothing to do until it is on again.
    static let clearedKey = "serena.thalia.cleared"
    /// Quiet time after a trigger (saves come in bursts).
    nonisolated static let debounce: Duration = .seconds(2)
    /// The first pass waits longer, so it never slows the launch.
    nonisolated static let firstDelay: Duration = .seconds(5)

    /// SwiftUI previews and test runs never write.
    nonisolated static var isPreviewOrTest: Bool {
        let environment = ProcessInfo.processInfo.environment
        let isPreview = environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        let isTest = environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
        return isPreview || isTest
    }

    /// Whether this instance may write at all: the real store, not the demo, the tour, a preview or a test.
    let canWrite: Bool
    /// Runs on the main actor right before a pass reads the store: the routine reconcile (`RoutineReconciler`, set by
    /// `AppModel`), so a pass never reads a routine's tick out of line with its steps – its iCloud trigger and this
    /// pass's may come in either order.
    @ObservationIgnored var beforePass: (() -> Void)?
    /// When a pass last wrote a day file or `source.json` on this device.
    private(set) var lastWritten: Date?
    /// This build has no App Group folder (unsigned build, group missing from the profile; on a Mac
    /// without the entitlement). That can't change while the app runs, so no further pass reads the store.
    private(set) var hasNoFolder = false

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var hasRun = false
    /// Off: the day the expired day files were last removed.
    @ObservationIgnored private var cleanedDay: String?
    #if canImport(UIKit)
    /// Held while a pass is due or running in the background.
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    #endif

    /// `isEnabled` false (demo, tour, previews): nothing is read from or written to the device.
    init(container: ModelContainer, settings: SettingsStore, isEnabled: Bool) {
        let defaults = UserDefaults.standard
        let writes = isEnabled && !settings.isEphemeral && !ThaliaDelivery.isPreviewOrTest
            && !container.configurations.contains { $0.isStoredInMemoryOnly }
        self.container = container
        self.settings = settings
        self.defaults = defaults
        canWrite = writes
        lastWritten = writes ? defaults.object(forKey: ThaliaDelivery.lastWrittenKey) as? Date : nil
    }

    /// "An Thalia liefern" as this device follows it.
    var isOn: Bool { settings.value.thaliaDeliver }

    /// The line in Settings → Thalia (German, like the section).
    var statusText: String {
        guard canWrite else {
            return settings.isEphemeral ? "In der Demo wird nichts geschrieben" : "Ohne festen Speicher wird nichts geschrieben"
        }
        guard isOn else { return "Aus" }
        guard !hasNoFolder else { return "Gemeinsamer App-Ordner fehlt" }
        guard let lastWritten else { return "Noch nichts geschrieben" }
        return "Zuletzt geschrieben: " + ThaliaDelivery.stampFormatter.string(from: lastWritten)
    }

    /// Starts listening; the first pass follows a few seconds after launch (in the background: after the
    /// usual quiet time). Call once – also from a background launch, which may never show a window.
    func start() {
        guard canWrite, !started else { return }
        started = true
        let center = NotificationCenter.default
        var names: [Notification.Name] = [.serenaDataChanged, .serenaSettingsChanged, .NSCalendarDayChanged]
        #if canImport(UIKit)
        names.append(UIApplication.didBecomeActiveNotification)
        #elseif canImport(AppKit)
        names.append(NSApplication.didBecomeActiveNotification)
        #endif
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.passSoon() }
            })
        }
        // Saves that don't go through SerenaStore (Undo on the main context).
        observers.append(center.addObserver(forName: ModelContext.didSave, object: container.mainContext,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.passSoon() }
        })
        // Nights from the other devices (and the watch): right after the own CloudKit import ends.
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { self?.passSoon() }
        })
        // Once the run loop is up: `start` may run before `UIApplication` exists (from the app's init).
        pending = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            self?.passSoon()
        }
    }

    /// A pass after `delay` of quiet (a newer trigger starts the wait again). The first pass in the
    /// foreground waits at least `firstDelay`; in the background there is no launch to slow down.
    func passSoon(after delay: Duration = ThaliaDelivery.debounce) {
        guard canWrite, started else { return }
        let inBackground = isInBackground
        if inBackground { beginBackgroundTask() }
        let wait = hasRun || inBackground ? delay : max(delay, ThaliaDelivery.firstDelay)
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.runPass()
        }
    }

    // MARK: Background launches

    private var isInBackground: Bool {
        #if canImport(UIKit)
        return UIApplication.shared.applicationState == .background
        #else
        return false
        #endif
    }

    /// Keeps a background launch alive until the pass is done (no-op without UIKit).
    private func beginBackgroundTask() {
        #if canImport(UIKit)
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Thalia") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
        #endif
    }

    private func endBackgroundTask() {
        #if canImport(UIKit)
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
        #endif
    }

    // MARK: Passes

    /// On; or off with the day files not emptied yet, or the expired ones not removed today.
    private func hasWork(today: String) -> Bool {
        isOn || !defaults.bool(forKey: ThaliaDelivery.clearedKey) || cleanedDay != today
    }

    /// Reads the window from the store now, then writes off the main thread. A trigger meanwhile runs
    /// another pass afterwards.
    private func runPass() {
        guard canWrite, !hasNoFolder else {
            endBackgroundTask()
            return
        }
        guard !running else {
            again = true
            return
        }
        let clock = DayClock.current
        let now = Date()
        let today = clock.day(now)
        let value = settings.value
        let deliver = value.thaliaDeliver
        if deliver { defaults.set(false, forKey: ThaliaDelivery.clearedKey) }
        guard hasWork(today: today) else {
            endBackgroundTask()
            return
        }
        hasRun = true
        let input: ThaliaFeed.Input?
        if deliver {
            beforePass?()
            do {
                input = try feedInput(today: today, settings: value, clock: clock)
            } catch {
                // Never write from a store that couldn't be read: every day file would lose its facts.
                AppLog.warning("Thalia: store not read: \(ThaliaDelivery.logText(error))", category: "thalia")
                endBackgroundTask()
                return
            }
        } else {
            input = nil
        }
        running = true
        let appVersion = AppVersion.main.marketing
        Task.detached(priority: .utility) { [weak self] in
            let result = ThaliaDelivery.write(input, today: today, now: now, clock: clock, appVersion: appVersion)
            await self?.finish(result, deliver: deliver, today: today, now: now)
        }
    }

    private func finish(_ result: WriteResult, deliver: Bool, today: String, now: Date) {
        running = false
        if result == .noFolder, !hasNoFolder {
            hasNoFolder = true
            AppLog.notice("Thalia: this build has no App Group folder, nothing is written", category: "thalia")
        }
        if result == .written || result == .partly {
            lastWritten = now
            defaults.set(now, forKey: ThaliaDelivery.lastWrittenKey)
        }
        if !deliver, result == .written || result == .unchanged || result == .noFolder {
            // Off, and the day files are empty now (and the expired ones removed): nothing more today.
            defaults.set(true, forKey: ThaliaDelivery.clearedKey)
            cleanedDay = today
        }
        if again {
            again = false
            passSoon()
        } else {
            endBackgroundTask()
        }
    }

    /// Serena's own diary, ticks, routines and programs as plain values (not in the trash, like
    /// `SerenaStore`): the ticks of today and the 62 days before, the nights of 13 more days (the 14-night
    /// sleep debt and the 7-night bedtime spread of the first covered days look back that far), every
    /// program record (Core keeps one per key and only started ones). Health data is never part of it:
    /// `HealthDay` is not read here. Throws when the store can't be read – unlike `SerenaStore`'s readers,
    /// which return nothing then.
    private func feedInput(today: String, settings value: SerenaSettings, clock: DayClock) throws -> ThaliaFeed.Input {
        let first = clock.day(today, adding: -BinisoftExchange.keepDays)
        let firstNight = clock.day(today, adding: -(BinisoftExchange.keepDays + SleepDebt.windowNights - 1))
        let context = container.mainContext
        let nights = try context.fetch(FetchDescriptor<Night>(predicate: #Predicate { $0.deletedAt == nil }))
            .filter { $0.wakeDay >= firstNight && $0.wakeDay <= today }.map(\.log)
        let checks = try context.fetch(FetchDescriptor<HabitLog>(predicate: #Predicate { $0.deletedAt == nil }))
            .filter { $0.wakeDay >= first }.map(\.value)
        let routines = try context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.deletedAt == nil }))
            .map(\.value)
        // Unstarted records stay in: Core first keeps the newest record of each key and only then drops the
        // unstarted ones, so a stopped program never falls back to an older started copy.
        let programs = try context.fetch(FetchDescriptor<Program>(predicate: #Predicate { $0.deletedAt == nil }))
            .map { record -> ThaliaFeed.ProgramInput in
                let item = LibraryPrograms.item(builtIn: BuiltInPrograms.program(record.key), record: record)
                return ThaliaFeed.ProgramInput(id: record.uuid, program: item.program, done: record.doneTasks,
                                               modifiedAt: record.modifiedAt)
            }
        return ThaliaFeed.Input(nights: nights, checks: checks, routines: routines, settings: value, programs: programs)
    }

    enum WriteResult: Equatable, Sendable {
        /// `partly`: some files were written, another one failed (the next pass tries again).
        case written, partly, unchanged, noFolder, failed
    }

    /// One pass's file work (off the main thread). `input` nil: delivering is off – the day files get no
    /// facts (Core writes `"facts":[]` only into files that had some) and `source.json` stays as it is.
    nonisolated static func write(_ input: ThaliaFeed.Input?, today: String, now: Date, clock: DayClock,
                                  appVersion: String) -> WriteResult {
        guard let folder = appFolder() else { return .noFolder }
        let facts = input.map { ThaliaFeed.facts($0, days: ThaliaExchangeWriter.coveredDays(today: today), clock: clock) } ?? [:]
        var changed = false
        var failed = false
        do {
            changed = try ThaliaExchangeWriter.sync(facts, source: ThaliaFeed.source, appFolder: folder, today: today,
                                                    now: now, timeZone: clock.timeZone)
        } catch let failure as ThaliaExchangeWriter.SyncFailure {
            // One day file failed; Core still wrote the other days and removed the old ones.
            changed = failure.changed
            failed = true
            AppLog.warning("Thalia: a day file not written: \(logText(failure.error))", category: "thalia")
        } catch {
            failed = true
            AppLog.warning("Thalia: day files not written: \(logText(error))", category: "thalia")
        }
        if let input {
            do {
                let refs = ThaliaFeed.refs(settings: input.settings, routines: input.routines, programs: input.programs)
                if try ThaliaExchangeWriter.writeSource(refs: refs, app: ThaliaFeed.appName, appVersion: appVersion,
                                                        appFolder: folder, now: now, timeZone: clock.timeZone) {
                    changed = true
                }
            } catch {
                failed = true
                AppLog.warning("Thalia: source.json not written: \(logText(error))", category: "thalia")
            }
        }
        // Once per pass, after the last file – also when another file failed.
        if changed { postChanged() }
        guard changed else { return failed ? .failed : .unchanged }
        AppLog.debug(input == nil ? "Thalia: day values emptied" : "Thalia: day values updated", category: "thalia")
        return failed ? .partly : .written
    }

    /// `<group>/Serena` (`SharedAppGroup` from Info.plist = `group.at.binisoft.shared`) – the same way
    /// `WidgetBridge` finds the group; nil without the App Group (unsigned builds) and on a Mac whose
    /// signed app lacks the entitlement. Off the main thread, never during launch (the first pass waits).
    nonisolated static func appFolder() -> URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup else { return nil }
        #if os(macOS)
        // Without the entitlement macOS would ask for access to other apps' data instead.
        guard hasAppGroupEntitlement(group) else { return nil }
        #endif
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(ThaliaFeed.appName, isDirectory: true)
    }

    #if os(macOS)
    /// Does the signed app really have the group? (Auftrag §8/§9.)
    nonisolated static func hasAppGroupEntitlement(_ group: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil)
        return (value as? [String])?.contains(group) ?? false
    }
    #endif

    /// Tells Thalia that files changed: the Darwin notification `at.binisoft.exchange.changed`.
    nonisolated static func postChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(BinisoftExchange.changedNotification as CFString),
                                             nil, nil, true)
    }

    /// An error for the log without folder paths: its domain and code.
    nonisolated static func logText(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(nsError.domain) \(nsError.code)"
    }

    /// "22.12.2026, 22:54" (de_AT, relative: "heute, 22:54").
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
