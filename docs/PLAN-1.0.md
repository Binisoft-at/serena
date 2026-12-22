# Serena 1.0 – plan

Serena is a sleep and recovery companion for iPhone and Apple Watch: one alarm clock for both
devices with a smart, gentle wake, a sleep diary that takes two taps, an honest analysis of every
night Apple Health knows about, a recovery score from the watch's overnight vitals, and programs,
routines and audio guides that another AI can write as a CSV file.

This file is the plan the first build follows (Binisoft HOW_WE_WORK: plan first, logic in Core with
Linux tests, the app as a thin layer on top).

## 1. Scope of 1.0

In:

- **Tonight** (home): next alarm, recommended bedtime and wind-down, "Going to bed" / "I'm up",
  last night at a glance, tonight's habits.
- **Sleep**: every night from Apple Health and from Serena's own diary, grouped by week and month,
  with filters (source, tag, score band); a night's detail (hypnogram, timing, efficiency,
  awakenings, stages, vitals, tags, note, smart-wake result, snoring); trends (duration, score,
  timing, regularity, debt, vitals).
- **Recovery**: a 0–100 readiness score from sleeping HRV, sleeping heart rate, sleep performance
  and sleep debt with respiratory rate, wrist temperature and SpO2 as penalties; contributors with
  their baselines; an energy curve for the day (two-process model); insights about what helps.
- **Library**: programs (multi-week plans), audio guides (wind-down, body scan, breathing,
  sleep stories) with Apple voices or ElevenLabs, ambient sounds with a sleep timer, routines,
  Learn (short articles on the science), CSV import with the AI prompt.
- **Alarms**: per-weekday schedule, one-off changes ("tomorrow at 6:10", "skip tomorrow"), smart
  window, minimum sleep, gentle ramp, snooze, where it rings (watch, iPhone, watch with iPhone
  backup, both).
- **Apple Watch**: next alarm and its switch, smart alarm (extended runtime session, motion and
  heart rate), "Going to bed" / "I'm up", morning check-in (quality, energy, tags), habits,
  complications (next alarm, last night's score).
- **Widgets** (iPhone): next alarm, last night, bedtime countdown.
- **Night sounds** (optional, iPhone in the bedroom): snoring, coughing, talking events with
  Apple's sound classifier; no audio kept unless "Keep short clips" is on.
- **Thalia**: sleep values and sleep habits for the Binisoft exchange (docs/THALIA.md).
- **Sync**: diary, habits, routines, programs and guides through the app's own CloudKit
  container; settings through iCloud key-value storage.

Out of 1.0 (later): the Mac app (`HAS_MAC=0`; the code stays portable), writing Serena's nights to
Apple Health, live AI generation inside the app (1.0 imports AI-written CSV files), sleep
coaching chat, social features.

## 2. Data and privacy rules

| Data | Where | Why |
|---|---|---|
| Diary nights (`Night`), habit ticks (`HabitLog`), routines, programs, guides, coach notes | SwiftData, `iCloud.at.binisoft.serena` (private DB) | the user's own entries, synced |
| Settings (`SerenaSettings` JSON) | iCloud key-value store `serena.settings.v1` + local mirror | small, synced, no CloudKit field changes |
| Health nights, vitals, scores, baselines (`HealthDay`) | SwiftData `cloudKitDatabase: .none` (device-only) | App Store 5.1.3(ii): no Health data in iCloud |
| Night sound events and clips (`NightRecording`) | device-only | private audio |
| ElevenLabs key | Keychain, Binisoft shared group, synchronizable | never in the repo or the store |
| Thalia exchange files | App Group `group.at.binisoft.shared/Serena/exchange` | only Serena's own diary nights and habits |

Health data is read on each iPhone and watch and analysed there. The morning check-in never copies
Health times into the diary: a diary night holds what the user tapped or typed, so what goes to
Thalia is Serena's own record.

## 3. Architecture

```
Packages/SerenaCore (pure Swift, Linux-tested)
  DayClock, NightLog, NightFlow, SerenaSettings, Habits          – the diary and its rules
  SleepData, NightBuilder, NightMetrics                           – Health samples → nights → metrics
  Baselines, SleepScore, SleepNeed, SleepDebt, Recovery           – scoring
  Regularity, Chronotype, EnergyForecast, BedtimeAdvisor          – rhythm
  SmartWake, ActivityCounts, AlarmPlanner, GentleWake, SoundEvents – waking and night sounds
  DayFactors, Insights, Trends                                    – what helps, charts
  SerenaCSV, Programs, GuideScript, AIPrompts                     – import and AI prompts
  ThaliaFeed, ThaliaExchangeWriter, ExchangeFormat                – Binisoft exchange
  LearnLibrary, SerenaTour                                        – content
Shared/ (app + watch)        SwiftData models, persistence, settings store, snapshot bridge
App/Sources/ (iPhone, iPad)  SwiftUI screens, HealthKit, AlarmKit, audio, night sounds, Thalia
Watch/Sources/               watch app, smart alarm session, check-in, WatchConnectivity
Widgets/, WatchWidgets/      WidgetKit (iPhone) and complications (watch)
```

The analysis runs as one pipeline (`DayAnalysis` in Core): samples → `NightBuilder` → metrics →
score, debt, need → baselines → recovery → insights. The app reads Health in `HealthService`,
hands plain values to Core, and stores the result per wake day in `HealthDay` (JSON payload).

## 4. Scores (details in docs/SCIENCE.md)

- **Sleep score (0–100)**: duration vs tonight's need (40), continuity – efficiency, wake after
  sleep onset, awakenings (25), timing against the person's regular midpoint (20), deep + REM share
  (10), latency (5). Missing parts are re-weighted. Bands: excellent ≥ 85, good ≥ 70, fair ≥ 50, poor.
- **Recovery (0–100)**: ln-HRV against a 30-day baseline (35), sleeping heart rate (20), last night's
  sleep score (25), sleep debt (10), breathing rate and wrist temperature deviations (5 each). A vital
  counts after 5 nights and gets full weight at 14; strong rises in breathing rate or temperature
  cap the score.
- **Sleep need**: personal base (age norm, then learned from free days) + debt repayment +
  training load − naps. **Debt**: weighted 14 nights, recent nights count more.
- **Regularity**: Sleep Regularity Index and bedtime / wake spread; chronotype from mid-sleep on
  free days (MCTQ, MSFsc); social jetlag.

## 5. Alarms and smart wake (details in docs/SMART_WAKE.md)

- The plan for each wake day comes from `SerenaSettings.plan(wakeDay:)`.
- **Watch**: a scheduled `WKExtendedRuntimeSession` (background mode `alarm`, `start(at:)`) starts at
  the window's start, reads the accelerometer and heart rate, and `SmartWake` decides when the user is in light
  sleep or awake (activity counts over the last minutes, heart-rate rise, minimum sleep reached).
  The alarm then plays a gentle haptic ramp; at the window's end it always rings.
- **iPhone**: an AlarmKit alarm at the latest wake time rings even in silent mode. In "watch with
  iPhone backup" it is set a few minutes later and cancelled as soon as the watch alarm is stopped
  (WatchConnectivity, and the synced night as fallback).
- Stopping an alarm ends the open diary night ("I'm up") with the origin `alarm`.

## 6. The Sleep screens

- **Sleep** (tab): a night-sky hero with the sleep score dial and its rating word, time in bed and
  time asleep, a written story of the night ("A strong night" with the reasons: score against the
  typical range, sleep against need, the standout stage, awakenings, onset against usual, tags,
  training, debt and tonight's lights-out), tonight's wind-down and lights-out, a stage timeline,
  and trend cards with the person's typical range (25th–75th percentile of recent nights) and a
  status (above / within / below normal, still calibrating).
- **Night detail**: eight rated factors (time asleep, heart-rate dip, REM, deep, efficiency,
  continuity, latency, timing) grouped as Excellent / Good / Fair / Poor with value, typical value,
  explanation and advice; the hypnogram; stage rings; time to fall asleep; overnight heart rate,
  HRV, breathing and SpO2 charts against the typical band; diary, sounds and sources.
- **Insights**: "What changes your sleep" – each behaviour (Health factors such as caffeine,
  alcohol, late training, daylight, plus every diary tag) with its impact on the sleep score in
  percent, confirmed only after a two-level false-discovery control; early hints marked as such;
  behaviours with too few nights shown as locked with their with/without counts (5 each). Weekday
  pattern, streaks and what the best nights have in common. Associations, never causes.
- **Trend detail**: 7 / 30 / 90 / 365 days, typical band, rolling average, personal records.

## 7. Import (docs/CSV_FORMAT.md, docs/AI_PROMPT.md)

One CSV format with a `type` column: `night`, `habit`, `routine`, `routine_step`, `program`,
`program_day`, `program_task`, `guide`, `guide_line`, `coach_note`, `setting`, `alarm`. Rows are
matched by `key`, so importing the same file twice updates instead of duplicating. The import shows
a preview with counts and warnings before anything is saved. The AI prompt in the app asks another
AI for exactly this format from the user's goals.

## 8. Design

Calm and quiet: a deep night palette in dark mode and a dawn palette in light mode, soft gradients,
one accent (moonlight teal), large rounded numbers, Liquid Glass for the tab bar, toolbars and
floating actions only. Every list can be grouped, filtered and searched; swipe actions for the
common things; the central "+" opens the create sheet. Explanations sit next to each score ("why
this number") and in Learn.

## 9. Tests

Core: every module has Linux tests (fixtures without personal data). The Thalia tests follow the
Auftrag §10. The app is checked by CI builds and screenshots (`[screenshots]`).

## 10. Open questions for Bini

- Should nights imported from a CSV (for example an export of another app) go to Thalia like the
  diary nights? 1.0: yes, they are the user's own record.
- Mac app: later, as diary, programs and trends without Health analysis.
