<p align="center"><img src="design/icon-1024.png" width="128" alt="Serena app icon: a lavender crescent moon hugging a cloud, with a warm star, on an indigo tile"></p>

# Serena – Your Sleep Buddy

App Store name **Serena - Your Sleep Buddy** · home-screen name **Serena** · bundle ID `at.binisoft.serena`
· iPhone + Apple Watch (iOS/watchOS 26) · German first (de_AT formats)

Serena is a calm sleep companion. It helps you close the day quietly and understand your own sleep. It
reads your sleep history from Apple Health and your own sleep diary, scores every night, and works out
your sleep need and sleep debt. It tells you when to start the evening routine and when to put the
lights out. On the Apple Watch it wakes you gently inside a window before your alarm time, as soon as
the watch notices movement or a rising pulse, and at the alarm time at the latest. The iPhone is the
backup alarm.

The icon is Binisoft's approved Serena Buddy: a lavender crescent moon hugging a cloud, with a warm star,
on an indigo tile ([design/app-icon](design/app-icon/README.md)). Inside the app the Buddy appears only as
that tile, quietly, and you can turn it down.

## What's in it

Four tabs: **Heute · Nächte · Routine · Wecker**. Settings sit behind the gear on the leading side of each
tab; "+" (create) is on Heute only.

- **Heute (Today)** – in the morning and the daytime it is about last night's Schlafwert: the score with its
  night story and "Details ansehen", then "Warum 82?" (each part of the score with its points, which add up to
  the score), "Deine Nacht" (bedtime, time asleep, awakenings, time to fall asleep, deep and REM sleep, the
  sleep debt as a neutral row, "Dein Gefühl" with the check-in, and one calm tip "Für heute Nacht") and
  "Verlauf" (the Schlafwert by day, week or month over 7, 30 or 90 days, with "Bericht ansehen"). From the
  evening start it shows no score at all: it offers "Abendroutine öffnen"; after "Ins Bett" it shows "Gute
  Nacht". Except while a night is open, "Schlafnotiz hinzufügen" adds a note to last night. Neither action
  needs the Buddy. Below: tonight's plan (read-only; the alarm row leads to the Wecker tab), tonight's habits
  (a morning routine with steps shows its steps there, each ticked on its own) and today's program step.
- **Nächte (Nights)** – the Schlafwert (sleep score, version 3: duration 40, continuity 20, timing 10 including
  wake-time consistency, deep and REM sleep 25, latency 5; see [docs/SCORE.md](docs/SCORE.md)) with a plain-language night
  story. It also has the hypnogram, ratings against your own usual range, sleep vitals (HRV, Schlafpuls,
  Atemfrequenz, heart-rate dip, SpO₂) and trends. "Energie heute" shows today's energy curve, from last
  night only. In the daytime, "Was deinen Schlafwert hebt" names at most two levers. "Was deinen Schlaf
  beeinflusst" shows what helps or hurts your sleep, from Health factors and your diary tags; it unlocks
  once there is enough data. When a source wrote one unbroken block, Serena says "Wachphasen nicht gemessen"
  instead of pretending you slept through.
- **Routine** – the evening routine on top ("Abendroutine öffnen": tonight's times, your evening steps –
  a routine with steps is ticked step by step and is done once all its steps are –, a calm guide, sounds with a
  sleep timer). Below it: programs, spoken guides (Apple voice, or ElevenLabs with
  your own key), procedural background sounds, your own routines and short articles on how it all works.
- **Wecker (Alarms)** – Serena is the alarm clock: a smart alarm on the watch (extended runtime session
  with motion and heart rate, gentle haptics, snooze) and an AlarmKit alarm on the iPhone as backup that
  rings even in silent mode. It has a week plan, one-off changes and "skip tomorrow". The Wecker tab is the only
  place on the iPhone where alarms change: a morning is edited in a sheet that applies only with "Fertig", and
  every one-off change has "Widerrufen" in its toast. Right after a skip the button brings that morning back
  ("Morgen wieder wecken") instead of skipping the next one, so a double tap changes nothing. Heute and
  Einstellungen show the next alarm read-only. Tapping the wind-down reminder opens the evening routine.
- **The Buddy** – one small anchor per screen at most: the Buddy row on the Heute card and the empty states.
  It is never in sheets, the tab bar, alarm screens, the player, the watch or widgets. Einstellungen →
  "Buddy-Hinweise": Ausführlich, Kompakt (default) or Leise. Leise hides the figure and its hints, and
  every function stays. It has no idle animation, and at night it stays still. The Buddy also writes a
  **Bericht** for 7, 30 or 90 days (mean score against the time before, what went better or worse, the
  biggest levers and next steps – from fixed templates, links rather than causes) and says on the report day
  "Dein Wochenbericht ist da.". It asks **at most one short question a day** ("Kurze Fragen", on by default)
  – in the morning and the daytime on the iPhone and the watch (inside the check-in for its quick tags), or in
  the evening routine about the coming night when the day had none yet; never as a notification, never on an
  iPad – and a "Ja" adds the diary tag, so the insights learn what Apple Health can't see. "Nein" and "Weiß
  nicht" stay on the iPhone, and no answer appears in the app's log. The score never changes through an answer.
- **Nachtgeräusche (Night sounds)** – optional snoring/coughing/talking detection with the iPhone
  microphone (SoundAnalysis). Clips are kept only on request, and everything stays on the device.
- **Import & export** – one CSV for nights, habits, routines, programs, guides, settings and notes,
  with a preview. The app has prompts that ask any AI to write it. See [docs/IMPORT.md](docs/IMPORT.md).
- **Thalia** – the nights, habits and program days you record in Serena go to Binisoft's Thalia through the
  Binisoft exchange folder (switch "An Thalia liefern"). Besides sleep, bedtime, wake time and quality,
  Serena sends extras from its own diary: time to fall asleep, time awake, morning energy, sleep debt,
  bedtime spread and program days. Nothing from Apple Health goes there. See [docs/THALIA.md](docs/THALIA.md).
- **Hera** – Hera is Binisoft's recovery app, and recovery lives there, not in Serena. Serena puts the
  last two months of sleep score, sleep need and sleep bank into one file on this device, which Hera can
  read: no iCloud, no backup. It is controlled by the switch "An Hera liefern" (on by default), and turning
  it off deletes the file. See [docs/HERA.md](docs/HERA.md).
- **Watch and widgets** – a watch app with last night's Schlafwert first (scored on the watch from its own
  Apple Health sleep, so it is there without the iPhone), the alarm, check-in, habits with routine steps, the
  Buddy's short question and "Deine Woche" on the report day; complications; Home and Lock Screen widgets
  (last night, next alarm, bedtime).
- **Tour, tips, demo** – an interactive tour on a practice page (Einstellungen → Serena-Tour), TipKit
  hints, and a `-Demo` launch with sample nights.

## Privacy

- Apple Health values stay on your own devices: the iPhone and the Apple Watch, which reads only its own
  sleep; between them only over WatchConnectivity. On the iPhone they live in a device-only SwiftData store
  (`cloudKitDatabase: .none`); they are never written to iCloud (App Store guideline 5.1.3(ii)), and never
  into the Thalia exchange.
- Your own entries (diary, habits, routines, programs, guides) sync through your private iCloud
  database `iCloud.at.binisoft.serena`. No server, no account, no analytics.
- The Hera file is device-only: it lives in the shared App Group, is excluded from backup and is never
  written on the watch or from the demo.
- Night-sound recordings and clips never leave the iPhone. The ElevenLabs key lives only in your
  iCloud Keychain.

## Repo layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec. `Serena.xcodeproj` is generated, never committed |
| `Config/` | `Base.xcconfig` (every identifier), `ci.env` (CI settings), Info.plist + entitlements per target |
| `Packages/SerenaCore` | All logic without Apple UI frameworks: night building, the sleep score and its coach, Heute's score texts and "Verlauf", need/debt, rhythm and energy curve, insights, smart wake, alarm planning and the one-morning draft, the routine checklist, sounds analysis, Buddy messages, reports and short questions, CSV, programs, guides, the Thalia exchange and the Hera file. Swift Testing, runs on Linux |
| `Shared/` | SwiftData models, the store every change goes through, settings (iCloud key-value), persistence, theme, demo data, widget bridge, watch link |
| `App/Sources`, `App/Resources` | iPhone app |
| `Watch/` | Apple Watch app (embedded in the iPhone app) |
| `Widgets/`, `WatchWidgets/` | iPhone widgets, watch complications |
| `Vendor/BinisoftKit` | Binisoft kit, synced from the handbook; don't edit it in this repo. Serena's copy carries German texts, so re-apply them after a sync |
| `scripts/ci`, `.github/workflows` | CI – synced from the handbook |
| `cloudkit/schema.ckdb` | CloudKit schema (imported by the CloudKit schema workflow) |
| `design/` | The app icon and the Buddy artwork ([design/app-icon/README.md](design/app-icon/README.md)) |
| `docs/` | [PLAN-1.0](docs/PLAN-1.0.md), [APP_ARCHITECTURE](docs/APP_ARCHITECTURE.md), [DESIGN](docs/DESIGN.md), [SCORE](docs/SCORE.md), [IMPORT](docs/IMPORT.md), [CSV_FORMAT](docs/CSV_FORMAT.md), [AI_PROMPT](docs/AI_PROMPT.md), [THALIA](docs/THALIA.md), [HERA](docs/HERA.md), [TOUR](docs/TOUR.md), [SETUP](docs/SETUP.md) |

## Build and check

```bash
make check      # no Mac: Core tests (Docker swift:6.2-noble or a toolchain) + syntax of the app code
make test       # Core tests with a local Swift
make open       # Mac: generate the project and open Xcode
```

To run signed on your own devices, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`
and set `DEVELOPMENT_TEAM`.

## CI and TestFlight

- **CI** (every push to `main`, PRs): Core tests on Linux, then an unsigned iOS build with the watch
  app, complications and widgets. `[screenshots]` in the commit message adds simulator screenshots.
  Commits that touch only Markdown or `docs/` skip CI.
  Results: `git fetch origin ci-output && git show origin/ci-output:ci/status.txt`.
- **TestFlight** (manual, `v*` tag, or `[testflight]` in the commit message): archive, check
  entitlements, upload; build number = run number. Results on the `ci-testflight` branch.
- **CloudKit schema** (manual): imports `cloudkit/schema.ckdb` into Development; then deploy to
  Production in the CloudKit Console.
- **App Store Connect status** (manual): processing state of the latest builds.

Setup (portal, App Store Connect, secrets, CloudKit): [docs/SETUP.md](docs/SETUP.md).
