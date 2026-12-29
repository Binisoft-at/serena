# Serena ↔ Hera (sleep file, wake-up file, morning file – format v1)

Hera, Binisoft's recovery app, owns everything about recovery. Serena computes no recovery any more
(owner's decision, 22 Dec. 2026). It gives Hera its sleep values instead: on each iPhone and iPad, Serena
keeps a JSON file in the shared App Group, `sleep.json`, which Hera reads on the same device. Serena writes it
only where Hera is set up. Neither app changes the other's data. There is no network, no server and no
permission prompt.

Since 23 Dec. 2026 (agreed with Hera) there are two more files:

- **`wake.json`** (Serena writes it, iPhone only): when Serena saw the person up this morning, what told her,
  and the next alarm. Hera sends the one morning message and plans it from this file. Only times of signs and
  the alarm plan, never an Apple Health value. See [Waking up (wake.json)](#waking-up-wakejson).
- **`morning.json`** (Hera writes it, Serena only reads it): whether Hera sends that morning message. When it
  doesn't, Serena sends her own message about the night ([NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)). See
  [Hera's morning.json](#heras-morningjson).

This is a separate way from the Binisoft exchange to Thalia ([THALIA.md](THALIA.md)). The values here come
partly from Apple Health, so they never go through the exchange, and Thalia never sees these files.

## What Serena delivers (sleep.json)

The file has one entry per night Serena has analysed, for today and the 62 days before, plus the need for
the coming night. Every number is a whole number: durations are in minutes, scores run 0–100.

| Field | Meaning |
|---|---|
| `v` | Format version, now 1. New fields come without a bump; readers ignore unknown fields. `v` rises only on an incompatible change. |
| `source`, `app`, `appVersion` | `"serena"`, `"Serena"`, Serena's marketing version |
| `generatedAt` | When the file was written: ISO 8601 with the device's offset, no fractions |
| `timeZone` | IANA zone the days were counted in (`"Europe/Vienna"`) |
| `scoreVersion` | Version of Serena's sleep-score formula, now 3. scoreVersion 2: Durchschlafen wird nur bewertet, wenn es gemessen wurde. scoreVersion 3: stricter weights duration 40 · continuity 20 · timing 10 · depth 25 · latency 5, a steeper duration curve and squared stage shortfalls (details in [SCORE.md](SCORE.md)). When it rises, every night in the file has been recomputed with the new formula. Hera's own copy of the score code (for nights not in the file) has to follow the same version. |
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
 {"asleepMin":435,"bankMin":-105,"baseNeedMin":480,"components":{"duration":78,"timing":86},
  "day":"2026-12-21","debtMin":105,"needMin":489,"score":80,"sleepEnd":"2026-12-21T06:55:00+01:00",
  "sleepStart":"2026-12-20T23:40:00+01:00","source":"diary"},
 {"asleepMin":437,"bankMin":-148,"baseNeedMin":480,"components":{"continuity":78,"depth":95,"duration":77,
  "latency":100,"timing":74},"day":"2026-12-22","debtMin":148,"needMin":495,"score":83,
  "sleepEnd":"2026-12-22T06:49:00+01:00","sleepStart":"2026-12-21T23:12:00+01:00","source":"health"}],
 "scoreVersion":3,"source":"serena","timeZone":"Europe/Vienna",
 "tonight":{"baseNeedMin":480,"day":"2026-12-23","debtMin":148,"needMin":501},"v":1}
```

The diary night has no `continuity`: it is one sleep block with nothing measured around it (since scoreVersion 2).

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

`<group.at.binisoft.shared>/Serena/hera/sleep.json`, one rolling file per device; on the iPhone `wake.json`
sits next to it in the same folder. Every write replaces a file atomically (temporary file, then rename). The
folder is lower case like `exchange/` and deliberately not inside `Serena/exchange/`, so Thalia never scans it.
The group comes from the Info.plist key `SharedAppGroup` (= `$(SHARED_APP_GROUP)`). Serena writes only into its
own folder `Serena/`.

**Only while Hera is set up here** (agreed with Hera): Serena writes the file only while the folder
`<group>/Hera/` exists. Hera creates it at its first start (from Hera 1.0.0 build 5). Serena checks that it
is there (`HeraSleep.isHeraSetUp(groupFolder:)`, constant `HeraSleep.heraFolderName = "Hera"`). It reads exactly
one file in it, `<group>/Hera/morning.json` (see [Hera's morning.json](#heras-morningjson)), and never creates,
writes or changes anything there.

**Deleting an app doesn't delete the App Group.** iOS removes the group's container only with the last app
of the group. So when Serena is deleted while another Binisoft app (Hera, Thalia, …) keeps the group,
`Serena/hera/sleep.json` stays as it was last written, and no notification comes. Hera can't tell a deleted
Serena from one that hasn't run for a while, so it should treat an old `generatedAt` as stale: show its age
("Stand: …") and not take the newest night for last night. The other way round, `<group>/Hera/` stays when
Hera is deleted while Serena keeps the group: Serena keeps writing its files on this device, and a
`morning.json` with `sends` true keeps Serena's own message away until it is older than three days (an open
question to Hera, see the end).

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
  Serena then reads Health, recomputes and writes the file. The alarm's stop intent and a watch message can
  launch Serena in the background too. In the background the 5 s launch delay is skipped, and a background task
  keeps Serena alive until the pass is done. None of this is guaranteed: Health can't be read while the iPhone
  is locked. Serena reads again when the iPhone is unlocked while she still runs and the last read failed or
  came before a wake-up sign, and when the app is next opened if the last read failed, a wake-up sign came
  after it, or it is 15 min or more old. Hera should show when its data is from ("Stand: heute, 07:05").
- All file work runs off the main thread. Errors go only to the app log (category `hera`; domain and code,
  no paths).
- `wake.json` goes through the same passes, plus one without the quiet time after every wake-up sign and clear
  (see [When wake.json is written](#when-wakejson-is-written)).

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
  devices. `wake.json` is the iPhone's only: an iPad removes one it finds.
- **Only with Hera set up**: no `<group>/Hera/` folder, no file (see "Where"). The status reads "Hera ist
  auf diesem Gerät noch nicht eingerichtet – Serena legt die Datei an, sobald Hera da ist.", and a file from
  earlier is removed (with the notification and "Zuletzt geschrieben"). All other guards apply as before.

## The switch

Einstellungen → Hera → **An Hera liefern** (`SerenaSettings.heraDeliver`). It is on by default and synced
in the existing settings JSON through iCloud key-value storage (no CloudKit schema change; the switch is a
preference, not Health data). The switch covers both of Serena's files. The section shows the status:
"Zuletzt geschrieben: heute, 07:05" (a change to either file), "Noch nichts geschrieben", "Aus", "Hera ist auf
diesem Gerät noch nicht eingerichtet – Serena legt die Datei an, sobald Hera da ist.", or one of the guard
texts. Footer on the iPad:

> Ist Hera auf diesem Gerät eingerichtet, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein
> Schlafkonto der letzten zwei Monate in einer Datei auf diesem Gerät ab. Hera kann diese Werte für deine
> Erholung verwenden. Die Datei verlässt dieses Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie.

Footer on the iPhone, which also writes `wake.json`:

> Ist Hera auf diesem Gerät eingerichtet, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein
> Schlafkonto der letzten zwei Monate sowie, wann du heute aufgewacht bist, woran Serena das bemerkt hat und
> wann dein nächster Wecker klingelt (keine Werte aus Apple Health), in Dateien auf diesem Gerät ab. Hera kann
> diese Werte für deine Erholung und ihre Morgen-Mitteilung verwenden. Die Dateien verlassen dieses Gerät nicht
> – kein iCloud, kein Backup. Ausschalten löscht sie.

Turning it off: the next pass deletes both files and the empty `hera/` folder, posts the notification once
and forgets "Zuletzt geschrieben". The switch doesn't change how Serena reads `morning.json` (see the open
questions at the end). After that nothing is written until it is on again. Hera then removes what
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

## Waking up (wake.json)

On the iPhone Serena keeps a second file for Hera: when she saw the person up this morning, what told her, and
the next alarm. Hera sends the one morning message and plans it from this file. Serena owns the alarm and the
wake-up sign, and sends no message of her own while Hera sends one (see [Hera's morning.json](#heras-morningjson)).

### The agreement of 2026-12-23 (verbatim)

```text
# Agreed with Hera (2026-12-23) – Hera sends the ONE morning message; Serena owns the alarm + wake signal

Serena writes <group>/Serena/hera/wake.json (iPhone only; same gate as sleep.json: heraDeliver on AND <group>/Hera exists, else remove;
same folder protection "until first unlock", same backup exclusion; atomic write; then post Darwin at.binisoft.serena.hera.changed):
  {"v":1,"source":"serena","day":"YYYY-MM-DD","awakeAt":"2026-12-23T06:49:00+01:00","by":"alarmWatch","writtenAt":"…","nextAlarm":"2026-12-24T06:45:00+01:00"}
- day = wake-up day. Dates ISO 8601 with offset, NO fractional seconds (ISO8601DateFormatter default). Max 16 KB.
- by: alarmWatch | alarmPhone | button | checkIn | opened | watchAnswer ("alarm*" = alarm stopped; others = Serena knew). Unknown by/fields ignored by Hera.
- First sign of a day stays. Snooze or a new "Ins Bett" in the same night removes awakeAt (field left out).
- "opened" only in the morning: from the wake window start or, without an alarm, from Serena's morning phase; and only if a night is open since the evening or a new night is in Health. Not 3 am, not naps.
- nextAlarm written on every change of the wake plan (also in the evening, without awakeAt); only when an alarm is set.
- No Apple Health value in wake.json.
Serena: AlarmKit alarms get a stopIntent (runs in Serena's process when stopped) -> write wake.json at once + read Health once.
Serena: HealthKit background delivery for sleep -> recompute in background, write sleep.json (no "few minutes later" timer).
Watch question: Serena's, fallback only: alarm stopped on the watch and ~15 min no sign of being up -> one quiet question. Otherwise never.
Serena never writes to Apple Health (toShare: []), won't add it.

Serena READS <group>/Hera/morning.json (never writes it):
  {"sends":true,"sentAt":"…","sentDay":"YYYY-MM-DD","source":"hera","v":1,"writtenAt":"…"}  (Hera struct MorningFile, Sources/HeraCore/Morning/MorningPlan.swift)
- sends true => Serena sends NO message about the night. Missing file, sends false, or writtenAt older than 3 days => Serena sends her own (sleep only).
- Empty sentDay with sends==true is NOT "nothing came" (person may have seen it in Hera) -> still no Serena message.
- sends is a setting state (on + notifications allowed + Health asked), decided at Serena's planning time.
Hera side: Binisoft-at/hera@2cf0e29 (SerenaWake.swift reader in Packages/HeraCore/Sources/HeraSleep/). Message at awakeAt+5 min (+20 when Health sleep ends >40 min before awakeAt).
Tell Hera Serena's commit when in.
```

Serena built it with five precisions, sent to Hera the same day (see "Settled with Hera" at the end): the
earliest sign within 5 min, the narrower clears, `nextAlarm` while snoozed, no `watchAnswer` for now plus the
synced diary close as a sign, and a request about the protection of `morning.json`. Not built: the watch
question (the owner prefers automatic recognition), so `watchAnswer` doesn't appear.

### The file

`<group.at.binisoft.shared>/Serena/hera/wake.json`. The test fixture, byte for byte (one line, compact, keys
sorted, slashes not escaped, no trailing newline):

```json
{"awakeAt":"2026-12-23T06:49:00+01:00","by":"alarmWatch","day":"2026-12-23","nextAlarm":"2026-12-24T06:45:00+01:00","source":"serena","v":1,"writtenAt":"2026-12-23T06:49:02+01:00"}
```

The watch alarm was stopped at 06:49 on 23 Dec., the file was written two seconds later, and the next alarm is
the regular one on 24 Dec. at 06:45.

| Field | Meaning |
|---|---|
| `v` | Format version, 1. Readers ignore unknown fields. |
| `source` | `"serena"` |
| `day` | The wake-up day the file speaks of, `"YYYY-MM-DD"`: the wake day of the diary night that is open now; else today until 18:00 and tomorrow from 18:00. In the evening the file names the coming morning, without `awakeAt`. |
| `awakeAt` | The morning's first sign of being up. Left out before any sign, after a clear, and while Serena's sign is about another day than `day`. |
| `by` | What the sign was: `alarmWatch` or `alarmPhone` (the alarm was stopped on the watch or the iPhone), `button` ("Ich bin wach"), `checkIn` (the morning check-in), `opened` (Serena opened in the morning), `watchAnswer` (reserved, not used). Only together with `awakeAt`. |
| `writtenAt` | When Serena wrote the file. |
| `nextAlarm` | The next alarm that hasn't rung yet: the latest wake time of the plan's next alarm, or the end of a running watch snooze if that is earlier. Once the morning's alarm was stopped (also a smart ring stopped before the wake time) it is the alarm after it. Left out without an alarm (off, skipped). |

- Missing values are left out, never `null`. Dates are ISO 8601 with the device's offset and no fractions
  (`+01:00` in winter, `+02:00` in summer, `DayClock.stamp`).
- At most 16 KB: a bigger file is neither written (`HeraWakeError.tooLarge`) nor read. The real one is under
  200 bytes.
- No Apple Health value is in the file: only times of signs Serena saw herself and the alarm plan. Apple Health
  alone never writes `awakeAt`; Hera reads Health itself.
- `by` can be missing next to `awakeAt` in one case: a newer Serena build on this iPhone stored a kind this build
  doesn't know.
- Reference code: `HeraWakeFormat.swift` (Foundation only, `HeraWake` prefix). It uses `HeraSleep.folder` and
  `HeraSleep.isDay` from `HeraSleepFormat.swift`, so Hera can copy it next to that file. `HeraWakeWriter.read(_:)`
  refuses a file over 16 KB, one that isn't a JSON object of this shape, a `v` below 1 or a `source` other than
  `"serena"`, and ignores unknown fields.

### The signs

All signs go through `WakeRules.accept` on the iPhone (`WakeService`); the watch and the iPad only report. A
sign carries its own time – the stop, the tap, the opening – never the time Serena heard of it.

| `by` | Where it comes from | When it counts | The diary night |
|---|---|---|---|
| `alarmWatch` | The watch alarm was stopped (`WatchEvent` `alarmStopped`: Stopp, double tap, the system alert, "Ich bin wach" while ringing or snoozed). Also a night that arrives through iCloud, closed with origin "alarm". | At any hour: the alarm defines the morning. Its wake day must be a real day within one day of the stop. | Ends at the stop, origin "alarm" |
| `alarmPhone` | An iPhone alarm was stopped: `SerenaAlarmStopIntent`, the stop intent of every AlarmKit ring (main, backup, fallback, snooze ring). AlarmKit's updates report it only for rings armed without the intent (an older build): a ring that just ends (unattended, dismissed otherwise) is no sign. | As `alarmWatch` | Ends at the stop, origin "alarm" |
| `button` | "Ich bin wach" on the iPhone or the watch (`WatchEvent` `wokeUp`, reason `button`), recorded only when it closed a night. Also a night closed on another device that arrives through iCloud. | From `explicitStart` until 12:00 | The tap ends it. At 03:00 it still ends the night, but writes no `awakeAt`. |
| `checkIn` | A saved morning check-in (iPhone, or the watch: `wokeUp`, reason `checkIn`) | From `explicitStart` until 12:00, and only for the night that just ended | Already ended |
| `opened` | Serena was opened and the person touched it (a tap or a scroll) with the window up (iPhone); the touch's time | From `morningStart` until 12:00, and only with an Apple Health night for the day, or a diary night that is open (18 h rule), started before `morningStart` and has been open for at least 3 h | Ends at the opening moment, with the toast "Guten Morgen – Nacht um 07:12 beendet" and "Widerrufen". On an alarm morning not before the ring time. |
| `watchAnswer` | Reserved for an answer to a watch question after the alarm; not built | (as `button`) | – |

Where the morning starts:

- `morningStart` (for `opened`): with an alarm that morning, the start of its smart window, else its wake time.
  Without one, the later of 05:00 and the planned wake time − 60 min. The plan has a wake time even with the
  alarm off, so a weekend plan of 08:00 means 07:00.
- `explicitStart` (for `button` and `checkIn`): the earliest of 05:00, the planned wake time − 60 min and
  `morningStart`. A tap at 04:30 before a 05:15 plan counts; a tap at 03:00 doesn't.
- The ring time, before which `opened` doesn't end the diary night: the alarm's wake time, or the end of a
  running snooze if that is later. An alarm stop after such an `opened` leaves `awakeAt` as it is, but is kept
  as `alarmStopAt`: the diary night ends at the stop.
- Apart from the alarm stops, every window ends at 12:00 of its wake day. A sleep that ends between 12:00 and
  18:00 is a nap, and no such sign counts then.

For every sign:

- It is dropped when it is more than 18 h old or more than 5 min in the future (another device's clock).
- Its wake day: an alarm stop names its morning; every other sign belongs to the night that ends at its time.
- Duplicates are harmless. The stop intent and AlarmKit's updates may both report one iPhone stop of a ring
  armed by an older build, a watch event can come by `sendMessage` and again by `transferUserInfo`, and the watch ends its own copy of the night before it
  sends. A sign with the same time changes nothing.

### The first sign, and when it moves

- Serena keeps one wake day at a time (`WakeState`: `day`, `awakeAt`, `by`, `clearedAt`, and `alarmStopAt` for an
  alarm stop after `opened`). A sign of a newer day starts a new one; a sign of an older day is dropped.
- The first sign of a day sets `awakeAt`.
- "First" means earliest. A sign that happened earlier replaces `awakeAt`, but only while now is less than 5 min
  after `awakeAt`, before any message about the morning can have gone out (Hera's comes at + 5 min). The usual
  case is the watch's stop that arrives by `transferUserInfo` after the iPhone saw Serena opened. After that
  `awakeAt` stays, also against an earlier sign that arrives later. So `awakeAt` only ever moves earlier, and
  only within those 5 min.

### What clears it

A clear removes `awakeAt` and `by`, keeps `day` and sets `clearedAt`. After it, only signs that happened later
count.

- **A watch snooze** (`WatchEvent` `alarmSnoozed`), at the snooze time. The iPhone has no snooze in 1.0.
- **"Ins Bett" again**, on the iPhone or the watch (`WatchEvent` `wentToBed`), only when the diary continues the
  night that just ended (`NightFlow.bedAction` is `.continueNight`): within 3 h of `awakeAt` and before 12:00.
  The rule looks at the diary as it was before the tap. A 10:30 nap, or "Ins Bett" in the evening, leaves
  `awakeAt` as it is.
- **The diary**: after every save and every iCloud import Serena compares the raw diary records with the state
  (`WakeRules.reconciled`, 0.5 s after the last change). An open night or part of the wake day that started at
  or after `awakeAt`, within 3 h and before 12:00, clears it at its start. That is the same rule as "Ins Bett",
  for a tap on another device that arrives through iCloud.
- **"Widerrufen"** on Serena's own close after `opened` (the person wasn't up yet), at the moment of the undo.
- **Ignored**: a clear whose own time is earlier than `awakeAt` (a snooze delivered by `transferUserInfo` after
  the later stop), a clear for an older wake day, and stale or future ones, as for signs. The alarm service
  ignores such a late snooze too (`AlarmServiceState.stoppedAt`): no iPhone ring is armed again for it.

The same comparison also closes nights the other way round. A diary night of the wake day that is still open
since before `awakeAt` and arrives later is ended at `awakeAt`, with origin "alarm" after an alarm stop and its
own origin otherwise. An example is the watch's "Ins Bett" coming through iCloud when the iPhone had no open
night at the stop. Without this, Heute would stay in "Gute Nacht" for up to 18 h. This holds whatever the sign
was, a check-in included, except `opened` before the ring time, which closes nothing until the alarm is stopped
(then at the stop, `alarmStopAt`, origin "alarm"). Nothing is compared once
`awakeAt` is more than 18 h old.

### Guards against false wake-ups

- **A 3 am phone check**: `opened` counts only from `morningStart`, `button` and `checkIn` only from
  `explicitStart`.
- **Unlocking straight into Serena** (left open after "Ins Bett"), Control Center, Notification Center, Face ID:
  `opened` needs a touch in Serena (a tap or a scroll) with the window up; time in front alone never counts,
  because the shortest Auto-Lock (30 s, also in Low Power Mode) or "Nie" would keep Serena in front on the
  nightstand. Leaving the front drops the opening.
- **A weekend without an alarm**: `opened` counts only from the plan's wake time − 60 min (05:00 at the
  earliest), and only with a night open for at least 3 h since before then, or with a Health night. The toast
  offers "Widerrufen", and "Ins Bett" within 3 h continues the night and clears `awakeAt`.
- **Naps**: nothing but an alarm stop counts from 12:00 on, and "Ins Bett" for a nap clears nothing.
- **An old open night**: the open night follows the diary's own rule (`NightFlow.openNight` on the raw records:
  started, not ended, less than 18 h ago), never the analysis' merged nights. A night left open days ago never
  makes `opened` count.
- **An alarm morning**: `opened` in the smart window counts as a sign, but the diary waits for the alarm's stop.
  If the person sleeps on, `awakeAt` keeps the opening once 5 min have passed.
- **No diary night**: alarm stops and the check-in still count; `opened` then needs a Health night.
- **Health-only users**: their signs are the alarm stops, the check-in and `opened` with a Health night.
- **Only the iPhone**: the watch only reports, and an iPad's "Ich bin wach" reaches the iPhone as a synced close.

### How the signs reach Serena

- **The iPhone alarm**: every ring carries `SerenaAlarmStopIntent` as its AlarmKit stop intent. AlarmKit runs it
  in Serena's process when the person stops the alarm, also when Serena isn't running. The intent:
  1. stops the alert first (`try? AlarmManager.shared.stop(id:)`), so a slow or failing launch never leaves it
     ringing;
  2. on the iPhone only, adds the sign (`alarmPhone`, the stop time, the ring's wake day) to the inbox file;
  3. hands it to the running wake-up detection (`WakeService.current`), if there is one.

  Then the open night ends at the stop (origin "alarm"), Night sounds stop, Health is read once, and `wake.json`
  and the night message follow. AlarmKit's updates no longer count for these rings: a ring that ends without
  the Stop button (unattended, dismissed otherwise) must not record a wake-up for someone who slept through it.
- **Alarms armed by an older build** have no stop intent. Serena arms them again once (`configVersion` 2), only
  in the foreground and only for rings more than 30 min ahead. Closer rings ring as they are; their stop is then
  seen only while Serena runs. Details in [APP_ARCHITECTURE.md](APP_ARCHITECTURE.md).
- **The watch** sends `WatchEvent`s through WatchConnectivity: `sendMessage` when the iPhone is reachable, else
  `transferUserInfo`, which waits for the next launch of any kind. Besides `alarmStopped` and `alarmSnoozed` there
  are two new kinds: `wokeUp` ("Ich bin wach" that ended a night while no alarm was active, reason `button`; a
  saved check-in, reason `checkIn`) and `wentToBed` (every "Ins Bett"). The iPhone decides with its own diary.
  The watch link now starts right after launch, so a background launch takes these events too. An older iPhone
  build can't decode the new kinds and drops them.
- **iCloud**: after each CloudKit import, a diary night of yesterday's wake day or later whose wake-up time
  changed, and that this iPhone didn't close itself, is a sign at its wake-up time when that lies in
  [`explicitStart`, 12:00) of its wake day: `alarmWatch` when the alarm closed it, else `button`. That covers lost
  watch events, older watch builds and an iPad's "Ich bin wach". Diary times are the person's own, never Apple
  Health values.
- **Serena opened**: the window becomes active, and the first touch in it (a window-level touch observer that
  takes part in no gesture) is the sign, at the touch's time. Without a Health night yet, the opening stays a
  candidate for up to 10 min and is asked again on every recompute while Serena stays in front.
- **The check-in**: after a confirmed save.

Every accepted sign triggers one Health read (`refreshForWake`), keeps a background launch alive for 25 s
(background task "Wake") and posts `.serenaWakeChanged`, which `wake.json` and the night message follow.

**Where the state lives**: `WakeState` sits in UserDefaults.standard (`serena.wake.state.v1`) on this iPhone
only: never the synced settings, key-value storage or CloudKit (`Shared/Models.swift` is unchanged). Each field
decodes on its own, so another build's state always reads. The stop intent's inbox is a small JSON file in
Serena's Application Support folder (`serena.wake-inbox.json`, not the App Group), written without file
protection, so it works before the first unlock. It holds kind, time and wake day of each stop, at most 32, drops
signs older than 18 h, and is emptied at the next start of the wake-up detection. Logs (category `wake`) name
kinds and days, never times.

### Before the first unlock

After a restart (an iOS update overnight) the iPhone alarm may ring before the iPhone was ever unlocked. The stop
intent then launches Serena while nothing protected can be read: the store, UserDefaults, key-value storage and
the App Group files.

- `SerenaApp.init` checks this with a sentinel file in Application Support, written with the protection "until
  the first unlock" (`ProtectedData.isAvailable()`): reading or creating it fails before the first unlock.
  `UIApplication.isProtectedDataAvailable` isn't used, because it is about complete protection and is false
  whenever the iPhone is locked, which is the usual case at an alarm stop.
- Such a launch opens no store (an empty in-memory one instead) and starts no service: no alarm sync, no Hera,
  Thalia, night message, Health or watch link. The stop intent only stops the alert and leaves the sign in the
  inbox.
- The alarm service also refuses to sync or save while protected data can't be read, or while its saved state
  exists but can't be decoded. A sync from an empty state would cancel the person's alarms as orphans and save
  the empty state over the real one.
- Once the iPhone is unlocked, Serena opens a fresh model on the real store, with or without a window: the
  locked model checks again at the first unlock (`protectedDataDidBecomeAvailable`), every activation and every
  later stop intent, and `SerenaApp`'s model holder swaps it outside any view. Its wake-up detection drains the
  inbox, ends the night at the stop time and writes `wake.json`. The 18 h limit counts from the stop's own time.
- One gap: a suspended process gets none of these until something runs it again (an activation, a stop intent);
  until then, or until iOS ends the process, nothing happens. Device test: UserDefaults read the real values in
  that same process after the unlock.

### When wake.json is written

- **The same gate as `sleep.json`**: "An Hera liefern" on and `<group>/Hera/` there, on an iPhone, with the real
  store; never from the demo, the tour, previews, tests or an in-memory store. Off, without Hera, or on an iPad,
  the same pass removes it.
- **The same folder** `Serena/hera/`: the same backup exclusion (confirmed before anything is written), the same
  protection `completeFileProtectionUntilFirstUserAuthentication`, written atomically.
- **The same pass**: `HeraDelivery` writes `sleep.json`, then `wake.json`, each on its own, so a problem with one
  never keeps the other back. When removing, `wake.json` goes first, so `hera/` goes once both are gone. Two
  writers in one folder could race, so it stays one pass. The Darwin notification
  `at.binisoft.serena.hera.changed` is posted once per pass when either file changed.
- **Triggers**: every accepted sign and every clear (`.serenaWakeChanged`), and the watch's snooze and stop,
  start a pass at once (in the foreground the first pass after launch still waits 5 s). Plan changes (wake time,
  skip, override) come through the settings, and every recompute and the foreground trigger a pass as for
  `sleep.json` (2 s of quiet). So `nextAlarm` is written in the evening too, without `awakeAt`.
- **Only on change**: the same bytes apart from `writtenAt` on the same local day mean no write. Otherwise, like
  `sleep.json`, it is rewritten once a day as a heartbeat. Like `sleep.json` it waits for the launch's first
  analysis.
- **Development builds** read it back as Hera would and log any difference (category `hera`).
- **Known**: the file is written only while Serena runs. After the alarm time without a new pass, it still shows
  that morning's `nextAlarm`: a `nextAlarm` earlier than now has rung.

## Hera's morning.json

Hera writes `<group.at.binisoft.shared>/Hera/morning.json` (its struct `MorningFile`,
`Sources/HeraCore/Morning/MorningPlan.swift`). Serena only reads it and never writes anything into
`<group>/Hera/`; it is the one file there Serena reads. It says whether Hera sends the morning message, and it
changes nothing about `wake.json`, which Serena writes either way. The test fixture:

```json
{"sends":true,"sentAt":"2026-12-23T06:54:00+01:00","sentDay":"2026-12-23","source":"hera","v":1,"writtenAt":"2026-12-22T21:10:00+01:00"}
```

`sends` is a setting state on Hera's side: its morning message is on, notifications are allowed and Health was
asked. While it is true and the file is fresh, Hera sends the one message about the night, and Serena sends none.

| `morning.json` | Serena's own message about the night |
|---|---|
| Missing, or this build has no App Group | Serena sends |
| `sends` is JSON `true` and `writtenAt` lies within 3 days of now (exactly 3 days still counts) | None: Hera sends. A pending one is withdrawn. |
| … with an empty or missing `sentDay` | None: the person may have seen the night in Hera already |
| `sends` `false`, missing, `null`, `1`, `"true"`, anything but a JSON Bool | Serena sends |
| `writtenAt` older than 3 days, more than 3 days ahead, missing or not a date | Serena sends |
| Empty, not JSON, not a JSON object, over 16 KB, or a `source` other than `"hera"` | Serena sends (as without a file) |
| There, but it can't be read now (data protection, permissions) | Serena waits: nothing new is scheduled, a pending request stays, the next pass reads again |
| Unknown fields, `v` above 1 | Ignored; read as usual |

- `sends` is strict: a lenient reading would hide a bug on Hera's side and silence Serena's message with it.
- The "more than 3 days ahead" case goes beyond the agreement: such a stamp says nothing about today and would
  otherwise silence Serena for good.
- Dates may come with an offset, "Z" or fractions. A field of the wrong type reads as missing; a missing `source`
  is fine.
- Serena reads at most 16 KB + 1 byte, off the main thread, on every pass of the night message while "Mitteilung
  zur Nacht" is on (`HeraMorningReader.read(groupFolder:now:)`), and decides at that moment. With the setting off
  the file isn't read.
- "Can't be read" happens before the first unlock, and while the iPhone is locked if Hera writes the file with
  complete protection. Hence the request to Hera to use "until the first unlock" (see "Settled with Hera").

## Code

| Where | What |
|---|---|
| `Packages/SerenaCore/Sources/SerenaCore/HeraSleepFormat.swift` | The reference file Hera copies verbatim (Foundation only, `HeraSleep` prefix): constants, folder helpers and the gate `HeraSleep.isHeraSetUp(groupFolder:)`, `HeraSleepFile`, encoder, `HeraSleepReader` (strict per night, see "Reading the file") with German reasons |
| `Packages/SerenaCore/Sources/SerenaCore/HeraFeed.swift` | Analysis → file: `HeraFeed.file(nights:tonight:today:now:clock:appVersion:)`, `scoreVersion` |
| `Packages/SerenaCore/Sources/SerenaCore/HeraWriter.swift` | Write when changed or once a day, and remove (folder included once it is empty) |
| `Packages/SerenaCore/Sources/SerenaCore/HeraWakeFormat.swift` | The wake.json reference file Hera can copy (Foundation only, `HeraWake` prefix): constants, `HeraWakeFile`, encoder, `HeraWakeWriter` (write on change or once a day, remove, read) |
| `Packages/SerenaCore/Sources/SerenaCore/WakeSignals.swift` | `WakeSignalKind` (the `by` values), `WakeSign`, `WakeState`, `WakeContext` and `WakeRules`: which sign counts, the earliest sign, the clears, the diary comparison, synced closes, the file's day, `nextAlarm`, `WakeRules.file` |
| `Packages/SerenaCore/Sources/SerenaCore/HeraMorningReader.swift` | `HeraMorningReader`: reads `<group>/Hera/morning.json` and decides who sends |
| `Packages/SerenaCore/Sources/SerenaCore/WatchEvent.swift` | The watch's `wokeUp` and `wentToBed` events, `WatchEvent.wakeSign` |
| `App/Sources/Services/HeraDelivery.swift` | Triggers, background task, App Group, the `<group>/Hera/` gate, file protection, backup exclusion, Darwin notification, status; both files in one pass (`write(_:wake:)`) |
| `App/Sources/Services/WakeService.swift` | The iPhone's wake-up detection (`WakeService`), the before-the-first-unlock check (`ProtectedData`) and the stop intent's inbox (`WakeInbox`) |
| `App/Sources/Alarms/SerenaAlarmStopIntent.swift` | The AlarmKit stop intent of every iPhone ring |
| `App/Sources/Services/AlarmService.swift` | The stop intent on every ring, the `configVersion` migration, the snooze end for `nextAlarm`, no sync before the first unlock |
| `App/Sources/Services/NightMessenger.swift` | Serena's own message, which reads `morning.json` ([NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)) |
| `App/Sources/Settings/SettingsHera.swift` (`SettingsHeraSection`) | The switch and the status line; the iPhone's footer names the wake-up |
| `App/Sources/AppModel.swift` (`hera`, `wake`) | Created next to Thalia (`isEnabled: !ephemeral && mode.allowsThalia`), the wake-up detection before Hera. Both start right after launch, also in a background launch (HealthKit, the stop intent, a watch message) |
| `Watch/Sources/WatchModel.swift`, `Watch/Sources/WatchCheckInView.swift` | The watch's `wokeUp` and `wentToBed` events |
| `Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/` | The byte-exact fixtures (`sleep.json`, `wake.json`, Hera's `morning.json`) and their README |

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

  For `wake.json` and `morning.json` (clock Europe/Vienna):
  - "Hera wake file" (`HeraWakeTests.swift`): the fixture byte for byte, built from a wake state and as a
    literal; the exact key set (no Health keys); nil keys left out, never `null`; `+01:00` and `+02:00` without
    fractions; the 16 KB limit; the writer (on change, the daily heartbeat, no temporary files); `remove` keeps
    `hera/` while `sleep.json` is there, in both orders; the reader's round trip and refusals.
  - "Wake signs", "Wake signs: clears and the diary", "Wake signs: the file's day and the next alarm" and "Wake
    signs: clock changes" (`WakeSignalTests.swift`): the first sign stays and an earlier one replaces it only
    within 5 min; a late watch stop replaces `opened`; an alarm stop at 04:30 without a diary night, the 18 h and
    5 min limits, a broken wake day; `button` at 03:00, 05:10, 04:10 with a 04:30 alarm and 04:30 with a 05:15
    plan; the check-in only for the night that just ended; `opened` before and in the window, a weekend plan of
    08:00, the 3 h rule, a Health night, 13:00, a night open longer than 18 h; no diary close before the ring
    time; the snooze, signs after it, a late snooze; "Ins Bett" at 07:05 and 09:40 clears, a 10:30 nap doesn't;
    the diary comparison (back in bed, a new night at 07:00, a nap, a late watch night closed); synced closes;
    the file's day at 18:00; `nextAlarm` from the plan, skipped, at the weekend, without an alarm and while
    snoozed; the days the clocks change (29 Mar. and 25 Oct. 2026).
  - "Hera morning file" (`HeraMorningTests.swift`): the fixture; missing or `false`; unreadable; exactly 3 days
    and one minute more; an empty `sentDay`; `sends` as `1` or `"true"`; dates with "Z" or fractions; unknown
    fields and `v` 2; not Hera's file; reading from a folder.
  - "Watch events" (`WatchEventTests.swift`): every kind round-trips, an unknown kind is dropped, and the wake
    signs the events carry.
- **Development builds**: after each write, `HeraDelivery` reads the files back as Hera would and logs any
  difference (category `hera`).
- **Simulator** (a build with the App Group entitlement): run the app without `-Demo`, record a night or
  connect Health, wait a few seconds, then run
  `cat "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/hera/sleep.json" | python3 -m json.tool`.
  - Without Hera on the simulator there is no file, and the status reads "Hera ist auf diesem Gerät noch
    nicht eingerichtet …". Run `mkdir "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Hera"`
    (or start Hera once), then bring Serena to the foreground. The file appears a few seconds later.
    Remove the `Hera` folder again and bring Serena to the foreground: the file is gone.
  - On an iPhone simulator `wake.json` sits next to it:
    `cat "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/hera/wake.json"`.
    In the evening it names tomorrow and the next alarm; "Ich bin wach" in the morning adds `awakeAt` and
    `"by":"button"`.
  - To try `morning.json`, write it by hand into the `Hera` folder, with today's time as `writtenAt`:
    `{"sends":true,"source":"hera","v":1,"writtenAt":"2026-12-23T07:00:00+01:00"}`. Serena then sends no message
    about the night, and its status reads "Hera schickt dir die Mitteilung zu deiner Nacht."
  - Turn the switch off: both files and the `hera/` folder are gone.
  - Launch with `-Demo`: nothing is written.
- **Device**: Einstellungen → Hera shows "Zuletzt geschrieben: …". Check that the folder is excluded from
  backup, that the file protection holds, and that a write happens during a background launch. None of
  these three has been verified on a device yet. The checks for `wake.json`, the stop intent and the launch
  before the first unlock are listed in [NIGHT-MESSAGE.md](NIGHT-MESSAGE.md#device-checks).

## The contract in short

- **Serena promises**:
  - one file per device at `<group>/Serena/hera/sleep.json`, format v1 as above, `scoreVersion` 3;
  - on the iPhone a second one, `<group>/Serena/hera/wake.json`, format v1 as above;
  - both written only while `<group>/Hera/` exists and "An Hera liefern" is on; otherwise earlier files are
    removed;
  - written atomically, in one pass, only on change or once a day, followed by `at.binisoft.serena.hera.changed`;
  - device-only, excluded from backup, protected until the first unlock;
  - never on the watch, never from the demo, tour, previews or tests; `wake.json` never on an iPad;
  - no raw Health values and no recovery; no Apple Health value at all in `wake.json`; Serena never writes to
    Apple Health (`toShare: []`);
  - `awakeAt` only from the morning's own signs as above: the earliest within 5 min, then it stays; cleared only as
    described in "What clears it";
  - switched off, both files are deleted and the notification is posted;
  - it reads `<group>/Hera/morning.json` and nothing else in `<group>/Hera/`, and never writes there. While that
    file says Hera sends, Serena sends no message about the night.
- **Hera promises**:
  - it creates `<group>/Hera/` at its first start (from 1.0.0 build 5) and leaves it there;
  - it treats an old `generatedAt` as stale: the file outlives a deleted Serena while another Binisoft app
    keeps the App Group;
  - when `scoreVersion` rises, it updates its copy of Serena's score code (used for nights that aren't in the
    file) to match;
  - it keeps the values, and everything it computes from them, on the device only: never in CloudKit, the
    key-value store or iCloud Drive, preferably not in the backup;
  - it passes nothing on, not to Thalia either (nothing in `Hera/exchange/`);
  - it reads only `Serena/hera/sleep.json` and `Serena/hera/wake.json`, never `Serena/brief.json` or
    `Serena/exchange/`;
  - it reads with `HeraSleepReader` as described in "Reading the file": unknown fields are ignored, a broken
    night is skipped, and a file without a `nights` list is refused;
  - with `v` greater than 1, it shows "Serena ist neuer – bitte Hera aktualisieren";
  - it ignores unknown fields and `by` values in `wake.json`;
  - it writes `<group>/Hera/morning.json` (`sends` as a JSON Bool) and, while it says so, sends the one morning
    message: at `awakeAt` + 5 min, or + 20 min when Apple Health's sleep ends more than 40 min before `awakeAt`.
- **Settled with Hera**:
  - Hera creates `<group>/Hera/` at its first start (Hera 1.0.0 build 5), so Serena writes only while that
    folder exists.
  - **The agreement of 2026-12-23** (verbatim under [Waking up (wake.json)](#waking-up-wakejson)): Hera sends the
    one morning message; Serena owns the alarm and the wake-up sign and writes `wake.json`; Serena reads
    `morning.json` and sends her own message about the night only when Hera doesn't. AlarmKit alarms get a stop
    intent; HealthKit's background delivery recomputes and writes `sleep.json` without a timer; Serena never
    writes to Apple Health. Hera's side: `Binisoft-at/hera@2cf0e29` (the `SerenaWake.swift` reader in
    `Packages/HeraCore/Sources/HeraSleep/`); Hera's code wasn't checked from Serena's side.
  - **Five precisions**, sent to Hera on 2026-12-23:
    1. "First sign" means the earliest: an earlier sign replaces `awakeAt` only within 5 min of it, then it
       stays.
    2. Only a watch snooze, or "Ins Bett" within 3 h of `awakeAt` and before 12:00, clears `awakeAt` (a nap
       later in the morning doesn't). A clear that arrives late and is older than `awakeAt` is ignored.
    3. While a watch snooze runs, `nextAlarm` is the snooze end.
    4. `watchAnswer` isn't used for now (the watch question isn't built). A closed diary night that arrives
       through iCloud (the watch's own close, an iPad's "Ich bin wach") counts as a sign: `alarmWatch` when the
       alarm closed it, else `button`.
    5. Please write `morning.json` with `completeFileProtectionUntilFirstUserAuthentication`, so Serena can read
       it in background launches while the iPhone is locked.
  - **To tell Hera with Serena's commit** (after the merge, as agreed): the commit, and what the build adds to
    the precisions:
    - "Widerrufen" on Serena's own close after `opened` clears `awakeAt` too (the person wasn't up yet); the
      diary comparison clears it for "Ins Bett" from another device, within the same 3 h;
    - `by` can be missing next to `awakeAt` (a kind from a newer Serena build);
    - a `nextAlarm` earlier than now has rung (no pass since the alarm time);
    - on an alarm morning `opened` counts from the smart window start; if the person sleeps on, `awakeAt` stays
      once 5 min have passed;
    - `wake.json` is rewritten once a day as a heartbeat, like `sleep.json`;
    - Serena's own message comes at + 5 min also without any Health night, and on the mornings of a person whose
      nights usually come from Apple Health it waits up to + 30 min for that night.
- **Answered by Hera** (2026-12-22/23):
  - Hera reads while the device is locked; the protection stays "until first unlock".
  - Hera uses every field of `sleep.json`; recovery is assigned to the wake-up day.
  - No "Hera öffnen" button in Serena 1.0 (a `hera://` scheme only if the owner wants one).
  - No Apple Health night at all: Hera's message comes at `awakeAt` + 5 min (+ 20 only when the Health sleep
    ends more than 40 min before `awakeAt`). `by` is optional for Hera; unknown `by` values and fields are ignored.
  - Hera rewrites `morning.json` whenever something changes and at least once on every day she runs, so the
    3-day limit covers a deleted Hera.
  - Darwin notifications reach only a running Hera; Hera plans her message from her own runtime (Health
    deliveries, her own app). No extra field is needed for now.
- **Decided in Serena**: "An Hera liefern" off does not change who sends. Hera reads Apple Health herself, so
  while `morning.json` says Hera sends, Serena stays silent; with Hera's message off, Serena sends her own.
- **Asked of Hera, no answer needed unless it doesn't fit**: write `morning.json` with
  `.completeFileProtectionUntilFirstUserAuthentication`, so Serena can read it while the iPhone is locked.
