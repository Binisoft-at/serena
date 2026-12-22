import SwiftUI
import SwiftData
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
        }
    }

    /// The sheet holds input that isn't saved yet (an editor, a form): navigation never closes it by itself –
    /// a tab changes behind it, another sheet waits until it is closed (`AppModel.present`).
    var holdsInput: Bool {
        switch self {
        case .sleepNote, .checkIn, .editNight, .routineEditor, .importData, .aiPrompt: true
        case .create, .settings, .eveningRoutine, .nightDetail, .trend, .insights, .sleepNeed, .connectHealth: false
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
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let mode: StorageMode
    let sync: SyncMonitor
    let toasts: ToastCenter
    let launch: LaunchOptions
    let isSandbox: Bool
    let settings: SettingsStore
    let analysis: AnalysisStore
    let alarms: AlarmService
    let recorder: NightRecorder
    let player: SoundPlayer
    let thalia: ThaliaDelivery
    /// The device-only sleep file for Hera (App Group, never iCloud).
    let hera: HeraDelivery
    let watch: WatchLink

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

    init(container: ModelContainer, mode: StorageMode, launch: LaunchOptions = .current, isSandbox: Bool = false) {
        self.container = container
        self.mode = mode
        self.launch = launch
        self.isSandbox = isSandbox
        let ephemeral = isSandbox || launch.isDemo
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
        thalia = ThaliaDelivery(container: container, settings: settings, isEnabled: !ephemeral && mode.allowsThalia)
        hera = HeraDelivery(analysis: analysis, settings: settings, container: container,
                            isEnabled: !ephemeral && mode.allowsThalia)
        watch = WatchLink.shared
        guard !isSandbox else { return }
        applyLaunchOptions()
        if !launch.isDemo { store.purgeExpired() }
        // Health observers right away: a background launch by HealthKit may never show a window. Hera's file
        // follows the analysis, so it starts with it.
        analysis.start()
        hera.start()
    }

    /// Now, or the demo's pretend time (`demoNow`). Heute, the night button and „Ins Bett“ use it.
    var now: Date { demoNow ?? Date() }

    var store: SerenaStore { SerenaStore(context: container.mainContext) }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    /// Starts the services once the first window is up.
    func startServices() {
        guard !isSandbox else { return }
        isWindowUp = true
        analysis.start()
        presentLaunchSheet()
        guard !launch.isDemo else { return }
        watch.activate()
        alarms.start(analysis: analysis, watch: watch)
        alarms.onAlarmStopped = { [weak self] _ in
            self?.wokeByAlarm(at: Date())
        }
        thalia.start()
        watch.onEvent = { [weak self] event in
            self?.handle(event)
        }
        publishBrief()
        NotificationCenter.default.addObserver(forName: .serenaAnalysisChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishBrief() }
        }
    }

    /// Sends the brief to the watch (the widgets get it from `AnalysisStore`).
    func publishBrief() {
        guard !isSandbox, !launch.isDemo else { return }
        watch.send(brief: analysis.brief, settings: settings.value)
    }

    /// The watch alarm rang, was stopped or woke you early.
    func handle(_ event: WatchEvent) {
        alarms.handle(event)
        switch event.kind {
        case .alarmStopped:
            wokeByAlarm(at: event.at)
        case .smartWake:
            store.updateExtras(wakeDay: event.wakeDay) { extras in
                extras.smartWakeAt = event.at
                extras.smartWakeReason = event.reason
                extras.smartWakeMinutesEarly = event.minutesEarly
            }
        default:
            break
        }
    }

    // MARK: The night

    /// "Ins Bett" (going to bed): starts the night, offers Night sounds, sets the alarm.
    func goingToBed() {
        let night = store.goingToBed(at: now)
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

    /// The alarm was stopped (iPhone or watch): ends the open night, stops Night sounds, offers the check-in.
    func wokeByAlarm(at time: Date) {
        guard let night = store.wakeUp(at: time, origin: .alarm) else { return }
        Task { await recorder.stop() }
        if settings.value.morningCheckIn, sheet == nil {
            sheet = .checkIn(night.wakeDay)
        }
    }

    /// "Ich bin wach" (I'm up): ends the night and opens the morning check-in.
    func wakeUp() {
        guard let night = store.wakeUp(at: now) else { return }
        Task { await recorder.stop() }
        if settings.value.morningCheckIn {
            sheet = .checkIn(night.wakeDay)
        } else {
            toasts.show("Guten Morgen", symbol: "sun.max.fill")
        }
    }

    // MARK: Navigation

    /// Shows a tab. An open sheet closes first (e.g. „Wecker stellen“ inside the sleep-need sheet) – but never one
    /// with input that isn't saved yet (`AppSheet.holdsInput`): then the tab changes behind it.
    func show(_ tab: AppTab) {
        if sheet?.holdsInput != true { sheet = nil }
        self.tab = tab
    }

    /// The Wecker tab, from anywhere (the night button, the plan rows, ⌥⌘A).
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
        guard !isSandbox, !launch.isDemo, tour == nil else { return }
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
    /// sleep, night, night-vitals, trends, insights, routine (alias library), alarms, evening-routine,
    /// sleep-note, check-in, create, import, settings.
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        switch launch.screen {
        case "tonight", "today", "recovery", "tonight-evening", "tonight-morning", "tonight-night", "tonight-empty",
             "evening-routine", "sleep-note":
            tab = .tonight
        case "sleep", "night", "night-vitals", "trends", "insights": tab = .sleep
        case "routine", "library": tab = .library
        case "alarms": tab = .alarms
        default: break
        }
        if launch.screen == "night-vitals" { nightDetailAnchor = .vitals }
        if launch.isDemo, let screen = launch.screen { applyDemoTime(screen) }
        pendingLaunchScreen = launch.screen
        if launch.startTour { startTour() }
    }

    /// The pretend time for the Heute phases, on the demo's latest day (the demo nights end today):
    /// morning after the last wake-up, evening shortly before the wind-down, night after „Ins Bett“ (with a
    /// demo night in progress).
    private func applyDemoTime(_ screen: String) {
        let clock = analysis.clock
        let day = analysis.latest?.wakeDay ?? clock.day(Date())
        // Tonight's plan when it belongs to that evening (it follows the real time, not the pretend one).
        var bedtime: BedtimeRecommendation?
        if let planned = analysis.tonight?.bedtime, clock.day(planned.lightsOut) == day {
            bedtime = planned
        }
        switch screen {
        case "tonight-morning":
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

extension StorageMode {
    /// Thalia gets nights only from Serena's real store – never demo, preview or in-memory ones.
    var allowsThalia: Bool {
        switch self {
        case .iCloud, .local: true
        default: false
        }
    }
}
