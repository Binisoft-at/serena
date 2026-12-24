# Serena 1.0 – plan

Serena is a calm sleep companion for iPhone and Apple Watch. It has one alarm clock for both devices
with a smart, gentle wake, a sleep diary that takes two taps, an evening routine one tap away, an honest
analysis of every night Apple Health knows about, and programs, routines and audio guides that another
AI can write as a CSV file. Recovery is not part of Serena: Binisoft's Hera owns it, and Serena hands Hera
its sleep values in a file on the device (§2, §11).

This file is the plan the first build follows (Binisoft HOW_WE_WORK: plan first, logic in Core with
Linux tests, the app as a thin layer on top).

## 1. Scope of 1.0

In – four tabs, **Heute · Nächte · Routine · Wecker**:

- **Heute** (home): one card for now, by the part of the day. In the morning and the daytime it is about last
  night's score: the score with the night story and "Details ansehen"; "Warum 82?" (each part with whole
  points that add up to the score); "Deine Nacht" (bedtime, time asleep, awakenings, time to fall asleep, deep
  and REM sleep, sleep debt as a neutral row, "Dein Gefühl", what you noted, one calm tip for tonight); and
  "Verlauf" – the score by day (7 days), by week (30 days) or by month (90 days), with "Bericht ansehen". From the
  evening start no score shows: it offers "Abendroutine öffnen"; after "Ins Bett" it shows "Gute Nacht" / "Ich
  bin wach". Except while a night is open, "Schlafnotiz hinzufügen" adds a note to last night. Then tonight's
  plan (read-only: need, wind-down, lights-out, the alarm row that opens the Wecker tab), tonight's habits
  (an evening routine with steps as its progress, a morning one with its steps to tick), today's program step.
  Nothing on Heute changes an alarm.
- **Nächte**: every night from Apple Health and from Serena's own diary, grouped by week and month, with
  filters (source, tag, score band). Each night has a detail (hypnogram, timing, efficiency, awakenings,
  stages, sleep vitals, tags, note, smart-wake result, snoring). Also: trends (duration, score, timing,
  regularity, bank, sleep vitals), today's energy curve ("Energie heute", from last night only), in the
  daytime "Was deinen Schlafwert hebt" (at most two levers), and the row "Bericht".
- **Routine**: the evening routine on top – a checklist where every step of your own routines is ticked on
  its own, and a routine counts as done exactly when all its steps are; programs (multi-week plans), audio
  guides (wind-down, body scan, breathing, sleep stories) with Apple voices or ElevenLabs, ambient sounds with a
  sleep timer, your own routines, Learn (short articles on the science), CSV import with the AI prompt.
- **Wecker** (a tab, not a sheet), the only place on the iPhone where alarms change: per-weekday schedule,
  one-off changes (a morning edited in a sheet that applies only with "Fertig"; "skip tomorrow" in one tap, and
  while its toast shows the same button brings that morning back; every one-off change with "Widerrufen"), smart
  window, minimum sleep, gentle ramp, snooze, where it rings
  (watch, iPhone, watch with iPhone backup, both).
- **The Buddy**: the approved icon artwork as a small tile on the Heute card and in empty states, with
  short calm hints from Core (`BuddyMessage`). The setting "Buddy-Hinweise" offers Ausführlich, Kompakt
  (default) and Leise; Leise hides the figure and its hints, and every function stays. The Buddy also keeps
  an eye on the trends: a **Bericht** for 7, 30 or 90 days (`TrendReports`, fixed templates: the mean score
  against the time before, what got better or weaker, the biggest levers and next steps, what it still wants to
  learn), a line on Heute on the report day ("Dein Wochenbericht ist da.") or for one trend of the day, and
  **short questions** (`BuddyQuestions`, at most one a calendar day and one a night, on by default, never a
  notification, iPhone and watch only): inside the morning check-in for the quick tags, on their own otherwise,
  in the evening routine for the coming night when the day had none of its own. A "Ja" adds the diary tag, so the
  insights learn what Apple Health can't see; the score never changes.
- **Apple Watch**: last night's score first, scored on the watch from its own Apple Health sleep; the next
  alarm as a read-only row (it changes only on the alarm screen); smart alarm (extended runtime session, motion
  and heart rate), "Ins Bett" / "Ich bin wach", morning check-in (quality, energy, tags, the Buddy's question
  as a highlighted tag), habits with routine steps, the Buddy's short question and "Deine Woche" on the report
  day (texts from the iPhone), complications (next alarm, last night's score). No Buddy figure on the watch.
- **Widgets** (iPhone): next alarm, last night, bedtime countdown.
- **Night sounds** (optional, iPhone in the bedroom): snoring, coughing, talking events with Apple's
  sound classifier; no audio kept unless "Keep short clips" is on.
- **Thalia**: sleep values, sleep habits, program days and the extras from Serena's own diary go to the
  Binisoft exchange ([THALIA.md](THALIA.md)).
- **Hera**: a device-only file with the sleep score, sleep need and sleep bank of the last two months
  ([HERA.md](HERA.md)).
- **Sync**: diary, habits, routines, programs and guides through the app's own CloudKit container;
  settings through iCloud key-value storage.

Out of 1.0 (later): recovery and readiness (Hera's job), the Mac app (`HAS_MAC=0`; the code stays
portable), writing Serena's nights to Apple Health, live AI generation inside the app (1.0 imports
AI-written CSV files; the Buddy's reports and questions are fixed templates), a conversational Buddy, deep
links, a URL scheme and App Shortcuts, social features. Planned for a later round (R4b, with the owner): see
the decision log of 24 Dec 2026.

## 2. Data and privacy rules

| Data | Where | Why |
|---|---|---|
| Diary nights (`Night`), habit ticks (`HabitLog`), routines, programs, guides, coach notes | SwiftData, `iCloud.at.binisoft.serena` (private DB) | the user's own entries, synced |
| Settings (`SerenaSettings` JSON, incl. `thaliaDeliver`, `heraDeliver`, `buddyPresence`, `buddyQuestions`, `mutedQuestions`, `reportWeekday`) | iCloud key-value store `serena.settings.v1` + local mirror | small, synced, no CloudKit field changes |
| Health nights, sleep vitals, scores, baselines, in-bed-only nights (`HealthDay`) | SwiftData `cloudKitDatabase: .none` (device-only) | App Store 5.1.3(ii): no Health data in iCloud |
| Night sound events and clips (`NightRecording`) | device-only | private audio |
| Buddy memory (closed hints, last gesture, last app opening, the day the report was opened, the day's trend notice kind) | UserDefaults, device-only | small, never synced |
| The Buddy's question log (`QuestionLog`: pinned question, answer or drop per wake day, 180 days; when a muted question was allowed again) | iPhone UserDefaults `serena.buddy.questions`, device-only (an iPad keeps none) | the answers are about the person; "Ja" is a diary tag, synced like any tag; the app's log never names a question or an answer |
| The Buddy's question and week for the watch (`SerenaBrief.buddy`) | WatchConnectivity only, cached on the watch | never in `brief.json` or iCloud |
| ElevenLabs key | Keychain, Binisoft shared group, synchronizable | never in the repo or the store |
| Thalia exchange files | App Group `group.at.binisoft.shared/Serena/exchange` | only Serena's own diary nights, habits and programs |
| Hera sleep file | App Group `group.at.binisoft.shared/Serena/hera/sleep.json`, excluded from backup | device-only; score, need, debt and bank per night; no vitals, no recovery |

Health data is read on each iPhone and watch and analysed there. The morning check-in and "Angaben
ergänzen" never copy Health times into the diary: a diary night holds what the user tapped or typed, so
what goes to Thalia is Serena's own record. The Hera file contains values derived from Health; it never
leaves the device and is never written on the watch or from the demo. Nothing here needs a change to
`Shared/Models.swift` or the CloudKit schema.

**The diary's night rule** (`NightFlow.nights`, shared with Thalia): everything of a night counts for its
wake-up day; a night ends between 18:00 the evening before and 12:00; several sleeps of one wake-up day are
parts of one night, and the gaps count as awake; a sleep that ends between 12:00 and 18:00 is a nap.
`SerenaStore.logs()` returns the aligned nights. Edits, check-ins and notes go into the record that holds
the night's times (`diaryRecord(wakeDay:)`). Apple Health nights keep one exception (a sleep that began
18:00–06:00 and lasted at least 3 h still counts when it ends after 12:00); [HERA.md](HERA.md) documents it.

## 3. Architecture

```
Packages/SerenaCore (pure Swift, Linux-tested)
  DayClock, NightLog, NightFlow, SerenaSettings, Habits          – the diary and its rules
  SleepData, NightBuilder, NightMetrics, NightVitalsBuilder       – Health samples → nights → metrics
  Baselines, SleepScore, NightRatings, SleepNeed, SleepDebt       – scoring
  ScoreCoach                                                      – what raises the score
  HomeScore, NightTopics, ScoreOverview                           – Heute's score cards and „Verlauf“
  Regularity, Chronotype, EnergyForecast, BedtimeAdvisor          – rhythm and today's energy
  SmartWake, ActivityCounts, AlarmPlanner, GentleWake, SoundEvents – waking and night sounds
  MorningAlarmDraft (AlarmEdits)                                   – one morning's alarm, edited as a draft
  RoutineChecklist, EveningChecklist                              – routine steps and the evening list
  DayFactors, Insights, Trends, NightStory                        – what helps, charts, the night's text
  BuddyMessage                                                    – the Buddy's phase, texts and actions
  TrendReports, TrendNotice, FactorAdvice                         – the Bericht and the day's trend line
  BuddyQuestions, QuestionLog, BuddyBrief                         – short questions, their log, the watch's part
  SerenaCSV, Programs, GuideScript, AIPrompts                     – import and AI prompts
  ThaliaFeed, ThaliaExchangeWriter, ExchangeFormat                – Binisoft exchange
  HeraSleepFormat, HeraFeed, HeraWriter                           – the sleep file for Hera
  BuiltInPrograms, BuiltInGuides, SerenaTour                      – content (Learn articles live in the app)
Shared/ (app + watch)        SwiftData models, persistence, store, settings store, theme, snapshot bridge
App/Sources/ (iPhone, iPad)  SwiftUI screens, the Buddy tile, HealthKit, AlarmKit, audio, night sounds,
                             Thalia and Hera delivery, notification routing
Watch/Sources/               watch app, smart alarm session, check-in, WatchConnectivity
Widgets/, WatchWidgets/      WidgetKit (iPhone) and complications (watch)
```

The analysis runs as one pipeline (`DayAnalysis` in Core): samples → `NightBuilder` → metrics →
score, debt, need → baselines → insights, plus tonight's outlook and today's energy curve. The app reads
Health in `HealthKitSource`, hands plain values to Core, and stores the result per wake day in `HealthDay`
(JSON payload). The app-level structure is in [APP_ARCHITECTURE.md](APP_ARCHITECTURE.md).

## 4. Scores (details in [SCORE.md](SCORE.md))

- **Sleep score (0–100)**, formula version 1:
  - duration against tonight's need (40);
  - continuity: efficiency, wake after sleep onset, awakenings (25);
  - timing: midpoint and wake-up against your usual ones, plus the target bedtime (25). Going to bed
    earlier never costs points;
  - deep + REM share (5);
  - latency (5).

  Parts Serena can't judge are left out and the rest re-weighted. When a source wrote one unbroken block,
  awakenings count as "Wachphasen nicht gemessen". Bands: excellent ≥ 85, good ≥ 70, fair ≥ 55, poor
  below. Every past night is recomputed with the current formula.
- **What raises the score** (`ScoreCoach`): from the last 7 scored nights (none older than 14 days), at
  most two levers with at least 3 points lost on average. In the daytime on Nächte with points and as Heute's
  tip „Für heute Nacht“; in the evening one calm action line on Heute (through the Buddy row), with no points
  and no debt figure. The Bericht ranks the same losses over its window
  ([SCORE.md](SCORE.md#8-the-score-in-the-bericht)).
- **Sleep need**: personal base (age norm, then learned from free days) + debt repayment + training load
  − naps. **Debt**: weighted 14 nights, recent nights count more; the signed **bank** ("Schlafkonto")
  allows a small credit.
- **Regularity**: Sleep Regularity Index and bedtime / wake spread; chronotype from mid-sleep on free days
  (MCTQ, MSFsc); social jetlag.
- **Energy curve** ("Energie heute"): the two-process model from last night and your rhythm, shown on
  Nächte for today only.
- **No recovery score.** Sleep vitals (HRV, Schlafpuls, Atemfrequenz, heart-rate dip, SpO₂) stay as sleep
  data. Wrist temperature is not read.

## 5. Alarms and smart wake

- The plan for each wake day comes from `SerenaSettings.plan(wakeDay:)` (`AlarmPlanner` for the rings).
- **Watch**: a scheduled `WKExtendedRuntimeSession` (background mode `alarm`, `start(at:)`) starts at the
  window's start and reads the accelerometer and the heart rate. `SmartWake` rings as soon as it notices
  movement (activity counts over the last minutes) or a rising pulse, once the minimum sleep is reached.
  At the window's end it always rings. Serena does not claim to see a sleep stage: the result says what the
  watch noticed ("Bewegung um 06:38 – 12 min vor 06:50 geweckt"). The alarm plays a gentle haptic ramp.
  The engine and its sources are documented in `Packages/SerenaCore/Sources/SerenaCore/SmartWake.swift`.
- **iPhone**: an AlarmKit alarm at the latest wake time rings even in silent mode. In "watch with
  iPhone backup" it is set a few minutes later and cancelled as soon as the watch alarm is stopped
  (WatchConnectivity, and the synced night as fallback).
- Stopping an alarm ends the open diary night ("Ich bin wach") with the origin `alarm`.
- **Wind-down reminder**: a local notification (thread `serena.winddown`) at the start of the evening
  routine; tapping it opens the evening routine.

## 6. The Nächte screens

- **Nächte** (tab): the sleep score dial and its rating word, time in bed and time asleep. A written
  story of the night ("A strong night" with the reasons: score against the typical range, sleep against
  need, the standout stage, awakenings, onset against usual, tags, training, debt and tonight's
  lights-out). Then today's energy, tonight's wind-down and lights-out, a stage preview, in the daytime
  what raises the score, and trend cards with the person's typical range (25th–75th percentile of recent
  nights) and a status (above / within / below normal, still calibrating).
- **Night detail**: eight rated factors (time asleep, heart-rate dip, REM, deep, efficiency,
  continuity, latency, timing) grouped as Excellent / Good / Fair / Poor or "Nicht gemessen", with
  value, typical value, explanation and advice. Then the hypnogram, stage rings, time to fall asleep,
  overnight heart rate, HRV, breathing and SpO₂ against the typical band, and diary, sounds and sources.
  A night with only time in bed gets no score and says so.
- **Insights**: "Was deinen Schlaf beeinflusst" – each behaviour (Health factors such as caffeine,
  alcohol, late training, daylight, plus every diary tag) with its impact on the sleep score in
  percent. An impact is confirmed only after a two-level false-discovery control, early hints are marked
  as such, and behaviours with too few nights are shown as locked with their with/without counts (5
  each). Weekday pattern, streaks and what the best nights have in common. Associations, never causes.
- **Trend detail**: 7, 30, 90 days or 1 year, typical band, rolling average, personal records.
- **Bericht** (sheet, from Nächte, Heute's „Verlauf“ and the Buddy line): 7, 30 or 90 days – the mean score
  against the same time before, Heute's chart, how it went, regularity, sleep bank and duration, what got
  better or weaker, at most three levers with next steps (a built-in habit can be added to the evening
  routine), what Serena still wants to learn with the morning's open question when it stands on its own (morning
  and daytime only). Every sentence is a template; in the evening without points or bank.

## 7. Import ([CSV_FORMAT.md](CSV_FORMAT.md), [AI_PROMPT.md](AI_PROMPT.md))

One CSV format with a `type` column: `night`, `habit`, `routine`, `routine_step`, `program`,
`program_day`, `program_task`, `guide`, `guide_line`, `coach_note`, `setting`, `alarm`. Rows are
matched by `key`, so importing the same file twice updates instead of duplicating. The import shows
a preview with counts and warnings before anything is saved. The AI prompt in the app asks another
AI for exactly this format from the user's goals. The categories `recovery` ("Erholung") for programs and
coach notes stay as import categories.

## 8. Design ([DESIGN.md](DESIGN.md))

The Unison Buddy design (handoff v1.0, 22 Dec 2026): warm light and deep indigo dark tokens, one
lavender-indigo accent, solid surfaces, gradients only inside the Buddy tile, the native system font with
tabular numerals, Dynamic Type, 44 pt targets, Reduce Motion respected, text contrast at least 4.5:1.
Liquid Glass only for the tab bar, toolbars, the bottom accessory and floating pills. The Buddy is the app
icon as a tile, at most one per screen, still by default and static at night. Explanations sit next to
each score and in Learn.

## 9. Tests

Core: every module has Linux tests (fixtures without personal data). Among them: the score formula and
coach, the Buddy's phases and texts (no debt or points in the evening, no banned phrases), the diary night
rule, the Thalia exchange (the v18 fixture byte for byte, and the extras) and the Hera file (byte-exact
fixture, window, no vitals or diary text). Kv1 added the watch's score parity, Heute's parts that add up to the
score, the periods of „Verlauf“ (and their empty text), the one-morning alarm draft (and the skip's undo), the
routine checklist rule (and its repair after a sync, an edit or an import, and the export's counts), the reports'
templates (calm in the evening) and the questions' pick, drops, pauses, log, mutes and the one-a-calendar-day
rule. The app is checked by CI builds and
screenshots (`[screenshots]`).

## 10. Open questions

- Should nights imported from a CSV (for example an export of another app) go to Thalia like the
  diary nights? 1.0: yes, they are the user's own record.
- Mac app: later, as diary, programs and trends without Health analysis.
- Hera: does it read while the device is locked? (The `<group>/Hera/` gate is settled: Serena writes only
  while that folder exists, see [HERA.md](HERA.md).)
- An older build that rewrites the synced settings drops `heraDeliver` and `buddyPresence`; they come
  back as on and Kompakt. The same holds for `buddyQuestions`, `mutedQuestions` and `reportWeekday` (back to
  on, nothing muted, Sunday). Ship the update to all devices together.

## 11. Decision log

**22 Dec 2026** (owner's decisions for the 1.0 redesign):

- **Recovery removed – Hera owns it.** No Erholung tab, no Erholungswert or readiness, no recovery fields
  in Core, the brief, widgets or the watch. Sleep vitals stay as sleep data. The energy curve moves to
  Nächte ("Energie heute", today's night only). Wrist temperature is no longer read. The import categories
  "recovery"/"Erholung" for programs and coach notes stay.
- **Score formula 1**: duration 40, continuity 25, timing 25 (with wake-time consistency), depth 5,
  latency 5; earlier to bed never costs points; "Wachphasen nicht gemessen" for one unbroken block; fair
  from 55. `ScoreCoach` shows "Was deinen Schlafwert hebt" in the daytime on Nächte and one evening line
  on Heute without points or debt.
- **Navigation**: four tabs Heute · Nächte · Routine · Wecker; the Wecker is a tab, not a sheet. Settings
  behind a gear on the leading side of each tab, "+" only on Heute. "Abendroutine öffnen" and
  "Schlafnotiz hinzufügen" (last night only) are reachable on Heute without the Buddy.
- **Design**: the Unison Buddy handoff tokens replace the night-sky look and the teal accent; native
  system font, no rounded numerals.
- **The Buddy** is the approved app icon artwork, shown only as a tile. It appears at most once per
  screen, never in sheets, the tab bar, alarm screens, the player, the watch or widgets. Presence setting
  "Buddy-Hinweise" (Ausführlich / Kompakt / Leise), synced. No idle loop: one small tilt in the daytime at
  most, one short scale after a confirmed save, never at night, static under Reduce Motion.
- **Sleep debt on Heute**: hidden in the evening; in the daytime a neutral row "Schlafschuld (14 Nächte)".
  "Schlafschuld" stays the noun for debt; "Schlafkonto" is only the signed bank.
- **Hera file**: Serena writes the sleep score, need, debt and bank of today and the 62 days before into
  a device-only file for Hera. Switch "An Hera liefern", on by default, synced; turning it off deletes
  the file.
- **Thalia**: extras from Serena's own diary (time to fall asleep, time awake, morning energy, sleep debt,
  bedtime spread) and program days; still nothing from Apple Health.
- **Diary**: Thalia's night rule (`NightFlow.nights`) for the diary; edits, check-ins and notes go into the
  record that holds the night's times.
- **Feedback**: the vendored toast stays as it is ("Gute Nacht" with its undo keeps its haptic); the
  success confirmation "Ansehen" lives on the Heute card.
- **No deep links**, URL scheme or App Shortcuts in 1.0. A notification router opens the evening routine
  when the wind-down reminder is tapped.

**24 Dec 2026** (Kv1, the owner's requests R0–R4a):

- **Schlafwert on the watch without the iPhone**: the watch reads its own sleep from Apple Health (sleep only)
  and scores it with the iPhone's `ScoreBasis`; one table (`BriefFace`) decides what the home and the
  complications show, so an old night is never „Letzte Nacht“ and nothing shows a number from the evening start.
  `brief.json` keeps only what the complications and widgets show.
- **Heute is about the score**: the hero, „Warum 82?“ (whole points that add up to the score), „Deine Nacht“
  with one tip, and „Verlauf“ – Tage = the last 7 days, Wochen = the last 30 days by week, Monate = the last 90
  days by month, named with their windows, from the first period with data; a tapped bar stays selected, and
  „In Nächte ansehen“ opens that day. The 24-hour dial is gone. Still no score, word, points or debt from the
  evening start.
- **Alarms change only in the Wecker tab** (on the watch: its alarm screen): no alarm control on Heute; the
  watch home's alarm switch became a read-only row; Einstellungen links to the Wecker tab instead of its own
  schedule and waking sections; a morning is edited as a draft with „Abbrechen“ and „Fertig“
  (`MorningAlarmDraft`); the one-tap skip stays, with „Widerrufen“ – while its toast shows, the button brings that
  morning back, so a double tap never skips two mornings.
- **Routine steps are ticked one by one.** A routine with steps counts as done exactly when all its steps are
  – one function (`SerenaStore.toggleChecklist`) on every surface; a step's tick is a `HabitLog` with the id
  `<routine ref>-step-<hash>` (no model change; the CSV export and Thalia skip step ticks). What no tap sees (two
  devices ticking at once, an edit of the steps, an import) is repaired: the iPhone alone reconciles the routine's
  own tick after each iCloud import, on foreground, on a new day and before each Thalia pass; an edit or an import
  does it on its own device; the watch never does. A morning routine's steps are ticked on Heute too. Nothing ticks
  „Abendroutine“ by itself. Durations and program tasks in the sheet are deferred.
- **The Buddy, part a (R4a)**: reports from templates (`TrendReports`, reusing Heute's `ScoreOverview`), the
  Buddy line on Heute, the report sheet, and short questions – at most one a calendar day (the Abendroutine's
  question waits for its morning when the day had one), on by default, pinned the day before, asked inside the
  check-in for the quick tags on the iPhone and the watch, on the iPhone and the watch only (never an iPad); never
  a notification or a wake-up sign. The watch's own store write of „Ja“ is the one writer (the iPhone doesn't
  apply it again); a watch mute is a setting and counts unless the question was allowed again since. The
  question log is device-only, and the app's log names no question or answer; the Buddy's part of the brief
  travels over WatchConnectivity only.
- **Deferred to R4b** (later, with the owner): on-device rephrasing of the Buddy's texts, the weekly report
  notification, personalising the coach from the answers (and changes to `ScoreCoach` and the evening order),
  and a new exercise tag. Also deferred: more editor sheets in the Wecker tab, and routine step durations.
