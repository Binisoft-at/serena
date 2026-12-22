# Serena → Hera (sleep file, format v1)

Hera, Binisoft's recovery app, owns everything about recovery. Serena computes no recovery any more
(owner's decision, 22 Dec. 2026). It gives Hera its sleep values instead: on each iPhone and iPad, Serena
keeps a single JSON file in the shared App Group, which Hera reads on the same device. Neither app changes
the other's data. There is no network, no server and no permission prompt.

This is a separate way from the Binisoft exchange to Thalia ([THALIA.md](THALIA.md)). The values here come
partly from Apple Health, so they never go through the exchange, and Thalia never sees this file.

## What Serena delivers

The file has one entry per night Serena has analysed, for today and the 62 days before, plus the need for
the coming night. Every number is a whole number: durations are in minutes, scores run 0–100.

| Field | Meaning |
|---|---|
| `v` | Format version, now 1. New fields come without a bump; readers ignore unknown fields. `v` rises only on an incompatible change. |
| `source`, `app`, `appVersion` | `"serena"`, `"Serena"`, Serena's marketing version |
| `generatedAt` | When the file was written: ISO 8601 with the device's offset, no fractions |
| `timeZone` | IANA zone the days were counted in (`"Europe/Vienna"`) |
| `scoreVersion` | Version of Serena's sleep-score formula, now 1: duration 40, continuity 25, timing 25 (bedtime and wake-time consistency), depth 5, latency 5 ([SCORE.md](SCORE.md)). When it rises, every night in the file has been recomputed. |
| `nights[]` | Ascending by `day`, only nights Serena knows |
| `nights[].day` | Wake-up day, `"YYYY-MM-DD"` |
| `nights[].score` | Serena's sleep score 0–100 |
| `nights[].components` | `duration`, `continuity`, `timing`, `depth`, `latency`, each 0–100. A part is left out when Serena couldn't judge it (no stages, a diary-only night); the rest is then re-weighted. Never filled with 0. |
| `nights[].asleepMin` | Minutes asleep (no time awake, no naps) |
| `nights[].needMin` | The sleep need this night was judged against: base + training + making up sleep debt − naps |
| `nights[].baseNeedMin` | Base need: the sleep goal, adjusted to the person after enough free days (6–10 h) |
| `nights[].debtMin` | Sleep debt after this night, ≥ 0 (last 14 nights, newer ones count more). Left out when there is not enough data. |
| `nights[].bankMin` | The signed sleep bank ("Schlafkonto") after this night: negative = debt, positive = credit (at most +120), as Serena shows it. Left out without data. |
| `nights[].sleepStart`, `sleepEnd` | Falling asleep and the final wake-up (ISO 8601 with offset) |
| `nights[].source` | `"health"` (a night from Apple Health, e.g. Apple Watch or Sleep Cycle) or `"diary"` (only Serena's diary) |
| `tonight` | `day` (wake-up day of the coming night), `needMin`, `baseNeedMin`, `debtMin` (the debt the night starts with; left out without data) |

Example (the test fixture, wrapped here; the file itself is one line, compact, keys sorted, slashes not
escaped, no trailing newline):

```json
{"app":"Serena","appVersion":"1.0.0","generatedAt":"2026-12-22T07:05:00+01:00","nights":[
 {"asleepMin":435,"bankMin":-105,"baseNeedMin":480,"components":{"continuity":100,"duration":83,"timing":86},
  "day":"2026-12-21","debtMin":105,"needMin":489,"score":89,"sleepEnd":"2026-12-21T06:55:00+01:00",
  "sleepStart":"2026-12-20T23:40:00+01:00","source":"diary"},
 {"asleepMin":437,"bankMin":-148,"baseNeedMin":480,"components":{"continuity":78,"depth":95,"duration":82,
  "latency":100,"timing":74},"day":"2026-12-22","debtMin":148,"needMin":495,"score":81,
  "sleepEnd":"2026-12-22T06:49:00+01:00","sleepStart":"2026-12-21T23:12:00+01:00","source":"health"}],
 "scoreVersion":1,"source":"serena","timeZone":"Europe/Vienna",
 "tonight":{"baseNeedMin":480,"day":"2026-12-23","debtMin":148,"needMin":501},"v":1}
```

**Not in the file**: recovery in any form, the score's label (cut-offs 85 / 70 / 55 are in SCORE.md), the
debt level, naps, any vital (heart rate, HRV, breathing, oxygen, temperature), stage minutes, source app
names, and diary notes, tags or ratings. Hera reads Apple Health itself for its raw values.

**Days**

- A night counts for the day it ends. A sleep that ends between 18:00 the day before and 12:00 is that day's
  night. A sleep that ends between 12:00 and 18:00 is a nap: it is not a night and only lowers the next
  night's need.
- Exception, Apple Health only: a sleep that began between 18:00 and 06:00 and lasted at least 3 h still
  counts as that day's night when it ends after 12:00. The diary has no such exception (`NightFlow.nights`).
  This is a known difference; don't "fix" it on one side only.
- Several sleep blocks of one wake-up day make one night. Days are counted in the file's `timeZone`.
- No night means no entry. A gap means "unknown", never 0 minutes; Serena estimates nothing. A night still
  open (in bed, not up yet) appears after the wake-up. A night with only time in bed (no sleep from any
  source) has no score and no entry.
- The file is the whole state. What isn't in it, Serena no longer delivers. A night's values can change
  later (a late watch sync, a diary correction, a new base need, a new `scoreVersion`).

## Where

`<group.at.binisoft.shared>/Serena/hera/sleep.json`, one rolling file per device. Every write replaces it
atomically (temporary file, then rename). The folder is lower case like `exchange/` and deliberately not
inside `Serena/exchange/`, so Thalia never scans it. The group comes from the Info.plist key
`SharedAppGroup` (= `$(SHARED_APP_GROUP)`). Serena writes only into its own folder `Serena/`.

## When

- A pass runs on every recompute of Serena's analysis (`.serenaAnalysisChanged`: new Health data, diary
  saves, settings, the day change, the end of the own CloudKit import), on every settings change and when
  the app comes to the foreground. Each trigger waits for 2 s of quiet. The first pass runs 5 s after launch.
- The file is written only when its content changes. The comparison ignores `generatedAt`. If nothing
  changed, the file is still rewritten once a day as a heartbeat, so `generatedAt` shows at least the last
  day Serena ran.
- After a write or a removal, Serena posts the Darwin notification `at.binisoft.serena.hera.changed`. It
  only reaches a running app, so Hera also reads the file at launch and when it comes to the foreground.
- **Background**: HealthKit wakes Serena when new sleep arrives (observer queries with background delivery).
  Serena then reads Health, recomputes and writes the file. In the background the 5 s launch delay is skipped,
  and a background task keeps Serena alive until the pass is done. None of this is guaranteed: Health can't
  be read while the iPhone is locked, and Serena reads again when the app is next opened (after 15 min or
  more since the last read). Hera should show when its data is from ("Stand: heute, 07:05").
- All file work runs off the main thread. Errors go only to the app log (category `hera`; domain and code,
  no paths).

## Guards

- **Only on this device**: no CloudKit, no iCloud key-value store, no iCloud Drive. Before anything is
  written, the folder `Serena/hera/` is created and excluded from backup (`isExcludedFromBackup`). The flag
  goes on the folder, because the atomic write replaces the file itself each time. Serena reads the flag
  back; if it can't be confirmed, nothing is written and a file already there is removed. The file protection is
  `completeFileProtectionUntilFirstUserAuthentication`: Serena writes during background launches, and Hera
  may read in the background. Hera keeps everything it takes over on the device too (App Store guideline
  5.1.3(ii)).
- **Never on the Apple Watch**: `HeraDelivery` is `#if os(iOS)` and only in the iPhone/iPad target.
- **Only real data**: never from the demo (`-Demo`), the tour's practice page, previews, tests, an
  in-memory store or a demo analysis. `canWrite` is false there, and the status reads "In der Demo wird
  nichts geschrieben" or "Ohne festen Speicher wird nichts geschrieben".
- **Off always removes**: a launch whose store opened only in memory after an error may not write, but it
  still removes the file when "An Hera liefern" is off (`mayRemove`: real settings, not the demo, the tour,
  a preview or a test), so "Ausschalten löscht sie" holds on every launch.
- **No App Group** (an unsigned build, or a profile without the group): the status reads "Gemeinsamer
  App-Ordner fehlt", and no further pass runs.
- **Never an empty file by mistake**: a pass doesn't write while there is no analysis yet. Hera would read
  an empty `nights` as "Serena delivers nothing".
- Every iPhone and iPad writes its own file from its own Health data, so the values can differ between
  devices.
- For now Serena writes even when there is no `<group>/Hera/` folder, so also without Hera installed. Once
  Hera reliably creates that folder, Serena can write only when it exists (open question to Hera).

## The switch

Einstellungen → Hera → **An Hera liefern** (`SerenaSettings.heraDeliver`). It is on by default and synced
in the existing settings JSON through iCloud key-value storage (no CloudKit schema change; the switch is a
preference, not Health data). The section shows the status: "Zuletzt geschrieben: heute, 07:05", "Noch
nichts geschrieben", "Aus", or one of the guard texts. Footer:

> Serena legt deinen Schlafwert, deinen Schlafbedarf und dein Schlafkonto der letzten zwei Monate in einer
> Datei auf diesem Gerät ab. Hera kann diese Werte für deine Erholung verwenden. Die Datei verlässt dieses
> Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie.

Turning it off: the next pass deletes the file and the empty `hera/` folder, posts the notification and
forgets "Zuletzt geschrieben". After that nothing is written until it is on again. Hera then removes what
it took over from Serena. Turning it back on writes the file with the next pass.

Known risk: an older Serena build that doesn't know `heraDeliver` drops the key when it saves the synced
settings. Newer builds then read the default, which is on. Ship the field to all devices at the same time.

## Code

| Where | What |
|---|---|
| `Packages/SerenaCore/Sources/SerenaCore/HeraSleepFormat.swift` | The reference file Hera copies verbatim (Foundation only, `HeraSleep` prefix): constants, `HeraSleepFile`, encoder, tolerant `HeraSleepReader` with German reasons |
| `Packages/SerenaCore/Sources/SerenaCore/HeraFeed.swift` | Analysis → file: `HeraFeed.file(nights:tonight:today:now:clock:appVersion:)`, `scoreVersion` |
| `Packages/SerenaCore/Sources/SerenaCore/HeraWriter.swift` | Write when changed or once a day, and remove (folder included) |
| `App/Sources/Services/HeraDelivery.swift` | Triggers, background task, App Group, file protection, backup exclusion, Darwin notification, status |
| `App/Sources/Settings/SettingsHera.swift` (`SettingsHeraSection`) | The switch and the status line |
| `App/Sources/AppModel.swift` (`hera`) | Created next to Thalia (`isEnabled: !ephemeral && mode.allowsThalia`) and started right after the analysis, so a HealthKit background launch can write too |
| `Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/` | The byte-exact fixture and its README |

## How to test

- **Core (Linux or Mac)**: run `swift test --package-path Packages/SerenaCore`. The suite "Hera file"
  (`HeraTests.swift`) covers:
  - the fixture byte for byte, read back with `HeraSleepReader`;
  - the window of today and the 62 days before;
  - no vitals, stages or diary text, checked by exact key sets;
  - bank, debt and rounding;
  - parts that stay missing;
  - the writer (it writes on change and once a day, leaves no temporary files, and `remove` takes the
    folder with it);
  - the tolerant reader (unknown fields, a broken night, a newer version);
  - a full `DayAnalysis.run` turned into the file.
- **Development builds**: after each write, `HeraDelivery` reads the file back as Hera would and logs any
  difference (category `hera`).
- **Simulator** (a build with the App Group entitlement): run the app without `-Demo`, record a night or
  connect Health, wait a few seconds, then run
  `cat "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/hera/sleep.json" | python3 -m json.tool`.
  - Turn the switch off: the file and the `hera/` folder are gone.
  - Launch with `-Demo`: nothing is written.
- **Device**: Einstellungen → Hera shows "Zuletzt geschrieben: …". Check that the folder is excluded from
  backup, that the file protection holds, and that a write happens during a background launch. None of
  these three has been verified on a device yet.

## The contract in short

- **Serena promises**:
  - one file per device at `<group>/Serena/hera/sleep.json`, format v1 as above;
  - written atomically, only on change or once a day, followed by `at.binisoft.serena.hera.changed`;
  - device-only, excluded from backup, protected until the first unlock;
  - never on the watch, never from the demo, tour, previews or tests;
  - no raw Health values and no recovery;
  - switched off, the file is deleted and the notification is posted.
- **Hera promises**:
  - it keeps the values, and everything it computes from them, on the device only: never in CloudKit, the
    key-value store or iCloud Drive, preferably not in the backup;
  - it passes nothing on, not to Thalia either (nothing in `Hera/exchange/`);
  - it reads only `Serena/hera/sleep.json`, never `Serena/brief.json` or `Serena/exchange/`;
  - it reads tolerantly: unknown fields are ignored, and a broken night is skipped;
  - with `v` greater than 1, it shows "Serena ist neuer – bitte Hera aktualisieren".
- **Open questions to Hera**:
  - Does Hera create `<group>/Hera/` on its first launch (the write gate)?
  - Does Hera read while the device is locked (the stricter file protection)?
  - Does Hera need every field?
  - Does Hera assign recovery to the wake-up day?
  - Should Serena's settings be able to open Hera?
