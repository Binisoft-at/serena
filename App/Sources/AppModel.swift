import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

enum AppTab: Hashable {
    case tonight, sleep, recovery, library
}

/// Every sheet the app can show. One place, so any screen (and the tour) can open any sheet.
enum AppSheet: Identifiable {
    case create
    case settings
    /// Alarm schedule, smart wake, where it rings.
    case alarms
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
        case .alarms: "alarms"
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
}

struct TourRequest: Identifiable {
    let id = UUID()
    let steps: [TourStep<SerenaTourSnapshot>]
}

/// App-wide state and services. The tour's practice page gets its own instance on its own in-memory store
/// (`isSandbox`): no Health, no alarms, no Thalia, nothing touches real data.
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
    let watch: WatchLink

    var tab: AppTab = .tonight
    var sheet: AppSheet?
    var tour: TourRequest?
    /// The practice page's model while the tour is open.
    var tourModel: AppModel?
    /// A CSV opened from Files / "Open in" – the import sheet picks it up.
    var pendingImport: URL?
    /// The night the Sleep tab shows (nil: the latest).
    var sleepDay: String?

    init(container: ModelContainer, mode: StorageMode, launch: LaunchOptions = .current, isSandbox: Bool = false) {
        self.container = container
        self.mode = mode
        self.launch = launch
        self.isSandbox = isSandbox
        let ephemeral = isSandbox || launch.isDemo
        sync = SyncMonitor(mode: isSandbox ? .demo : mode, appName: AppInfo.name)
        toasts = ToastCenter()
        settings = ephemeral ? SettingsStore(ephemeral: true) : SettingsStore.shared
        analysis = AnalysisStore(context: container.mainContext, settings: settings,
                                 health: ephemeral ? nil : HealthKitSource(), isDemo: ephemeral)
        alarms = AlarmService(settings: settings, isEnabled: !ephemeral)
        recorder = NightRecorder(context: container.mainContext, settings: settings, isEnabled: !ephemeral)
        player = SoundPlayer()
        thalia = ThaliaDelivery(container: container, settings: settings, isEnabled: !ephemeral && mode.allowsThalia)
        watch = WatchLink.shared
        guard !isSandbox else { return }
        applyLaunchOptions()
        if !launch.isDemo { store.purgeExpired() }
        // Health observers right away: a background launch by HealthKit may never show a window.
        analysis.start()
    }

    var store: SerenaStore { SerenaStore(context: container.mainContext) }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    /// Starts the services once the first window is up.
    func startServices() {
        guard !isSandbox else { return }
        analysis.start()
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
        let night = store.goingToBed()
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
        guard let night = store.wakeUp() else { return }
        Task { await recorder.stop() }
        if settings.value.morningCheckIn {
            sheet = .checkIn(night.wakeDay)
        } else {
            toasts.show("Guten Morgen", symbol: "sun.max.fill")
        }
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

    /// A CSV opened from Files or another app.
    func open(_ url: URL) {
        AppLog.info("Opened \(url.lastPathComponent)", category: "import")
        pendingImport = url
        sheet = .importData
    }

    // MARK: Launch arguments (screenshots in CI)

    /// `-Demo -DemoScreen <name>` opens a screen; `-Tour` / `-TourStep <id>` open the tour.
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        let latest = analysis.latest?.wakeDay
        switch launch.screen {
        case "tonight": tab = .tonight
        case "sleep": tab = .sleep
        case "recovery": tab = .recovery
        case "library": tab = .library
        case "night":
            tab = .sleep
            if let latest { sheet = .nightDetail(latest) }
        case "night-vitals":
            tab = .sleep
            if let latest { sheet = .nightDetail(latest) }
        case "trends":
            tab = .sleep
            sheet = .trend(.timeAsleep, nil)
        case "insights":
            tab = .sleep
            sheet = .insights
        case "alarms": sheet = .alarms
        case "check-in":
            if let latest { sheet = .checkIn(latest) }
        case "create": sheet = .create
        case "import": sheet = .importData
        case "settings": sheet = .settings
        default: break
        }
        if launch.startTour { startTour() }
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
