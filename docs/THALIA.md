# Serena → Thalia (Binisoft exchange, format v1)

Serena hands its sleep values and sleep habits to Thalia, Binisoft's planner (Thalia 1.17.0 or later),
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

`ref` of a value fact is the metric itself; `origin` is always `"app"`. Facts are sorted by `at`, then `id`.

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
  that is on, also those never met yet, as `{"id":"<ref>","title":"<title>","kind":"habit"}`, sorted by
  id. The four metrics need no ref. Default: 3 refs; at most the 9 built-in habits plus one per active
  routine.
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
  Serena's alarm, typed in (night editor, morning check-in), CSV import. Nothing from Apple Health –
  `HealthDay` (device-only) is never read for the exchange.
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
| `Packages/SerenaCore/Sources/SerenaCore/ThaliaFeed.swift` | facts and refs from plain diary values |
| `Packages/SerenaCore/Sources/SerenaCore/ThaliaExchangeWriter.swift` | day files, clean-up, `source.json` |
| `App/Sources/Services/ThaliaDelivery.swift` | triggers, reading the store, App Group, Darwin notification |
| `App/Sources/SettingsView.swift` (`SettingsThaliaSection`) | the switch and the status line |

## How to test

- **Core (Linux or Mac)**: `swift test --package-path Packages/SerenaCore`. The suites "Thalia exchange",
  "Thalia exchange: facts" and "Thalia exchange: files" cover Auftrag §10: kinds, ids and dates, the
  day by time zone, reading back with `ExchangeReader`, the sync rules in a temporary folder, the
  fixtures (`Tests/SerenaCoreTests/Fixtures/exchange/`), nothing from Health, changed, deleted and
  synced records, switches, and Serena's nights (23:20–06:50 → 1400 / 410 / 7.5, 00:40 → 40, two parts
  4.0 + 3.2 → 7.2, naps).
- **Simulator** (a build that carries the App Group entitlement): run the app (not `-Demo`), record a
  night, wait a few seconds, then look at the files:
  `open "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/exchange"`.
- **Device**: Einstellungen → Thalia shows "Zuletzt geschrieben: …". Open Thalia on the same device;
  "Aus den Apps" shows e.g. "Schlafdauer 7,4 h · Einschlafzeit 23:20 · Aufwachzeit 06:50 · Schlafziel
  erreicht". If the line says "Gemeinsamer App-Ordner fehlt", the signed app lacks the App Group.

## Open questions

- The night editor starts a day that only Apple Health knows from Health's times; saving it makes those
  times a diary night (synced, and delivered as `origin "app"`). Proposed: start such a day from the plan
  and let "Deine Notizen → Bearbeiten" open the morning check-in there (it writes no times).
- Nights imported from a CSV (possibly another app's export) are delivered like the diary nights
  (docs/PLAN-1.0.md §10).
