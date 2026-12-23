#if os(iOS)
import Foundation
import Observation
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

// Serena → Hera (docs/HERA.md). On each iPhone and iPad Serena keeps one rolling file in its own App Group
// folder for Hera, Binisoft's recovery app: `<group>/Serena/hera/sleep.json` – the sleep score and its
// parts, minutes asleep, sleep need, sleep debt and the sleep bank of today and the 62 days before, plus
// tonight's need. SerenaCore builds the file (`HeraFeed`) and writes or removes it (`HeraWriter`); this class
// only runs the passes, sets the file protection and the backup exclusion and tells Hera.
//
// On the iPhone a second file sits next to it, `<group>/Serena/hera/wake.json`: when Serena saw the person up
// this morning and what told her (an alarm stop, "Ich bin wach", the check-in, Serena opened), plus the next
// alarm. Only times of signs and the alarm plan, never a Health value. The WakeService builds it
// (`WakeRules.file`), `HeraWakeWriter` writes it. Both files go through the same pass, behind the same gate,
// into the same protected, backup-excluded folder, and are removed together: two writers in one folder could
// race, and `hera/` is deleted only once it is empty.
//
// The values come partly from Apple Health, so the file stays on this device: never iCloud, CloudKit,
// key-value storage or iCloud Drive, the folder is excluded from backup, the file is protected until the
// first unlock. Deliberately outside `Serena/exchange/`: Thalia never sees it. Never on the watch (this
// file is iOS only), never from the demo, the tour's practice store, previews, tests or an in-memory store,
// never with demo analysis. Errors go to the app log only (category "hera").

/// Runs Serena's passes for Hera. A pass takes the current analysis on the main actor (plain `Sendable`
/// values) and does everything else off the main thread: the file, the backup flag, the Darwin
/// notification `at.binisoft.serena.hera.changed`.
///
/// Triggers: every recompute of the analysis (`.serenaAnalysisChanged` – Health, diary, settings, the day
/// change, the CloudKit import), every settings change, the app coming to the foreground (all after 2 s of
/// quiet), and 5 s after launch. A wake-up sign or clear (`.serenaWakeChanged`) passes without the quiet time:
/// Hera plans its morning message from wake.json. A background launch (HealthKit, the alarm's stop intent, a
/// watch message) skips the launch delay and keeps a background task until the pass is done.
///
/// The switch "An Hera liefern" (`SerenaSettings.heraDeliver`) syncs to every device; on by default. Off:
/// the next pass deletes the file (and the empty `hera/` folder) and posts the notification; after that
/// nothing is written until it is on again. Removing also runs on a launch that may not write (`mayRemove`:
/// the store opened only in memory after an error), so "Ausschalten löscht sie" always holds.
///
/// The gate agreed with Hera: Serena writes only while Hera is set up on this device, i.e. `<group>/Hera/`
/// exists (Hera creates it at its first start; `HeraSleep.isHeraSetUp`). On without it, a pass writes
/// nothing, removes a file from earlier (posting the notification) and the status says so. Every pass looks
/// again – also the one when the app comes to the foreground – so the file follows soon after Hera's first
/// start.
@MainActor
@Observable
final class HeraDelivery {
    /// When a pass last wrote the file on this device (device-only defaults; removed with the file).
    static let lastWrittenKey = "serena.hera.lastWritten"
    /// Quiet time after a trigger (recomputes come in bursts).
    nonisolated static let debounce: Duration = .seconds(2)
    /// The first pass in the foreground waits longer, so it never slows the launch.
    nonisolated static let firstDelay: Duration = .seconds(5)
    /// Atomic, and readable once the device was unlocked after a restart: Serena writes from background
    /// launches and Hera may read in the background. Darwin only, so it lives here and not in Core.
    nonisolated static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    /// Whether this instance may write at all: the real store and analysis, not the demo, the tour, a
    /// preview or a test.
    let canWrite: Bool
    /// Whether this instance may remove the file when "An Hera liefern" is off: every launch with the real
    /// settings (not the demo, the tour, a preview or a test) – also one whose store opened only in memory,
    /// which may not write, so a file from an earlier launch never outlives the switch.
    let mayRemove: Bool
    /// When a pass last wrote the file on this device.
    private(set) var lastWritten: Date?
    /// This build has no App Group folder (unsigned build, group missing from the profile). That can't
    /// change while the app runs, so no further pass runs.
    private(set) var hasNoFolder = false
    /// At the last pass with the switch on, Hera wasn't set up on this device (no `<group>/Hera/`): nothing
    /// is written and an earlier file is gone. Every pass looks again.
    private(set) var heraMissing = false

    @ObservationIgnored private let analysis: AnalysisStore
    @ObservationIgnored private let settings: SettingsStore
    /// The wake-up detection (iPhone): wake.json comes from it. Nil, or one that writes none (iPad, demo): the
    /// pass removes wake.json.
    @ObservationIgnored private let wake: WakeService?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var hasRun = false
    /// Off, and the file is gone: nothing to do until it is on again.
    @ObservationIgnored private var isCleared = false
    /// Held while a pass is due or running in the background (HealthKit launch).
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// `isEnabled` false (demo, tour, previews): nothing is read from or written to the device.
    init(analysis: AnalysisStore, settings: SettingsStore, container: ModelContainer, wake: WakeService? = nil,
         isEnabled: Bool) {
        let defaults = UserDefaults.standard
        let real = !settings.isEphemeral && !analysis.isDemo && !ThaliaDelivery.isPreviewOrTest
        let writes = isEnabled && real && !container.configurations.contains { $0.isStoredInMemoryOnly }
        self.analysis = analysis
        self.settings = settings
        self.wake = wake
        self.defaults = defaults
        canWrite = writes
        mayRemove = real
        lastWritten = writes ? defaults.object(forKey: HeraDelivery.lastWrittenKey) as? Date : nil
    }

    /// "An Hera liefern" as this device follows it.
    var isOn: Bool { settings.value.heraDeliver }

    /// The line in Settings → Hera (German, like the section).
    var statusText: String {
        guard canWrite else {
            return settings.isEphemeral || analysis.isDemo
                ? "In der Demo wird nichts geschrieben" : "Ohne festen Speicher wird nichts geschrieben"
        }
        guard isOn else { return "Aus" }
        guard !hasNoFolder else { return "Gemeinsamer App-Ordner fehlt" }
        guard !heraMissing else {
            return "Hera ist auf diesem Gerät noch nicht eingerichtet – Serena legt die Datei an, sobald Hera da ist."
        }
        guard let lastWritten else { return "Noch nichts geschrieben" }
        return "Zuletzt geschrieben: " + HeraDelivery.stampFormatter.string(from: lastWritten)
    }

    /// Starts listening; the first pass follows a few seconds after launch (in the background: after the
    /// usual quiet time). Call once – also from a background launch, which may never show a window.
    func start() {
        guard canWrite || mayRemove, !started else { return }
        // Before the first unlock after a restart (an alarm stopped on the lock screen can launch Serena then) the
        // settings read as defaults and the folder can't be written: no pass in such a launch, the next one starts.
        guard ProtectedData.isAvailable() else {
            AppLog.notice("Hera: protected data can't be read yet, not started", category: "hera")
            return
        }
        started = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.serenaAnalysisChanged, .serenaSettingsChanged,
                                          UIApplication.didBecomeActiveNotification]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.passSoon() }
            })
        }
        observers.append(center.addObserver(forName: .serenaWakeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.passSoon(after: .zero) }
        })
        // Once the run loop is up: `start` may run before `UIApplication` exists (from the app's init).
        pending = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            self?.passSoon()
        }
    }

    /// A pass after `delay` of quiet (a newer trigger starts the wait again). The first pass in the
    /// foreground waits at least `firstDelay`.
    func passSoon(after delay: Duration = HeraDelivery.debounce) {
        guard canWrite || mayRemove, started else { return }
        let inBackground = UIApplication.shared.applicationState == .background
        if inBackground { beginBackgroundTask() }
        let wait = hasRun || inBackground ? delay : max(delay, HeraDelivery.firstDelay)
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.runPass()
        }
    }

    // MARK: Passes

    /// Takes the analysis now, then writes (or removes) off the main thread. A trigger meanwhile runs
    /// another pass afterwards. A launch that may not write (`canWrite` false) only ever removes.
    private func runPass() {
        guard canWrite || mayRemove, !hasNoFolder else {
            endBackgroundTask()
            return
        }
        guard !running else {
            again = true
            return
        }
        let deliver = settings.value.heraDeliver
        if deliver { isCleared = false }
        let current = analysis.analysis
        // Off and gone: nothing to do. On without an analysis (not computed yet): never an empty file,
        // Hera would drop every night. On while this launch may not write: the file stays as it is.
        guard deliver ? canWrite && current != nil : !isCleared else {
            endBackgroundTask()
            return
        }
        hasRun = true
        running = true
        let clock = analysis.clock
        let now = Date()
        let nights = current.map { Array($0.nights.values) } ?? []
        let tonight = current?.tonight
        let appVersion = AppVersion.main.marketing
        // wake.json: the iPhone's only (the contract with Hera); nil removes it.
        let wakeFile = deliver && UIDevice.current.userInterfaceIdiom == .phone ? wake?.heraFile(now: now) : nil
        Task.detached(priority: .utility) { [weak self] in
            let file = deliver
                ? HeraFeed.file(nights: nights, tonight: tonight, today: clock.day(now), now: now, clock: clock,
                                appVersion: appVersion)
                : nil
            let result = HeraDelivery.write(file, wake: wakeFile)
            await self?.finish(result, deliver: deliver, now: now)
        }
    }

    private func finish(_ result: WriteResult, deliver: Bool, now: Date) {
        running = false
        switch result {
        case .noFolder:
            if !hasNoFolder {
                hasNoFolder = true
                AppLog.notice("Hera: this build has no App Group folder, nothing is written", category: "hera")
            }
        case .noHera:
            if !heraMissing {
                heraMissing = true
                AppLog.info("Hera: not set up on this device, nothing is written", category: "hera")
            }
            // The file is gone (or was never there): "Zuletzt geschrieben" goes with it.
            lastWritten = nil
            defaults.removeObject(forKey: HeraDelivery.lastWrittenKey)
        case .written:
            heraMissing = false
            lastWritten = now
            defaults.set(now, forKey: HeraDelivery.lastWrittenKey)
        case .unchanged, .failed:
            // On: both come only after the gate, so Hera is set up (the file already says the same, or the
            // write itself went wrong).
            if deliver { heraMissing = false }
        case .removed:
            break
        }
        if !deliver, result == .removed || result == .unchanged {
            // Off, and the file is gone: nothing more until it is on again.
            isCleared = true
            lastWritten = nil
            defaults.removeObject(forKey: HeraDelivery.lastWrittenKey)
        }
        if again {
            again = false
            passSoon()
        } else {
            endBackgroundTask()
        }
    }

    // MARK: Background launches

    /// Keeps a HealthKit background launch alive until the pass is done (no-op in the foreground).
    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Hera") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: File work (off the main thread)

    enum WriteResult: Equatable, Sendable {
        /// `written`: a file changed (or the daily heartbeat). `removed`: switched off, the files are deleted.
        /// `unchanged`: nothing to do (same content today; off and no file). `noHera`: on, but Hera isn't set
        /// up on this device – nothing written, earlier files removed.
        case written, removed, unchanged, noFolder, noHera, failed
    }

    /// One pass's file work, for both files. `file` nil: delivering is off – both files and the empty `hera/`
    /// folder go. On while Hera isn't set up on this device (no `<group>/Hera/`): nothing is written, and earlier
    /// files (from a build without the gate, or a Hera set up before) go the same way. `wake` nil while on (an
    /// iPad, a launch without the wake-up detection): wake.json goes, sleep.json is written. The Darwin
    /// notification is posted once per pass, whatever changed.
    nonisolated static func write(_ file: HeraSleepFile?, wake: HeraWakeFile? = nil) -> WriteResult {
        guard let groupFolder = groupFolder() else { return .noFolder }
        let appFolder = HeraSleep.appFolder(groupFolder: groupFolder)
        guard let file else {
            // wake.json first: `HeraWriter.remove` then finds `hera/` empty and deletes it.
            do {
                let wakeRemoved = try HeraWakeWriter.remove(appFolder: appFolder)
                let sleepRemoved = try HeraWriter.remove(appFolder: appFolder)
                guard wakeRemoved || sleepRemoved else { return .unchanged }
                postChanged()
                AppLog.info("Hera: files removed (switched off)", category: "hera")
                return .removed
            } catch {
                AppLog.warning("Hera: files not removed: \(ThaliaDelivery.logText(error))", category: "hera")
                return .failed
            }
        }
        // The gate agreed with Hera: only while `<group>/Hera/` exists (Hera creates it at its first start).
        // Always `.noHera` here, also when an earlier file can't be removed: the status says why nothing is
        // written, and a `.failed` with the switch on means Hera is set up.
        guard HeraSleep.isHeraSetUp(groupFolder: groupFolder) else {
            do {
                let wakeRemoved = try HeraWakeWriter.remove(appFolder: appFolder)
                let sleepRemoved = try HeraWriter.remove(appFolder: appFolder)
                if wakeRemoved || sleepRemoved {
                    postChanged()
                    AppLog.info("Hera: files removed (Hera isn't set up on this device)", category: "hera")
                }
            } catch {
                AppLog.warning("Hera: earlier files not removed: \(ThaliaDelivery.logText(error))", category: "hera")
            }
            return .noHera
        }
        // The folder first, excluded from backup before any value lands in it. The flag sits on the folder:
        // the atomic write replaces the files themselves each time. Without a confirmed exclusion nothing is
        // written, and files already there go: never a backup of Health-derived values.
        let folder = HeraSleep.folder(appFolder: appFolder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            AppLog.warning("Hera: folder not created: \(ThaliaDelivery.logText(error))", category: "hera")
            return .failed
        }
        guard excludeFromBackup(folder) else {
            AppLog.warning("Hera: the folder isn't excluded from backup, nothing is written", category: "hera")
            let wakeRemoved = (try? HeraWakeWriter.remove(appFolder: appFolder)) == true
            let sleepRemoved = (try? HeraWriter.remove(appFolder: appFolder)) == true
            if wakeRemoved || sleepRemoved { postChanged() }
            return .failed
        }
        // Each file on its own: a problem with one never keeps the other back.
        var changed = false
        var failed = false
        do {
            if try HeraWriter.write(file, appFolder: appFolder, options: writeOptions) {
                changed = true
                #if DEBUG
                verify(file, appFolder: appFolder)
                #endif
                AppLog.debug("Hera: sleep.json written (\(file.nights.count) nights)", category: "hera")
            }
        } catch {
            failed = true
            AppLog.warning("Hera: sleep.json not written: \(ThaliaDelivery.logText(error))", category: "hera")
        }
        do {
            if let wake {
                if try HeraWakeWriter.write(wake, appFolder: appFolder, options: writeOptions) {
                    changed = true
                    #if DEBUG
                    verify(wake, appFolder: appFolder)
                    #endif
                    AppLog.debug("Hera: wake.json written", category: "hera")
                }
            } else if try HeraWakeWriter.remove(appFolder: appFolder) {
                changed = true
                AppLog.info("Hera: wake.json removed (no wake-up detection on this device)", category: "hera")
            }
        } catch {
            failed = true
            AppLog.warning("Hera: wake.json not \(wake == nil ? "removed" : "written"): \(ThaliaDelivery.logText(error))",
                           category: "hera")
        }
        if changed { postChanged() }
        if failed { return .failed }
        return changed ? .written : .unchanged
    }

    /// The App Group's container (`SharedAppGroup` from Info.plist = `group.at.binisoft.shared`): Serena's
    /// folder `<group>/Serena` in it is the same one `WidgetBridge` and `ThaliaDelivery` use, Hera's is
    /// `<group>/Hera`. Nil without the App Group (unsigned builds).
    nonisolated static func groupFolder() -> URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    /// Keeps `url` (the `hera/` folder and everything in it) out of iCloud and device backups. True only when
    /// the flag reads back as set; false (logged) when it could not be set or confirmed.
    nonisolated static func excludeFromBackup(_ url: URL) -> Bool {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        do {
            try target.setResourceValues(values)
            // Read it back from the file system, not from the URL's cache.
            var check = url
            check.removeAllCachedResourceValues()
            guard try check.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
                AppLog.warning("Hera: backup exclusion doesn't read back as set", category: "hera")
                return false
            }
            return true
        } catch {
            AppLog.warning("Hera: backup exclusion not set: \(ThaliaDelivery.logText(error))", category: "hera")
            return false
        }
    }

    /// Tells Hera that the file changed or is gone: the Darwin notification `at.binisoft.serena.hera.changed`.
    nonisolated static func postChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(HeraSleep.changedNotification as CFString),
                                             nil, nil, true)
    }

    #if DEBUG
    /// Development builds read wake.json back as Hera would and log any difference.
    nonisolated static func verify(_ file: HeraWakeFile, appFolder: URL) {
        guard let data = try? Data(contentsOf: HeraWakeWriter.fileURL(appFolder: appFolder)) else {
            AppLog.warning("Hera: wake.json can't be read back", category: "hera")
            return
        }
        if HeraWakeWriter.read(data) != file {
            AppLog.warning("Hera: wake.json reads back differently", category: "hera")
        }
    }

    /// Development builds read the file back as Hera would and log any difference.
    nonisolated static func verify(_ file: HeraSleepFile, appFolder: URL) {
        guard let data = try? Data(contentsOf: HeraWriter.fileURL(appFolder: appFolder)) else {
            AppLog.warning("Hera: the file can't be read back", category: "hera")
            return
        }
        switch HeraSleepReader.read(data) {
        case .success(let read):
            if read.file != file || !read.skipped.isEmpty {
                AppLog.warning("Hera: the file reads back differently (\(read.skipped.count) nights skipped)",
                               category: "hera")
            }
        case .failure(let error):
            AppLog.warning("Hera: the file doesn't read back: \(error.reason)", category: "hera")
        }
    }
    #endif

    /// "22.12.2026, 07:05" (de_AT, relative: "heute, 07:05").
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
