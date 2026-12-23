import Foundation
import Observation
import SwiftData
import BinisoftKit
import SerenaCore

/// Where the watch's navigation stack can go.
enum WatchRoute: Hashable {
    case checkIn(String)
    case habits
    case alarm
}

/// The morning check-in offered after the alarm was stopped or the night ended.
struct WatchCheckInRequest: Identifiable, Hashable {
    let wakeDay: String
    var id: String { wakeDay }
}

/// The watch app's state and actions: the shared store (synced on its own through iCloud), the synced settings,
/// the link to the iPhone and the smart alarm. Demo launches and previews keep everything in memory and never
/// touch the alarm, WatchConnectivity or the complications.
@MainActor
@Observable
final class WatchModel {
    let container: ModelContainer
    let launch: LaunchOptions
    let isPreview: Bool
    let settings: SettingsStore
    let link: WatchLink
    let alarm: WatchAlarmSession

    var path: [WatchRoute] = []
    var checkIn: WatchCheckInRequest?
    /// The moment the texts refer to ("Morgen", "Heute"); renewed whenever the app comes to the front.
    private(set) var now = Date()

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false

    init(container: ModelContainer, launch: LaunchOptions = .current, isPreview: Bool = false) {
        self.container = container
        self.launch = launch
        self.isPreview = isPreview
        settings = launch.isDemo || isPreview ? SettingsStore(ephemeral: true) : SettingsStore.shared
        link = WatchLink.shared
        alarm = WatchAlarmSession.shared
    }

    var isDemo: Bool { launch.isDemo || isPreview }
    var store: SerenaStore { SerenaStore(context: container.mainContext) }
    var clock: DayClock { .current }

    /// Starts the link and the alarm once, at launch – before the system can hand over an alarm session.
    func start() {
        guard !started else { return }
        started = true
        alarm.configure(container: container, settings: settings, link: link, isEnabled: !isDemo)
        alarm.onWokeUp = { [weak self] day in
            // The ring screen closes in the same moment; a sheet asked for while it is still closing doesn't appear.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                self?.offerCheckIn(day)
            }
        }
        guard !isDemo else { return }
        link.onBrief = { [weak self] _ in self?.publishComplications() }
        link.activate()
        for name in [Notification.Name.serenaDataChanged, .serenaSettingsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.publishComplications() }
            })
        }
        publishComplications()
    }

    /// The app came to the front: the only moment watchOS lets it schedule the alarm.
    func becameActive() {
        now = Date()
        guard !isDemo else { return }
        alarm.refresh("app active")
        publishComplications()
    }

    // MARK: Brief

    /// Last night and tonight from the iPhone (a sample in demo launches and previews).
    var brief: SerenaBrief? {
        isDemo ? Self.sampleBrief(now: now, clock: clock) : link.brief
    }

    /// Writes the brief for the complications, with tonight's alarm from this watch's settings (a skip on the
    /// watch shows at once, before the iPhone sends a new brief).
    func publishComplications() {
        guard !isDemo else { return }
        let local = WatchBriefPatch.local(link.brief, settings: settings.value, inBedSince: store.openNight()?.inBedAt,
                                          now: Date(), clock: clock)
        WidgetBridge.publish(local)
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
    /// tells the iPhone; then the check-in. With no night open nothing is sent: the button counts as a sign only
    /// when it ended a night.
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
        offerCheckIn(night.wakeDay)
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

    func offerCheckIn(_ wakeDay: String) {
        guard settings.value.morningCheckIn else { return }
        checkIn = WatchCheckInRequest(wakeDay: wakeDay)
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

    func toggle(_ habit: HabitDefinition) {
        store.toggle(habit: habit.id, wakeDay: habitDay(habit))
    }

    // MARK: Samples

    /// The clearly made-up brief of demo launches and previews.
    static func sampleBrief(now: Date, clock: DayClock) -> SerenaBrief {
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        return SerenaBrief(
            generatedAt: now,
            lastNight: SerenaBrief.LastNight(wakeDay: today, score: 84, label: ScoreLabel(score: 84).title,
                                             asleepMinutes: 452, headline: "Beispielnacht: ruhig und erholsam"),
            debtMinutes: 25,
            tonight: SerenaBrief.Tonight(wakeDay: tomorrow, windDownAt: clock.date(day: tomorrow, minutes: -105),
                                         lightsOutAt: clock.date(day: tomorrow, minutes: -60),
                                         wakeAt: clock.date(day: tomorrow, minutes: 405), alarmOn: true,
                                         smartWindowMinutes: 25, needMinutes: 470))
    }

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

/// The brief as the watch's complications show it: the iPhone's brief with tonight's alarm from this watch's
/// settings and the night started on the watch.
enum WatchBriefPatch {
    static func local(_ brief: SerenaBrief?, settings: SerenaSettings, inBedSince: Date?, now: Date,
                      clock: DayClock) -> SerenaBrief {
        var result = brief ?? SerenaBrief(generatedAt: now)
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
