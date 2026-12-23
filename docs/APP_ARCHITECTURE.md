# Serena – app architecture

How the iPhone app, the watch app and the widgets are put together, and the contracts between the
parts. The logic lives in SerenaCore (Foundation only, tested on Linux); the app layer reads Apple
Health, keeps the stores, plays and records sound, rings alarms, writes the Thalia and Hera files and
draws the screens. How it looks is in [DESIGN.md](DESIGN.md).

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
| Settings (`SerenaSettings`, incl. `thaliaDeliver`, `heraDeliver`, `buddyPresence`) | iCloud key-value store + UserDefaults copy (`SettingsStore`) | iCloud |
| Apple Health cache (`HealthDay` → `HealthDayRecord` JSON, incl. in-bed-only nights) | SwiftData, device-only configuration | never (guideline 5.1.3(ii)) |
| Night recordings (`NightRecording`, clips in Application Support/NightAudio, excluded from backup) | device-only | never |
| Buddy memory (`BuddyMemory`: closed hints, last gesture, last app opening) | UserDefaults | never |
| Brief for widgets/complications (`SerenaBrief`) | App Group `group.at.binisoft.shared/Serena/brief.json` | – |
| Thalia exchange (`ThaliaExchangeWriter`) | App Group `…/Serena/exchange/` | – |
| Hera sleep file (`HeraWriter`, [HERA.md](HERA.md)) | App Group `…/Serena/hera/sleep.json`, folder excluded from backup, iPhone/iPad only | never |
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
```

`AnalysisStore` recomputes on `.serenaDataChanged`, `.serenaSettingsChanged`, day change, CloudKit
import end and Health observer callbacks; it then publishes the brief and posts `.serenaAnalysisChanged`.
`HeraDelivery` follows that notification (2 s of quiet, on foreground, 5 s after launch) and writes the
file off the main thread. `ThaliaDelivery` follows the store and the settings.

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
  for the window when needed. Notifications in the foreground show as a banner. Nothing else is routed.
- **Sheets with input** (`AppSheet.holdsInput`: Schlafnotiz, check-in, night editor, routine editor, import,
  AI prompt) are never closed by navigation: `show(_:)` changes the tab behind them, and `present(_:)` (the
  wind-down reminder, the keyboard commands, opening a file) keeps the new sheet waiting until that one is
  closed (`presentPending`, from the sheet's onDismiss).
- **URLs**: no URL scheme, deep links or App Shortcuts in 1.0. `onOpenURL` hands every file to the CSV
  import (`pendingImport`).

## Contracts

Types other parts rely on. Names and signatures are fixed; everything else is up to the area.

### Foundation (Shared, App)
- `AppModel` (`App/Sources/AppModel.swift`): `container`, `mode`, `toasts`, `launch`, `isSandbox`,
  `settings: SettingsStore`, `analysis: AnalysisStore`, `alarms: AlarmService`,
  `recorder: NightRecorder`, `player: SoundPlayer`, `thalia: ThaliaDelivery`, `hera: HeraDelivery`,
  `watch: WatchLink`, `tab: AppTab`, `sheet: AppSheet?`, `sleepDay: String?`, `store: SerenaStore`,
  `demoNow: Date?`, `now: Date` (`demoNow ?? Date()`), `goingToBed()`, `wakeUp()`, `startTour()`,
  `pendingImport: URL?`, and for navigation:
  - `showAlarms()` – closes any sheet, then `tab = .alarms`;
  - `openEveningRoutine()` – the „Abendroutine“ sheet;
  - `addSleepNote(wakeDay: String? = nil)` – the „Schlafnotiz“ sheet; nil means the latest diary or
    analysed night's wake day; does nothing when there is none.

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
  `lastRefresh`, `isRefreshing`, `revision`).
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
    `@discardableResult checkIn(wakeDay:quality:energy:tags:note:) -> Bool`.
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
  `SleepSource.health(bundleID:name:productType:)`.

### Alarms (App/Sources/Services/AlarmService.swift, App/Sources/Alarms)
- `@MainActor @Observable final class AlarmService`: `init(settings: SettingsStore, isEnabled: Bool)`,
  `start(analysis: AnalysisStore, watch: WatchLink)`, `isAuthorized: Bool`,
  `nextAlarm: AlarmOccurrence?`, `requestAuthorization() async -> Bool`, `reschedule()`,
  `handle(_ event: WatchEvent)`.
- The wind-down reminder keeps `content.threadIdentifier = "serena.winddown"`; `NotificationRouter` keys on
  it.
- `AlarmsView()` is the Wecker tab's root (title „Wecker“, no „Fertig“).

### Sound (App/Sources/Services, App/Sources/Sound)
- `@MainActor @Observable final class NightRecorder`: `init(context: ModelContext, settings:
  SettingsStore, isEnabled: Bool)`, `isRecording: Bool`, `canRecord: Bool`,
  `start(wakeDay: String) async`, `stop() async`.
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
  SettingsStore, container: ModelContainer, isEnabled: Bool)`, `start()`, `isOn: Bool`, `canWrite: Bool`,
  `lastWritten: Date?`, `hasNoFolder: Bool`, `heraMissing: Bool`, `statusText: String` (see
  [HERA.md](HERA.md)). iOS only; `isEnabled` is false for the demo, the tour, previews and in-memory stores.
  It writes `HeraFeed.file(...)` with `HeraWriter.write` when `heraDeliver` is on and
  `HeraSleep.isHeraSetUp(groupFolder:)` holds (otherwise it removes an earlier file), removes the file when
  it is off, and posts `HeraSleep.changedNotification` after a write or a removal.
- `SettingsHeraSection` (`App/Sources/Settings/SettingsHera.swift`): the switch „An Hera liefern“ and its
  status, next to the Thalia section in `SettingsView`. The „Buddy-Hinweise“ picker (Ausführlich /
  Kompakt / Leise) binds `SerenaSettings.buddyPresence`.

### Watch link (Shared/WatchLink.swift)
- `@MainActor @Observable final class WatchLink`: `static let shared`, `activate()`, `isReachable`.
  iOS: `send(brief: SerenaBrief, settings: SerenaSettings)`, `onEvent: ((WatchEvent) -> Void)?`,
  `isWatchAppInstalled`. watchOS: `brief: SerenaBrief?`, `send(_ event: WatchEvent)`.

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
  network, Thalia or Hera.
- Apple Health values never go to iCloud, the Thalia exchange or the diary.
- `Vendor/BinisoftKit` is synced from the handbook; don't edit it here.
- Errors go to `AppLog` (and a toast when the person has to know).
