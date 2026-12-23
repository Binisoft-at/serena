# Serena → Hera (sleep file, format v1)

Hera, Binisoft's recovery app, owns everything about recovery. Serena computes no recovery any more
(owner's decision, 22 Dec. 2026). It gives Hera its sleep values instead: on each iPhone and iPad, Serena
keeps a single JSON file in the shared App Group, which Hera reads on the same device. Serena writes it only
where Hera is set up. Neither app changes the other's data. There is no network, no server and no
permission prompt.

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
| `scoreVersion` | Version of Serena's sleep-score formula, now 2. scoreVersion 2: Durchschlafen wird nur bewertet, wenn es gemessen wurde (details in [SCORE.md](SCORE.md)). When it rises, every night in the file has been recomputed with the new formula. Hera's own copy of the score code (for nights not in the file) has to follow the same version. |
| `nights[]` | Ascending by `day`, only nights Serena knows |
| `nights[].day` | Wake-up day, `"YYYY-MM-DD"` |
| `nights[].score` | Serena's sleep score 0–100 |
| `nights[].components` | `duration`, `continuity`, `timing`, `depth`, `latency`, each 0–100. A part is left out when Serena couldn't judge it (no stages, a diary-only night, Durchschlafen that wasn't measured); the rest is then re-weighted. Never filled with 0. |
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
 {"asleepMin":435,"bankMin":-105,"baseNeedMin":480,"components":{"duration":83,"timing":86},
  "day":"2026-12-21","debtMin":105,"needMin":489,"score":84,"sleepEnd":"2026-12-21T06:55:00+01:00",
  "sleepStart":"2026-12-20T23:40:00+01:00","source":"diary"},
 {"asleepMin":437,"bankMin":-148,"baseNeedMin":480,"components":{"continuity":78,"depth":95,"duration":82,
  "latency":100,"timing":74},"day":"2026-12-22","debtMin":148,"needMin":495,"score":81,
  "sleepEnd":"2026-12-22T06:49:00+01:00","sleepStart":"2026-12-21T23:12:00+01:00","source":"health"}],
 "scoreVersion":2,"source":"serena","timeZone":"Europe/Vienna",
 "tonight":{"baseNeedMin":480,"day":"2026-12-23","debtMin":148,"needMin":501},"v":1}
```

The diary night has no `continuity`: it is one sleep block with nothing measured around it (scoreVersion 2).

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

**Only while Hera is set up here** (agreed with Hera): Serena writes the file only while the folder
`<group>/Hera/` exists. Hera creates it at its first start (from Hera 1.0.0 build 5). Serena only checks
that it is there (`HeraSleep.isHeraSetUp(groupFolder:)`, constant `HeraSleep.heraFolderName = "Hera"`) and
never creates, reads or changes anything in it.

**Deleting an app doesn't delete the App Group.** iOS removes the group's container only with the last app
of the group. So when Serena is deleted while another Binisoft app (Hera, Thalia, …) keeps the group,
`Serena/hera/sleep.json` stays as it was last written, and no notification comes. Hera can't tell a deleted
Serena from one that hasn't run for a while, so it should treat an old `generatedAt` as stale: show its age
("Stand: …") and not take the newest night for last night. The other way round, `<group>/Hera/` stays when
Hera is deleted while Serena keeps the group, and Serena keeps writing its file on this device.

## When

- A pass runs on every recompute of Serena's analysis (`.serenaAnalysisChanged`: new Health data, diary
  saves, settings, the day change, the end of the own CloudKit import), on every settings change and when
  the app comes to the foreground. Each trigger waits for 2 s of quiet. The first pass runs 5 s after launch.
- Every pass with the switch on checks `<group>/Hera/` again. Without it, the pass writes nothing and
  removes a file from earlier (an older build wrote without this check), posting the notification. If that
  removal fails, the app log says so, the status still reads that Hera isn't set up, and the next pass tries
  again. Once Hera has started for the first time, the next pass writes the file, at the latest when Serena
  next comes to the foreground.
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
- **Only with Hera set up**: no `<group>/Hera/` folder, no file (see "Where"). The status reads "Hera ist
  auf diesem Gerät noch nicht eingerichtet – Serena legt die Datei an, sobald Hera da ist.", and a file from
  earlier is removed (with the notification and "Zuletzt geschrieben"). All other guards apply as before.

## The switch

Einstellungen → Hera → **An Hera liefern** (`SerenaSettings.heraDeliver`). It is on by default and synced
in the existing settings JSON through iCloud key-value storage (no CloudKit schema change; the switch is a
preference, not Health data). The section shows the status: "Zuletzt geschrieben: heute, 07:05", "Noch
nichts geschrieben", "Aus", "Hera ist auf diesem Gerät noch nicht eingerichtet – Serena legt die Datei an,
sobald Hera da ist.", or one of the guard texts. Footer:

> Ist Hera auf diesem Gerät eingerichtet, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein
> Schlafkonto der letzten zwei Monate in einer Datei auf diesem Gerät ab. Hera kann diese Werte für deine
> Erholung verwenden. Die Datei verlässt dieses Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie.

Turning it off: the next pass deletes the file and the empty `hera/` folder, posts the notification and
forgets "Zuletzt geschrieben". After that nothing is written until it is on again. Hera then removes what
it took over from Serena. Turning it back on writes the file with the next pass, as long as Hera is set up
on the device.

Known risk: an older Serena build that doesn't know `heraDeliver` drops the key when it saves the synced
settings. Newer builds then read the default, which is on. Ship the field to all devices at the same time.

## Reading the file

Hera reads with `HeraSleepReader.read(_:)` from its verbatim copy of `HeraSleepFormat.swift`. The enum
`HeraSleep` keeps its name, although it can clash with a module of the same name on Hera's side; Hera
handles that clash in its own copy, and Serena doesn't rename anything. The reader is strict where a wrong
value would mislead and tolerant everywhere else, one night at a time:

- **The file is refused** (`.failure` with a German reason) when it is empty, not JSON or not an object;
  when `source` is missing or not `"serena"`; when `v` is below 1 or above the version the reader knows
  ("Serena ist neuer – bitte Hera aktualisieren"); and when `nights` is missing ("Das Feld „nights“ fehlt.")
  or not a list ("Das Feld „nights“ hat einen falschen Typ."; `null` included). `v` and `source` are checked
  first, so a newer format is reported as such. An empty list is fine, and so is a missing `tonight`.
- **A night is skipped**, and the rest of the file stays, when its `day` is missing or not a calendar day;
  when `score`, `asleepMin`, `needMin` or `baseNeedMin` is missing or not a number; when `score` or any part
  of `components` is not a number or lies outside 0–100; or when `components` is not an object. Parts
  that are missing or `null` mean "not judged". Out-of-range values are never clamped.
- **Still tolerant**: unknown fields are ignored. A number may come as a decimal or as text ("81", "80,6") and
  is rounded first, so 99.6 counts as 100 and 100.6 as 101, which is out of range.
- **Each skip reason names the night** by its day when the day is readable, else by its position in the
  list (counted from 1): "Nacht 2026-12-21: Schlafwert 140 liegt nicht zwischen 0 und 100.", "Nacht
  2026-12-21: Teilwert „depth“ 140 liegt nicht zwischen 0 und 100.", "Nacht 2026-12-21: Teilwert „timing“
  ist keine Zahl.", "Nacht 3: Das Feld „day“ fehlt.", "Nacht 2: „2026-13-40“ ist kein Tag (erwartet
  JJJJ-MM-TT).". Only the first problem of a night is named.
- Decoding `HeraSleepFile` directly with `JSONDecoder` follows the same rules (it skips the same nights and
  refuses a file without a `nights` list). Only `read` checks `v` and `source` and collects the reasons.

These are reader rules, not a format change: Serena clamps every score and part to 0–100 before writing, so
its files always pass and `v` stays 1. The public API stays source-compatible. Nothing is renamed or
removed, and the only additions are `HeraSleep.heraFolderName`, `appFolder(groupFolder:)`,
`heraFolder(groupFolder:)` and `isHeraSetUp(groupFolder:)`.

## Code

| Where | What |
|---|---|
| `Packages/SerenaCore/Sources/SerenaCore/HeraSleepFormat.swift` | The reference file Hera copies verbatim (Foundation only, `HeraSleep` prefix): constants, folder helpers and the gate `HeraSleep.isHeraSetUp(groupFolder:)`, `HeraSleepFile`, encoder, `HeraSleepReader` (strict per night, see "Reading the file") with German reasons |
| `Packages/SerenaCore/Sources/SerenaCore/HeraFeed.swift` | Analysis → file: `HeraFeed.file(nights:tonight:today:now:clock:appVersion:)`, `scoreVersion` |
| `Packages/SerenaCore/Sources/SerenaCore/HeraWriter.swift` | Write when changed or once a day, and remove (folder included) |
| `App/Sources/Services/HeraDelivery.swift` | Triggers, background task, App Group, the `<group>/Hera/` gate, file protection, backup exclusion, Darwin notification, status |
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

  The suite "Hera reader" (`HeraReaderTests.swift`, inline JSON) covers the reader rules one case at a
  time: `nights` missing or of the wrong type, a missing `tonight`, a score or part outside 0–100 or not a
  number, `components` that isn't an object, reasons by day or by position, decoding the type directly. It
  also covers the gate with a temporary folder: no `Hera/` folder, a file called `Hera`, the earlier file
  removed, then written once `Hera/` exists.
- **Development builds**: after each write, `HeraDelivery` reads the file back as Hera would and logs any
  difference (category `hera`).
- **Simulator** (a build with the App Group entitlement): run the app without `-Demo`, record a night or
  connect Health, wait a few seconds, then run
  `cat "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/hera/sleep.json" | python3 -m json.tool`.
  - Without Hera on the simulator there is no file, and the status reads "Hera ist auf diesem Gerät noch
    nicht eingerichtet …". Run `mkdir "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Hera"`
    (or start Hera once), then bring Serena to the foreground. The file appears a few seconds later.
    Remove the `Hera` folder again and bring Serena to the foreground: the file is gone.
  - Turn the switch off: the file and the `hera/` folder are gone.
  - Launch with `-Demo`: nothing is written.
- **Device**: Einstellungen → Hera shows "Zuletzt geschrieben: …". Check that the folder is excluded from
  backup, that the file protection holds, and that a write happens during a background launch. None of
  these three has been verified on a device yet.

## The contract in short

- **Serena promises**:
  - one file per device at `<group>/Serena/hera/sleep.json`, format v1 as above, `scoreVersion` 2;
  - written only while `<group>/Hera/` exists; without it, an earlier file is removed;
  - written atomically, only on change or once a day, followed by `at.binisoft.serena.hera.changed`;
  - device-only, excluded from backup, protected until the first unlock;
  - never on the watch, never from the demo, tour, previews or tests;
  - no raw Health values and no recovery;
  - switched off, the file is deleted and the notification is posted.
- **Hera promises**:
  - it creates `<group>/Hera/` at its first start (from 1.0.0 build 5) and leaves it there;
  - it treats an old `generatedAt` as stale: the file outlives a deleted Serena while another Binisoft app
    keeps the App Group;
  - when `scoreVersion` rises, it updates its copy of Serena's score code (used for nights that aren't in the
    file) to match;
  - it keeps the values, and everything it computes from them, on the device only: never in CloudKit, the
    key-value store or iCloud Drive, preferably not in the backup;
  - it passes nothing on, not to Thalia either (nothing in `Hera/exchange/`);
  - it reads only `Serena/hera/sleep.json`, never `Serena/brief.json` or `Serena/exchange/`;
  - it reads with `HeraSleepReader` as described in "Reading the file": unknown fields are ignored, a broken
    night is skipped, and a file without a `nights` list is refused;
  - with `v` greater than 1, it shows "Serena ist neuer – bitte Hera aktualisieren".
- **Settled with Hera**: Hera creates `<group>/Hera/` at its first start (Hera 1.0.0 build 5), so Serena
  writes only while that folder exists.
- **Open questions to Hera**:
  - Does Hera read while the device is locked (the stricter file protection)?
  - Does Hera need every field?
  - Does Hera assign recovery to the wake-up day?
  - Should Serena's settings be able to open Hera?
