# Serena's Sleep Score

How Serena turns one night into a score from 0 to 100, which night it reads when several sources
recorded it, how it suggests what to change, and how the watch computes the same score on its own.
Everything here is in SerenaCore (`SleepScore`, `NightMetrics`, `NightBuilder`, `Hypnogram`, `DayAnalysis`,
`ScoreCoach`, `ScoreBasis`, `WatchScore`) and is tested on Linux. The weights are published here and in the
app on purpose.

## 1. Formula

Five parts, each scored 0–100, then weighted:

| Part | Weight | What it measures |
|---|---|---|
| Duration (`duration`) | 40 | Sleep against tonight's need |
| Continuity (`continuity`) | 20 | Efficiency, wake after sleep onset, awakenings |
| Timing (`timing`) | 10 | Midpoint and wake-up against your usual ones; target bedtime |
| Depth (`depth`) | 25 | Deep and REM shares against healthy ranges |
| Latency (`latency`) | 5 | Minutes from lights-out to sleep |

`score = Σ wᵢ·sᵢ / Σ wᵢ` over the parts Serena could judge. A part that is unknown (no stages, no
bedtime, too few earlier nights) is left out and the others are re-weighted; it is never guessed.
Labels: excellent ≥ 85, good ≥ 70, fair ≥ 55, poor below.

Every past night is recomputed with the current formula, so a change of weights shifts old scores
a little too.

The formula has a version (`HeraFeed.scoreVersion`, delivered to Hera, which keeps a copy of this code
for nights not in its file). It rises with every change of weights, parts or curves.

- **Version 1**: the formula Serena 1.0 shipped with.
- **Version 2**: continuity counts only what was measured (section 3). One asleep block with nothing
  around it has no continuity at all: the part is left out and the others are re-weighted, like a
  missing depth or latency (before: an efficiency of 100 % by construction gave continuity 100). Time
  awake typed in as a total no longer counts as exactly one wake-up: continuity is then efficiency and
  time awake only, (0.40 · efficiency + 0.35 · wake after sleep onset) / 0.75. Nothing else changed.
- **Version 3** (current): stricter, chosen by the owner after comparing Serena with Bevel on the same
  nights, where Serena scored clearly higher. Bevel and Oura weigh time asleep and
  sleep depth heavily and timing little or not at all; under version 2 a short, shallow night at the usual
  time still scored well because timing carried a quarter of the score.
  - Weights duration 40 · continuity 20 · timing 10 · depth 25 · latency 5 (were 40 · 25 · 25 · 5 · 5).
  - Duration: each 10 % short of the need costs 20 points, `100 − 200 · (1 − asleep/need)` (was 150:
    7 of 8 h now 75, was 81; 6 of 8 h now 50, was 63).
  - Depth: deep 60 % · REM 40 % (was half and half); a share below its range scores
    `100 · (share / lower)²` (was `100 · share / lower`: 10 % deep against 13 % now 59, was 77).
  - Continuity, timing and latency curves, the labels and the re-weighting are unchanged. The heart-rate
    dip stays out of the score: recovery is Hera's.

## 2. The parts

**Duration (40).** 100 from the need up to 2 h beyond it; each 10 % short costs 20 points (7 of
8 h → 75, 6 of 8 h → 50); beyond +2 h, 10 points per hour down to 70. The need is the base need plus training
load and debt payback minus naps (`SleepNeed`). Restricted sleep degrades next-day function
dose-dependently (Van Dongen et al. 2003).

**Continuity (20).** 40 % efficiency (asleep ÷ in bed: 95 % → 100, 85 % → 80, 75 % → 45,
65 % → 0), 35 % wake after sleep onset (10 min → 100, 20 → 85, 50 → 40, 90 → 0), 25 % awakenings
of at least 2 minutes (≤ 1 → 100, 3 → 70, 5 → 40, 8 → 0). Anchors are the NSF sleep-quality
indicators (Ohayon et al. 2017); fragmented sleep leaves people sleepier at the same total
(Bonnet 1986; Stepanski 2002). Only the sub-parts that were measured count (section 3).

**Timing (10).** Up to three sub-parts, each 100 at "as usual":

- *mid*: the night's midpoint against your regular midpoint, Gaussian with σ = 60 min
  (30 min → 88, 1 h → 61, 2 h → 14);
- *wake*: the final wake-up against your regular wake-up, 15 minutes free, then the same curve
  (30 min → 97, 1 h → 75, 2 h → 22);
- *bed*: with a target bedtime, more than 15 minutes late costs on the same curve.

Mix: mid 40 % · wake 30 % · bed 30 %; without a target bedtime mid 55 % · wake 45 %; re-weighted
over what is known. "Regular" means the circular mean of the nights in the 14 days before (at least
3). **Going to bed earlier never costs points:** an earlier midpoint counts as on time when the
wake-up stayed within 15 minutes of the usual one. Irregular timing is linked to worse health at
equal duration (Phillips et al. 2017; Windred et al. 2024). Small since version 3: a night at your
usual time that was short or shallow is not a good night.

**Depth (25).** 60 % deep share, 40 % REM share of staged sleep, against age-adjusted ranges
(adults: deep 13–23 %, REM 20–25 %; Carskadon & Dement; Ohayon et al. 2004; Boulos et al. 2019).
Inside the range 100; below with the square of the share (three quarters of the lower bound → 56,
half → 25); above −2 per percentage point, at least 70. Deep sleep carries the body's recovery and REM
the mind's, which is why Bevel and Oura weigh them heavily. Wearable staging only moderately agrees
with polysomnography (Chinoy et al. 2021): one night's stages are an estimate, the trend is reliable.
Only with real stages; without them the other parts share its weight.

**Latency (5).** 5–20 min → 100; 0 min → 70 (falling asleep at once signals sleep pressure);
30 min → 80, 60 → 30, 90 → 0. Only when Serena knows when you went to bed.

## 3. "Nicht gemessen"

Some sources write one unbroken "asleep" block, and a diary night without awake minutes is the
same. Then 0 awakenings would mean "not recorded", not "slept through", and without a time in bed
around the block the efficiency would be 100 % by construction. Continuity counts only what the
night's data shows. `NightMetrics` carries three flags; each one, when true, implies the one above it:

| Flag | False when | Continuity |
|---|---|---|
| `efficiencyMeasured` | One asleep block with nothing around it: no in-bed window, no awake time, no stages, no second block. In bed is then the sleep itself (`inBedMinutes == asleepMinutes`). | Not judged: left out, the other parts re-weighted |
| `interruptionsMeasured` | One unbroken asleep block inside an in-bed window (an app that writes in bed + asleep, like Sleep Cycle; the diary's lights-out or getting up; the iPhone's bedtime) | Efficiency alone |
| `awakeningsMeasured` | Also when the time awake was typed in as a total (`NightLog.awakeMinutes`) | (0.40 · efficiency + 0.35 · wake after sleep onset) / 0.75, no awakenings part |

`interruptionsMeasured` is true only when the night has awake time, real stages, more than one
asleep stretch, or a gap between falling asleep and the final wake-up. A diary night's typed awake
minutes are placed as one gap in the middle of its longest asleep stretch, so total and wake after
sleep onset are right; how often you woke up stays unknown. `awakenings` then counts only the breaks
between the parts of the night (a lower bound). A night in parts without typed minutes counts its
breaks as wake-ups, as before.

What the app shows:

- **One block, nothing around it**: no continuity row in the score. The rating grid shows
  "Schlafeffizienz" and "Durchschlafen" as "Nicht gemessen" (`RatedFactor.isMeasured == false`); the
  explanation says the source (or the diary) has only the sleep block. Such nights are left out of
  your typical ranges for efficiency and time awake. Their efficiency is unknown everywhere else too:
  the "Schlafeffizienz" trend card and chart show no value for them (`TrendMetric.efficiency`), they
  can't set the "Beste Schlafeffizienz" record or feed insights (`DayOutcome.efficiency` nil), and the
  coach's average efficiency leaves them out (`ScoreCoach.averageEfficiency`).
- **One block in an in-bed window**: the score row reads "93 % Schlafeffizienz · Wachphasen nicht
  gemessen", the grid "Wachphasen nicht gemessen". Left out of your typical range for time awake.
- **Time awake typed in as a total**: the score row reads "94 % Schlafeffizienz · 30 min wach", the
  grid "30 min wach". No count anywhere (score, grid, night story); the explanation says the time
  awake was entered as a total. Thalia's `awake_min` is unchanged.

## 4. Which source a night comes from

Apple Health does not merge overlapping sleep from several sources, so Serena chooses.

- **Episodes.** Samples of all sources are chained into sleep episodes while gaps stay under
  90 minutes. An episode ending 18:00–12:00 belongs to the night of its wake-up day.
- **Primary source per episode.** Candidates are the sources that recorded at least 70 % of the
  asleep minutes of the source that recorded the most. Among them: your order in the settings,
  then the kind (Apple Watch, ring, band, app, Serena, iPhone), then real stages, then the most
  sleep. A watch that stopped after 3 of 8 hours no longer hides a full night another app recorded.
  Only the primary's samples are used, so nothing is counted twice; the episodes of a night are
  joined, and the gaps between them count as awake.
- **Source names.** Apple's devices are shown by type ("Apple Watch", "iPhone"), never by their
  device name. Other apps keep their own name. The device model in Health only decides between
  watch and iPhone for Apple's own bundles; an app on the iPhone stays an app.
- **One in-bed window.** In this order: the primary's own "in bed"; else that of an app, ring or
  band whose "in bed" overlaps the sleep; else your diary's lights-out and out-of-bed; else an Apple
  device's "in bed" (the iPhone's bedtime). A window counts only when it overlaps the sleep and
  starts at most 3 hours before the first minute asleep. Windows of different sources are never
  combined.
- **Only "in bed".** When a source wrote time in bed but no sleep, the night is reported as
  incomplete (`InBedOnlyNight`) and gets no score. A diary night for the same day is used instead.

Apple Health values stay on your own devices: they never go to iCloud and never into the Thalia exchange.
Between the iPhone and the watch they travel only over WatchConnectivity (section 6).

## 5. What raises the score (`ScoreCoach`)

- Looks at the last 7 scored nights, none older than 14 days.
- Points a part cost in a night: (100 − part score) × its weight. Averaged over the nights that had
  the part.
- A part becomes a lever with at least 3 nights and at least 3 points on average. At most 2
  levers, the biggest first. No advice with fewer than 3 scored nights.
- Each lever has one step with tonight's time: lights-out for the need (duration); lights-out near
  your usual time and wake-up as usual (timing); the start of the wind-down (latency); go to bed
  when tired and get up after about 20 minutes awake, or a dark, quiet, cool room and little to
  drink (continuity); a cool, dark room and no alcohol (depth). When duration and timing are both
  levers they share the earlier lights-out.
- The daytime text may name the points ("im Schnitt 6 Punkte pro Nacht"). The evening text is one
  action with a time, with no points and no sleep debt.
- Serena never shows a projected score. Every piece of advice comes with: "Wenn du noch nicht müde
  bist, darf es auch etwas später werden."

## 6. The same score on the watch (`ScoreBasis`, `WatchScore`)

The watch reads its own night from Apple Health (sleep only) right after waking, while the iPhone on the
nightstand is still locked, and scores it with the same Core code. It needs no history of its own: every input
of section 1 that depends on earlier nights is known the evening before, and the iPhone sends it ahead.

**What the iPhone sends.** Every brief the iPhone makes (`SerenaBrief.make`) carries a `ScoreBasis` for
tonight's night (its wake day), sent to the watch with the brief over WatchConnectivity:

| Field | What it is | Where it comes from |
|---|---|---|
| `needMinutes` | the night's need: base need + training load + debt payback − naps (`SleepNeed.totalMinutes`) | `DayAnalysis.run` step 5, the same function and inputs step 3 uses for that night the next morning |
| `regularMidpoint`, `regularWake` | your usual midpoint and final wake-up of the 14 days before (nil in the first nights) | `SleepScore.regularMidpoint`, `SleepScore.regularClockTime` over every analysed night |
| `wakeDay`, `madeAt` | the night it is for, and when it was made (a later one replaces an earlier one) | – |

The target bedtime and the age (for depth) come from the watch's own copy of the synced settings when it
scores, as `DayAnalysis` takes them. Continuity, depth and latency need only the night itself. The watch keeps
the bases of the newest 3 wake days (after 05:00 the iPhone's brief already carries the next night's while this
morning's is still needed).

**What the watch computes** (`WatchScore.lastNight`), the steps `DayAnalysis.run` takes for one day:

1. The night: the watch's Health night of the wake day, built with the same rules as on the iPhone (section 4,
   with the synced source order and ignored sources), with the diary's lights-out where it fits
   (`DayAnalysis.metrics(for:log:)`); else the diary night once it has ended.
2. `SleepScore.compute` with the basis: the same parts, weights and curves (section 1), so the same formula
   version.

The result has the same number, word, time asleep, times, parts (value texts and sentences included), basis
(Health or diary) and source as the iPhone's for that night, and is marked `device: .watch`. It has no night
story headline: the watch's line under the number is „Am meisten gekostet: …“ when the part that cost the most
scored under 70, else the iPhone's headline when there is one. It has no sleep debt either (the debt needs
14 nights; the „Schlafschuld“ row waits for the iPhone's value).

**Which basis.** The basis made for that night gives the exact number. Without it, the newest basis of up to
3 days before still gives one, approximately (the need and the usual times move a little from night to night):
that night is marked `isApproximate`, and its detail on the watch says the number is an estimate („auf der Uhr
geschätzt“). A basis made for a later night never scores an earlier one. With no basis at all (the iPhone app
not opened for days) the watch scores nothing itself: until the iPhone's value arrives the watch's home says
„Nacht gemessen“ – Serena needs the iPhone once for the number – when it has the night (`waitsForBasis`); the
complication shows „Schlafwert folgt“ and from 12:00 „Kein Schlafwert“.

**Which number shows** (`SerenaBrief.merged`). A night dated after today is ignored, and a newer wake day wins.
For the same night, in this order:

1. the iPhone's value from Apple Health – it sees every source and the full history, and it is the number on
   Nächte;
2. the watch's value from Apple Health;
3. the iPhone's diary value (or a value from an older build, which has no basis);
4. the watch's diary value.

So once the iPhone has read the same night it replaces the watch's value for good, even if the two differ by a
point. A diary-only value the iPhone made at the alarm stop (still locked) never replaces the watch's Health
value, and the watch never replaces its own Health value of a morning with a diary-only one.

**Waiting for Health.** When Apple Health is your usual source (a Health night on at least 3 of the 7 wake days
before, `NightMessagePlan.healthIsUsual`, sent with the brief as `healthIsUsual`), a diary-only value of this
morning shows as „Wird ausgewertet …“ until 12:00, so the number doesn't jump minutes later when the watch has
saved its night. From 12:00 the diary value shows.

**When it is exact.** The watch's number equals the iPhone's when both have the same night and settings, and the
basis was made after the day's training load and naps were complete (an evening recompute on the iPhone). Where
it can still differ, the iPhone's value takes over once it arrives:

- a basis from earlier in the day, or from up to 3 days before;
- a sleep source only the iPhone has, if Apple Health doesn't sync it to the watch (not verified);
- the watch reading before the system has saved the whole night;
- an „Ins Bett“ tap on the iPhone that hasn't reached the watch through iCloud yet (latency);
- a one-off alarm change for a past day that is dropped between evening and morning (`pruneOverrides`): it can
  change whether an earlier night counts as free of an alarm, and so the base need.

**The parity test.** `ScoreBasisTests.theWatchsScoreEqualsTheIPhones` runs 14 nights of the demo fixture
(`DemoSleep`: 45 nights of Health records and 28 diary nights ending on 2026-12-20). For each night W it makes the
basis from an iPhone run at 21:00 the evening before (the records before W plus W's naps and training load, the
diary before W), runs the iPhone again at 11:00 the next morning with everything up to W, and scores W on the
watch from only its last 2 days of records and 3 days of diary. The watch's night must equal the iPhone's in
every field but `device` and `headline` – score, parts with their texts, minutes, times, basis and source – and
the basis's need must equal the night's. The fixture covers naps, training load and the diary's lights-out.
`aDiaryOnlyNightScoresAlike` does the same for a diary-only night. Any change to `SleepScore`, `SleepNeed`,
`NightBuilder` or `DayAnalysis` must keep both green.

## 7. The score on Heute

Heute shows the morning's score in three cards; none of them computes anything new.

- **„Warum 82?“** (`SleepScore.parts`, `ScorePart`). Each part of the score becomes a row with whole points that
  add up to the score exactly, by largest-remainder rounding (Hamilton's method, ties to the earlier part):
  - `maxPoints`: the part's weight × 100, rounded so they add up to 100 – 40 · 20 · 10 · 25 · 5 with all five
    parts, 57 · 29 · 14 without depth and latency (section 1's re-weighting);
  - `points`: the part's score × its `maxPoints`, rounded so they add up to the score, never below 0 or above
    the part's `maxPoints`. A score of 82 never shows rows that add up to 81 or 83.

  The rating word of a row uses the night detail's grid (85 / 70 / 50). Only the part that cost the most points
  (`SleepScore.weakest`) is marked „Kostete am meisten“; none when every part is at 100.
- **The tip** („Für heute Nacht“, `HomeScore.tip`): the coach's top lever (section 5, the daytime wording);
  else, when the night's weakest part scored below 70, that part's advice; else none. Always with „Wenn du noch
  nicht müde bist, darf es auch etwas später werden.“ Never in the evening or at night (`HomeScoreStyle.hidden`
  from the evening start, at night and while a night is open – no score, word, points or debt then).
- **„Verlauf“** (`ScoreOverview`): the mean Schlafwert per day (the last 7 days), per ISO week (the last 30 days)
  or per month (the last 90 days), over the nights that have a score; the clock times as circular means. The
  comparison with the window before is the trends' sentence (`TrendChange`), from 3 scored nights on each side.
  Nothing is stored; it is computed from the analysed nights each time.

The hero shows a night at most 7 days old (`HomeScore.maximumAgeDays`, the watch's week), and only a night of
today as „Letzte Nacht“.

## 8. The score in the Bericht

The Buddy's Bericht (`TrendReports.make`, 7, 30 or 90 days) reads the score and changes nothing:

- the mean Schlafwert of the window against the same number of days before, from `ScoreOverview` (one chart
  and one sentence generator for Heute and the Bericht); under 3 scored nights in the window there is no
  report;
- the headline from ±3 points of difference (`TrendReports.headlineThreshold`);
- **levers**: the parts that cost points over the window's nights (`ScoreCoach.losses`: at least 3 nights and 3
  points on average, at most 2 parts), the influences confirmed in „Was deinen Schlaf beeinflusst“ that
  happened in the window, and at most one early hint – ranked by the points they cost per night (an influence:
  the mean score × its impact × how often it happened), at most 3. Links, never causes;
- in the evening and at night no points and no sleep bank (`BuddyCopy.isCalmForEvening`).

The Buddy's short questions and diary tags never enter the formula: a „Ja“ adds a tag, and tags only feed the
insights. The Schlafwert of a night doesn't change when it is answered.
