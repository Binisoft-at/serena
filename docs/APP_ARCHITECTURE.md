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
UIKit-only API there without `#if os(iOS)`. Asset symbols are generated per target
(`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`): `Image(.serenaBuddy)` and
`Image(.serenaBuddySmall)` exist only in the iPhone app, so the Buddy lives in `App/Sources/Buddy/` and
never in `Shared/`. No Mac app in 1.0.

## Data

| What | Where | Synced |
|---|---|---|
| Diary nights, habits, routines, programs, guides, coach notes (`Shared/Models.swift`) | SwiftData `.private(iCloud.at.binisoft.serena)` | iCloud |
| Settings (`SerenaSettings`, incl. `thaliaDeliver`, `heraDeliver`, `nightMessage`, `buddyPresence`) | iCloud key-value store + UserDefaults copy (`SettingsStore`) | iCloud |
| Apple Health cache (`HealthDay` → `HealthDayRecord` JSON, incl. in-bed-only nights) | SwiftData, device-only configuration | never (guideline 5.1.3(ii)) |
| Night recordings (`NightRecording`, clips in Application Support/NightAudio, excluded from backup) | device-only | never |
| Buddy memory (`BuddyMemory`: closed hints, last gesture, last app opening) | UserDefaults | never |
| Brief for widgets/complications (`SerenaBrief`) | App Group `group.at.binisoft.shared/Serena/brief.json` | – |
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

Wake-up signs (alarm stop intent, watch events, „Ich bin wach“, check-in, opening, nights closed elsewhere)
   ──WakeService (WakeRules)──▶ WakeState ──.serenaWakeChanged──▶ HeraDelivery (wake.json, iPhone)
                                                             └──▶ NightMessenger (serena.night.<day>, iPhone)
```

`AnalysisStore` recomputes on `.serenaDataChanged`, `.serenaSettingsChanged`, day change, CloudKit
import end and Health observer callbacks; it then publishes the brief and posts `.serenaAnalysisChanged`.
`HeraDelivery` follows that notification (2 s of quiet, on foreground, 5 s after launch) and writes the
files off the main thread; a wake-up sign or clear (`.serenaWakeChanged`) passes at once. `ThaliaDelivery`
follows the store and the settings. `NightMessenger` follows the wake state, the analysis and the settings and
decides whether Serena posts her own message about the night ([NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)).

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
  AI prompt) are never closed by navigation: `show(_:)` changes the tab behind them, and `present(_:)` (the
  wind-down reminder, the keyboard commands, opening a file) keeps the new sheet waiting until that one is
  closed (`presentPending`, from the sheet's onDismiss).
- **URLs**: no URL scheme, deep links or App Shortcuts in 1.0. `onOpenURL` hands every file to the CSV
  import (`pendingImport`).

## Contracts

Types other parts rely on. Names and signatures are fixed; everything else is up to the area.

### Foundation (Shared, App)
- `AppModel` (`App/Sources/AppModel.swift`): `init(container:mode:launch:isSandbox:isLockedLaunch:)`,
  `container`, `mode`, `toasts`, `launch`, `isSandbox`, `isLockedLaunch`,
  `settings: SettingsStore`, `analysis: AnalysisStore`, `alarms: AlarmService`,
  `recorder: NightRecorder`, `player: SoundPlayer`, `thalia: ThaliaDelivery`, `hera: HeraDelivery`,
  `wake: WakeService`, `nightMessenger: NightMessenger`,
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
    night; waits for the window, does nothing while the tour is open.

  Views read it with `@Environment(AppModel.self)`.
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

  The Wecker is a tab, not a sheet.
- `SettingsStore` (`value`, `update(_:)`, `adopt(_:)`), `AnalysisStore` (`analysis`, `days`, `latest`,
  `hasNights`, `tonight`, `clock`, `night(_:)`, `inBedOnly(_:)`, `latestInBedOnly`, `record(_:)`,
  `log(_:)`, `story(_:)`, `ratings(_:)`, `trendCards(_:metrics:)`, `trendSummary(_:from:to:)`,
  `impactBoard`, `insightReport`, `brief`, `connectHealth()`, `refresh(days:)`, `healthAsked`,
  `lastRefresh`, `isRefreshing`, `revision`; for the wake-up and the night message `refreshForWake(at:)` (one
  read after every accepted sign), `isRefreshDue(now:)`, `refreshIfDue(now:)`, `lastSuccessfulRead` (when the
  last successful read began, kept across launches), `hasHealthNight(_:)`, `healthNightDays`,
  `usualSourceIsHealth(days:minimum:before:)`). A `refresh` asked for while a read runs is no longer dropped: the
  running read reads once more. `openNight` is for the brief only (merged nights, no 18 h limit); the wake rules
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
    `diaryRecord(wakeDay:) -> Night?`;
  - saving: `saveNote(wakeDay:note:tags:) -> Bool`, `@discardableResult save(_ what: String) -> Bool`,
    `@discardableResult save(_ log: NightLog, importKey: String? = nil) -> Night?` (nil on failure),
    `@discardableResult checkIn(wakeDay:quality:energy:tags:note:) -> Bool`;
  - for the wake-up: `@discardableResult closeNight(id:at:origin:) -> Bool` (ends an open record at a wake-up
    that came first, stamped now so iCloud keeps the close) and
    `@discardableResult undoWakeUp(_:to:closedAt:) -> Bool` (the undo of Serena's own close after an opening: only
    while the record still ends at `closedAt`; rating, energy, tags and note stay).
- `SleepNoteView(wakeDay:)`: a note and tags for one night. It confirms „Deine Schlafnotiz ist
  gespeichert.“ only after `saveNote` returned true; otherwise it keeps the input and offers „Erneut
  speichern“.

### Heute and the Buddy (App/Sources/Tonight, App/Sources/Buddy, App/Sources/Routine)
- `BuddyFigure(size:)` – the Buddy tile from `Image(.serenaBuddy)`; `BuddyAvatar(size:)` – the small tile
  from `Image(.serenaBuddySmall)`. Clipped to a continuous rounded rectangle (22.5 % corner radius),
  never mirrored, `accessibilityHidden`. Used only by the Heute card's Buddy row and empty states.
- The Heute card builds a Core `BuddyContext` (plan times, the open night, the last wake-up,
  `lastRefresh`, the days since the last opening, the coach's `eveningText`, whether the wind-down habit
  is ticked) and shows `BuddyMessage.message(for:presence:)`. Each `BuddyAction` maps to navigation:
  `openRoutine` → `openEveningRoutine()`, `addNote` → `addSleepNote(wakeDay:)`, `showNight` →
  `.nightDetail`, `completeNight` → `.checkIn` or `.editNight`, `showDataStatus` and `openSettings` →
  `.settings`, `addNight` → `.editNight(nil)`.
- `EveningRoutineView()` – the „Abendroutine“ sheet (`NavigationStack`, title „Abendroutine“,
  „Fertig“). `EveningRoutineSummaryCard()` – the compact card at the top of the Routine tab: tonight's
  times and „Abendroutine öffnen“ (→ `openEveningRoutine()`).

### Health (App/Sources/Services/HealthKitSource.swift)
- `final class HealthKitSource: HealthSource` with `init()`. It reads sleep, heart rate, HRV, respiratory
  rate, SpO₂ and the day factors; no wrist temperature. Sources are named with
  `SleepSource.health(bundleID:name:productType:)`. Background delivery: sleep `.immediate`, heart rate and HRV
  `.hourly`. The observer's completion handler is called at once (HealthKit backs off and stops background
  delivery after three unanswered callbacks); in the background the callback holds the task "Health observer"
  until `AnalysisStore` has taken its own. It never writes to Health (`toShare: []`).

### Alarms (App/Sources/Services/AlarmService.swift, App/Sources/Alarms)
- `@MainActor @Observable final class AlarmService`: `init(settings: SettingsStore, isEnabled: Bool)`,
  `start(analysis: AnalysisStore, watch: WatchLink)`, `isAuthorized: Bool`,
  `nextAlarm: AlarmOccurrence?`, `requestAuthorization() async -> Bool` (also asks for notifications when the
  wind-down reminder or the night message is on), `reschedule()`, `handle(_ event: WatchEvent)` (ignores
  `wokeUp` and `wentToBed`; posts `.serenaWakeChanged` after a watch snooze or stop),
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
- `AlarmsView()` is the Wecker tab's root (title „Wecker“, no „Fertig“).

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
  `hasNoFolder: Bool`, `statusText: String` (see [THALIA.md](THALIA.md)). It passes the diary, habits,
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
  status, next to the Thalia section in `SettingsView`. The „Buddy-Hinweise“ picker (Ausführlich /
  Kompakt / Leise) binds `SerenaSettings.buddyPresence`. On the iPhone its footer also names the wake-up and
  the next alarm (wake.json).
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
  iOS: `send(brief: SerenaBrief, settings: SerenaSettings)`, `onEvent: ((WatchEvent) -> Void)?`,
  `isWatchAppInstalled`. watchOS: `brief: SerenaBrief?`, `send(_ event: WatchEvent)`.
- `WatchEvent.Kind` (Core) also has `wokeUp` (reason `button` or `checkIn`: "Ich bin wach" that ended a night
  with no alarm active, a saved check-in) and `wentToBed` (every „Ins Bett“). `WatchEvent.wakeSign` turns
  `alarmStopped` and `wokeUp` into wake signs. The iPhone activates the link right after launch, so a background
  launch handles events too. The watch posts no notification and writes no Hera or Thalia file.

## Launch arguments (screenshots in CI)

`-Demo` (sample data in memory) with `-DemoScreen <screen>`:

| Screen | Shows |
|---|---|
| `tonight` (also `today`) | Heute at the real time |
| `tonight-evening`, `tonight-morning`, `tonight-night` | Heute at a pretend time (`demoNow`): before the wind-down, after waking, during an open night |
| `tonight-empty` | Heute without any night |
| `sleep`, `night`, `night-vitals`, `trends`, `insights` | Nächte; the night detail (scrolled to the vitals); a trend; the insights |
| `routine` (also `library`) | the Routine tab |
| `alarms` | the Wecker tab |
| `evening-routine`, `sleep-note`, `check-in` | the Abendroutine, Schlafnotiz and check-in sheets |
| `create`, `import`, `settings` | the „Neu“, import and settings sheets |
| `recovery` | a harmless alias for `tonight` (old CI arguments) |

Also `-Tour`, `-TourStep <id>`, `-ResetTour`. Sheets open once the window is up (and, for a night, once
the analysis has one). The screens CI captures are listed in `Config/ci.env`.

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
  network, Thalia, Hera or the night message.
- Apple Health values never go to iCloud, the Thalia exchange or the diary. The wake-up state, the stop intent's
  inbox, the night message's record, `wake.json` and the key-value store never hold an Apple Health value. Known
  exceptions, both device-only: the watch caches the brief it gets from the iPhone (last night's score, time
  asleep, bedtime and final wake-up) in its UserDefaults (`serena.watch.brief`), and the widgets' `brief.json` in
  the App Group holds the same brief. Serena never writes to Apple Health (`toShare: []`).
- The wake-up detection, `wake.json` and the night message are the iPhone's only (`UIDevice` idiom `.phone`).
- A launch before the first unlock starts no service and opens no store (`ProtectedData`).
- `Vendor/BinisoftKit` is synced from the handbook; don't edit it here.
- Errors go to `AppLog` (and a toast when the person has to know).
