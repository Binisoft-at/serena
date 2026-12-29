import Foundation
import Observation
import SwiftData
import WatchKit
import WidgetKit
import BinisoftKit
import SerenaCore

/// Where the watch's navigation stack can go.
enum WatchRoute: Hashable {
    case checkIn(String)
    case habits
    case alarm
    /// Last night's detail ("Was den Wert ausmacht") for a wake day.
    case night(String)
    /// "Deine Woche": the Buddy's 7-day glance from the iPhone (`WatchReportView`).
    case week
    /// "Andere Antwort" to this morning's short question: "Weiß nicht" and "Nicht mehr fragen"
    /// (`WatchQuestionAnswersView`).
    case otherAnswer
}

/// The watch app's state and actions: the shared store (synced on its own through iCloud), the synced settings,
/// the link to the iPhone, the smart alarm, the watch's own score (`WatchScoreEngine`) and the Buddy's question
/// and week from the iPhone's brief (`WatchModel+Questions`). Demo launches and previews keep everything in memory
/// and never touch the alarm, WatchConnectivity, Apple Health or the complications.
@MainActor
@Observable
final class WatchModel {
    let container: ModelContainer
    let launch: LaunchOptions
    let isPreview: Bool
    let settings: SettingsStore
    let link: WatchLink
    let alarm: WatchAlarmSession
    let engine: WatchScoreEngine

    var path: [WatchRoute] = []
    /// The moment the texts refer to ("Morgen", "Heute"); renewed whenever the app comes to the front and
    /// whenever the brief is published.
    private(set) var now = Date()
    /// The brief the watch shows and publishes (`publishComplications`); nil before the first publish.
    private(set) var displayBrief: SerenaBrief?
    /// A Serena complication is on one of the watch's faces (WidgetKit); nil until known. The night detail
    /// suggests adding one otherwise: background refreshes only run with one on the active face.
    private(set) var complicationInstalled: Bool?
    /// The Buddy question answered on this watch, "id|wakeDay" (device-only UserDefaults
    /// `WatchModel.answeredKey`), so it stays hidden offline. Written only by `WatchModel+Questions`; nil in demo
    /// launches and previews.
    var answeredQuestionKey: String?
    /// An answer just given on the home: its "Danke, ist notiert." stands in the question's place until the home
    /// next appears (`WatchModel+Questions`).
    var questionThanks: WatchQuestionThanks?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// The morning (`checkInDay`) the app last went to the background on: a page left open then gives way to the
    /// home on a new morning (`startNewMorning`).
    @ObservationIgnored private var backgroundDay: String?
    /// The home's face in the system's last snapshot of the app (`prepareSnapshot`), nil until one is taken in
    /// this process; and the face a snapshot was last asked for (`refreshSnapshot(over:)`).
    @ObservationIgnored private var snapshotFace: BriefFace?
    @ObservationIgnored private var requestedSnapshotFace: BriefFace?

    /// The running app's model, for the app delegate's snapshot tasks (set in `start()`; never in previews).
    static weak var running: WatchModel?

    init(container: ModelContainer, launch: LaunchOptions = .current, isPreview: Bool = false) {
        self.container = container
        self.launch = launch
        self.isPreview = isPreview
        settings = launch.isDemo || isPreview ? SettingsStore(ephemeral: true) : SettingsStore.shared
        link = WatchLink.shared
        alarm = WatchAlarmSession.shared
        engine = WatchScoreEngine.shared
        if !launch.isDemo && !isPreview {
            answeredQuestionKey = UserDefaults.standard.string(forKey: Self.answeredKey)
        }
    }

    var isDemo: Bool { launch.isDemo || isPreview }
    var store: SerenaStore { SerenaStore(context: container.mainContext) }
    var clock: DayClock { .current }

    /// Starts the link, the alarm and the score engine once, at launch – before the system can hand over an alarm
    /// session. Nothing here waits for Apple Health: the engine shows its cached night at once and reads in a task
    /// of its own.
    func start() {
        guard !started else { return }
        started = true
        if !isPreview { Self.running = self }
        alarm.configure(container: container, settings: settings, link: link, isEnabled: !isDemo)
        engine.configure(container: container, settings: settings, link: link, isEnabled: !isDemo)
        alarm.onWokeUp = { [weak self] _ in
            // The home's hero shows the score (or "Wird ausgewertet …") as soon as the ring screen closes; no sheet
            // covers it – the check-in is the row below. The engine reads the night now and again shortly after
            // (its background refresh follows the alarm stop, `WatchScoreSchedule`).
            self?.path = []
            self?.engine.refresh(.wokeUp)
        }
        guard !isDemo else { return }
        engine.onChange = { [weak self] in self?.publishInBackground() }
        engine.homeFace = { [weak self] date in
            guard let self else { return nil }
            // nil: the face the system's picture of the app shows or is about to show (the snapshot asked for, else
            // the last one taken), else the one last published.
            return date.map { self.face(at: $0) } ?? self.requestedSnapshotFace ?? self.snapshotFace ?? self.scoreFace
        }
        link.onBrief = { [weak self] _ in
            self?.publishInBackground()
            // A new brief may carry the basis this morning's night still waited for.
            self?.engine.refresh(.brief)
        }
        link.activate()
        for name in [Notification.Name.serenaDataChanged, .serenaSettingsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.publishInBackground()
                    self?.engine.refresh(.dataChanged)
                }
            })
        }
        publishComplications()
        engine.start()
    }

    /// The app came to the front: the only moment watchOS lets it schedule the alarm. The cached face is already
    /// up; the engine reads Health again unless this morning's night is fresh. A score not seen yet today brings
    /// the home (and its hero) back to the front.
    func becameActive() {
        now = Date()
        guard !isDemo else { return }
        // The home appears afresh: an answer's "Danke, ist notiert." has had its moment.
        clearQuestionThanks()
        alarm.refresh("app active")
        publishComplications()
        startNewMorning()
        showUnseenScore()
        engine.refresh(.foreground)
        updateComplicationInstalled()
    }

    /// The app went to the background: the next background refresh is asked for (only one is kept by watchOS).
    func wentToBackground() {
        guard !isDemo else { return }
        backgroundDay = checkInDay
        engine.scheduleNext()
    }

    /// The system is about to take its picture of the app (the Dock, the first frame on a wrist raise): the home is
    /// brought to this moment, never left at the face of the last time the app was in front. After a long pause
    /// (`returnToHome`, watchOS's return to the default state) and on a new morning, pages left open give way to
    /// the home – only this morning's check-in stays (its answers aren't saved yet). Returns whether the app is
    /// back at its home and when the picture goes stale (the face's next change).
    func prepareSnapshot(returnToHome: Bool) -> (atHome: Bool, expires: Date?) {
        guard !isDemo else { return (path.isEmpty, nil) }
        publishComplications()
        if returnToHome {
            path = Self.keepingCheckIn(path, day: checkInDay)
        } else {
            startNewMorning()
        }
        snapshotFace = scoreFace
        requestedSnapshotFace = nil
        return (path.isEmpty, displayBrief?.faceChanges(after: now, clock: clock).first)
    }

    /// `publishComplications` for news that can come while the app isn't in front (the score engine's new night,
    /// HealthKit's delivery, the iPhone's brief, a synced change), plus a fresh snapshot when the home's face
    /// changed: the system's picture of the app is what a wrist raise shows first, and it would keep the old face
    /// – „Wird ausgewertet …“ until noon – while the score is already in.
    private func publishInBackground() {
        let before = scoreFace
        publishComplications()
        refreshSnapshot(over: before)
    }

    /// Asks watchOS for a snapshot now when the app is in the background and its home's face differs from the one
    /// the last snapshot shows (`before`, the face published until now, when none was taken in this process). Once
    /// per new face (`prepareSnapshot` takes it); a request that fails may be asked again. Not while the app is
    /// in front or only inactive (wrist down, Always On): the live app shows then, and leaving it takes a
    /// snapshot anyway.
    private func refreshSnapshot(over before: BriefFace) {
        guard !isDemo, WKApplication.shared().applicationState == .background else { return }
        let face = scoreFace
        guard face != (snapshotFace ?? before), face != requestedSnapshotFace else { return }
        requestedSnapshotFace = face
        WKApplication.shared().scheduleSnapshotRefresh(withPreferredDate: Date(), userInfo: nil) { [weak self] error in
            guard let error else { return }
            AppLog.notice("Watch snapshot not scheduled: \(error.localizedDescription)", category: "watch")
            Task { @MainActor in
                if self?.requestedSnapshotFace == face { self?.requestedSnapshotFace = nil }
            }
        }
    }

    /// A new morning since the app went to the background: habits, the night detail, the alarm page or an earlier
    /// night's check-in left open the day before don't greet the person – the home with the hero does.
    private func startNewMorning() {
        guard let day = backgroundDay, day != checkInDay else { return }
        backgroundDay = nil
        let kept = Self.keepingCheckIn(path, day: checkInDay)
        if kept != path { path = kept }
    }

    /// Only a check-in of `day` survives a return to the home.
    private static func keepingCheckIn(_ path: [WatchRoute], day: String) -> [WatchRoute] {
        path.filter { $0 == .checkIn(day) }
    }

    // MARK: Brief

    /// What the watch shows: the iPhone's brief with the better of its night and the watch's own
    /// (`SerenaBrief.merged`), tonight's alarm from this watch's settings and its open night (`WatchBriefPatch`) –
    /// the same brief the complications get. A sample in demo launches and previews.
    var brief: SerenaBrief? {
        isDemo ? Self.sampleBrief(now: now, clock: clock) : displayBrief
    }

    /// The face of the home and the complications at `now` (`BriefFace`). Demo launches and previews are pinned
    /// to the morning, so the sample's score shows (the CI screenshot of the home).
    var scoreFace: BriefFace { face(at: now) }

    /// The face at `date` (for a view that follows the clock).
    func face(at date: Date) -> BriefFace {
        if isDemo {
            let sample = Self.sampleBrief(now: now, clock: clock)
            let morning = clock.date(day: clock.day(now), minutes: Self.sampleMorningMinutes) ?? date
            return sample.face(at: morning, clock: clock)
        }
        return displayBrief?.face(at: date, clock: clock) ?? .empty
    }

    /// The morning check-in row: on in the settings, in the morning or the day, and the night not rated yet.
    var needsCheckIn: Bool { needsCheckIn(for: store.diaryNight(wakeDay: checkInDay)) }

    /// `needsCheckIn` with this morning's diary night (`checkInDay`) already read, so the home's prompt slot
    /// (`homePrompt`) reads it once.
    func needsCheckIn(for night: NightLog?) -> Bool {
        guard settings.value.morningCheckIn else { return false }
        switch scoreFace {
        case .evening, .night: return false
        case .score, .pending, .missing, .empty: break
        }
        return night?.quality == nil
    }

    /// The watch hasn't shown Apple Health's permission form yet (never in demo launches and previews).
    var needsHealthAccess: Bool { !isDemo && engine.needsHealthAccess }

    /// The watch has this morning's night but no basis from the iPhone to score it (`WatchScoreEngine`); never in
    /// demo launches and previews.
    var waitsForBasis: Bool { !isDemo && engine.waitsForBasis }

    /// "Erlauben": the system's permission form on the watch, then a read.
    func requestHealthAccess() {
        guard !isDemo else { return }
        Task { await engine.requestHealthAccess() }
    }

    /// Writes the brief for the complications: the iPhone's brief, the watch's own night where it is better, and
    /// tonight's alarm from this watch's settings (a skip on the watch shows at once, before the iPhone sends a new
    /// brief). `WidgetBridge` slims it (`forWidgets`) and writes only a changed one.
    func publishComplications() {
        guard !isDemo else { return }
        let moment = Date()
        let local = WatchBriefPatch.local(link.brief, own: engine.ownBrief, settings: settings.value,
                                          inBedSince: store.openNight()?.inBedAt, now: moment, clock: clock)
        now = moment
        if !local.hasSameContent(as: displayBrief) { displayBrief = local }
        WidgetBridge.publish(local)
        // The home is in front: a score that lands now is on screen (no later return to the home for it).
        if path.isEmpty { markScoreSeen() }
    }

    private static let seenScoreKey = "serena.watch.seenScoreDay"

    /// The first time today's score is there when the app comes to the front: back to the home, so the hero shows
    /// it – but never away from a page with input not saved yet (`holdsInput`, e.g. a check-in begun while the
    /// night was still on its way): the home with the hero is right behind it. Runs on every activation, a wrist
    /// raise out of Always On included, so the score counts as seen from the first one.
    private func showUnseenScore() {
        guard markScoreSeen(), let top = path.last, !holdsInput(top) else { return }
        path = []
    }

    /// A page with input that isn't saved yet, which nothing pops from under the person's finger: this morning's
    /// check-in (its answers are saved with "Fertig") and the alarm screen (its wake-time draft). A check-in of an
    /// earlier night left open is stale.
    func holdsInput(_ route: WatchRoute) -> Bool {
        switch route {
        case .checkIn(let day): day == checkInDay
        case .alarm: true
        // An answer is saved with its tap; the week only shows.
        case .habits, .night, .week, .otherAnswer: false
        }
    }

    /// Marks today's score as seen; true the first time.
    @discardableResult
    private func markScoreSeen() -> Bool {
        guard case .score(let night) = scoreFace else { return false }
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.seenScoreKey) != night.wakeDay else { return false }
        defaults.set(night.wakeDay, forKey: Self.seenScoreKey)
        return true
    }

    private func updateComplicationInstalled() {
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            let installed: Bool? = switch result {
            case .success(let widgets): !widgets.isEmpty
            case .failure: nil
            }
            Task { @MainActor [weak self] in
                guard let self, self.complicationInstalled != installed else { return }
                self.complicationInstalled = installed
            }
        }
    }

    // MARK: The night

    /// "Ins Bett": starts the night on the watch, or continues the one you just got up from. The record syncs to the
    /// iPhone through iCloud; the event tells it at once, because back in bed soon after getting up clears the
    /// morning's wake-up there (the iPhone decides with its own diary).
    func goingToBed() {
        let moment = Date()
        let record = store.goingToBed(at: moment)
        AppLog.info("Going to bed on the watch", category: "night")
        publishComplications()
        guard !isDemo else { return }
        link.send(WatchEvent(kind: .wentToBed, wakeDay: record.wakeDay, at: moment))
    }

    /// "Ich bin wach": stops a ringing or snoozed alarm (that sends `alarmStopped`), else ends the open night and
    /// tells the iPhone; then the engine reads the night (the check-in is the home's row, no sheet). With no night
    /// open nothing is sent: the button counts as a sign only when it ended a night.
    func wakeUp() {
        if alarm.isAlarmActive {
            alarm.stop()
            return
        }
        let moment = Date()
        guard let night = store.wakeUp(at: moment) else { return }
        AppLog.info("Up on the watch", category: "night")
        publishComplications()
        sendWokeUp(.button, wakeDay: night.wakeDay, at: moment)
        engine.refresh(.wokeUp)
    }

    /// A morning check-in was saved on the watch (`WatchCheckInView`).
    func checkedIn(_ wakeDay: String) {
        sendWokeUp(.checkIn, wakeDay: wakeDay, at: Date())
    }

    /// Tells the iPhone at once about a sign of being up on the watch – iCloud would bring the diary change only
    /// later. The iPhone decides whether it counts as the morning's wake-up; `reason` is the sign's
    /// `WakeSignalKind`, which `WatchEvent.wakeSign` reads back. Never in demo launches and previews.
    private func sendWokeUp(_ sign: WakeSignalKind, wakeDay: String, at time: Date) {
        guard !isDemo else { return }
        link.send(WatchEvent(kind: .wokeUp, wakeDay: wakeDay, at: time, reason: sign.rawValue))
    }

    /// The night the morning check-in is for: this morning's (until 4 am still the one before).
    var checkInDay: String {
        let today = clock.day(now)
        return clock.hour(now) < 4 ? clock.day(today, adding: -1) : today
    }

    // MARK: Alarm

    /// The coming morning: its plan, the alarm if it rings, skipped or not.
    var comingDay: AlarmDay {
        let value = settings.value
        let day = AlarmPlanner.comingWakeDay(settings: value, now: now, clock: clock)
        return AlarmPlanner.day(day, settings: value, clock: clock)
    }

    /// The coming morning's alarm on or off (skip, or back on).
    func setAlarm(_ isOn: Bool, for day: AlarmDay) {
        let current = settings.value
        let moment = Date()
        let updated: SerenaSettings
        if isOn {
            updated = day.isSkipped
                ? AlarmPlanner.clearOverride(day.wakeDay, in: current, now: moment, clock: clock)
                : AlarmPlanner.setWake(day.plan.wake, for: day.wakeDay, in: current, now: moment, clock: clock)
        } else {
            updated = AlarmPlanner.skip(day.wakeDay, in: current, now: moment, clock: clock)
        }
        apply(updated)
    }

    /// A one-off wake time for a morning (minutes after midnight).
    func setWake(_ minutes: Int, for wakeDay: String) {
        apply(AlarmPlanner.setWake(minutes, for: wakeDay, in: settings.value, now: Date(), clock: clock))
    }

    /// Back to the regular schedule for a morning.
    func clearOverride(_ wakeDay: String) {
        apply(AlarmPlanner.clearOverride(wakeDay, in: settings.value, now: Date(), clock: clock))
    }

    private func apply(_ updated: SerenaSettings) {
        settings.update { $0 = updated }
        now = Date()
        guard !isDemo else { return }
        link.send(settings: settings.value)
        alarm.refresh("alarm changed on the watch")
        publishComplications()
    }

    // MARK: Habits

    /// The habits you tick yourself (Serena ticks the automatic ones from the night).
    var manualHabits: [HabitDefinition] {
        HabitCatalog.active(settings: settings.value, routines: store.routines().map(\.value)).filter { !$0.isAutomatic }
    }

    /// The night a tick now counts for.
    func habitDay(_ habit: HabitDefinition) -> String {
        HabitCatalog.wakeDay(for: habit, doneAt: now, clock: clock)
    }

    // Ticking goes through one path only, the same rule as the iPhone (`SerenaStore.toggleChecklist`): a habit row
    // with `toggleChecked(_:)`, a routine's step with `toggle(step:of:wakeDay:)` (`WatchModel+Routines`). No tick here
    // writes a HabitLog by itself, so a routine with steps is never ticked as a whole.

    // MARK: Samples

    /// Demo launches and previews show the sample at this time of the morning (07:30).
    static let sampleMorningMinutes = 7 * 60 + 30

    /// The clearly made-up brief of demo launches and previews: a night scored on the watch, with its parts.
    static func sampleBrief(now: Date, clock: DayClock) -> SerenaBrief {
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        return SerenaBrief(
            generatedAt: now,
            lastNight: SerenaBrief.LastNight(wakeDay: today, score: 84, label: ScoreLabel(score: 84).title,
                                             asleepMinutes: 452, headline: "Beispielnacht: ruhig und erholsam",
                                             bedtime: clock.date(day: today, minutes: -62),
                                             wakeTime: clock.date(day: today, minutes: 6 * 60 + 52),
                                             basis: .health, device: .watch, sourceName: SourceKind.appleWatch.title,
                                             contributors: sampleContributors),
            debtMinutes: 25,
            tonight: SerenaBrief.Tonight(wakeDay: tomorrow, windDownAt: clock.date(day: tomorrow, minutes: -105),
                                         lightsOutAt: clock.date(day: tomorrow, minutes: -60),
                                         wakeAt: clock.date(day: tomorrow, minutes: 405), alarmOn: true,
                                         smartWindowMinutes: 25, needMinutes: 470))
    }

    /// The sample night's parts (made up; with Core's titles and weights they add up to its 84).
    static let sampleContributors: [ScoreContributor] = {
        let parts: [(SleepScore.Factor, Int, String, String)] = [
            (.duration, 88, "7 h 32 min von 7 h 50 min", "Beispiel: knapp an deinem Bedarf."),
            (.continuity, 90, "93 % Schlafeffizienz", "Beispiel: kaum wach in der Nacht."),
            (.timing, 72, "35 min später als sonst", "Beispiel: etwas später ins Bett als sonst."),
            (.depth, 76, "1 h 05 min Tiefschlaf", "Beispiel: etwas wenig Tiefschlaf."),
            (.latency, 85, "12 min", "Beispiel: schnell eingeschlafen."),
        ]
        let total = parts.map { $0.0.weight }.reduce(0, +)
        return parts.map { factor, score, value, text in
            ScoreContributor(id: factor.rawValue, title: factor.title, score: score, weight: factor.weight / total,
                             valueText: value, explanation: text)
        }
    }()

    /// A model on a seeded in-memory store for previews.
    static func preview() -> WatchModel {
        let container = ModelStore.inMemory(name: "\(AppInfo.name)WatchPreview",
                                            models: Persistence.models + Persistence.deviceOnlyModels,
                                            seed: DemoData.seed)
        let model = WatchModel(container: container, isPreview: true)
        model.start()
        return model
    }
}

/// The brief as the watch shows it and its complications get it: the iPhone's brief, with the watch's own night
/// where it is newer or better (`SerenaBrief.merged`: the engine's Health night beats the iPhone's diary value and
/// yesterday's night; the iPhone's Health night beats it), tonight's alarm from this watch's settings and the
/// night started on the watch. The iPhone-only parts (`scoreBasis`, the Buddy's question and week `buddy`, later
/// fields) are carried along; `WidgetBridge` strips them for the App Group file (`forWidgets`).
enum WatchBriefPatch {
    static func local(_ brief: SerenaBrief?, own: SerenaBrief? = nil, settings: SerenaSettings, inBedSince: Date?,
                      now: Date, clock: DayClock) -> SerenaBrief {
        var result = SerenaBrief.merged(phone: brief, watch: own, today: clock.day(now))
            ?? SerenaBrief(generatedAt: now)
        let day = AlarmPlanner.comingWakeDay(settings: settings, now: now, clock: clock)
        let plan = settings.plan(wakeDay: day, clock: clock)
        var tonight: SerenaBrief.Tonight
        if let sent = result.tonight, sent.wakeDay == day {
            tonight = sent
        } else {
            let lightsOut = plan.bedtimeDate(clock: clock)
            tonight = SerenaBrief.Tonight(
                wakeDay: day,
                windDownAt: lightsOut.map { $0.addingTimeInterval(-Double(settings.windDownMinutes) * 60) },
                lightsOutAt: lightsOut, alarmOn: plan.alarmOn, smartWindowMinutes: plan.smartWindow)
        }
        tonight.wakeAt = plan.wakeDate(clock: clock)
        tonight.alarmOn = plan.alarmOn
        tonight.smartWindowMinutes = plan.smartWindow
        result.tonight = tonight
        result.inBedSince = inBedSince
        return result
    }
}
