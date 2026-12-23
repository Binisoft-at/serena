# Serena's Sleep Score

How Serena turns one night into a score from 0 to 100, which night it reads when several sources
recorded it, and how it suggests what to change. Everything here is in SerenaCore
(`SleepScore`, `NightMetrics`, `NightBuilder`, `Hypnogram`, `DayAnalysis`, `ScoreCoach`) and is
tested on Linux. The weights are published here and in the app on purpose.

## 1. Formula

Five parts, each scored 0–100, then weighted:

| Part | Weight | What it measures |
|---|---|---|
| Duration (`duration`) | 40 | Sleep against tonight's need |
| Continuity (`continuity`) | 25 | Efficiency, wake after sleep onset, awakenings |
| Timing (`timing`) | 25 | Midpoint and wake-up against your usual ones; target bedtime |
| Depth (`depth`) | 5 | Deep and REM shares against healthy ranges |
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

## 2. The parts

**Duration (40).** 100 from the need up to 2 h beyond it; each 10 % short costs 15 points (6 of
8 h → 63); beyond +2 h, 10 points per hour down to 70. The need is the base need plus training
load and debt payback minus naps (`SleepNeed`). Restricted sleep degrades next-day function
dose-dependently (Van Dongen et al. 2003).

**Continuity (25).** 40 % efficiency (asleep ÷ in bed: 95 % → 100, 85 % → 80, 75 % → 45,
65 % → 0), 35 % wake after sleep onset (10 min → 100, 20 → 85, 50 → 40, 90 → 0), 25 % awakenings
of at least 2 minutes (≤ 1 → 100, 3 → 70, 5 → 40, 8 → 0). Anchors are the NSF sleep-quality
indicators (Ohayon et al. 2017); fragmented sleep leaves people sleepier at the same total
(Bonnet 1986; Stepanski 2002). Only the sub-parts that were measured count (section 3).

**Timing (25).** Up to three sub-parts, each 100 at "as usual":

- *mid*: the night's midpoint against your regular midpoint, Gaussian with σ = 60 min
  (30 min → 88, 1 h → 61, 2 h → 14);
- *wake*: the final wake-up against your regular wake-up, 15 minutes free, then the same curve
  (30 min → 97, 1 h → 75, 2 h → 22);
- *bed*: with a target bedtime, more than 15 minutes late costs on the same curve.

Mix: mid 40 % · wake 30 % · bed 30 %; without a target bedtime mid 55 % · wake 45 %; re-weighted
over what is known. "Regular" means the circular mean of the nights in the 14 days before (at least
3). **Going to bed earlier never costs points:** an earlier midpoint counts as on time when the
wake-up stayed within 15 minutes of the usual one. Irregular timing is linked to worse health at
equal duration (Phillips et al. 2017; Windred et al. 2024), and it is the part you control most.

**Depth (5).** Half deep share, half REM share of staged sleep, against age-adjusted ranges
(adults: deep 13–23 %, REM 20–25 %; Carskadon & Dement; Ohayon et al. 2004; Boulos et al. 2019).
Inside the range 100; below in proportion; above at least 70. Small on purpose: wearable staging
only moderately agrees with polysomnography (Chinoy et al. 2021). Only with real stages.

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

Apple Health values stay on the device: they never go to iCloud and never into the Thalia exchange.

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
