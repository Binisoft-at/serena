# Serena – app architecture

How the iPhone app, the watch app and the widgets are put together, and the contracts between the
parts. The logic lives in SerenaCore (Foundation only, tested on Linux); the app layer reads Apple
Health, keeps the stores, plays and records sound, rings alarms and draws the screens.

## Targets

| Target | Platform | Sources |
|---|---|---|
| Serena | iOS 26 | `App/Sources`, `Shared` |
| SerenaWatch | watchOS 26 | `Watch/Sources`, `Shared` |
| SerenaWidgets | iOS 26 (WidgetKit) | `Widgets/Sources`, `Shared/WidgetBridge.swift`, `Shared/AppInfo.swift` |
| SerenaWatchWidgets | watchOS 26 (complications) | `WatchWidgets/Sources`, `Shared/WidgetBridge.swift`, `Shared/AppInfo.swift` |

Everything in `Shared/` compiles for iOS **and** watchOS: no HealthKit, AlarmKit, SoundAnalysis,
UIKit-only API there without `#if os(iOS)`. No Mac app in 1.0.

## Data

| What | Where | Synced |
|---|---|---|
| Diary nights, habits, routines, programs, guides, coach notes (`Shared/Models.swift`) | SwiftData `.private(iCloud.at.binisoft.serena)` | iCloud |
| Settings (`SerenaSettings`) | iCloud key-value store + UserDefaults copy (`SettingsStore`) | iCloud |
| Apple Health cache (`HealthDay` → `HealthDayRecord` JSON) | SwiftData, device-only configuration | never (guideline 5.1.3(ii)) |
| Night recordings (`NightRecording`, clips in Application Support/NightAudio, excluded from backup) | device-only | never |
| Brief for widgets/complications (`SerenaBrief`) | App Group `group.at.binisoft.shared/Serena/brief.json` | – |
| Thalia exchange (`ThaliaExchangeWriter`) | App Group `…/Serena/exchange/` | – |
| ElevenLabs key | Keychain, shared access group | iCloud Keychain |

All changes to Serena's own records go through `SerenaStore` (`Shared/SerenaStore.swift`); it saves
and posts `.serenaDataChanged`. Areas that need more store operations add them in an
`extension SerenaStore` in their own files.

## Flow

```
HealthKit ──HealthKitSource──▶ HealthDayRecord (device-only cache)
Diary (SwiftData) ─────────────▶ NightLog
                                   │
                      AnalysisStore.recomputeNow()  (SerenaCore DayAnalysis)
                                   │
        ┌──────────────┬───────────┼─────────────┬──────────────┐
   Sleep screens   Tonight     Recovery     SerenaBrief ──▶ widgets, watch (WatchLink)
```

`AnalysisStore` recomputes on `.serenaDataChanged`, `.serenaSettingsChanged`, day change, CloudKit
import end and Health observer callbacks; it then publishes the brief and posts
`.serenaAnalysisChanged`.

## Contracts

Types other parts rely on. Names and signatures are fixed; everything else is up to the area.

### Foundation (Shared, App)
- `AppModel` (`App/Sources/AppModel.swift`): `container`, `mode`, `toasts`, `launch`, `isSandbox`,
  `settings: SettingsStore`, `analysis: AnalysisStore`, `alarms: AlarmService`,
  `recorder: NightRecorder`, `player: SoundPlayer`, `thalia: ThaliaDelivery`, `watch: WatchLink`,
  `tab: AppTab`, `sheet: AppSheet?`, `sleepDay: String?`, `store: SerenaStore`, `goingToBed()`,
  `wakeUp()`, `startTour()`, `pendingImport: URL?`. Views read it with `@Environment(AppModel.self)`.
- `AppSheet` cases and the view each opens (each sheet view has its own `NavigationStack` and a
  Done/Cancel button): `.create` SerenaCreateSheet, `.settings` `SettingsView()`, `.alarms`
  `AlarmsView()`, `.checkIn(day)` `CheckInView(wakeDay:)`, `.editNight(day?)`
  `NightEditorView(wakeDay:)`, `.nightDetail(day)`
  `NightDetailView(wakeDay:)`, `.trend(metric, day?)` `TrendDetailView(metric:wakeDay:)`,
  `.insights` `InsightsView()`, `.sleepNeed(day?)` `SleepNeedView(wakeDay:)`, `.importData`
  `ImportView()`, `.aiPrompt` `AIPromptView()`, `.routineEditor(id?)` `RoutineEditorView(routineID:)`,
  `.connectHealth` `ConnectHealthView()`.
- Tabs: `TonightView()`, `SleepView()`, `RecoveryView()`, `LibraryView()` (no arguments; each sits
  in the tab's `NavigationStack`).
- `SettingsStore` (`value`, `update(_:)`, `adopt(_:)`), `SerenaStore`, `AnalysisStore` (`analysis`,
  `days`, `latest`, `night(_:)`, `record(_:)`, `log(_:)`, `story(_:)`, `ratings(_:)`,
  `trendCards(_:metrics:)`, `trendSummary(_:from:to:)`, `impactBoard`, `insightReport`, `brief`, `connectHealth()`,
  `refresh(days:)`, `healthAsked`, `isRefreshing`, `revision`).
- Design system `Shared/Theme/SerenaTheme.swift`: `Palette`, `NightSky`, `serenaCard()`,
  `serenaScreen()`, `CaptionLabel`, `ValueText`, `SectionTitle`, `ScoreRing`, `ScoreDial`,
  `ShareRing`, `RatingBar`, `StatusLabel`, `BandSparkline`, `GlassPill`. Numbers: `SerenaFormat`.

### Health (App/Sources/Services/HealthKitSource.swift)
- `final class HealthKitSource: HealthSource` with `init()`.

### Alarms (App/Sources/Services/AlarmService.swift)
- `@MainActor @Observable final class AlarmService`: `init(settings: SettingsStore, isEnabled: Bool)`,
  `start(analysis: AnalysisStore, watch: WatchLink)`, `isAuthorized: Bool`,
  `nextAlarm: AlarmOccurrence?`, `requestAuthorization() async -> Bool`, `reschedule()`,
  `handle(_ event: WatchEvent)`.

### Sound (App/Sources/Services)
- `@MainActor @Observable final class NightRecorder`: `init(context: ModelContext, settings:
  SettingsStore, isEnabled: Bool)`, `isRecording: Bool`, `canRecord: Bool`,
  `start(wakeDay: String) async`, `stop() async`.
- `@MainActor @Observable final class SoundPlayer`: `init()`, `isPlaying: Bool`, `title: String?`,
  `stop()`.
- `struct NightSoundsCard: View` with `init(wakeDay: String)` – the night's sounds for the night detail
  (shows nothing when the night has no recording).

### Settings and Thalia (App/Sources)
- `enum SecureStore`: `static var elevenLabsKey: String?`, `static func setElevenLabsKey(_ key: String?)`
  (Keychain, shared access group `$(AppIdentifierPrefix)at.binisoft.shared`).
- `@MainActor @Observable final class ThaliaDelivery`: `init(container: ModelContainer, settings:
  SettingsStore, isEnabled: Bool)`, `start()`, `isOn: Bool`, `canWrite: Bool`, `lastWritten: Date?`,
  `hasNoFolder: Bool`, `statusText: String` (see docs/THALIA.md).

### Watch link (Shared/WatchLink.swift)
- `@MainActor @Observable final class WatchLink`: `static let shared`, `activate()`, `isReachable`.
  iOS: `send(brief: SerenaBrief, settings: SerenaSettings)`, `onEvent: ((WatchEvent) -> Void)?`,
  `isWatchAppInstalled`. watchOS: `brief: SerenaBrief?`, `send(_ event: WatchEvent)`.

## Rules for the app code
- Swift 5 language mode, iOS/watchOS 26 SDK (Xcode 26). No API newer than iOS 26.
- UI and services are `@MainActor`; observable state uses `@Observable`.
- Colours, cards and numbers only through the design system and `SerenaFormat`.
- Every custom graphic has an accessibility label or is hidden from VoiceOver; Dynamic Type works.
- Demo launches (`-Demo`), the tour and previews never touch Health, alarms, the microphone, the
  network or Thalia.
- Errors go to `AppLog` (and a toast when the person has to know).
