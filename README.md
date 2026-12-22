<p align="center"><img src="design/icon-1024.png" width="128" alt="Serena icon"></p>

# Serena – Your Sleep Buddy

App Store name **Serena - Your Sleep Buddy** · home-screen name **Serena** · bundle ID `at.binisoft.serena`
· iPhone + Apple Watch (iOS/watchOS 26) · German first (de_AT formats)

Serena is a calm sleep coach. It reads your sleep history from Apple Health, scores every night,
works out your sleep need and sleep debt, tells you when to wind down and when to put the lights
out, and wakes you gently in a light-sleep moment – on the Apple Watch, with the iPhone as backup.

## What's in it

- **Heute Nacht (Tonight)** – a 24-hour bedtime dial (drag the wake time, 5-minute steps),
  recommended wind-down and lights-out, "Ins Bett" / "Ich bin wach", tonight's habits, last night at
  a glance, today's program step.
- **Schlaf (Sleep)** – Schlafwert (sleep score: duration 40, continuity 25, timing 20, depth 10,
  latency 5) with a plain-language night story, hypnogram, ratings against your own usual range,
  vitals, trends, sleep need, and "Was deinen Schlaf beeinflusst" (what helps or hurts your sleep,
  from Health factors and your diary tags; unlocks once there is enough data).
- **Erholung (Recovery)** – a recovery score from HRV, sleeping heart rate, sleep, debt, breathing
  rate and wrist temperature against your personal baseline, plus today's energy curve.
- **Wecker (Alarms)** – Serena is the alarm clock: a smart alarm on the watch (extended runtime
  session + motion, gentle haptics, snooze), an AlarmKit alarm on the iPhone as backup that rings
  even in silent mode, a week plan, one-off changes and "skip tomorrow".
- **Nachtgeräusche (Night sounds)** – optional snoring/coughing/talking detection with the iPhone
  microphone (SoundAnalysis); clips only on request; everything stays on the device.
- **Bibliothek (Library)** – programs, spoken guides (Apple voice, or ElevenLabs with your own key),
  procedural background sounds with a sleep timer, routines, short articles on how it all works.
- **Import & export** – one CSV for nights, habits, routines, programs, guides, settings and notes,
  with a preview; prompts for any AI to write it. See [docs/IMPORT.md](docs/IMPORT.md).
- **Thalia** – nights recorded in Serena are delivered to Thalia through the Binisoft exchange
  folder (switch "An Thalia liefern"). See [docs/THALIA.md](docs/THALIA.md).
- **Watch and widgets** – watch app with alarm, check-in and habits; complications; Home and Lock
  Screen widgets (last night, next alarm, bedtime).
- **Tour, tips, demo** – interactive tour on a practice page (Einstellungen → Serena-Tour), TipKit
  hints, `-Demo` launch with sample nights.

## Privacy

- Apple Health values stay on the device: they live in a device-only SwiftData store
  (`cloudKitDatabase: .none`) and are never written to iCloud (App Store guideline 5.1.3(ii)).
- Your own entries (diary, habits, routines, programs, guides) sync through your private iCloud
  database `iCloud.at.binisoft.serena`. No server, no account, no analytics.
- Night-sound recordings and clips never leave the iPhone. The ElevenLabs key lives only in your
  iCloud Keychain.

## Repo layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec. `Serena.xcodeproj` is generated, never committed |
| `Config/` | `Base.xcconfig` (every identifier), `ci.env` (CI settings), Info.plist + entitlements per target |
| `Packages/SerenaCore` | All logic without Apple UI frameworks: night building, scores, recovery, need/debt, rhythm, insights, smart wake, alarm planning, sounds analysis, CSV, programs, guides, Thalia exchange. Swift Testing, runs on Linux |
| `Shared/` | SwiftData models, the store every change goes through, settings (iCloud key-value), persistence, theme, demo data, widget bridge, watch link |
| `App/Sources`, `App/Resources` | iPhone app |
| `Watch/` | Apple Watch app (embedded in the iPhone app) |
| `Widgets/`, `WatchWidgets/` | iPhone widgets, watch complications |
| `Vendor/BinisoftKit` | Binisoft kit, synced from the handbook. Serena's copy carries German texts – re-apply them after a sync |
| `scripts/ci`, `.github/workflows` | CI – synced from the handbook |
| `cloudkit/schema.ckdb` | CloudKit schema (imported by the CloudKit schema workflow) |
| `docs/` | [PLAN-1.0](docs/PLAN-1.0.md), [APP_ARCHITECTURE](docs/APP_ARCHITECTURE.md), [DESIGN](docs/DESIGN.md), [CSV_FORMAT](docs/CSV_FORMAT.md), [AI_PROMPT](docs/AI_PROMPT.md), [THALIA](docs/THALIA.md), [TOUR](docs/TOUR.md), [SETUP](docs/SETUP.md) |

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
  Results: `git fetch origin ci-output && git show origin/ci-output:ci/status.txt`.
- **TestFlight** (manual, `v*` tag, or `[testflight]` in the commit message): archive, check
  entitlements, upload; build number = run number. Results on the `ci-testflight` branch.
- **CloudKit schema** (manual): imports `cloudkit/schema.ckdb` into Development; then deploy to
  Production in the CloudKit Console.
- **App Store Connect status** (manual): processing state of the latest builds.

Setup (portal, App Store Connect, secrets, CloudKit): [docs/SETUP.md](docs/SETUP.md).
