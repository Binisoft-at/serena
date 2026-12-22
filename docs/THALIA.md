# Serena → Thalia (Binisoft exchange, format v1)

Serena hands its sleep values, sleep habits and program days to Thalia, Binisoft's planner (Thalia 1.17.0 or later),
through small JSON files in the shared App Group. Thalia reads them on the same device and computes its
values from them; neither app changes the other's data. No network, no server, no permission prompt.

## What Serena delivers

Source id `serena`, folder `Serena`. Everything of a night counts for the day the night **ends** (the
wake-up day): the night from the 21st to the 22nd and the habits of the evening before go into
`days/<22nd>.json`. A night is a sleep that ends between 18:00 the evening before and 12:00, in the
device's time zone. A nap (ends 12:00–18:00) gives no fact. A value Serena doesn't know is left out –
nothing is estimated.

| Fact | `kind` / `metric` | `id` | Value | `unit` | `at` |
|---|---|---|---|---|---|
| Sleep | `value` / `sleep_h` (sum) | `sleep_h-<day>` | hours, one decimal; all parts of the night, minus known time awake | `h` | wake-up |
| Bedtime | `value` / `bedtime` (last) | `bedtime-<day>` | minutes after midnight 0–1439 (23:20 → 1400, 00:40 → 40) | `Uhrzeit` | the moment itself (may be the evening before) |
| Wake time | `value` / `wake_time` (last) | `wake_time-<day>` | minutes after midnight (06:50 → 410) | `Uhrzeit` | wake-up |
| Sleep quality | `value` / `sleep_quality` (last) | `sleep_quality-<day>` | whole number 1–5, only when rated | – | wake-up |
| Habit met | `habit.done` | `<ref>-<day>` | – | – | when it was met or ticked |
| Time to fall asleep | `value` / `sleep_latency_min` (last) | `sleep_latency_min-<day>` | going to bed → falling asleep, whole minutes; only when both are known (a night in parts: the first part) | `min` | falling asleep |
| Awake in the night | `value` / `awake_min` (last) | `awake_min-<day>` | breaks between the parts of the night plus typed time awake, whole minutes; only once the night is over and something is known | `min` | wake-up |
| Morning energy | `value` / `morning_energy` (last) | `morning_energy-<day>` | the check-in's 1–5 (1 = erschöpft … 5 = voller Energie), only when rated | – | wake-up (none without a known night) |
| Sleep debt | `value` / `sleep_debt_h` (last) | `sleep_debt_h-<day>` | debt after this night, hours with one decimal (see below) | `h` | wake-up |
| Bedtime spread | `value` / `bedtime_spread_min` (last) | `bedtime_spread_min-<day>` | standard deviation of the last 7 `bedtime` values up to this night, around their mean across midnight, whole minutes; from 4 nights on, this night included | `min` | the bedtime |
| Program day done | `habit.done`, ref `program-<uuid>` | `program-<uuid>-<day>` | `refTitle` the program's name, `title` "Tag 3 von 7" | – | none (Serena doesn't store when a task was ticked) |

`ref` of a value fact is the metric itself; `origin` is always `"app"`. Facts are sorted by `at`, then `id`
(a fact without `at` first).

The last six rows are Serena's extras (owner's decision, Dec. 2026). Program days use the known kind
`habit.done`. Thalia lists the five metrics from Thalia 1.18.0 (build 68) on; Serena's `ExchangeFormat.swift` is
that reference file, copied unchanged (Thalia commit 088c7a0). An older Thalia keeps them as "nicht verwendet".
`ThaliaFeed.extraMetrics` holds Serena's side (id, agg, unit, name); a test checks it against Thalia's table.

**Conversions**

- `bedtime` is falling asleep when Serena knows it (typed in the night editor, or `asleep` in a CSV),
  otherwise going to bed (the "Ins Bett" tap, which only knows going to bed).
- `sleep_h` counts from the same moment to the wake-up, minus the time awake Serena knows.
- `sleep_quality`: Serena's own rating already uses 1–5 (5 = very good); it is passed on as it is,
  clamped to 1–5. No rating (or 0) → no fact.
- A night in two parts (up in the night, back in bed) gives **one** `sleep_h` with the sum; `bedtime`
  comes from the first part, `wake_time` from the last. Separate records of one wake day that don't
  overlap (back in bed after more than three hours) count the same way; overlapping records (copies
  from two devices) are merged.
- A night still open (back in bed, not up yet) gives only `bedtime` and `in_bed_on_time` until the
  wake-up is known.
- This is the diary's own rule (`NightFlow.nights`): Serena's diary, its analysis and Thalia count the same
  night. A nap that ends after 12:00 never stands in for the night.
- `sleep_latency_min` exists when falling asleep is known (night editor, or `asleep` in a CSV); the
  "Ins Bett" tap alone never gives it.
- `awake_min`: minutes asleep plus `awake_min` are the night from its start to its end. Two sleeps more than three
  hours apart count the whole break as awake (23:00–01:00 and 04:30–07:00 → 4.5 h asleep, 210 min awake).
  A typed 0 (CSV `awake_min`) is sent as 0.
- `sleep_debt_h` uses Serena's sleep-debt rule (`SleepDebt`): the last 14 nights from Serena's diary
  against the sleep goal in Serena, the newest night weighing 1.0 and the oldest 0.25, a surplus repays
  at most 2 h per night, never below 0. Only when this night has hours and at least 7 of the 14 do. No
  naps and nothing from Apple Health, so it can differ from the debt the app shows (which also uses
  Health nights, naps and the personal need).
- Debt and spread look back up to 13 nights before the first covered day, so a pass reads the diary of
  the last 75 days. A new sleep goal changes the debt on every covered day that has one; an edited night can
  change the debt of the 13 days after it and the spread of the 6 days after it. Only the days whose facts change are
  rewritten.
- **Program days** (`habit.done`): a day of a started program counts when it has tasks and all are ticked
  (as the Library's "Tag erledigt"); it goes into the file of its calendar day. One record per program
  (the newest; equal dates: the smaller id). Stopped or restarted, its earlier days drop out of the files.

**Habits** (`habit.done`, only on days they are met, one per habit and day). Only habits that are on
in Serena (Einstellungen → Gewohnheiten) count:

| `ref` | Title (`refTitle`) | Met when | Default |
|---|---|---|---|
| `in_bed_on_time` | Rechtzeitig im Bett | asleep (else in bed) at or before the planned bedtime plus grace | on |
| `sleep_goal` | Schlafziel erreicht | `sleep_h` ≥ the sleep goal | on |
| `wind_down` | Abendroutine erledigt | ticked | on |
| `consistent_wake` | Pünktlich aufgestanden | wake-up within 30 min of the planned wake time | off |
| `screens_off` | Bildschirmfrei vor dem Schlafen | ticked | off |
| `no_late_caffeine` | Kein Koffein am Nachmittag | ticked | off |
| `no_alcohol` | Kein Alkohol | ticked | off |
| `morning_light` | Morgenlicht getankt | ticked | off |
| `cool_dark_room` | Kühles, dunkles Schlafzimmer | ticked | off |
| `routine-<uuid>` | the routine's name | ticked (own routines, while active; the synced id, lowercased) | – |

Ticked habits use the first tick of the night as `at`. `in_bed_on_time` and `sleep_goal` use the
current schedule and sleep goal, so changing them rewrites the covered days.

## Where

`<group.at.binisoft.shared>/Serena/exchange/`

- `source.json` – `v`, `source`, `app` ("Serena"), `appVersion`, `generatedAt`, `refs`: every habit
  that is on, also those never met yet, and every started program, as
  `{"id":"<ref>","title":"<title>","kind":"habit"}`, sorted by id. Value facts need no ref. Default: 3
  refs; at most the 9 built-in habits plus one per active routine and one per started program.
- `days/YYYY-MM-DD.json` – one file per wake-up day.

The folder comes from the Info.plist key `SharedAppGroup` (= `$(SHARED_APP_GROUP)`). Serena writes only
its own folder and never reads Thalia's catalog (Serena has no groups, so there is no "Thalia category").

## When

A pass runs after Serena's own saves (2 s debounce), right after the own CloudKit import, when the app
comes to the foreground, at the day change, on every settings change, and 5 s after launch. A pass
builds today and the 62 days before from the synced store and writes only the days whose facts changed
(compared without `generatedAt`). A day that had a file and now has nothing gets `"facts":[]`; a day
that never had anything gets no file. Day files older than 62 days are deleted. `source.json` is
written at once when its refs or the app version change, otherwise once a day (heartbeat). After the
files, one Darwin notification `at.binisoft.exchange.changed`. Writes are atomic; JSON is compact with
sorted keys and unescaped slashes; dates are ISO 8601 with the device's offset and no fractions.

All file work runs off the main thread; errors only go to the app log (category `thalia`). A day file
that can't be written doesn't stop the others.

## Guards

- **Only Serena's own nights**: `Night` records – "Ins Bett" / "Ich bin wach" (iPhone, watch), stopping
  Serena's alarm, typed in (night editor, morning check-in), CSV import – and Serena's own `Program`
  records. Nothing from Apple Health – `HealthDay` (device-only) is never read for the exchange, also not
  what Sleep Cycle or other apps write into Apple Health. A night someone imports as a file is part of their
  diary and is delivered (owner's decision).
- **Nothing derived from Apple Health**: sleep score, sleep need, the sleep bank, stages and vitals never go
  through the exchange. Recovery is Hera's; Health-derived values go only into a separate device-only file
  outside `Serena/exchange/`, never to Thalia.
- **Never on the Apple Watch**: the app layer is `#if !os(watchOS)` and only in the iPhone/iPad target.
  Nights recorded on the watch reach the files through sync.
- **Only the real store**: never in the demo (`-Demo`), the tour's practice page, previews, tests or
  an in-memory store.
- **Every iPhone and iPad** writes the same content from the synced store; Thalia only sees files on
  its own device. No Mac app in 1.0 (the runtime entitlement check for macOS is in place for later).

## The switch

Einstellungen → Thalia → **An Thalia liefern** (`SerenaSettings.thaliaDeliver`): on by default, synced
in the existing settings JSON through iCloud key-value storage (no CloudKit schema change). Off: the
next pass writes `"facts":[]` into this device's existing day files (Thalia then drops Serena's values),
creates no new files and leaves `source.json` alone; only the clean-up of old files keeps running. The
section shows "Zuletzt geschrieben: …" and the hint that Thalia takes the values once it is opened on
the device.

## Code

| Where | What |
|---|---|
| `Packages/SerenaCore/Sources/SerenaCore/ExchangeFormat.swift` | Thalia's reference file, copied unchanged |
| `Packages/SerenaCore/Sources/SerenaCore/ThaliaFeed.swift` | facts, extras and refs from plain diary and program values |
| `Packages/SerenaCore/Sources/SerenaCore/NightFlow.swift` | `NightFlow.nights`: Serena's nights, one rule for diary, analysis and Thalia |
| `Packages/SerenaCore/Sources/SerenaCore/ThaliaExchangeWriter.swift` | day files, clean-up, `source.json` |
| `App/Sources/Services/ThaliaDelivery.swift` | triggers, reading the store, App Group, Darwin notification |
| `App/Sources/SettingsView.swift` (`SettingsThaliaSection`) | the switch and the status line |

## How to test

- **Core (Linux or Mac)**: `swift test --package-path Packages/SerenaCore`. The suites "Thalia exchange",
  "Thalia exchange: facts" and "Thalia exchange: files" cover Auftrag §10: kinds, ids and dates, the
  day by time zone, reading back with `ExchangeReader`, the sync rules in a temporary folder, the
  fixtures (`Tests/SerenaCoreTests/Fixtures/exchange/`), nothing from Health, changed, deleted and
  synced records, switches, and Serena's nights (23:20–06:50 → 1400 / 410 / 7.5, 00:40 → 40, two parts
  4.0 + 3.2 → 7.2, naps). "Thalia exchange: extras" covers the five extra metrics and program days, and
  checks Serena's file for a whole week against `Fixtures/exchange-extras/` byte for byte. "Diary nights"
  checks the night rule itself (naps past noon, two blocks, open parts, two devices, the edit target).
- **Simulator** (a build that carries the App Group entitlement): run the app (not `-Demo`), record a
  night, wait a few seconds, then look at the files:
  `open "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/exchange"`.
- **Device**: Einstellungen → Thalia shows "Zuletzt geschrieben: …". Open Thalia on the same device;
  "Aus den Apps" shows e.g. "Schlafdauer 7,4 h · Einschlafzeit 23:20 · Aufwachzeit 06:50 · Schlafziel
  erreicht". If the line says "Gemeinsamer App-Ordner fehlt", the signed app lacks the App Group. The
  extras show up there once Thalia's table knows them.

## Decisions

- The night editor no longer takes Apple Health's times. A day that only Health knows starts from the plan,
  and "Deine Notizen → Bearbeiten" opens the morning check-in there (it writes no times).
- Nights imported from a CSV (possibly another app's export) are delivered like the diary nights
  (docs/PLAN-1.0.md §10).
- `appVersion` stays "1.0.0"; the format stays `v: 1`.
- The diary uses Thalia's night rule (`NightFlow.nights`).
- Serena sends the five extras and program days.

The report for Bini is in [THALIA-BERICHT.md](THALIA-BERICHT.md).
