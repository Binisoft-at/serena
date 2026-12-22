# Serena – design

How Serena looks, feels and is laid out. The app layer follows this file; the logic behind every
number lives in SerenaCore (docs/SCIENCE.md explains it).

Benchmark: the sleep module of the leading recovery apps (Bevel, WHOOP, Oura, Rise). Serena covers the
same ground – a quality ring, a written story of the night, contributor ratings, stages against your
typical range, overnight vitals, trends with a normal band, a sleep bank, a bedtime planner, behaviour
impact – and goes further where they stop: it measures time to fall asleep (the "Going to bed" tap or
the smart alarm), explains every number where it is shown, wakes you gently with a smart alarm on the
watch with an iPhone backup, hears snoring if you want, and turns AI-written programs into a plan.

## 1. Look and feel

**Mood: a calm night sky.** Deep blue-teal night, soft moonlight, a gentle wave motif (the app icon:
a crescent moon over calm waves). Quiet, unhurried, never clinical.

| Token | Night (dark) | Dawn (light) | Use |
|---|---|---|---|
| `bgTop` / `bgBottom` | `#0B1422` → `#111C2E` | `#EEF2F8` → `#F7F4EE` | screen background gradient |
| `card` | `#16233A` (85 %) | `#FFFFFF` | cards, tiles |
| `cardRaised` | `#1D2D47` | `#F1F4F9` | inner tiles, pressed |
| `ink` / `inkSoft` | `#EEF2F8` / `#9AA8BF` | `#14202F` / `#5B6880` | text |
| `moon` (accent) | `#8FD6C8` | `#2E9C8C` | accent, rings, buttons |
| `deep` | `#5B6CFF` | `#4656E0` | deep sleep |
| `core` | `#7F9CFF` | `#6A86F0` | core / light sleep |
| `rem` | `#B79CFF` | `#8E6FE8` | REM |
| `awake` | `#FF9F6B` | `#E8793F` | awake, warnings, debt |
| `good` | `#6FD39A` | `#2F9E62` | positive, normal range |
| `heart` | `#FF7AA2` | `#E0507E` | heart rate |
| `hrv` | `#5FD6C4` | `#1FA190` | HRV |
| `breath` | `#B58CFF` | `#8B5CF0` | respiratory rate |
| `oxygen` | `#5CC8FF` | `#1E9AD6` | SpO2 |

- The Sleep and Tonight headers show a **night sky**: a vertical gradient, a few twinkling stars, a
  soft moon glow and two layered wave silhouettes at the bottom (drawn in SwiftUI, no images). In Dawn
  the sky turns pale blue to warm sand with a low sun glow.
- **Type**: SF Pro Rounded for numbers (large, bold, `monospacedDigit()`), SF Pro for text. Values
  carry their unit smaller and lighter ("7h 57m", "58.1 bpm"). Captions sit above values with a small
  SF Symbol.
- **Cards**: 20 pt corner radius, `card` fill, no borders, 16 pt padding, 12 pt spacing. Liquid Glass
  only for the tab bar, toolbars, floating pills and the bottom accessory (`glassEffect` where the
  system gives it).
- **Rings**: thick (14 pt) round-capped arcs with an angular gradient of the metric's colour; a faint
  track; small rings on stage tiles show the night's share and a tick for the typical range.
- **Motion**: rings fill on appear (0.8 s ease-out), numbers count up, cards fade in staggered;
  everything off under Reduce Motion. Light haptics on taps that change data.
- **Ratings** (contributors): Excellent / Good / Fair / Poor with a short coloured bar under the word
  (`moon`, `good`, `awake` at 70 %, `awake`).
- **Status** under trend values: "Above normal" (`deep`), "Normal range" (`good`), "Below normal"
  (`awake`), "Later than normal" / "Earlier than normal", "Debt" (`awake`), "Surplus" (`good`).
- Both appearances follow the system unless Settings → Appearance says otherwise; the Night look is
  designed first.

## 2. Navigation

Tab bar (Liquid Glass, minimises on scroll): **Tonight · Sleep · Recovery · Library**, plus a search
tab. A **bottom accessory** shows the next alarm and the night button ("Going to bed" / "I'm up").
The **+** (top right on Tonight, and the create sheet everywhere) offers: Going to bed, Log a night,
Log a nap, Tick a habit, New routine, Import a file, Ask an AI for a program, Write a guide.
Settings open from the Tonight toolbar (gear). Alarms open from the alarm-clock button in every
top bar.

## 3. Screens

### Tonight (home)
1. **Night sky header** with the time to wind-down or bedtime ("Wind down in 1 h 12 min"), tonight's
   wake-up and the big night button.
2. **Last night** card: score ring, time asleep, headline of the night story, recovery chip; tap →
   night detail.
3. **Bedtime planner**: wind down · target bedtime tiles; a **24-hour dial** (midnight top, noon
   bottom) with the sleep arc from lights-out (bed symbol) to the wake-up (alarm symbol), the
   wind-down tick and the smart window as a lighter arc; "Wake up at 06:45 ›" (opens the alarm);
   "Tonight's sleep needed 8 h 1 m ›" (opens the need breakdown: base + training + debt payback −
   naps).
4. **Tonight's habits** (evening ones, tick off), **guide suggestion** (a wind-down guide or sound),
   a **program** card when one runs ("Day 4 of 14 · lights out 23:00").

### Sleep (history and today's night)
- Top: title "Sleep" with the night's date as a menu ("Today, 22 November ▾" → calendar); swipe left
  and right to move between nights.
- Header: night sky with the **score ring** ("88" and the label "Great"), below it **Time in bed** and
  **Time asleep** tiles with an up/down arrow against your typical range.
- **Night story** card: an emoji-free moon symbol, a headline ("A standout night", "Short night,
  broken sleep", "Great stages, short night", "One strong night, debt still remains") and three to
  five sentences comparing the night with the night before and your typical range, naming the
  standout stage, awakenings, lights-out time, the day's training and your tags. Written by Serena's
  own rules (SerenaCore `NightStory`), so it is always there, offline.
- **View insights ›** (behaviour impact).
- **Sleep timeline**: the day's sleep events (main sleep, naps) with time, score and duration; **+**
  logs a nap or a night by hand; "View timeline" opens the night detail.
- **Trends**: one card per metric – Sleep score, Time asleep, REM, Deep, Heart rate dip, Sleep bank,
  Bedtime, Wake time, Time to fall asleep, Efficiency, Regularity – with the value, its status, and a
  sparkline of the last 14 nights over a shaded band of your typical range (the current value as a dot
  at the end). Tap → trend detail.
- **History** (toolbar list button): all nights grouped by week or month, filter by source, tag,
  score band, weekday, search notes; swipe to edit or delete diary nights.

### Night detail (sheet)
Header "Main sleep · Sun 22 Nov, 22:54". Then, top to bottom:
1. **Sleep score** row with a small ring.
2. **Sleep period** 22:54 – 07:01, Time in bed, Time asleep.
3. **Contributor grid** (2 columns): Time asleep, Heart rate dip, REM, Deep, Efficiency, Continuity,
   Time to fall asleep, Timing – each "Excellent/Good/Fair/Poor" with its bar. Tap → a sheet with the
   value, the rule ("7–9 h for adults"), your typical range and one sentence on how to improve.
4. "Measured by Apple Watch · lights-out from your diary" (source line, never a person's name).
5. **Night story** (full).
6. **Sleep stages**: hypnogram (awake on top in `awake`, REM, core, deep levels; rounded steps;
   awake spikes as thin bars), start and end time, "Typical range" legend, duration; then four tiles
   Awake / REM / Core / Deep with h:mm:ss, the share in % and a small ring with the typical range.
7. **Sleep needed** row (→ need breakdown).
8. **Time to fall asleep**: value on a Fast · Normal · Late scale with a marker. Without a lights-out
   time: "Tap Going to bed tonight – Serena measures how long you take to fall asleep."
9. **Overnight vitals**: one chart with a segmented switch **HR · HRV · RR · SpO2 · Temp**; heart rate as
   dots with a smoothed line, HRV as an area line, RR as a line, SpO2 as dots with a 90 % guide, wrist
   temperature as the deviation from your baseline; the average in large type ("58.1 bpm average").
10. **Smart wake** result ("Woke you at 06:38 in light sleep, 12 min early") and **Night sounds**
    (snoring minutes, events, clips) when recorded.
11. **Your notes**: quality and energy (1–5), tags, note – editable here.
A floating glass **pill** at the bottom repeats the headline; tapping it scrolls to the story.

### Trend detail
Range picker 2W · 1M · 3M · 6M · 1Y; a chart with the typical band, average and the selected
night; "Your typical range 7 h 10 m – 8 h 05 m"; best and worst; "What it is", "Why it matters",
"How to improve" (short, from Learn).

### Insights (behaviour impact)
Title "What changes your sleep", subtitle "How your days and habits affect your sleep score".
- **Impact list**: each behaviour with its impact on the sleep score in % and a bar going left
  (negative, `awake`) or right (positive, `moon`) from the centre: "Mindful minutes +4 %", "Late
  workout −6 %", "Alcohol −11 %". Sorted by size.
- **Low confidence**: effects with few nights, greyed, "Keep logging to firm these up".
- **Locked**: tags and behaviours with fewer than 5 days with and 5 without in the last 90 days,
  showing the counts (✕ 6 · ✓ 3) – "Log at least 5 of each to unlock".
- Below: weekday pattern, your best nights have in common, streaks.

### Recovery
Score ring (0–100, "Ready to push" … "Rest and recover"), the guidance sentence, contributor rows
(HRV, sleeping heart rate, sleep, sleep debt, breathing rate, wrist temperature) each with today's
value against a baseline band; calibration ("3 more nights until your baseline is set"); the
**energy curve** for today (grogginess, peak, afternoon dip, second wind, wind-down window) with "now"
marked; vitals cards with sparklines.

### Library
Programs (built in and imported; progress, today's tasks), Guides (wind-down, breathing, body scan,
sleep stories; Apple or ElevenLabs voice), Sounds (rain, ocean, brown/pink noise, forest, fire; sleep
timer with fade-out), Routines, Learn (short articles), Import (CSV and AI prompts).

### Alarms
Per-weekday schedule (wake time, alarm on/off, bedtime target), one-off changes (tomorrow at …, skip
tomorrow), smart wake (window 10–30 min, minimum sleep), where it rings (Watch, iPhone, Watch with
iPhone backup, both), gentle ramp, snooze length, sound.

### Apple Watch
Home: next alarm with its switch, the night button, last night's score and time asleep; Check-in
(quality, energy, tags); Habits; Alarm (skip tomorrow, change time); the smart-alarm wake screen
(Stop, Snooze) with a slow haptic ramp. Complications: next alarm, last night's score.

## 4. Words

Plain, warm, short. Second person ("you slept"), no medical claims, no blame. Numbers with units the
way people say them: "7 h 57 min", "22:54", "58 bpm". The Thalia section in Settings is German (as
in every Binisoft app); everything else is English.
