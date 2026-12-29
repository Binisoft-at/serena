# Serena – app architecture

How the iPhone app, the watch app and the widgets are put together, and the contracts between the
parts. The logic lives in SerenaCore (Foundation only, tested on Linux); the app layer reads Apple
Health, keeps the stores, plays and records sound, rings alarms, notices the morning's wake-up, writes the
Thalia and Hera files, posts Serena's message about the night and draws the screens. How it looks is in
[DESIGN.md](DESIGN.md).

## Targets

| Target | Platform | Sources |
|---|---|---|
| Serena | iOS 26 | `App/Sources`, `App/Resources`, `Shared` |
| SerenaWatch | watchOS 26 | `Watch/Sources`, `Watch/Resources`, `Shared` |
| SerenaWidgets | iOS 26 (WidgetKit) | `Widgets/Sources`, `Shared/WidgetBridge.swift`, `Shared/AppInfo.swift` |
| SerenaWatchWidgets | watchOS 26 (complications) | `WatchWidgets/Sources`, `Shared/WidgetBridge.swift`, `Shared/AppInfo.swift` |

Everything in `Shared/` compiles for iOS **and** watchOS: no HealthKit, AlarmKit, SoundAnalysis,
UIKit-only API there without `#if os(iOS)`. So the watch's own Health reader
(`Watch/Sources/WatchHealthReader.swift`) lives in the watch target, as a copy of the sleep part of the iPhone's
`HealthKitSource` (see *Watch score*). Asset symbols are generated per target
(`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`): `Image(.serenaBuddy)` and
`Image(.serenaBuddySmall)` exist only in the iPhone app, so the Buddy lives in `App/Sources/Buddy/` and
never in `Shared/`. No Mac app in 1.0.

## Data

| What | Where | Synced |
|---|---|---|
| Diary nights, habits, routines, programs, guides, coach notes (`Shared/Models.swift`); a routine step's tick is a `HabitLog` with the id `<routine ref>-step-<hash>` (`HabitCatalog.stepRef`) | SwiftData `.private(iCloud.at.binisoft.serena)` | iCloud |
| Settings (`SerenaSettings`, incl. `thaliaDeliver`, `heraDeliver`, `nightMessage`, `buddyPresence`, `buddyQuestions`, `mutedQuestions`, `reportWeekday`) | iCloud key-value store + UserDefaults copy (`SettingsStore`) | iCloud |
| Apple Health cache (`HealthDay` → `HealthDayRecord` JSON, incl. in-bed-only nights) | SwiftData, device-only configuration | never (guideline 5.1.3(ii)) |
| The watch's Apple Health reads (`WatchHealthReader`: sleep of yesterday and today as `HealthDayRecord`) | memory only, on the watch | never |
| Night recordings (`NightRecording`, clips in Application Support/NightAudio, excluded from backup) | device-only | never |
| Buddy memory (`BuddyMemory`: closed hints, last gesture, last app opening; the day the report was opened, `serena.buddy.reportSeen`; the day's trend notice as "<day>\|<kind>", no number, `serena.buddy.notice`) | UserDefaults | never |
| The Buddy's question log (`QuestionLog`: per wake day the pinned question id, the answer or why and when it was dropped, 180 days; the muted ids last seen and when each was allowed again; no Health value). iPhone only: an iPad neither pins nor asks | iPhone UserDefaults `serena.buddy.questions` | never |
| The question answered on the watch ("<id>\|<wakeDay>") | watch UserDefaults `serena.watch.answered` | never |
| Heute's „Verlauf“ segment (`ScorePeriodKind` raw value, a UI preference) | iPhone UserDefaults `serena.home.trendRange` | never |
| Brief for widgets/complications (`SerenaBrief.forWidgets(on:)`: score, word, time asleep, tonight's plan without its need, the open night; on the iPhone also the headline, on the watch the wake-up, basis and `healthIsUsual`) | App Group `group.at.binisoft.shared/Serena/brief.json` (the group is shared with the sibling apps), one file on the iPhone and one on the watch, excluded from backup after every write | never |
| The iPhone's whole brief on the watch (with the score's parts, the source, the `ScoreBasis` and the Buddy's question and week, `brief.buddy`) | watch UserDefaults `serena.watch.brief`, `serena.watch.briefReceivedAt` | never |
| The score bases (`ScoreBasis`, one per wake day, the newest 3) | watch UserDefaults `serena.watch.scoreBasis` | never |
| The night the watch scored itself (`WatchScoreEngine.ownBrief`) | watch UserDefaults `serena.watch.ownBrief` | never |
| The day today's score was first on screen (a day, no value) | watch UserDefaults `serena.watch.seenScoreDay` | never |
| The day this morning's night last went to the watch face (a day, no value) | iPhone UserDefaults `serena.watch.facePushDay` | never |
| Thalia exchange (`ThaliaExchangeWriter`) | App Group `…/Serena/exchange/` | – |
| Hera sleep file (`HeraWriter`, [HERA.md](HERA.md)) | App Group `…/Serena/hera/sleep.json`, folder excluded from backup, iPhone/iPad only | never |
| Hera wake-up file (`HeraWakeWriter`, [HERA.md](HERA.md#waking-up-wakejson)): times of signs and the alarm plan, no Health value | App Group `…/Serena/hera/wake.json`, next to `sleep.json`, iPhone only | never |
| Hera's morning file (`HeraMorningReader`; Hera writes it, Serena only reads it) | App Group `…/Hera/morning.json` | – |
| Wake-up state (`WakeState`: day, `awakeAt`, `by`, `clearedAt`, `alarmStopAt`) | UserDefaults `serena.wake.state.v1`, iPhone only | never |
| The stop intent's inbox (`WakeInbox`: kind, time and wake day of alarm stops) | Application Support `serena.wake-inbox.json`, no file protection (written before the first unlock) | never |
| Night message record (`NightMessageRecord`: day, flags, a counter – no text, no time) | UserDefaults `serena.nightMessage.state.v1`, iPhone only | never |
| The last successful Health read (a time, no value); the day the check-in was last offered | UserDefaults `serena.health.lastRead`, `serena.checkIn.offeredDay` | never |
| ElevenLabs key | Keychain, shared access group | iCloud Keychain |

All changes to Serena's own records go through `SerenaStore` (`Shared/SerenaStore.swift`); it saves
and posts `.serenaDataChanged`. Areas that need more store operations add them in an
`extension SerenaStore` in their own files. No feature of 1.0 needs a change to `Shared/Models.swift` or
the CloudKit schema.

**The diary's night rule.** `SerenaStore.logs()` returns the diary nights aligned by
`NightFlow.nights(_:clock:)`, the same rule Thalia gets: all records of one wake-up day form one night,
which keeps the id of the record that holds the night's times. `diaryNight(wakeDay:)` is that night,
`diaryRecord(wakeDay:)` the record that holds its times. Edits, check-ins and notes write into
`diaryRecord`. Because the diary night merges every record of the day (each field from the newest copy that
has it), the rating, energy, tags and note are also copied into the day's other records, so a cleared value
can't come back from an older copy; their times and `modifiedAt` stay. The night editor saves the whole
diary night into that record alone: the day's other ended records lose their times (a nap keeps its own,
an open night is never touched), so a sleep cut off in the editor doesn't come back as a part.

## Flow

```
HealthKit ──HealthKitSource──▶ HealthDayRecord (device-only cache)
Diary (SwiftData) ─────────────▶ NightLog (aligned by NightFlow.nights)
                                   │
                      AnalysisStore.recomputeNow()  (SerenaCore DayAnalysis)
                                   │
   ┌────────────┬─────────────┬────┴─────────┬───────────────────┐
 Heute       Nächte      HeraDelivery    SerenaBrief ──▶ widgets, watch (WatchLink)
(BuddyMessage, (ScoreCoach,  (HeraFeed →
 ScoreCoach)  EnergyForecast) HeraWriter, device-only)

Diary + habits + programs ──ThaliaDelivery (ThaliaFeed)──▶ Binisoft exchange (no Health values)

iCloud import end, foreground, new day, start of each Thalia pass (iPhone, real store)
   ──RoutineReconciler (SerenaStore.reconcileRoutines, Core's RoutineChecklist.repair)──▶ routine ticks

Wake-up signs (alarm stop intent, watch events, „Ich bin wach“, check-in, opening, nights closed elsewhere)
   ──WakeService (WakeRules)──▶ WakeState ──.serenaWakeChanged──▶ HeraDelivery (wake.json, iPhone)
                                                             └──▶ NightMessenger (serena.night.<day>, iPhone)

Analysis ──BuddyReports (TrendReports)──▶ Heute's Buddy line, Bericht, brief.buddy.week
Analysis + settings ──BuddyQuestionService (BuddyQuestions, QuestionLog)──▶ question cards, check-in row,
                                                                            brief.buddy.question
   „Ja“ (iPhone) ──SerenaStore.addTag──▶ diary tag      watch „Ja“ ──watch store──▶ diary tag (iCloud)
   watch answers ──WatchEvent.answered──▶ BuddyQuestionService.receive (log, mute; never the tag)

Watch:
HealthKit (sleep) ──WatchHealthReader──▶ HealthDayRecord (memory) ─────┐
Diary (SwiftData) ─────────────────────────────────────────────────────┼──WatchScore──▶ ownBrief (own night)
iPhone brief ──WatchLink──▶ ScoreBasis cache (serena.watch.scoreBasis) ─┘
SerenaBrief.merged(iPhone brief, ownBrief) ──WatchBriefPatch──▶ home (BriefFace; brief.buddy: question, week)
                                                            └──▶ WidgetBridge (forWidgets) ──▶ complications
```

`AnalysisStore` recomputes on `.serenaDataChanged`, `.serenaSettingsChanged`, day change, CloudKit
import end and Health observer callbacks; it then publishes the brief and posts `.serenaAnalysisChanged`.
`HeraDelivery` follows that notification (2 s of quiet, on foreground, 5 s after launch) and writes the
files off the main thread; a wake-up sign or clear (`.serenaWakeChanged`) passes at once. `ThaliaDelivery`
follows the store and the settings; each pass first runs the routine reconcile (`beforePass`), so it never reads a
routine's own tick out of line with its steps. `NightMessenger` follows the wake state, the analysis and the
settings and decides whether Serena posts her own message about the night ([NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)).

On the watch, `WatchScoreEngine` scores this morning's night itself from the watch's Apple Health and the
iPhone's `ScoreBasis` ([SCORE.md](SCORE.md#6-the-same-score-on-the-watch-scorebasis-watchscore)), so the score is
on the wrist and the face while the iPhone is still locked. `WatchModel.publishComplications` merges it with the
iPhone's brief (`SerenaBrief.merged`: the iPhone's Health value wins, then the watch's), patches in the watch's
alarm and open night, and publishes the result; the home and the complications show it through Core's
`BriefFace`. It runs after every engine result, every brief from the iPhone, every diary or settings change and
every return to the front.

## Launch and background

- **Before the first unlock** after a restart, the alarm's stop intent can launch Serena while nothing protected
  can be read. `SerenaApp.init` checks `ProtectedData.isAvailable()` (a sentinel file in Application Support with
  the protection "until the first unlock"; `UIApplication.isProtectedDataAvailable` is about complete protection
  and false whenever the iPhone is locked). Without it, Serena opens no store: an empty in-memory one
  (`SerenaLocked`) and `AppModel(isLockedLaunch: true)`, which counts as ephemeral: in-memory settings, no Health,
  a demo analysis (no widget write), alarms disabled, nothing started. The stop intent leaves its sign in
  `WakeInbox`. The locked model listens from its init for the first unlock (`protectedDataDidBecomeAvailable`),
  activations and later stop intents (`.serenaCheckUnlocked`). Once protected data can be read, `onUnlocked` makes
  `SerenaApp`'s `AppModelHolder` build a model on the real store, outside any view and so also without a window
  (`takeOver(from:)` carries a tapped notification, `.id(ObjectIdentifier(model))` rebuilds a view tree if there
  is one), and its services start as in a normal launch.
- **Cheap init**: `SerenaApp.init` and `AppModel.init` run before the stop intent's `perform()`, so `AppModel.init`
  only builds objects. Everything that needs no window starts on the next main-actor turn
  (`startWindowFreeServices`): expired trash, the analysis (Health observers), Hera, the night message, the
  wake-up detection (callbacks set before it starts), the watch link (`onEvent`, then `activate`), the alarms,
  Thalia and the watch brief. So a background launch – HealthKit, the stop intent, a watch message, an iCloud
  push – does the whole update without a window.
- **With the window** (`startServices`, from `RootView.task`): the launch sheet, a tapped night message, then on
  every `didBecomeActive` the window's `TouchObserver`, the morning opening (`wake.appBecameActive(at:)`, which
  counts at the first touch) and the check-in when it is due.
- **Background tasks**: "Health", "Health observer", "Wake", "Hera", "Thalia", "Night message" and "Night sounds"
  each keep a background launch alive until their work is done. They share iOS's budget of about 30 s per
  launch.
- **The morning check-in** is offered at once when Serena is in front with the window up and no sheet is open,
  else at the next morning opening (iPhone, before 12:00, for today's ended and unrated diary night, once per day).
- **The watch**: `SerenaWatchApp.init` calls `WatchModel.start()` before the system can hand over an alarm session
  (`SerenaWatchDelegate.handle(_ extendedRuntimeSession:)` adopts it first thing). `start()` configures the alarm,
  then the score engine (its cached night is loaded synchronously, so the first frame shows it), the link, and
  starts the engine last; nothing there waits for Apple Health – the read runs in a task of its own. In the
  background watchOS wakes the app for the scheduled score refresh (`WKApplicationRefreshBackgroundTask`), for
  WatchConnectivity content and for HealthKit's sleep delivery (at most hourly: watchOS caps sleep there, whatever
  frequency the app asks for). Scheduled refreshes and
  deliveries only come with a Serena complication on the active face; opening the app always reads.

## Navigation

- **Tabs** (`AppTab`, `RootView.MainTabs`, `.sidebarAdaptable`): `.tonight` „Heute“ `TonightView()`,
  `.sleep` „Nächte“ `SleepView()`, `.library` „Routine“ `LibraryView()`, `.alarms` „Wecker“
  `AlarmsView()`. Each tab sits in its own `NavigationStack`, takes no arguments, and puts the settings
  gear on the leading side of its toolbar; only Heute has „+“ (`.create`).
- **Bottom accessory** (`NightAccessory`): the next alarm (tap → `showAlarms()`) and the night button
  (`goingToBed()` / `wakeUp()`).
- **Sheets**: one `AppSheet?` on `AppModel`; see the contract below. Another open sheet closes first.
- **Keyboard** (`SerenaCommands`): ⌘1–⌘4 the tabs, ⌘N Neu, ⇧⌘N Nacht eintragen, ⌥⌘N Schlafnotiz
  hinzufügen, ⇧⌘R Abendroutine öffnen, ⌥⌘A Wecker stellen, ⇧⌘I Importieren.
- **Notifications** (`NotificationRouter`, `App/Sources/Services/NotificationRouter.swift`): the delegate of
  `UNUserNotificationCenter`, set before launch finishes so a tap that launched the app is routed too. A tap
  on the wind-down reminder (thread `serena.winddown`) calls `AppModel.openEveningRoutine()`, which waits
  for the window when needed. A tap on Serena's message about the night (thread `serena.night`) calls
  `AppModel.openNightDetail(day)` with the message's wake day, taken as a String (userInfo `wakeDay`) before the
  hop to the main actor; it opens `.nightDetail(day)` and waits for the window too (`pendingNightDetail`). In the
  foreground the night message goes only into the list (`[.list]`); everything else shows as a banner. Nothing
  else is routed.
- **Sheets with input** (`AppSheet.holdsInput`: Schlafnotiz, check-in, night editor, routine editor, import,
  AI prompt, a morning's alarm) are never closed by navigation: `show(_:)` changes the tab behind them, and
  `present(_:)` (the wind-down reminder, the keyboard commands, opening a file) keeps the new sheet waiting until
  that one is closed (`presentPending`, from the sheet's onDismiss).
- **URLs**: no URL scheme, deep links or App Shortcuts in 1.0. `onOpenURL` hands every file to the CSV
  import (`pendingImport`).

## Contracts

Types other parts rely on. Names and signatures are fixed; everything else is up to the area.

### Foundation (Shared, App)
- `AppModel` (`App/Sources/AppModel.swift`): `init(container:mode:launch:isSandbox:isLockedLaunch:)`,
  `container`, `mode`, `toasts`, `launch`, `isSandbox`, `isLockedLaunch`,
  `settings: SettingsStore`, `analysis: AnalysisStore`, `alarms: AlarmService`,
  `recorder: NightRecorder`, `player: SoundPlayer`, `thalia: ThaliaDelivery`,
  `routineReconciler: RoutineReconciler`, `hera: HeraDelivery`, `wake: WakeService`, `nightMessenger: NightMessenger`,
  `watch: WatchLink`, `tab: AppTab`, `sheet: AppSheet?`, `sleepDay: String?`, `store: SerenaStore`,
  `demoNow: Date?`, `now: Date` (`demoNow ?? Date()`), `goingToBed()`, `wakeUp()`, `startTour()`,
  `pendingImport: URL?`, `startServices()`, `handle(_ event: WatchEvent)`,
  `wokeByAlarm(at:wakeDay:kind:)` (safe to call twice for one stop), `onUnlocked`, `reopenOnceUnlocked()` and
  `takeOver(from:)` (the reopen after a launch before the first unlock, through `AppModelHolder` in
  `SerenaApp.swift`), and for navigation:
  - `showAlarms()` – closes any sheet, then `tab = .alarms`;
  - `openEveningRoutine()` – the „Abendroutine“ sheet;
  - `addSleepNote(wakeDay: String? = nil)` – the „Schlafnotiz“ sheet; nil means the latest diary or
    analysed night's wake day; does nothing when there is none;
  - `openNightDetail(_ wakeDay: String?)` – the night detail from a tapped night message; nil means the latest
    night; waits for the window, does nothing while the tour is open;
  - `openReport(_ range: ScorePeriodKind = .days)` – the „Bericht“ sheet (`BuddyReports.swift`);
  - `@discardableResult changeAlarmMorning(_ wakeDay: String, _ change: (SerenaSettings) -> SerenaSettings) ->
    UUID?` – the one way a one-off change of a morning is made (`AlarmsDayViews.swift`): applies it, then shows
    `MorningAlarmDraft.confirmation` as a toast with „Widerrufen“, which puts that morning's override back as it
    was (`MorningAlarmDraft.restore`); returns the toast's id (nil when the morning stayed as it was).

  It also holds the Buddy's services: `buddyQuestions: BuddyQuestionService` and `reports: BuddyReports`. Views
  read it with `@Environment(AppModel.self)`.
- `AppTab`: `.tonight`, `.sleep`, `.library`, `.alarms` (Heute, Nächte, Routine, Wecker).
- `AppSheet` cases and the view each opens (each sheet view has its own `NavigationStack` and a
  Fertig/Abbrechen button):

  | Case | `id` | View |
  |---|---|---|
  | `.create` | `create` | `SerenaCreateSheet` |
  | `.settings` | `settings` | `SettingsView()` |
  | `.eveningRoutine` | `evening-routine` | `EveningRoutineView()` |
  | `.sleepNote(day)` | `sleep-note-<day>` | `SleepNoteView(wakeDay:)` |
  | `.checkIn(day)` | `check-in-<day>` | `CheckInView(wakeDay:)` |
  | `.editNight(day?)` | `edit-night-<day>` / `edit-night-new` | `NightEditorView(wakeDay:)` |
  | `.nightDetail(day)` | `night-<day>` | `NightDetailView(wakeDay:)` |
  | `.trend(metric, day?)` | `trend-<metric>-<day>` | `TrendDetailView(metric:wakeDay:)` |
  | `.insights` | `insights` | `InsightsView()` |
  | `.sleepNeed(day?)` | `need-<day>` | `SleepNeedView(wakeDay:)` |
  | `.importData` | `import` | `ImportView()` |
  | `.aiPrompt` | `ai-prompt` | `AIPromptView()` |
  | `.routineEditor(id?)` | `routine-<id>` | `RoutineEditorView(routineID:)` |
  | `.connectHealth` | `connect-health` | `ConnectHealthView()` |
  | `.alarmMorning(day)` | `alarm-morning-<day>` | `AlarmsMorningEditor(wakeDay:)` (holds input) |
  | `.report(range)` | `report-days` / `report-weeks` / `report-months` | `ReportView(range:)` |

  The Wecker is a tab, not a sheet; `.alarmMorning` opens only from its week list.
- `SettingsStore` (`value`, `update(_:)`, `adopt(_:)`), `AnalysisStore` (`analysis`, `days`, `latest`,
  `hasNights`, `tonight`, `clock`, `night(_:)`, `inBedOnly(_:)`, `latestInBedOnly`, `record(_:)`,
  `log(_:)`, `story(_:)`, `ratings(_:)`, `trendCards(_:metrics:)`, `trendSummary(_:from:to:)`,
  `impactBoard`, `insightReport`, `brief`, `connectHealth()`, `refresh(days:)`, `healthAsked`,
  `lastRefresh`, `isRefreshing`, `revision`; for the wake-up and the night message `refreshForWake(at:)` (one
  read after every accepted sign), `isRefreshDue(now:)`, `refreshIfDue(now:)`, `lastSuccessfulRead` (when the
  last successful read began, kept across launches), `hasHealthNight(_:)`, `healthNightDays`,
  `usualSourceIsHealth(days:minimum:before:)`). A `refresh` asked for while a read runs is no longer dropped: the
  running read reads once more; `refreshIfDue` (the app coming to the front) does the same, so a background read
  that started before the watch synced is followed by one more. Saving a read keeps the overnight values the
  cache had for the same night when the new read has none (`HealthDayRecord.keepingVitals(of:)`: a vitals query
  that failed, or heart rate not synced yet, never wipes them). The log line "Health read: … nights n, heart rate
  n, HRV n, breathing n" counts the nights with those values (counts only). Once per run, when the app comes to
  the front, `checkHealthAccessOnce()` asks `HealthSource.needsAuthorizationRequest()` and shows Health's form
  again when some of Serena's types were never asked for. `openNight` is for the brief only (merged nights, no 18 h limit); the wake rules
  use `NightFlow.openNight` on the raw records.
- Design system `Shared/Theme/SerenaTheme.swift`:
  - `Palette`: `background`, `surface`, `surfaceRaised`, `textPrimary`, `textSecondary`, `divider`,
    `controlBorder`, `focus`, `successText`, `warningText`, `errorText`, `brand`, `accent`,
    `actionFill`, `actionForeground`, `subtleSurface`, `onSubtle`; the data colours for chart marks;
    `rating(_:)`, `score(_:)`, `tone(_:)`, `metric(_:)`, `stage(_:)`.
  - `Spacing` (`tight` 8, `item` 12, `cardPadding` 20, `page` 20, `section` 24, `touch` 44), `Radius`
    (`card` 24, `small` 16, `button` 16), `Motion` (`fast`, `standard`, `gesture`, `celebrationMax`).
  - `serenaCard(padding:raised:)`, `serenaScreen()`, `serenaPrimaryAction()`, `serenaSecondaryAction()`.
  - `CaptionLabel`, `ValueText`, `SectionTitle`, `ScoreRing`, `ScoreDial`, `ShareRing`, `RatingBar`,
    `StatusLabel`, `BandSparkline`, `GlassPill`.

  Numbers and dates: `SerenaFormat`.

### Diary (Shared/SerenaStore.swift, App/Sources/Night)
- `SerenaStore`:
  - reading: `logs()` (the aligned diary nights), `diaryNight(wakeDay:) -> NightLog?`,
    `diaryRecord(wakeDay:) -> Night?` and `nights(wakeDay:)` (these fetch only that wake day's records),
    `openNight(now:)` (fetches only records without a wake-up);
  - saving: `saveNote(wakeDay:note:tags:) -> Bool`, `@discardableResult save(_ what: String) -> Bool`,
    `@discardableResult save(_ log: NightLog, importKey: String? = nil) -> Night?` (nil on failure),
    `@discardableResult checkIn(wakeDay:quality:energy:tags:note:) -> Bool`;
  - for the wake-up: `@discardableResult closeNight(id:at:origin:) -> Bool` (ends an open record at a wake-up
    that came first, stamped now so iCloud keeps the close) and
    `@discardableResult undoWakeUp(_:to:closedAt:) -> Bool` (the undo of Serena's own close after an opening: only
    while the record still ends at `closedAt`; rating, energy, tags and note stay);
  - for the Buddy's answers (`Shared/SerenaStore+Answers.swift`): `addTag(_ id:wakeDay:) -> AnswerTagResult`
    ("Ja": the tag onto the diary night through `checkIn`, keeping its rating, energy, other tags and note; a day
    without a record gets one without times) and `removeTag(_ id:wakeDay:) -> AnswerTagResult` („Rückgängig“);
    `AnswerTagResult` is `.changed`, `.unchanged` or `.failed`. A tag is only ever written from a tap, never
    derived from Health;
  - for the checklist (`Shared/SerenaStore+Checklist.swift`): `habitLogs(on:)`, `ticked(wakeDay:) -> Set<String>`
    and `@discardableResult toggleChecklist(_ id:wakeDay:routines:at:) -> ChecklistChange` – the one way a habit,
    a routine or a routine step is ticked on any surface (Heute, the Abendroutine, the watch). It applies Core's
    `RoutineChecklist.toggle` (a step flips and its routine follows: ticked with the last step, unticked with the
    first one taken back) and writes the whole change in one save. Not on the watch (`#if !os(watchOS)`) and a
    no-op on an in-memory store (`isPersistentStore`): `@discardableResult reconcileRoutines(wakeDays:only:fully:at:)
    -> Bool` – Core's `RoutineChecklist.repair` in one save, only routine ticks written: each routine's current
    night (`RoutineChecklist.currentDay`) and `fully` as they are, the earlier nights (default: today and
    Thalia's window, `RoutineChecklist.recentDays`) only where they were ticked step by step against today's steps
    and the routine's `modifiedAt` is not later than that night's last tick; `reconcileEdited(_:timingBefore:at:)`
    (after an edit in `RoutineEditorView`: the current night under the new and the old timing); and
    `writeRepair(_:over:)` (writes a repair without saving; the import uses it inside its own save).
- `RoutineReconciler` (`App/Sources/AppModel.swift`): the one writer that repairs on its own, iPhone and the real
  store only (never the watch, an iPad, the demo, the tour, a locked launch or an in-memory store): `start()`
  (after each CloudKit import end, on `NSCalendarDayChanged` and once at launch, 1 s debounce), `runSoon()`
  (also when Serena comes to the front) and `run(at:)` (synchronous, `ThaliaDelivery.beforePass`).
- The import (`App/Sources/Import/ImportApply.swift`, `applyImport`) keeps the rule in its own save: an imported
  tick of a whole routine with steps also ticks the steps it lacks (`RoutineChecklist.stepsToTick`; the CSV has
  no step ticks), then the routines the file changed or ticked are repaired (current night, the night under an
  old timing, the file's nights), all with undo. The export (`ImportExportFile.write`) writes and counts the same
  records (`RoutineChecklist.exportRecords`: no step ticks, each routine's current night in line).
- `SleepNoteView(wakeDay:)`: a note and tags for one night. It confirms „Deine Schlafnotiz ist
  gespeichert.“ only after `saveNote` returned true; otherwise it keeps the input and offers „Erneut
  speichern“.

### Heute and the Buddy (App/Sources/Tonight, App/Sources/Buddy, App/Sources/Routine)
- `BuddyFigure(size:)` – the Buddy tile from `Image(.serenaBuddy)`; `BuddyAvatar(size:)` – the small tile
  from `Image(.serenaBuddySmall)`. Clipped to a continuous rounded rectangle (22.5 % corner radius),
  never mirrored, `accessibilityHidden`. Used only by the Heute card's Buddy row and empty states.
- `TonightView()` – Heute, in this order: `TonightNowCard` (the score hero in the morning and the daytime,
  `HomeScoreStyle`), the Apple Health hint, `TonightScoreWhyCard` („Warum 82?“, `SleepScore.parts`),
  `TonightNightTopicsCard` („Deine Nacht“, `NightTopics`, with the tip `HomeScore.tip` and the Buddy's question
  for today's night; `questionReplacesCheckIn` when „Morgen-Check-in“ is off and the question is not a quick tag:
  it then takes the check-in button's place), `TonightLastNightCard` (only while this morning's night is
  incomplete), `TonightTrendCard` („Verlauf“, `ScoreOverview`; scroll anchor `tonight-trend`; its segment in
  `serena.home.trendRange`, in memory in demo and sandbox launches; a tap selects a bar through `chartGesture` and
  `ChartProxy.selectXValue(at:)` and the selection stays until a second tap or another segment; the empty state is
  `ScoreOverview.emptyStateText`), `TonightPlanCard` (read-only; the alarm row calls `showAlarms()`),
  `TonightHabitsCard` (a morning routine with steps as `RoutineStepsBlock(routine:wakeDay:)`, `.id(wakeDay)`;
  an evening one as a row that opens the Abendroutine), `TonightProgramCard`. No score card from the evening
  start, at night or in an open night. „Alle Nächte nach Wochen/Monaten“ is a value link (`TrendGrouping`) whose
  `navigationDestination` sits on `TonightView` itself, so the pushed `HistoryView` stays when the cards leave.
- The Heute card builds a Core `BuddyContext` (plan times, the open night, the last wake-up,
  `lastRefresh`, the days since the last opening, the coach's `eveningText`, whether the wind-down habit
  is ticked, `reportLine` = `reports.buddyLine(phase:now:)`) and shows `BuddyMessage.message(for:presence:)`.
  Each `BuddyAction` maps to navigation: `openRoutine` → `openEveningRoutine()`, `addNote` →
  `addSleepNote(wakeDay:)`, `showNight` → `.nightDetail`, `completeNight` → `.checkIn` or `.editNight`,
  `showDataStatus` and `openSettings` → `.settings`, `addNight` → `.editNight(nil)`, `showReport` →
  `openReport(.days)`.
- `BuddyReports` (`App/Sources/Buddy/BuddyReports.swift`): `report(_ range: ScorePeriodKind, phase:now:) ->
  TrendReport?` (Core's `TrendReports.make`, cached per recompute, settings, window, day and evening mode),
  `buddyLine(phase:now:) -> String?` (day phase only: „Dein Wochenbericht ist da.“ on the report day until
  opened – asked by the night count alone, `TrendReports.hasReport`, so Heute's body never builds the whole
  report with the board and the insights –, else the day's `TrendNotice`, pinned by kind for the day in
  `BuddyMemory`), `markSeen(now:)`,
  `isReportDay(now:)`, `weekGlance(now:) -> BuddyBrief.Week?` (for the watch). `ReportView(range:)` – the
  „Bericht“ sheet (`App/Sources/Report`); opening it calls `markSeen`.
- `BuddyQuestionService` (`App/Sources/Buddy/BuddyQuestionService.swift`), the one owner of `QuestionLog` on
  the iPhone (`QuestionLogStore`, `serena.buddy.questions`); on an iPad every entry point does nothing or returns
  nil: `start()`, `refresh(now:phase:)` (notes the settings' mutes, `QuestionLog.followMutes`; pins tomorrow's
  question from 12:00 and drops today's by Core's rules, and earlier days' open pins the data settle by now – after
  recomputes, settings changes and phase changes),
  `offer(_ moment:phase:now:) -> QuestionOffer?`, `answered(_ moment:phase:now:)` (this run's „Danke“),
  `checkInOffer(wakeDay:phase:now:)` (the check-in's highlighted tag), `answer(_:to:phase:now:) -> Bool`
  („Ja“ → `store.addTag`, „Nicht mehr fragen“ → `mutedQuestions`, then the log), `undo(_ moment:) -> Bool`,
  `receive(_ event: WatchEvent)` (a watch answer: logged, the newest act on the night wins; a mute goes into the
  settings on its own unless the question was allowed again since the tap, `QuestionLog.acceptsMute`; it never
  writes the tag again – the watch did), `briefQuestion(now:)` and `nextBriefChange(after:)` (for the watch), and
  `onLogChange` (→ `publishBrief`). Demo, tour and a locked launch use a practice log in memory and send nothing.
  Its AppLog lines (and the watch's) name neither the question nor the answer.
- `BuddyQuestionCard(moment:now:style:standaloneOnly:)` and `BuddyQuestionSection(moment:now:)` – the question as a
  card (Heute; the Bericht in the morning and the daytime with `standaloneOnly`, never a quick-tag question) or a
  list section (the Abendroutine; Core offers the evening's question only when the day had none of its own,
  `BuddyQuestions.dayHadQuestion`); `CheckInView` shows the check-in question as its own row
  (`CheckInQuestionRow`, „Heute fragt Serena“) and answers „Ja“ after the save when its tag was chosen. A
  check-in saved with a rating or the energy without it settles the question by Core's drop rule; it is never
  logged as „Nein“.
- `EveningRoutineView()` – the „Abendroutine“ sheet (`NavigationStack`, title „Abendroutine“,
  „Fertig“): sections from Core's `EveningChecklist.groups` (`App/Sources/Routine/EveningChecklistRows.swift`),
  every tick through `SerenaStore.toggleChecklist` for `DayClock.nightDay(for:)`. `EveningRoutineSummaryCard()` –
  the compact card at the top of the Routine tab: tonight's times, the progress („3 von 5 Schritten erledigt“)
  and „Abendroutine öffnen“ (→ `openEveningRoutine()`).

### Health (App/Sources/Services/HealthKitSource.swift)
- `final class HealthKitSource: HealthSource` with `init()`. It reads sleep, heart rate, HRV, respiratory
  rate, SpO₂ and the day factors; no wrist temperature. Sources are named with
  `SleepSource.health(bundleID:name:productType:)`. Background delivery: sleep `.immediate`, heart rate and HRV
  `.hourly`. `needsAuthorizationRequest()` is `getRequestStatusForAuthorization` == `.shouldRequest`. The
  observer's completion handler is called at once (HealthKit backs off and stops background
  delivery after three unanswered callbacks); in the background the callback holds the task "Health observer"
  until `AnalysisStore` has taken its own. It never writes to Health (`toShare: []`).
- The watch reads its own sleep with `WatchHealthReader` (*Watch score* below). Its time window and its copies of
  `HealthKitTypes.stage`, `sleepSource` and `isLocked` must stay equal to the iPhone's, or the two devices build
  different nights and the scores differ: change both files together.

### Alarms (App/Sources/Services/AlarmService.swift, App/Sources/Alarms)
- `@MainActor @Observable final class AlarmService`: `init(settings: SettingsStore, isEnabled: Bool)`,
  `start(analysis: AnalysisStore, watch: WatchLink)`, `isAuthorized: Bool`,
  `nextAlarm: AlarmOccurrence?`, `requestAuthorization() async -> Bool` (also asks for notifications when the
  wind-down reminder or the night message is on), `reschedule()`, `handle(_ event: WatchEvent)` (ignores
  `wokeUp`, `wentToBed` and `answered`; posts `.serenaWakeChanged` after a watch snooze or stop),
  `onAlarmStopped: ((String) -> Void)?` (from AlarmKit's updates, only for rings without the stop intent: armed
  by an older build, or on the iPad; a ring with it reports a real Stop through the intent, and its end alone is
  no sign), `snoozeUntil(wakeDay:)` and `runningSnoozeUntil(now:)` (the watch snooze's end: wake.json's
  `nextAlarm` and the ring time). `AlarmServiceState.stoppedAt` keeps the watch stop's time per wake day: a
  snooze that arrives after it (by `transferUserInfo`) re-arms nothing.
- **The stop intent**: every iPhone ring (main, backup, fallback, snooze ring) is built with
  `.alarm(schedule:attributes:stopIntent:)` and `SerenaAlarmStopIntent(alarmID:wakeDay:)`. No snooze on the iPhone
  in 1.0, so no secondary intent and no countdown. Info.plist needs no new key: AlarmKit asks only for
  `NSAlarmKitUsageDescription`, and `NSSupportsLiveActivities` is for apps that start Live Activities through
  ActivityKit, which Serena doesn't.
- **`configVersion`** (`AlarmService.configVersion` = 2, `AlarmServiceState.configVersion: Int?`, nil for a state
  of an older build): rings armed before the stop intent are armed again once – cancel, then schedule with the
  same id and time. Only while Serena is active in the foreground, only rings the sync's diff didn't touch and
  only those more than `migrationLead` (30 min) ahead; closer rings ring as they are. A ring that was cancelled
  but couldn't be scheduled again is left out of `phoneRings`, so the next sync adds it. The version is saved once
  nothing was skipped or failed; else the next foreground sync tries again. Every run is logged ("iPhone alarms
  with the stop intent: … armed again, … left as they are (ringing within 30 min), … failed").
- **Before the first unlock** the service never syncs or saves (`ensureState`): not while `ProtectedData` says
  no, and not while its saved state exists but can't be decoded (each field decodes on its own, so only data that
  isn't a JSON object at all). It tries again at every sync and every watch event, and logs the refusal once.
- The wind-down reminder keeps `content.threadIdentifier = "serena.winddown"`; `NotificationRouter` keys on
  it.
- `AlarmsView()` is the Wecker tab's root (title „Wecker“, no „Fertig“) and the only iPhone screen that changes
  `SerenaSettings.days`, `overrides`, smart wake or the sound. A tap on a week row presents
  `.alarmMorning(day)`; `AlarmsMorningEditor(wakeDay:)` edits a Core `MorningAlarmDraft` (`AlarmEdits.swift`:
  `hasChanges`, `apply`, `restore`, `confirmation`, `useRegular`) and writes only on „Fertig“, through
  `changeAlarmMorning`; „Abbrechen“ with a change asks first, and `interactiveDismissDisabled` holds it while
  there is one. The skip button and the row swipes use `changeAlarmMorning` too, so every one-off change has the
  undo toast. While the skip's toast is current (`ToastCenter.current?.id`), the skip button stays on that
  morning as „… wieder wecken“ and runs the toast's undo (`performUndo`), so a double tap never skips two
  mornings. `AlarmsWeekdayView` holds „Für alle … übernehmen“. Heute (`TonightPlanCard`), the bottom
  accessory and Einstellungen only call `showAlarms()`.

### Sound (App/Sources/Services, App/Sources/Sound)
- `@MainActor @Observable final class NightRecorder`: `init(context: ModelContext, settings:
  SettingsStore, isEnabled: Bool)`, `isRecording: Bool`, `canRecord: Bool`,
  `start(wakeDay: String) async`, `stop() async`. `stop()` holds the background task "Night sounds" until the
  report is saved: in a stop-intent launch the recording was what kept Serena running.
- `@MainActor @Observable final class SoundPlayer`: `init()`, `isPlaying: Bool`, `title: String?`,
  `stop()`.
- `struct NightSoundsCard: View` with `init(wakeDay: String)` – the night's sounds for the night detail
  (shows nothing when the night has no recording).

### Settings, Thalia and Hera (App/Sources)
- `enum SecureStore`: `static var elevenLabsKey: String?`, `static func setElevenLabsKey(_ key: String?)`
  (Keychain, shared access group `$(AppIdentifierPrefix)at.binisoft.shared`).
- `@MainActor @Observable final class ThaliaDelivery`: `init(container: ModelContainer, settings:
  SettingsStore, isEnabled: Bool)`, `start()`, `isOn: Bool`, `canWrite: Bool`, `lastWritten: Date?`,
  `hasNoFolder: Bool`, `statusText: String` (see [THALIA.md](THALIA.md)), `beforePass: (() -> Void)?` (the routine
  reconcile, run on the main actor before a delivering pass reads the store). It passes the diary, habits,
  routines and programs (`ThaliaFeed.ProgramInput`) into the feed, with all extras on.
- `@MainActor @Observable final class HeraDelivery`: `init(analysis: AnalysisStore, settings:
  SettingsStore, container: ModelContainer, wake: WakeService? = nil, isEnabled: Bool)`, `start()`, `isOn: Bool`,
  `canWrite: Bool`, `lastWritten: Date?`, `hasNoFolder: Bool`, `heraMissing: Bool`, `statusText: String` (see
  [HERA.md](HERA.md)). iOS only; `isEnabled` is false for the demo, the tour, previews and in-memory stores.
  It writes `HeraFeed.file(...)` with `HeraWriter.write` when `heraDeliver` is on and
  `HeraSleep.isHeraSetUp(groupFolder:)` holds (otherwise it removes an earlier file), removes the file when
  it is off, and posts `HeraSleep.changedNotification` after a write or a removal. On the iPhone the same pass
  writes `wake.heraFile(now:)` with `HeraWakeWriter.write`, or removes `wake.json` when there is none
  (`write(_:wake:)`; the iPad always removes it). `start()` refuses before the first unlock and may be called
  again later.
- `SettingsHeraSection` (`App/Sources/Settings/SettingsHera.swift`): the switch „An Hera liefern“ and its
  status, next to the Thalia section in `SettingsView`. On the iPhone its footer also names the wake-up and
  the next alarm (wake.json).
- `SettingsBuddySection` (`App/Sources/Settings/SettingsBuddy.swift`): the „Buddy-Hinweise“ picker (Ausführlich /
  Kompakt / Leise, `SerenaSettings.buddyPresence`), „Kurze Fragen“ (`buddyQuestions`), „Stummgeschaltete Fragen
  wieder erlauben“ (clears `mutedQuestions`) and „Wochenbericht am“ (`reportWeekday`, ISO 1–7, 7 = Sonntag).
- **Test notes** (`App/Sources/Feedback`), only in TestFlight and development builds (`FeedbackCenter.isTestBuild`,
  the sandbox receipt) and never in demo launches (`isAvailable`). `FeedbackCenter.shared` (`@MainActor
  @Observable`): `store` (`FeedbackStore`), `showsButton` / `setShowsButton(_:)` (device-only default
  `serena.feedback.button`, on by default in test builds), `isOpen`, `screen` (set by `RootView` to
  `AppModel.feedbackScreen`: the tab and the open sheet's case name, never content), `install()` (from `RootView`'s
  task; it then follows the active scene and the Hell/Dunkel setting), `open(screenshot:)`, `close()`.
  - The button and the notes live in `FeedbackButtonWindow`, a window above the app (level `.normal + 1`). It takes
    touches only on the button and the open notes, and the keyboard only while they are open. Its root
    (`FeedbackButtonController`) answers the status bar from the app's own controller (the root or the last
    full-screen cover), and the window takes Serena's appearance setting, so neither the status bar nor the colours
    change because the button is there. Drag the button up or down (`serena.feedback.position`).
  - A tap takes a picture of the app's window (at most 2× scale, standard range; the button isn't in it) and
    presents `FeedbackView` from the button window, never on the app's own controllers: the app's sheets (check-in,
    a notification's night) open beneath and stay. `FeedbackHostController` reports the sheet gone however it
    closed, and the button comes back.
  - `FeedbackStore`: `entries` (`FeedbackEntry`: date, text, screen, build, picture names), `add(text:images:
    screen:)`, `delete(_:)`, `clear()` (also removes earlier PDFs), `thumbnail(_:)` (cached). Kept in Application
    Support/Feedback (JSON and JPEGs, excluded from backup, never synced – no CloudKit schema change); a list that
    can't be read is moved aside, not overwritten.
  - `FeedbackView`: the new note (the screenshot attached, more from Photos, scaled to 2000 px off the main
    thread by `FeedbackImage`). A started note – text, or pictures from Photos – is kept however the sheet closes.
    Then the list, „Als PDF senden“ (`FeedbackExport`, a `Transferable` PDF made by `FeedbackPDF` when shared: the
    notes with their pictures and, with „Protokoll anhängen“, the log's last 400 lines; the previous PDF is
    removed first), „Nur den Text kopieren“ and „Liste leeren“.
  - **„An Claude senden“** (`FeedbackSender`, `FeedbackGitHub`, `FeedbackPacket`), the Binisoft test-notes
    convention shared by all apps: one **private** GitHub repository for every app (e.g. `Binisoft-at/test-notes`;
    sending is refused unless GitHub says it is private), per app a branch `inbox-<app>` – Serena's
    `inbox-serena` – with an open (draft) pull request to `main` titled "Serena: Testnotizen", which Serena's
    Claude session follows (a pull request's events go to one session only). One send = one commit on
    `inbox-serena` with `serena/<yyyy-MM-dd-HHmmss>/notes.md`, the pictures (`<note>-<picture>.jpg`) and, with
    „Protokoll anhängen“, `log.txt`; then one comment whose first line is
    `<!-- binisoft-test-notes v1 app=serena -->`, then the notes' text (`@` defused, at most 60 000 characters)
    and the folder. The app finds the pull request with `GET /repos/{repo}/pulls?state=open&head={owner}:inbox-serena`.
    Sent notes stay in the list, marked „an Claude gesendet“, until „Gesendete aus der Liste löschen“.
  - The connection is entered once in any Binisoft app („„An Claude senden“ einrichten“, `FeedbackSetupView`): the
    repository and a fine-grained token for that repository alone with Contents and Pull requests: read and
    write. `FeedbackKeychain` keeps it in the shared keychain group (service `at.binisoft.test-notes`, account
    `github`, synchronizable, after first unlock) as JSON `{"repository":"…","token":"…"}`; removing it in one app
    removes it for all, and the app says so. „Prüfen und sichern“ checks that the repository is private and
    Serena's inbox exists before keeping anything. Nothing of it is in the repository; the log names only error
    kinds and counts, never the token or the repository. `FeedbackPacket` and `FeedbackGitHub` are Foundation only.
  - The log goes out with the notes, so log lines hold counts and states only, never sleep or Health values.
  - Einstellungen → Hilfe has „Test-Notizen“ and the switch „Knopf für Test-Notizen“ (test builds only, not on the
    tour's practice page).
- `SettingsAlarmsLinkSection` (private in `SettingsView.swift`, „Wecker und Zeitplan“): „Nächster Wecker“
  read-only and „Im Tab „Wecker“ ändern“ → `showAlarms()`. Settings has no schedule, waking or alarm-sound
  section of its own any more.
- The „Morgen“ section of `SettingsView`: „Morgen-Check-in“ and, on the iPhone only, „Mitteilung zur Nacht“
  (`SerenaSettings.nightMessage`) with `nightMessenger.statusText` below it while it is on. Turning it on calls
  `nightMessenger.requestFullPermission()`.

### Wake-up and the night message (App/Sources/Services, App/Sources/Alarms; iOS only)
See [HERA.md](HERA.md#waking-up-wakejson) for the rules and [NIGHT-MESSAGE.md](NIGHT-MESSAGE.md) for the message.
- `Notification.Name.serenaWakeChanged` (`"at.binisoft.serena.wakeChanged"`): a sign was accepted, a clear
  happened, or the watch snooze changed. HeraDelivery and NightMessenger follow it.
- `@MainActor @Observable final class WakeService` (`WakeService.swift`): `init(settings:analysis:container:
  alarms:isEnabled:)`, `static let stateKey` (`"serena.wake.state.v1"`), `static weak var current` (set by
  `start()`; the stop intent hands its sign over through it), `isEnabled` (false also on the iPad, in tests and
  with an in-memory store), `state: WakeState`, `lastInteractionAt`, `awake`, `heraFile(now:) -> HeraWakeFile?` (nil:
  remove wake.json), `start()` (idempotent; refuses before the first unlock), `record(_ sign:) -> Bool` (the
  caller closes the diary), `clear(wakeDay:at:) -> Bool` (watch snooze, undo; call before reopening a night),
  `wentToBed(at:) -> Bool` (call before the store saves "Ins Bett"), `drainInbox()`, `appBecameActive(at:)` (only
  with the window up; waits for a touch), `userInteracted(at:)` (the first touch since then is the opening, from
  `TouchObserver`). Callbacks: `onAccepted` (every accepted sign →
  `analysis.refreshForWake`), `onAlarmStop` (every fresh stop from the inbox, also a duplicate → must be
  idempotent), `onOpened(sign, mayCloseDiary)`, `onInteracted` (→ `nightMessenger.markSeen`), `closeNight` (→
  `store.closeNight(id:at:origin:)`). It builds every `WakeContext` from the raw records
  (`store.nights().map(\.log)`), compares the diary after every save, `ModelContext.didSave` and CloudKit import,
  and takes nights closed elsewhere as signs.
- `enum ProtectedData` (`isAvailable()`): the before-the-first-unlock check, from any thread.
- `enum WakeInbox` (`add(_:now:)`, `drain(now:)`, `maxSigns` 32): the stop intent's inbox file.
- `final class TouchObserver: UIGestureRecognizer` (`WakeService.swift`, `install()` at every activation): one per
  window; reports every touch to `WakeService.current?.userInteracted()`, then fails at once, never cancels or
  delays a touch and never prevents another recognizer.
- `struct SerenaAlarmStopIntent: LiveActivityIntent` (`App/Sources/Alarms/SerenaAlarmStopIntent.swift`): title
  „Wecker stoppen“, `isDiscoverable = false`, parameters `alarmID` and `wakeDay`. `perform()` is not bound to the
  main actor: it first calls `try? AlarmManager.shared.stop(id:)`, so the stop doesn't wait behind the launch's
  startup work, then on the main actor and on the iPhone adds an `alarmPhone` sign to `WakeInbox` and calls
  `WakeService.current?.drainInbox()`, or posts `.serenaCheckUnlocked` when no service runs.
- `@MainActor @Observable final class NightMessenger` (`NightMessenger.swift`): `init(analysis:settings:container:
  isEnabled:wake:)` (`wake` is a closure that returns the `WakeState`), `static let stateKey`
  (`"serena.nightMessage.state.v1"`), `isEnabled`, `authorization`, `heraDecision`, `lastDelivered`, `statusText`,
  `mayAskForFullPermission` ("Mitteilungen erlauben" in Settings), `start()`, `planSoon(after:)`,
  `markSeen(day:at:)`, `requestFullPermission() async -> Bool`, and the nonisolated
  `wake(_:day:)`, `wakeDay(fromIdentifier:)` and `wakeDay(of:)` (for `NotificationRouter`).
- `NotificationRouter.nightThread` = `NightMessage.threadIdentifier` (`"serena.night"`).

### Watch link (Shared/WatchLink.swift)
- `@MainActor @Observable final class WatchLink`: `static let shared`, `activate()`, `isReachable`.
  - iOS: `send(brief: SerenaBrief, settings: SerenaSettings)`, `onEvent: ((WatchEvent) -> Void)?`,
    `isWatchAppInstalled`. The brief goes whole, with its `scoreBasis` and, on an iPhone, the Buddy's part
    (`SerenaBrief.buddy`: `BuddyBrief` with the morning `question` and the `week`, added by
    `AppModel.publishBrief` to this copy only; only the App Group file is slimmed, and it never carries `buddy`).
    `publishBrief` runs at every recompute, at `BuddyQuestionService.onLogChange`, when Serena comes to the front
    and once more a moment after `nextBriefChange` (12:00, the evening start) while Serena runs. Once
    per morning a Health night of today with a score also goes to the watch face with
    `transferCurrentComplicationUserInfo` – only while `isComplicationEnabled` and transfers are left; the wake day
    it went for is kept in `serena.watch.facePushDay`.
  - watchOS: `brief: SerenaBrief?`, `onBrief`, `send(_ event: WatchEvent)`, `scoreBases: [ScoreBasis]` (every
    brief received adds its basis, an older brief too; `ScoreBasis.keeping`, cached in `serena.watch.scoreBasis`
    and loaded at init, together with the cached brief's), `waitUntilDelivered(timeout:)` (default 8 s: until
    `hasContentPending` is false on an activated session, then 250 ms for the hop to the main actor).
- `WatchEvent.Kind` (Core) also has `wokeUp` (reason `button` or `checkIn`: "Ich bin wach" that ended a night
  with no alarm active, a saved check-in), `wentToBed` (every „Ins Bett“) and `answered` (a Buddy answer on the
  watch: `reason` = the question id, `detail` = the answer's raw value, `wakeDay` = the question's night; the
  iPhone routes it to `buddyQuestions.receive` only). `WatchEvent.wakeSign` turns `alarmStopped` and `wokeUp`
  into wake signs; `answered` is never one. The iPhone activates the link right after launch, so a background
  launch handles events too. The watch posts no notification, writes no Hera or Thalia file and sends nothing
  about its score to the iPhone (no `WatchEvent` for it).

### Widget brief (Shared/WidgetBridge.swift)
- `enum WidgetBridge`: `publish(_ brief: SerenaBrief)` and `read() -> SerenaBrief?`, on the iPhone
  (`AnalysisStore.recomputeNow`) and the watch (`WatchModel.publishComplications`).
- `publish` writes `brief.forWidgets(on:)` (`.watch` on the watch, `.phone` on the iPhone) to
  `<group>/Serena/brief.json`, only when that slim brief changed
  (`hasSameContent`, which ignores `generatedAt` and `scoreBasis.madeAt`), then reloads all timelines. After
  every write it sets `isExcludedFromBackup` and reads it back (the atomic write replaces the file, and with it
  the flag); a failure is a warning in the log, and the widgets still get the file.
- `SerenaBrief.forWidgets()` keeps a fixed list of fields: score, word, time asleep, headline, wake-up, basis,
  tonight's wind-down, lights-out, wake time, alarm and smart window, the open night and `healthIsUsual`
  (`basis` and `healthIsUsual` because `BriefFace` holds a diary-only morning back while Health is the usual
  source). The score's parts, the source, the device, `isApproximate`, the score basis, the sleep debt,
  tonight's need, the bedtime, the Buddy's question and week (`buddy`) and any field a later version adds stay out
  of the group, which the sibling apps
  share, unless they are added there on purpose (no widget or complication shows them). `forWidgets(on:)` cuts
  it to one device's surfaces: the watch's file has no headline (no complication shows it), the iPhone's has no
  wake-up, basis or `healthIsUsual` (its widgets don't follow `BriefFace`).

### Watch score (Watch/Sources, SerenaCore)
The watch shows last night's Schlafwert without the iPhone. The number:
[SCORE.md](SCORE.md#6-the-same-score-on-the-watch-scorebasis-watchscore); the faces:
[DESIGN.md](DESIGN.md#apple-watch-widgets-complications).
- **Core** (Foundation only, tested on Linux):
  - `SerenaBrief.LastNight` has `basis` (`.health` / `.diary`), `device` (`.phone` / `.watch`), `sourceName`,
    `contributors` and `isApproximate` (true only for a watch score with a basis of an earlier night);
    `SerenaBrief` has `scoreBasis` and `healthIsUsual`, which `make(...)` fills. All optional
    and decoded leniently: a brief from an older build decodes, and an unknown value reads as nil.
    `LastNight.init?(_ night: NightAnalysis, headline:device:)` is the one mapping for both devices.
  - `SerenaBrief.merged(phone:watch:today:)` (the iPhone's brief with the better of the two nights),
    `hasSettledNight(on:)`, `forWidgets()`.
  - `ScoreBasis` (`wakeDay`, `needMinutes`, `regularMidpoint`, `regularWake`, `madeAt`;
    `make(analysis:clock:now:)`, `serves(_:)`, `isExact(for:)`, `best(for:in:)`, `keeping(_:adding:)`,
    `encoded(_:)`, `decodedList(_:)`).
  - `WatchScore.lastNight(wakeDay:records:logs:bases:settings:clock:now:)`: the watch's night with
    `device: .watch` and no headline, `isApproximate` when its basis was made for an earlier night; nil without
    a night that has metrics or without a basis that serves the day.
  - `WatchScoreSchedule.nextRefresh(now:todayHasScore:anchor:tomorrowAnchor:clock:)`: anchor + 10, 25, 45, 75,
    120, 180, 240, 300 min while this morning's night is missing, at least 5 min ahead, else tomorrow's anchor +
    10 min; `anchor(wakeDay:logs:settings:clock:)` is the diary's wake-up (the alarm stopped, „Ich bin wach“),
    else the plan's wake time; without either the schedule takes 07:00.
  - `BriefFace` (`.score(_)`, `.pending`, `.missing(previous:)`, `.evening(lightsOutAt:alarmAt:)`,
    `.night(alarmAt:inBedSince:)`, `.empty`), `SerenaBrief.face(at:clock:)` and
    `faceChanges(after:within:clock:)` (the moments the face changes, at least 5 min apart);
    `endsOpenNight(since:at:clock:)` (this morning's measured night ended an open night nobody closed: from
    05:00, a scored night of today that woke up after it began; the faces then ignore that open night);
    `LastNight.whyLine`, `weakest`, `contributorsByLoss`; `ScoreContributor.lostPoints`.
- `@MainActor final class WatchHealthReader`: `isAvailable`, `requestStatus() async` (HealthKit's
  `getRequestStatusForAuthorization`; `.shouldRequest` shows the home's card),
  `requestAuthorization() async -> Bool` (`toShare: []`, reads `sleepAnalysis` only),
  `records(from:to:settings:clock:) async throws -> [HealthDayRecord]` (the wake days yesterday and today, built
  with `NightBuilder` as on the iPhone),
  `observe(_:)` (an observer query on sleep; it asks for `.immediate` background delivery as the iPhone does, but
  watchOS caps sleep at hourly, so the morning's quick reads are `WatchScoreSchedule`'s; set up once the permission form
  was shown; it answers HealthKit once the refresh is done, at the latest after 10 s), `isLocked(_:)` (a locked
  watch: the engine keeps its cache).
- `@MainActor @Observable final class WatchScoreEngine` (`shared`):
  - `configure(container:settings:link:isEnabled:)` loads `serena.watch.ownBrief` synchronously; `isEnabled` is
    false in demo launches and previews (nothing is read, cached or scheduled). `start()` starts the first read
    and is never awaited.
  - `refresh(_ reason:) -> Task<Void, Never>`: `launch`, `wokeUp`, `background`, `delivery` and `access` read
    Health; `foreground` reads unless this morning's Health night is there and the last read is under 15 min
    old; `brief` and `dataChanged` only recompute (they read only when nothing is in memory, at most once a
    minute). Runs are serial; a request during a run is folded into one more run. A read asked for within
    10 s of the running one's start is not repeated, except `delivery` and `access` once that read has queried
    Health (new samples may be missing from it).
  - After each run: `WatchScore.lastNight` for today with the cached bases and today's diary night (fetched by
    wake day, as are the anchors' today and tomorrow – never the whole diary). A diary-only value
    never replaces a cached Health night of the same day, and an older day never replaces a newer one
    (`replaces(_:with:)`). A new value is cached, logged (the day, the basis kind and whether the basis was
    exact – never minutes or scores) and published (`onChange`). `waitsForBasis` is true while the last read has
    today's Health night but no basis serves today. Then `scheduleNext()` asks for the next
    background refresh (`WatchScoreSchedule`; watchOS keeps one at a time).
  - `handleBackgroundRefresh(_:)` schedules the next refresh first, then reads, and completes the task once
    (`WatchTaskCompletion`, also from the expiration handler) – with a new snapshot only when the face now
    differs from the one the snapshot shows or was asked for (`homeFace`, a change of the clock alone included).
    `settle(within:)` waits for the runs asked so far; `requestHealthAccess() async`; `merged(now:)`.
  - State: `ownBrief`, `needsHealthAccess`, `waitsForBasis`, `isReading`, `lastRead`.
- `WatchModel` (`Watch/Sources/WatchModel.swift`): `engine`, `brief` (what the watch shows: the merged and
  patched brief; the sample in demo launches), `displayBrief`, `scoreFace` and `face(at:)` (demo launches pinned
  to 07:30, `sampleMorningMinutes`), `needsCheckIn`, `needsHealthAccess` and `waitsForBasis` (never in demo
  launches),
  `requestHealthAccess()`, `complicationInstalled` (`WidgetCenter.getCurrentConfigurations`),
  `wentToBackground()` (remembers the morning, `checkInDay`, and schedules the next refresh).
  `publishComplications()` publishes
  `WatchBriefPatch.local(link.brief, own: engine.ownBrief, settings:inBedSince:now:clock:)`:
  `SerenaBrief.merged`, then tonight's alarm from the watch's settings and the night started on the watch. After
  the alarm stop and after „Ich bin wach“ the path is cleared and the engine reads; there is no check-in sheet
  (the check-in is the home's row, `WatchRoute.checkIn`). When the app becomes active (a wrist raise included)
  with today's score not yet seen (`serena.watch.seenScoreDay`), the path is cleared too – unless its top page
  holds input not saved yet (`holdsInput(_:)`: this morning's check-in, the alarm). The score also counts as seen
  when it is published while the home is in front (an empty path). On a new morning since the app went to the
  background (`startNewMorning`), pages left open give way to the home; only this morning's check-in stays.
  `prepareSnapshot(returnToHome:)` brings the home to this moment before the system takes its snapshot, and after
  watchOS's return to the default state also returns to the home (this morning's check-in stays); it returns
  whether the app is at its home and the face's next change as the snapshot's expiry; it remembers the face the
  snapshot shows. News that can come while the app isn't in front (the engine's new night, the iPhone's brief, a
  synced change) is published through `publishInBackground()`: when the app is in the background (not merely
  inactive) and the home's face now differs from the snapshot's, it asks for a snapshot at once
  (`scheduleSnapshotRefresh`, once per new face, again after a failed request), so a wrist raise doesn't first
  show „Wird ausgewertet …“ while the score is in. A background refresh decides its own snapshot after the work,
  against the face asked for or taken, so one change asks once. `WatchModel.running` is the
  model the app delegate reaches it through.
- **The Buddy on the watch** (`Watch/Sources/WatchModel+Questions.swift`, `WatchBuddyViews.swift`): `buddy`
  (the merged brief's `BuddyBrief`; nil in demo launches and previews), `homePrompt: WatchHomePrompt?`
  (`.checkIn`, then `.answered` – this run's „Danke“, `questionThanks` –, then `.question` for a question of its
  own, i.e. not `inCheckIn`), `standaloneQuestion`, `checkInQuestion(wakeDay:)` (a quick-tag question for this
  morning's unrated night: the check-in's highlighted tag), `answerQuestion(_:to:) -> Bool` („Ja“ →
  `store.addTag`, the one writer of that answer; then `WatchEvent.answered` for every answer; the question is
  remembered under `answeredKey` = `serena.watch.answered`, "<id>|<wakeDay>"),
  `checkInSaved(asking:tagged:rated:)` (after the check-in's own save: the tag chosen is „Ja“; rated without it,
  only hidden here – the iPhone's drop rule settles it), `clearQuestionThanks()`, `week` and `weekRow` (on the
  report day, morning and daytime only). A question shows only for today's night (`checkInDay`) in the morning
  and the daytime, with „Kurze Fragen“ on and the question not muted, not answered here and its tag not on the
  night. Nothing is shown, written or sent in demo launches and previews; nothing posts a notification.
- **Routine steps on the watch** (`WatchModel+Routines.swift`): `routineDay(_:)`, `toggle(step:of:wakeDay:) ->
  ChecklistChange` (to the night the page shows) and `toggleChecked(_ habit:)`, both through
  `store.toggleChecklist` (the iPhone's rule; the watch writes only the synced store and never reconciles).
  `WatchHabitsView` links a routine with steps to `WatchRoutineStepsView` (a plain `NavigationLink`, not a route),
  which keeps the night it opened on in `@State`, so its query and its ticks stay on that night.
- `WatchRoute`: `.checkIn(day)`, `.habits`, `.alarm`, `.night(day)` (`WatchNightView`), `.week`
  (`WatchReportView`), `.otherAnswer` (`WatchQuestionAnswersView`). `WatchHomeView`'s `navigationDestination` and
  `WatchModel.holdsInput(_:)` switch over every case, so a new route must be added to both (`.week` and
  `.otherAnswer` hold no input).
- `SerenaWatchDelegate.handle(_ backgroundTasks:)`: a `WKApplicationRefreshBackgroundTask` goes to
  `WatchScoreEngine.handleBackgroundRefresh`; a `WKWatchConnectivityRefreshBackgroundTask` activates the link,
  waits for `waitUntilDelivered()` and the engine (at most 4 s), then completes once; a
  `WKSnapshotRefreshBackgroundTask` calls `prepareSnapshot` (`returnToHome` for `.returnToDefaultState`), waits
  one turn of the main actor and completes with `setTaskCompleted(restoredDefaultState:estimatedSnapshotExpiration:userInfo:)`;
  any other task, and every task in a demo launch, completes at once.
- The complications (`WatchWidgets/Sources/SerenaWatchWidgets.swift`, kinds `serena.brief` and
  `serena.watch.alarm`) read only `brief.json` and never Health: each timeline entry carries
  `brief.face(at:clock:)`; entries at now and at `faceChanges`, plus the alarm, lights-out and the end of the
  „Wecker“ complication's morning score (`morningScoreSpan`, 3 h after the wake-up); policy
  `.after(first face change)`, or 6 h when nothing changes.

## Launch arguments (screenshots in CI)

`-Demo` (sample data in memory) with `-DemoScreen <screen>`:

| Screen | Shows |
|---|---|
| `tonight` (also `today`) | Heute at the real time |
| `tonight-evening`, `tonight-morning`, `tonight-night` | Heute at a pretend time (`demoNow`): before the wind-down, after waking, during an open night |
| `tonight-empty` | Heute without any night |
| `tonight-trend` | Heute in the morning, scrolled to „Verlauf“ on „Wochen“ |
| `sleep`, `night`, `night-vitals`, `trends`, `insights` | Nächte; the night detail (scrolled to the vitals); a trend; the insights |
| `routine` (also `library`) | the Routine tab |
| `alarms`, `alarm-edit` | the Wecker tab; one morning's alarm (`.alarmMorning`) over it |
| `evening-routine`, `sleep-note`, `check-in` | the Abendroutine, Schlafnotiz and check-in sheets |
| `create`, `import`, `settings` | the „Neu“, import and settings sheets |
| `report` | the Nächte tab with the 7-day „Bericht“ |
| `recovery` | a harmless alias for `tonight` (old CI arguments) |

Also `-Tour`, `-TourStep <id>`, `-ResetTour`. Sheets open once the window is up (and, for a night, once
the analysis has one). The screens CI captures are listed in `Config/ci.env` (`SCREENSHOT_SCREENS`:
`tonight tonight-evening tonight-morning tonight-night tonight-trend sleep night night-vitals trends insights
routine alarms evening-routine sleep-note settings create tour`; `LARGE_TEXT_SCREENS`: `tonight tonight-evening
sleep night evening-routine alarms`). `alarm-edit` and `report` can be launched by hand but aren't captured. The
watch's `home` (`WATCH_SCREENS`) shows the sample night's hero: in demo launches the face is pinned to 07:30 and
the Health card, the Buddy's question and the week never show.

## Rules for the app code
- Swift 5 language mode, iOS/watchOS 26 SDK (Xcode 26). No API newer than iOS 26.
- UI and services are `@MainActor`; observable state uses `@Observable`.
- Colours, spacing, cards, buttons and numbers only through the design system and `SerenaFormat`. No
  gradients outside the Buddy tile; no `.rounded` font design.
- The Buddy only as `BuddyFigure` / `BuddyAvatar`, at most once per screen, never in sheets, the tab bar,
  the accessory, alarm screens, the player, the watch, widgets or complications.
- Every custom graphic has an accessibility label or is hidden from VoiceOver; Dynamic Type works; touch
  targets are at least 44 pt; Reduce Motion turns movement off; night views stay static.
- Demo launches (`-Demo`), the tour and previews never touch Health, alarms, the microphone, the
  network, Thalia, Hera or the night message. On the watch the score engine is off in them and the Health card
  never shows.
- Diary tags come only from a tap (the check-in, the Schlafnotiz, the night editor, a „Ja“ to a short
  question), never from an Apple Health value. A question's answer never changes the Schlafwert, and a question
  is never a notification or a wake-up sign. The question log (`serena.buddy.questions`), `serena.watch.answered`,
  the report and notice days are device-only UserDefaults; the Buddy's settings (`buddyQuestions`,
  `mutedQuestions`, `reportWeekday`) are synced settings without any Health value. The app's log never names a
  question or an answer (a self-report).
- Apple Health values never go to iCloud, the Thalia exchange or the diary. The wake-up state, the stop intent's
  inbox, the night message's record, `wake.json` and the key-value store never hold an Apple Health value. Known
  exceptions, all on the person's own devices (between the iPhone and the watch only over WatchConnectivity):
  - the watch reads its own sleep from Apple Health and keeps the records in memory only;
  - in its UserDefaults the watch caches the brief it gets from the iPhone (last night's score, time asleep,
    bedtime, final wake-up, source, the score's parts, the score basis and the Buddy's week – its mean and
    change, as text) in `serena.watch.brief`, the score bases in `serena.watch.scoreBasis`, and the night it
    scored itself in `serena.watch.ownBrief`;
  - the widgets' `brief.json` in the App Group holds the slimmed brief (`forWidgets()`) and is excluded from
    backup.

  Serena never writes to Apple Health (`toShare: []` on both devices).
- The wake-up detection, `wake.json` and the night message are the iPhone's only (`UIDevice` idiom `.phone`).
- A launch before the first unlock starts no service and opens no store (`ProtectedData`).
- `Vendor/BinisoftKit` is synced from the handbook; don't edit it here.
- Errors go to `AppLog` (and a toast when the person has to know).
