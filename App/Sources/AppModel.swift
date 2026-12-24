import SwiftUI
import SwiftData
import CoreData
import UIKit
import BinisoftKit
import SerenaCore

/// The four tabs: Heute · Nächte · Routine · Wecker.
enum AppTab: Hashable {
    /// „Heute“ (`TonightView`).
    case tonight
    /// „Nächte“ (`SleepView`).
    case sleep
    /// „Routine“ (`LibraryView`, the evening routine on top).
    case library
    /// „Wecker“ (`AlarmsView`).
    case alarms
}

/// Every sheet the app can show. One place, so any screen (and the tour) can open any sheet.
enum AppSheet: Identifiable {
    case create
    case settings
    /// The evening routine („Abendroutine“): tonight's times, the evening steps, a guide and sounds.
    case eveningRoutine
    /// A note and tags for a night („Schlafnotiz“), by wake day.
    case sleepNote(String)
    /// Morning check-in for a wake day.
    case checkIn(String)
    /// Edit a night's times by hand (nil: a new night).
    case editNight(String?)
    /// The night detail (score, contributors, stages, vitals) for a wake day.
    case nightDetail(String)
    /// A trend's detail, for the night of a wake day (nil: latest).
    case trend(TrendMetric, String?)
    case insights
    /// How tonight's (or a night's) sleep need adds up.
    case sleepNeed(String?)
    case importData
    /// Copy a prompt for an AI to write a program, guide or night import.
    case aiPrompt
    /// New or edit a routine (nil: new).
    case routineEditor(UUID?)
    /// Explains Health access, then asks for it.
    case connectHealth
    /// One morning's alarm in the Wecker tab, by wake day: the switch and the wheel change a draft that only
    /// „Fertig“ saves (`AlarmsMorningEditor`).
    case alarmMorning(String)
    /// The Buddy's „Bericht“ for 7, 30 or 90 days (`ReportView`, `AppModel.openReport`).
    case report(ScorePeriodKind)

    var id: String {
        switch self {
        case .create: "create"
        case .settings: "settings"
        case .eveningRoutine: "evening-routine"
        case .sleepNote(let day): "sleep-note-" + day
        case .checkIn(let day): "check-in-" + day
        case .editNight(let day): "edit-night-" + (day ?? "new")
        case .nightDetail(let day): "night-" + day
        case .trend(let metric, let day): "trend-" + metric.rawValue + "-" + (day ?? "latest")
        case .insights: "insights"
        case .sleepNeed(let day): "need-" + (day ?? "tonight")
        case .importData: "import"
        case .aiPrompt: "ai-prompt"
        case .routineEditor(let id): "routine-" + (id?.uuidString ?? "new")
        case .connectHealth: "connect-health"
        case .alarmMorning(let day): "alarm-morning-" + day
        case .report(let range): "report-" + range.rawValue
        }
    }

    /// The sheet holds input that isn't saved yet (an editor, a form): navigation never closes it by itself –
    /// a tab changes behind it, another sheet waits until it is closed (`AppModel.present`).
    var holdsInput: Bool {
        switch self {
        case .sleepNote, .checkIn, .editNight, .routineEditor, .importData, .aiPrompt, .alarmMorning: true
        case .create, .settings, .eveningRoutine, .nightDetail, .trend, .insights, .sleepNeed, .connectHealth,
             .report: false
        }
    }
}

/// A section the night detail scrolls to when it opens (its `.id`).
enum NightDetailAnchor: Hashable {
    case vitals
}

struct TourRequest: Identifiable {
    let id = UUID()
    let steps: [TourStep<SerenaTourSnapshot>]
}

/// App-wide state and services. The tour's practice page gets its own instance on its own in-memory store
/// (`isSandbox`): no Health, no alarms, no Thalia, no Hera, nothing touches real data.
///
/// A launch before the first unlock after a restart (`isLockedLaunch`: the alarm's stop intent can launch Serena
/// then) is treated the same way: nothing protected can be read yet, so the store, the settings and every service
/// stay closed. The stop intent leaves its sign in `WakeInbox`. Once the iPhone has been unlocked, `onUnlocked`
/// lets `SerenaApp`'s model holder open a fresh model – with or without a window.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let mode: StorageMode
    let sync: SyncMonitor
    let toasts: ToastCenter
    let launch: LaunchOptions
    let isSandbox: Bool
    /// Launched before the first unlock after a restart: Serena's data can't be read yet, so nothing starts.
    let isLockedLaunch: Bool
    let settings: SettingsStore
    let analysis: AnalysisStore
    let alarms: AlarmService
    let recorder: NightRecorder
    let player: SoundPlayer
    let thalia: ThaliaDelivery
    /// Keeps the routines' own ticks in line with their steps after what no tap here saw (iPhone, real store only).
    let routineReconciler: RoutineReconciler
    /// The device-only sleep file for Hera (App Group, never iCloud).
    let hera: HeraDelivery
    /// The morning's wake-up (iPhone): wake.json for Hera and Serena's own night message follow it.
    let wake: WakeService
    /// Serena's own message about the night (iPhone, only when Hera doesn't send one).
    let nightMessenger: NightMessenger
    let watch: WatchLink
    /// The Buddy's short questions (at most one a day, never at night, never a notification); their history is
    /// device-only (`QuestionLogStore`).
    let buddyQuestions: BuddyQuestionService
    /// The Buddy's reports: the Bericht, the day's line on Heute.
    let reports: BuddyReports

    var tab: AppTab = .tonight
    var sheet: AppSheet?
    var tour: TourRequest?
    /// The practice page's model while the tour is open.
    var tourModel: AppModel?
    /// A CSV opened from Files / "Open in" – the import sheet picks it up.
    var pendingImport: URL?
    /// The night the Nächte tab shows (nil: the latest).
    var sleepDay: String?
    /// Where the night detail scrolls to once it opens (`-DemoScreen night-vitals`); the detail clears it.
    var nightDetailAnchor: NightDetailAnchor?
    /// The time Heute pretends it is (`-DemoScreen tonight-evening`, `-morning`, `-night`); nil: the real
    /// time. Only demo launches set it.
    var demoNow: Date?
    /// The `-DemoScreen` whose sheet is still to open: `startServices` opens it once the window is up.
    /// A notification tapped before the window is up waits here too.
    @ObservationIgnored private var pendingLaunchScreen: String?
    /// A sheet asked for while a sheet with input was open (`present`): it opens once that one is closed
    /// (`presentPending`, from the sheet's onDismiss).
    @ObservationIgnored private var pendingSheet: AppSheet?
    /// The first window is up (`startServices` ran): sheets can be shown.
    @ObservationIgnored private var isWindowUp = false
    /// The services that need no window run (`startWindowFreeServices`).
    @ObservationIgnored private var servicesStarted = false
    /// The window's observers (`startServices`) are in place.
    @ObservationIgnored private var windowObserversAdded = false
    /// A night message tapped before the window was up: its night opens once it is (`openNightDetail`).
    @ObservationIgnored private var pendingNightDetail: String?
    /// A launch before the first unlock: called once Serena's data can be read. `SerenaApp`'s model holder then
    /// replaces this model with one on the real data, outside any view, so also in a launch without a window.
    @ObservationIgnored var onUnlocked: (() -> Void)?
    /// What a launch before the first unlock listens to until then (`watchForUnlock`).
    @ObservationIgnored private var unlockObservers: [NSObjectProtocol] = []
    /// `onUnlocked` was called.
    @ObservationIgnored private var unlockHandled = false
    /// The brief is made again at the next moment the clock alone changes the watch's question
    /// (`scheduleBriefCheck`).
    @ObservationIgnored private var briefCheck: Task<Void, Never>?

    /// The wake day the morning check-in was last offered for (device-only): it is offered once per morning, also
    /// when the alarm was stopped while Serena wasn't in front.
    static let checkInOfferedKey = "serena.checkIn.offeredDay"
    /// How long the undo toast of a night Serena ended by herself stays (`ToastCenter`, 4.5 s with Undo), plus a
    /// moment: the check-in sheet would cover it, so it waits that long.
    nonisolated static let undoWindow: Duration = .seconds(5)

    /// - Parameter isLockedLaunch: Serena was launched before the first unlock after a restart (`SerenaApp`
    ///   checks `ProtectedData`). The store is an in-memory one then; settings stay in memory and nothing starts.
    init(container: ModelContainer, mode: StorageMode, launch: LaunchOptions = .current, isSandbox: Bool = false,
         isLockedLaunch: Bool = false) {
        self.container = container
        self.mode = mode
        self.launch = launch
        self.isSandbox = isSandbox
        self.isLockedLaunch = isLockedLaunch
        // Before the first unlock UserDefaults and iCloud key-value storage read empty: the shared settings would
        // keep those defaults for the whole run, and a save would write them over the real ones.
        let ephemeral = isSandbox || launch.isDemo || isLockedLaunch
        let real = !ephemeral && mode.allowsThalia
        // `-DemoScreen tonight-empty`: Heute without any night. Before the analysis reads the store.
        if !isSandbox, launch.isDemo, mode == .demo, launch.screen == "tonight-empty" {
            AppModel.clearDemoNights(container.mainContext)
        }
        sync = SyncMonitor(mode: isSandbox ? .demo : mode, appName: AppInfo.name)
        toasts = ToastCenter()
        settings = ephemeral ? SettingsStore(ephemeral: true) : SettingsStore.shared
        analysis = AnalysisStore(context: container.mainContext, settings: settings,
                                 health: ephemeral ? nil : HealthKitSource(), isDemo: ephemeral)
        alarms = AlarmService(settings: settings, isEnabled: !ephemeral)
        recorder = NightRecorder(context: container.mainContext, settings: settings, isEnabled: !ephemeral)
        player = SoundPlayer()
        thalia = ThaliaDelivery(container: container, settings: settings, isEnabled: real)
        routineReconciler = RoutineReconciler(container: container, isEnabled: real)
        let wakeService = WakeService(settings: settings, analysis: analysis, container: container, alarms: alarms,
                                      isEnabled: real)
        wake = wakeService
        hera = HeraDelivery(analysis: analysis, settings: settings, container: container, wake: wakeService,
                            isEnabled: real)
        nightMessenger = NightMessenger(analysis: analysis, settings: settings, container: container, isEnabled: real,
                                        wake: { [weak wakeService] in wakeService?.state })
        watch = WatchLink.shared
        // Demo, the tour and a launch before the first unlock work on in-memory copies: nothing reaches the real
        // question log or the Buddy's memory.
        buddyQuestions = BuddyQuestionService(analysis: analysis, settings: settings,
                                              log: QuestionLogStore.store(ephemeral: ephemeral), isPractice: ephemeral)
        reports = BuddyReports(analysis: analysis, settings: settings, memory: ephemeral ? .practice : .shared)
        guard !isSandbox else { return }
        guard !isLockedLaunch else {
            AppLog.notice("Launched before the first unlock: no service starts", category: "launch")
            watchForUnlock()
            return
        }
        applyLaunchOptions()
        // Cheap init: `SerenaApp.init` runs before the alarm's stop intent can stop the alert. Everything that
        // needs no window starts on the next main-actor turn – also in a background launch (HealthKit, the stop
        // intent, a watch message) that may never show one.
        Task { @MainActor [weak self] in
            self?.startWindowFreeServices()
        }
    }

    /// Now, or the demo's pretend time (`demoNow`). Heute, the night button and „Ins Bett“ use it.
    var now: Date { demoNow ?? Date() }

    var store: SerenaStore { SerenaStore(context: container.mainContext) }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    /// Starts everything that needs no window, once: Health observers (a background launch by HealthKit may never
    /// show a window), Hera's files, the night message, the wake-up detection (which drains the stop intent's
    /// inbox), the watch link (a watch message can launch Serena in the background), the alarms and Thalia.
    /// The callbacks are set before each service starts, so its first sign or event finds them.
    private func startWindowFreeServices() {
        guard !isSandbox, !isLockedLaunch, !servicesStarted else { return }
        servicesStarted = true
        if !launch.isDemo { store.purgeExpired() }
        analysis.start()
        // Hera's file follows the analysis, so it starts with it.
        hera.start()
        guard !launch.isDemo else { return }
        // After the analysis: the questions follow its recomputes, the settings and the day. Demo launches need
        // no call – the cards bring the practice log up to date at the demo's pretend time. A changed log (a pin,
        // an answer here or on the watch) changes the watch's question: the brief follows.
        buddyQuestions.onLogChange = { [weak self] in
            self?.publishBrief()
        }
        buddyQuestions.start()
        nightMessenger.start()
        wake.onAccepted = { [weak self] sign in
            // One Health read, so the night, the score and what follows them catch up.
            self?.analysis.refreshForWake(at: sign.at)
        }
        wake.onAlarmStop = { [weak self] sign in
            self?.wokeByAlarm(at: sign.at, wakeDay: sign.wakeDay, kind: sign.kind)
        }
        wake.onOpened = { [weak self] sign, mayCloseDiary in
            self?.wokeByOpening(sign, mayCloseDiary: mayCloseDiary)
        }
        wake.onInteracted = { [weak self] at in
            self?.nightSeen(at: at)
        }
        wake.closeNight = { [weak self] id, time, origin in
            self?.store.closeNight(id: id, at: time, origin: origin) ?? false
        }
        wake.start()
        // Events that came in before this are kept by the link and handed over now.
        watch.onEvent = { [weak self] event in
            self?.handle(event)
        }
        watch.activate()
        alarms.start(analysis: analysis, watch: watch)
        alarms.onAlarmStopped = { [weak self] day in
            self?.wokeByAlarm(at: Date(), wakeDay: day, kind: .alarmPhone)
        }
        // Before Thalia: its passes read the routine ticks right after the reconcile.
        routineReconciler.start()
        thalia.beforePass = { [weak self] in
            self?.routineReconciler.run()
        }
        thalia.start()
        publishBrief()
        NotificationCenter.default.addObserver(forName: .serenaAnalysisChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishBrief() }
        }
    }

    /// The first window is up: what needs it (the launch sheet, a tapped night message, the morning opening and
    /// the check-in offer) follows; the window-free services start here too if their task hasn't run yet.
    func startServices() {
        guard !isSandbox else { return }
        guard !isLockedLaunch else {
            reopenOnceUnlocked()
            return
        }
        isWindowUp = true
        startWindowFreeServices()
        presentLaunchSheet()
        presentPendingNightDetail()
        guard !launch.isDemo, !windowObserversAdded else { return }
        windowObserversAdded = true
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        }
        // The first activation may have passed before the window came up.
        if UIApplication.shared.applicationState == .active { becameActive() }
    }

    /// A launch before the first unlock listens, from its init and without a window, for what may run the process
    /// once the iPhone is unlocked: the first unlock itself, an activation, a later stop intent
    /// (`.serenaCheckUnlocked`). Each checks `ProtectedData` again (`reopenOnceUnlocked`).
    private func watchForUnlock() {
        let names: [Notification.Name] = [UIApplication.protectedDataDidBecomeAvailableNotification,
                                          UIApplication.didBecomeActiveNotification,
                                          UIApplication.willEnterForegroundNotification,
                                          .serenaCheckUnlocked]
        for name in names {
            unlockObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil,
                                                                          queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reopenOnceUnlocked() }
            })
        }
    }

    /// A launch before the first unlock: once Serena's data can be read, `onUnlocked` opens a model on the real
    /// store (its services start, the wake-up detection drains the stop intent's inbox). Until then nothing.
    func reopenOnceUnlocked() {
        guard isLockedLaunch, !unlockHandled, let onUnlocked, ProtectedData.isAvailable() else { return }
        unlockHandled = true
        for observer in unlockObservers { NotificationCenter.default.removeObserver(observer) }
        unlockObservers = []
        AppLog.info("Unlocked after a launch before the first unlock: opening Serena's data", category: "launch")
        onUnlocked()
    }

    /// What a model opened after a launch before the first unlock takes over from that one (`SerenaApp`): a
    /// notification tapped while it was still the app's.
    func takeOver(from locked: AppModel) {
        if let day = locked.pendingNightDetail, pendingNightDetail == nil { pendingNightDetail = day }
        if let screen = locked.pendingLaunchScreen, pendingLaunchScreen == nil { pendingLaunchScreen = screen }
    }

    /// Sends the brief to the watch (the widgets get theirs from `AnalysisStore`). This copy alone carries the
    /// Buddy's part – the open morning question and the week at a glance (`SerenaBrief.buddy`, WatchConnectivity
    /// only, never the App Group file). `WatchLink` sends only a changed brief. It runs at every recompute, when
    /// the question log changed (`BuddyQuestionService.onLogChange`), when Serena comes to the front and at the
    /// next moment the clock alone changes the question (`scheduleBriefCheck`).
    func publishBrief() {
        guard !isSandbox, !launch.isDemo, !isLockedLaunch else { return }
        var brief = analysis.brief
        // Only an iPhone has a watch (WatchConnectivity): an iPad skips the Buddy's work.
        if UIDevice.current.userInterfaceIdiom == .phone {
            let now = Date()
            let buddy = BuddyBrief(question: buddyQuestions.briefQuestion(now: now), week: reports.weekGlance(now: now))
            brief.buddy = buddy.isEmpty ? nil : buddy
            scheduleBriefCheck(after: now)
        }
        watch.send(brief: brief, settings: settings.value)
    }

    /// At 12:00 tomorrow's question is pinned and from the evening start the watch gets the coming night's
    /// question in place of today's (`BuddyQuestionService.nextBriefChange`) – with no recompute in between, so
    /// the brief is made again a moment after the next of those times while Serena runs. A suspended app doesn't
    /// run it then; the next recompute or opening sends the brief.
    private func scheduleBriefCheck(after now: Date) {
        briefCheck?.cancel()
        briefCheck = nil
        guard let next = buddyQuestions.nextBriefChange(after: now) else { return }
        let delay = next.timeIntervalSince(now) + 5
        briefCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.publishBrief()
        }
    }

    /// What the watch told the iPhone: its alarm rang, was stopped, snoozed or woke you early; "Ich bin wach", a
    /// check-in, "Ins Bett" or a Buddy answer there. The alarm service goes first (it cancels the iPhone's backup
    /// rings).
    func handle(_ event: WatchEvent) {
        alarms.handle(event)
        switch event.kind {
        case .alarmStopped:
            wokeByAlarm(at: event.at, wakeDay: event.wakeDay, kind: .alarmWatch)
        case .alarmSnoozed:
            wake.clear(wakeDay: event.wakeDay, at: event.at)
        case .wentToBed:
            // The watch's diary changed first and reaches this iPhone later through iCloud: the rule looks at this
            // iPhone's diary as it is, before the continued night arrives.
            wake.wentToBed(at: event.at)
        case .wokeUp:
            guard let sign = event.wakeSign else { break }
            if sign.kind == .button, store.wakeUp(at: event.at) != nil {
                // The watch ended its own copy of the night; this iPhone's copy ends at the same tap.
                Task { await recorder.stop() }
            }
            // The watch sends "button" only when its tap ended a night, so it counts even when this iPhone's copy
            // was already closed by iCloud.
            wake.record(sign)
        case .smartWake:
            store.updateExtras(wakeDay: event.wakeDay) { extras in
                extras.smartWakeAt = event.at
                extras.smartWakeReason = event.reason
                extras.smartWakeMinutesEarly = event.minutesEarly
            }
        case .answered:
            // Only the question log learns of it (and a mute goes into the settings): the watch wrote its "Ja" tag
            // into its own diary, which arrives through iCloud. Never a wake-up sign.
            buddyQuestions.receive(event)
        default:
            break
        }
    }

    // MARK: The night

    /// "Ins Bett" (going to bed): starts the night, offers Night sounds, sets the alarm.
    func goingToBed() {
        let time = now
        // Before the store saves: back in bed soon after the wake-up clears it, and the rule needs the diary as it
        // was (a 10:30 nap leaves the wake-up as it is).
        wake.wentToBed(at: time)
        let night = store.goingToBed(at: time)
        alarms.reschedule()
        if settings.value.recordSnoring, recorder.canRecord {
            Task { await recorder.start(wakeDay: night.wakeDay) }
        }
        toasts.show("Gute Nacht", symbol: "moon.zzz.fill") { [weak self] in
            guard let self else { return }
            Task { await self.recorder.stop() }
            self.store.cancelOpenNight(night)
        }
    }

    /// The alarm was stopped (iPhone or watch): the morning's wake-up sign, then the open night ends at the stop,
    /// Night sounds stop and the check-in is offered. Safe to call twice for one stop (the stop intent and
    /// AlarmKit's updates both report it): the sign is taken once, and a night that has ended stays as it is.
    func wokeByAlarm(at time: Date, wakeDay: String?, kind: WakeSignalKind) {
        wake.record(WakeSign(kind: kind, at: time, wakeDay: wakeDay))
        guard let night = store.wakeUp(at: time, origin: .alarm) else { return }
        Task { await recorder.stop() }
        offerCheckIn(night.wakeDay)
    }

    /// "Ich bin wach" (I'm up): ends the night and opens the morning check-in. The tap is the morning's wake-up
    /// sign only when it ended a night.
    func wakeUp() {
        let time = now
        guard let night = store.wakeUp(at: time) else { return }
        wake.record(WakeSign(kind: .button, at: time, wakeDay: night.wakeDay))
        Task { await recorder.stop() }
        if settings.value.morningCheckIn {
            markCheckInOffered(night.wakeDay)
            sheet = .checkIn(night.wakeDay)
        } else {
            toasts.show("Guten Morgen", symbol: "sun.max.fill")
        }
    }

    /// Serena opened in the morning counted as the wake-up (`WakeService`, at the first touch). On a morning
    /// with an alarm, not before it rang: then the diary waits for the alarm's stop (`mayCloseDiary` false).
    /// Otherwise the night still open ends at the opening moment, with an undo toast – else Heute would stay in
    /// "Gute Nacht" for up to 18 hours.
    private func wokeByOpening(_ sign: WakeSign, mayCloseDiary: Bool) {
        guard mayCloseDiary, let open = store.openNight(now: sign.at) else { return }
        let previous = open.log
        guard let night = store.wakeUp(at: sign.at) else { return }
        Task { await recorder.stop() }
        let day = night.wakeDay
        let time = SerenaFormat.clock(sign.at, clock: analysis.clock)
        toasts.show("Guten Morgen – Nacht um \(time) beendet", symbol: "sun.max.fill") { [weak self] in
            self?.undoOpenedWakeUp(night, previous: previous, wakeDay: day, closedAt: sign.at)
        }
        // The check-in sheet would cover the undo toast: it comes once the toast is gone, if the night stayed
        // closed.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: AppModel.undoWindow)
            guard let self, night.wokeAt == sign.at else { return }
            self.offerCheckIn(day)
        }
    }

    /// "Widerrufen" on that toast: the wake-up goes first (comparing the diary in between would end the night
    /// again), then the night is open as before. A check-in sheet for that night closes.
    private func undoOpenedWakeUp(_ record: Night, previous: NightLog, wakeDay: String, closedAt: Date) {
        wake.clear(wakeDay: wakeDay, at: Date())
        guard store.undoWakeUp(record, to: previous, closedAt: closedAt) else { return }
        AppLog.info("Morning opening undone (\(wakeDay))", category: "wake")
        if case .checkIn(let day)? = sheet, day == wakeDay { sheet = nil }
    }

    /// The person touched Serena in front: they see the night in the app, so Serena's message about it is
    /// withdrawn (or no longer replaced).
    private func nightSeen(at time: Date) {
        nightMessenger.markSeen(day: NightMessagePlan.day(now: time, clock: analysis.clock), at: time)
    }

    /// Serena came to the front with the window up: the morning opening waits for the first touch (the window's
    /// `TouchObserver`), and the check-in if one is due.
    private func becameActive() {
        guard isWindowUp, !isLockedLaunch else { return }
        TouchObserver.install()
        wake.appBecameActive(at: Date())
        // Ticks of the watch or another device may have arrived while Serena was away.
        routineReconciler.runSoon()
        offerCheckInIfDue()
        // The watch's question may have moved on with the time of day while Serena was away.
        publishBrief()
    }

    // MARK: The morning check-in

    /// Offers the check-in for the night that just ended: at once when Serena is in front with the window up and no
    /// other sheet is open, else at the next morning opening (`offerCheckInIfDue`). Never while the tour is open.
    private func offerCheckIn(_ wakeDay: String) {
        guard settings.value.morningCheckIn, isWindowUp, tour == nil, sheet == nil,
              UIApplication.shared.applicationState == .active else { return }
        markCheckInOffered(wakeDay)
        sheet = .checkIn(wakeDay)
    }

    /// At a morning opening: the check-in for today's night when it ended this morning (an alarm stopped while
    /// Serena wasn't in front, the watch, another device), it isn't rated yet and wasn't offered before. iPhone
    /// only, like the wake-up detection: an iPad opened later would ask again for a check-in skipped on the phone.
    /// A tag that a "Ja" to the Buddy's question for this night put there (in the evening sheet) doesn't count as
    /// a check-in.
    private func offerCheckInIfDue() {
        guard settings.value.morningCheckIn, isWindowUp, tour == nil, sheet == nil,
              UIDevice.current.userInterfaceIdiom == .phone else { return }
        let clock = analysis.clock
        let at = Date()
        let day = clock.day(at)
        let question = buddyQuestions.log.pinned(for: day)
        let answeredTag: String? = question?.answer == .yes ? question?.questionID : nil
        guard let end = WakeRules.morningEnd(wakeDay: day, clock: clock), at < end,
              UserDefaults.standard.string(forKey: Self.checkInOfferedKey) != day,
              let night = store.diaryNight(wakeDay: day), let woke = night.wokeAt,
              woke <= at, clock.day(woke) == day,
              night.qualityValue == nil, night.energy == nil,
              night.tags.allSatisfy({ $0 == answeredTag }) else { return }
        markCheckInOffered(day)
        sheet = .checkIn(day)
    }

    private func markCheckInOffered(_ wakeDay: String) {
        guard !isSandbox, !launch.isDemo else { return }
        UserDefaults.standard.set(wakeDay, forKey: Self.checkInOfferedKey)
    }

    // MARK: Navigation

    /// Shows a tab. An open sheet closes first (e.g. „Wecker stellen“ inside the sleep-need sheet) – but never one
    /// with input that isn't saved yet (`AppSheet.holdsInput`): then the tab changes behind it.
    func show(_ tab: AppTab) {
        if sheet?.holdsInput != true { sheet = nil }
        self.tab = tab
    }

    /// The Wecker tab, from anywhere (the night button, Heute's plan rows, the Wecker link in Settings, ⌥⌘A) –
    /// the only place where alarms change. It closes Settings and other sheets without input (`show`).
    func showAlarms() {
        show(.alarms)
    }

    /// „Abendroutine öffnen“: Heute, the Routine tab, the + sheet, ⇧⌘R and the wind-down reminder.
    func openEveningRoutine() {
        guard tour == nil else {
            AppLog.info("Evening routine not opened: the tour is open", category: "navigation")
            return
        }
        // A notification that launched the app arrives before the window: open it once the window is up.
        guard isSandbox || isWindowUp else {
            pendingLaunchScreen = "evening-routine"
            return
        }
        present(.eveningRoutine)
    }

    /// A tap on Serena's message about the night (`NotificationRouter`): that night's detail, for its own wake day
    /// (nil: the latest night). Like the evening routine it waits for the window when the tap launched the app.
    func openNightDetail(_ wakeDay: String?) {
        guard tour == nil else {
            AppLog.info("Night detail not opened: the tour is open", category: "navigation")
            return
        }
        guard isSandbox || isWindowUp else {
            pendingNightDetail = wakeDay ?? ""
            return
        }
        guard let day = wakeDay.flatMap({ $0.isEmpty ? nil : $0 }) ?? analysis.latest?.wakeDay else { return }
        present(.nightDetail(day))
    }

    /// The night message tapped before the window was up, shortly after it is (like `presentLaunchSheet`).
    private func presentPendingNightDetail() {
        guard let day = pendingNightDetail else { return }
        pendingNightDetail = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            self?.openNightDetail(day)
        }
    }

    /// „Schlafnotiz hinzufügen“ for a night (nil: last night, `lastNightWakeDay`). Does nothing without a
    /// night.
    func addSleepNote(wakeDay: String? = nil) {
        guard let day = wakeDay ?? lastNightWakeDay() else { return }
        present(.sleepNote(day))
    }

    /// The night a „Schlafnotiz“ is for: the latest diary or analysed night up to today, never the night in
    /// progress or a later one. Nil when there is none yet.
    func lastNightWakeDay() -> String? {
        let clock = analysis.clock
        let at = now
        let today = clock.day(at)
        let openDay = store.openNight(now: at)?.wakeDay
        var days = store.logs().map(\.wakeDay)
        if let latest = analysis.latest?.wakeDay { days.append(latest) }
        return days.filter { $0 <= today && $0 != openDay }.max()
    }

    /// Shows a sheet. Another open sheet closes first and the new one follows once it is gone (as in
    /// `startTour`); the same sheet stays as it is. A sheet with input that isn't saved yet (`holdsInput`: the
    /// night editor, the check-in, a sleep note …) is never replaced: the new sheet waits and opens once that
    /// one is closed (`presentPending`). The wind-down reminder and the keyboard commands come this way.
    func present(_ next: AppSheet) {
        guard let current = sheet else {
            sheet = next
            return
        }
        guard current.id != next.id else { return }
        guard !current.holdsInput else {
            pendingSheet = next
            AppLog.info("Sheet \(next.id) waits until \(current.id) is closed", category: "navigation")
            return
        }
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, self.sheet == nil, self.tour == nil else { return }
            self.sheet = next
        }
    }

    /// A sheet closed: the one that waited for it (`present`) opens now. AppChrome calls it from the sheet's
    /// onDismiss, so the next sheet never collides with the closing one.
    func presentPending() {
        guard let next = pendingSheet else { return }
        pendingSheet = nil
        guard sheet == nil, tour == nil else { return }
        sheet = next
    }

    // MARK: Tour

    /// Opens the tour once after install, and the What's new steps after an update that added some.
    func offerTourIfNeeded() {
        guard !isSandbox, !launch.isDemo, !isLockedLaunch, tour == nil else { return }
        let steps = TourSchedule().stepsToOffer(SerenaTour.catalog)
        guard !steps.isEmpty else { return }
        AppLog.info("Tour offered (\(steps.count) steps)", category: "tour")
        tour = TourRequest(steps: steps)
    }

    /// Replay from Settings → Serena-Tour. A sheet has to close first.
    func startTour() {
        guard sheet != nil else {
            tour = TourRequest(steps: SerenaTour.catalog.allSteps)
            return
        }
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.tour = TourRequest(steps: SerenaTour.catalog.allSteps)
        }
    }

    func finishTour() {
        TourSchedule().markSeen(SerenaTour.catalog)
        tour = nil
        tourModel = nil
    }

    /// A CSV opened from Files or another app. The import sheet waits while another sheet holds input.
    func open(_ url: URL) {
        AppLog.info("Opened \(url.lastPathComponent)", category: "import")
        pendingImport = url
        present(.importData)
    }

    // MARK: Launch arguments (screenshots in CI)

    /// `-Demo -DemoScreen <name>` opens a screen; `-Tour` / `-TourStep <id>` open the tour.
    /// The tab is set right away; a sheet waits for the window (`presentLaunchSheet`).
    ///
    /// Names: tonight (alias today, recovery), tonight-evening, tonight-morning, tonight-night, tonight-empty,
    /// tonight-trend (Heute at the morning time; `TonightView` scrolls to „Verlauf“), sleep, night, night-vitals,
    /// trends, insights, routine (alias library), alarms, alarm-edit (the Wecker tab with the morning editor for
    /// the coming wake day), evening-routine, sleep-note, check-in, create, import, settings, report (the Bericht
    /// for 7 days, over the Nächte tab).
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        switch launch.screen {
        case "tonight", "today", "recovery", "tonight-evening", "tonight-morning", "tonight-night", "tonight-empty",
             "tonight-trend", "evening-routine", "sleep-note":
            tab = .tonight
        case "sleep", "night", "night-vitals", "trends", "insights", "report": tab = .sleep
        case "routine", "library": tab = .library
        case "alarms", "alarm-edit": tab = .alarms
        default: break
        }
        if launch.screen == "night-vitals" { nightDetailAnchor = .vitals }
        if launch.isDemo, let screen = launch.screen { applyDemoTime(screen) }
        pendingLaunchScreen = launch.screen
        if launch.startTour { startTour() }
    }

    /// The pretend time for the Heute phases, on the demo's latest day (the demo nights end today):
    /// morning after the last wake-up (also for tonight-trend, Heute's score and „Verlauf“), evening shortly
    /// before the wind-down, night after „Ins Bett“ (with a demo night in progress).
    private func applyDemoTime(_ screen: String) {
        let clock = analysis.clock
        let day = analysis.latest?.wakeDay ?? clock.day(Date())
        // Tonight's plan when it belongs to that evening (it follows the real time, not the pretend one).
        var bedtime: BedtimeRecommendation?
        if let planned = analysis.tonight?.bedtime, clock.day(planned.lightsOut) == day {
            bedtime = planned
        }
        switch screen {
        case "tonight-morning", "tonight-trend":
            if let woke = analysis.latest?.metrics?.finalWake, clock.day(woke) == day,
               clock.minutesAfterMidnight(woke) < 11 * 60 {
                demoNow = woke.addingTimeInterval(25 * 60)
            } else {
                demoNow = clock.date(day: day, minutes: 7 * 60 + 30)
            }
        case "tonight-evening", "evening-routine":
            demoNow = bedtime.map { $0.windDownAt.addingTimeInterval(-15 * 60) }
                ?? clock.date(day: day, minutes: 21 * 60)
        case "tonight-night":
            guard let lightsOut = bedtime?.lightsOut ?? clock.date(day: day, minutes: 22 * 60 + 30) else { return }
            let inBed = lightsOut.addingTimeInterval(5 * 60)
            demoNow = inBed.addingTimeInterval(55 * 60)
            // The demo store is in memory: a night in progress since shortly after lights-out.
            if store.openNight(now: inBed.addingTimeInterval(60)) == nil {
                _ = store.goingToBed(at: inBed)
                analysis.recomputeNow()
            }
        default:
            break
        }
    }

    /// `-DemoScreen tonight-empty`: removes the demo's nights, Health days and habit ticks (in-memory demo
    /// store only), so Heute shows its empty state.
    private static func clearDemoNights(_ context: ModelContext) {
        for night in (try? context.fetch(FetchDescriptor<Night>())) ?? [] { context.delete(night) }
        for day in (try? context.fetch(FetchDescriptor<HealthDay>())) ?? [] { context.delete(day) }
        for habit in (try? context.fetch(FetchDescriptor<HabitLog>())) ?? [] { context.delete(habit) }
        try? context.save()
    }

    /// `-DemoScreen` names whose sheet shows the latest night: they wait for the analysis to have one.
    private static let nightScreens: Set<String> = ["night", "night-vitals", "check-in", "sleep-note"]

    /// The sheet for a `-DemoScreen` name (nil: none, or no night analysed yet).
    private func launchSheet(for screen: String) -> AppSheet? {
        let latest = analysis.latest?.wakeDay
        switch screen {
        case "night", "night-vitals": return latest.map { AppSheet.nightDetail($0) }
        case "check-in": return latest.map { AppSheet.checkIn($0) }
        case "sleep-note": return lastNightWakeDay().map { AppSheet.sleepNote($0) }
        case "evening-routine": return .eveningRoutine
        case "trends": return .trend(.timeAsleep, nil)
        case "insights": return .insights
        case "create": return .create
        case "import": return .importData
        case "settings": return .settings
        case "alarm-edit":
            return .alarmMorning(AlarmPlanner.comingWakeDay(settings: settings.value, now: Date(), clock: .current))
        case "report": return .report(.days)
        default: return nil
        }
    }

    /// Opens the `-DemoScreen` sheet once, shortly after the window is up: a sheet set while the app is
    /// still launching can get lost on a slow simulator. A night's sheet also waits (up to 10 s) for the
    /// analysis – demo data is analysed in `AnalysisStore.init`, so it's usually there at once.
    private func presentLaunchSheet() {
        guard let screen = pendingLaunchScreen else { return }
        pendingLaunchScreen = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            for _ in 0..<50 {
                guard let self else { return }
                if let sheet = self.launchSheet(for: screen) {
                    if self.sheet == nil, self.tour == nil { self.sheet = sheet }
                    return
                }
                guard AppModel.nightScreens.contains(screen) else { return }
                try? await Task.sleep(for: .milliseconds(200))
            }
            AppLog.notice("Demo screen \(screen): no night to open", category: "launch")
        }
    }
}

/// The one writer that brings the routines' own ticks (`routine-<uuid>`) back in line with their steps after what no
/// tap on this iPhone saw: steps the watch or another device ticked at the same time as this one, which only meet
/// after the iCloud sync. Runs after each iCloud import, when Serena comes to the front, on a new day and at the start
/// of each Thalia pass (`ThaliaDelivery.beforePass`), over each routine's current night and Thalia's window
/// (`SerenaStore.reconcileRoutines`, Core's `RoutineChecklist.repair`).
///
/// On the iPhone and Serena's real store only, so one device repairs and two never write the same night at once:
/// never on the watch, an iPad, the demo, the tour, a launch before the first unlock or an in-memory store. An edit
/// or an import brings its own routine ticks in line on the device that makes it.
@MainActor
final class RoutineReconciler {
    /// Quiet time after a trigger (an iCloud import ends in bursts).
    nonisolated static let debounce: Duration = .seconds(1)

    let isEnabled: Bool
    private let container: ModelContainer
    private var observers: [NSObjectProtocol] = []
    private var pending: Task<Void, Never>?
    private var started = false

    /// `isEnabled` false (demo, tour, a launch before the first unlock): it never writes.
    init(container: ModelContainer, isEnabled: Bool) {
        self.container = container
        self.isEnabled = isEnabled && UIDevice.current.userInterfaceIdiom == .phone
            && !container.configurations.contains { $0.isStoredInMemoryOnly }
    }

    /// Starts listening (once) and reconciles soon.
    func start() {
        guard isEnabled, !started else { return }
        started = true
        let center = NotificationCenter.default
        // Ticks from the other devices: right after the own iCloud import ends.
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { self?.runSoon() }
        })
        // A new day moves each routine's current night.
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.runSoon() }
        })
        runSoon()
    }

    /// A reconcile after `debounce` of quiet (a newer trigger starts the wait again).
    func runSoon() {
        guard isEnabled, started else { return }
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: RoutineReconciler.debounce)
            guard !Task.isCancelled else { return }
            self?.run()
        }
    }

    /// Reconciles now; true when something was written.
    @discardableResult
    func run(at now: Date = Date()) -> Bool {
        guard isEnabled else { return false }
        return SerenaStore(context: container.mainContext).reconcileRoutines(at: now)
    }
}

extension StorageMode {
    /// Thalia gets nights only from Serena's real store – never demo, preview or in-memory ones.
    var allowsThalia: Bool {
        switch self {
        case .iCloud, .local: true
        default: false
        }
    }
}
