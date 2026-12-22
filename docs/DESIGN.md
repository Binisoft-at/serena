# Serena – design

How Serena looks, feels and is laid out. The app layer follows this file; the logic behind every
number lives in SerenaCore (docs/SCIENCE.md explains it). Serena speaks German first: the UI copy quoted
below is the German text the app shows, and §4 lists the words to use.

Benchmark: the sleep module of the leading recovery apps (Bevel, WHOOP, Oura, Rise). Serena covers the
same ground – a quality ring, a written story of the night, contributor ratings, stages against your
typical range, overnight vitals, trends with a normal band, a sleep bank, a bedtime planner, behaviour
impact – and goes further where they stop: it measures time to fall asleep (the "Ins Bett" tap or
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
  carry their unit smaller and lighter ("7 h 57 min", "58,1 S/min", "92 %"). Captions sit above values
  with a small SF Symbol.
- **Cards**: 20 pt corner radius, `card` fill, no borders, 16 pt padding, 12 pt spacing. Liquid Glass
  only for the tab bar, toolbars, floating pills and the bottom accessory (`glassEffect` where the
  system gives it).
- **Rings**: thick (14 pt) round-capped arcs with an angular gradient of the metric's colour; a faint
  track; small rings on stage tiles show the night's share and a tick for the typical range.
- **Motion**: rings fill on appear (0.8 s ease-out), numbers count up, cards fade in staggered;
  everything off under Reduce Motion. Light haptics on taps that change data.
- **Ratings** (contributors): "Ausgezeichnet" / "Gut" / "Mittel" / "Schwach" with a short coloured
  bar under the word (`moon`, `good`, `awake` at 70 %, `awake`).
- **Status** under trend values: "Über normal" (`deep`), "Im Normalbereich" (`good`), "Unter normal"
  (`awake`), "Später als üblich" / "Früher als üblich", "Schlafschuld" (`awake`), "Guthaben" (`good`),
  "Ausgeglichen", and "Lernt noch" while the typical range is calibrating.
- Both appearances follow the system unless Einstellungen → Darstellung says otherwise; the Night look
  is designed first.

## 2. Navigation

Tab bar (Liquid Glass, minimises on scroll): **Heute Nacht · Schlaf · Erholung · Bibliothek**
(Tonight · Sleep · Recovery · Library in this doc), plus a search tab. A **bottom accessory** shows
the next alarm ("Wecker 06:45", "Licht aus 23:00") and the night button ("Ins Bett" / "Ich bin wach").
The **+** (top right on Tonight, and the create sheet "Neu" everywhere) offers: "Ins Bett",
"Morgen-Check-in", "Nacht eintragen", "Nickerchen eintragen", "Gewohnheit abhaken", "Neue Routine",
"Wecker", "Datei importieren", "Programm mit einer KI erstellen", "Anleitung schreiben".
Settings ("Einstellungen") open from the Tonight toolbar (gear). Alarms ("Wecker") open from the
alarm-clock button in every top bar.

## 3. Screens

### Tonight ("Heute Nacht", home)
1. **Night sky header** with the time to wind-down or bedtime ("Abendroutine ab 22:10"), tonight's
   wake-up and the big night button.
2. **Last night** ("Letzte Nacht") card: score ring, time asleep, headline of the night story,
   recovery chip; tap → night detail.
3. **Bedtime planner**: "Abendroutine" · "Ziel-Schlafenszeit" tiles; a **24-hour dial** (midnight top,
   noon bottom) with the sleep arc from lights-out (bed symbol) to the wake-up (alarm symbol), the
   wind-down tick and the smart window ("Weckfenster") as a lighter arc; "Aufwachen um 06:45 ›" (opens
   the alarm); "Schlafbedarf heute Nacht 8 h 1 min ›" (opens the need breakdown: base + training +
   debt payback − naps).
4. **Tonight's habits** (evening ones, tick off), **guide suggestion** (a wind-down guide or sound),
   a **program** card when one runs ("Tag 4 von 14 · Licht aus 23:00").

### Sleep ("Schlaf", history and today's night)
- Top: title "Schlaf" with the night's date as a menu ("Heute, 22. November ▾" → calendar); swipe
  left and right to move between nights.
- Header: night sky with the **score ring** ("88" and the label "Ausgezeichnet"), below it "Zeit im
  Bett" and "Geschlafen" tiles with an up/down arrow against your typical range.
- **Night story** card: an emoji-free moon symbol, a headline (SerenaCore `NightStory`: a standout
  night, a short and broken night, great stages but a short night, a strong night with debt still
  left) and three to five sentences comparing the night with the night before and your typical range,
  naming the standout stage, awakenings, lights-out time, the day's training and your tags. Written by
  Serena's own rules, so it is always there, offline.
- **Insights** link ("Erkenntnisse ›", behaviour impact).
- **Sleep timeline**: the day's sleep events (main sleep, naps) with time, score and duration; **+**
  logs a nap or a night by hand; "Zeitleiste ansehen" opens the night detail.
- **Trends**: one card per metric – "Schlafwert", "Schlafdauer", "REM-Schlaf", "Tiefschlaf",
  "Herzfrequenz-Absenkung", "Schlafkonto", "Schlafenszeit", "Aufwachzeit", "Einschlafzeit",
  "Schlafeffizienz", "Regelmäßigkeit" – with the value, its status, and a sparkline of the last 14
  nights over a shaded band of your typical range (the current value as a dot at the end). Tap → trend
  detail.
- **History** (toolbar list button): all nights grouped by week or month, filter by source, tag,
  score band, weekday, search notes; swipe to edit or delete diary nights.

### Night detail (sheet)
Header "Hauptschlaf · So., 22. Nov., 22:54". Then, top to bottom:
1. "Schlafwert" row with a small ring.
2. Sleep period "22:54–07:01", "Zeit im Bett", "Schlafdauer".
3. **Contributor grid** (2 columns): "Schlafdauer", "Herzfrequenz-Absenkung", "REM-Schlaf",
   "Tiefschlaf", "Schlafeffizienz", "Durchschlafen", "Einschlafzeit", "Schlafzeitpunkt" – each
   "Ausgezeichnet" / "Gut" / "Mittel" / "Schwach" with its bar. Tap → a sheet with the value, the rule
   ("7–9 h für Erwachsene"), your typical range and one sentence on how to improve.
4. Source line, e.g. "Apple Watch · Licht aus laut Schlaftagebuch" (never a person's name).
5. **Night story** (full).
6. **Sleep stages**: hypnogram (awake on top in `awake`, REM, core, deep levels; rounded steps;
   awake spikes as thin bars), start and end time, "Typischer Bereich" legend, duration; then four
   tiles "Wach" / "REM-Schlaf" / "Kernschlaf" / "Tiefschlaf" with h:mm:ss, the share in % and a small
   ring with the typical range.
7. "Schlafbedarf" row (→ need breakdown).
8. "Einschlafzeit": value on a fast · normal · slow scale with a marker. Without a lights-out time:
   "Tippe heute Abend auf „Ins Bett“ – Serena misst, wie lange du zum Einschlafen brauchst."
9. **Overnight vitals**: one chart with a segmented switch (heart rate, HRV, respiratory rate, SpO2,
   temperature); heart rate as dots with a smoothed line, HRV as an area line, respiratory rate as a
   line, SpO2 as dots with a 90 % guide, wrist temperature as the deviation from your baseline; the
   average in large type ("58,1 S/min im Durchschnitt").
10. "Smartes Wecken" result ("Leichter Schlaf – Bewegung um 06:38, 12 min vor 06:50 geweckt") and
    "Nachtgeräusche" (snoring minutes, events, clips) when recorded.
11. **Your notes**: quality and energy (1–5), tags, note – editable here.
A floating glass **pill** at the bottom repeats the headline; tapping it scrolls to the story.

### Trend detail
Range picker 2 W · 1 M · 3 M · 6 M · 1 J; a chart with the typical band, average and the selected
night; "Dein typischer Bereich: 7 h 10 min – 8 h 5 min"; best and worst; "Was es ist", "Warum es
wichtig ist", "So verbesserst du es" (short, from Learn).

### Insights ("Erkenntnisse", behaviour impact)
Title "Was deinen Schlaf beeinflusst", subtitle "Wie sich deine Tage und Gewohnheiten auf deinen
Schlafwert auswirken".
- **Impact list**: each behaviour with its impact on the sleep score in % and a bar going left
  (negative, `awake`) or right (positive, `moon`) from the centre: "Achtsamkeit +4 %", "Intensives
  Training am Abend −6 %", "Alkohol −11 %". Sorted by size. Confidence tiers: "Erster Hinweis",
  "Wahrscheinlich", "Klares Muster".
- **Low confidence** ("Erster Hinweis"): effects with few nights, greyed; more nights firm them up.
- **Locked** ("Noch zu wenige Nächte"): tags and behaviours with fewer than 5 days with and 5 without
  in the last 90 days, showing the counts (✕ 6 · ✓ 3).
- Below: weekday pattern, your best nights have in common, streaks.

### Recovery
Title "Erholung". Score ring ("Erholungswert" 0–100, "Bereit für mehr" … "Gönn dir Ruhe"), the
guidance sentence, contributor rows ("HRV", "Schlafpuls", "Schlaf", "Schlafschuld", "Atemfrequenz",
"Handgelenkstemperatur") each with today's value against a baseline band; while calibrating
("Lernt noch") it says how many nights are still missing ("Noch 3 Nächte"); the **energy curve**
("Energie") for today (grogginess, peak, afternoon dip, second wind, wind-down window) with "Jetzt"
marked; vitals cards with sparklines.

### Library ("Bibliothek")
Programs (built in and imported; progress, today's tasks), Guides (wind-down, breathing, body scan,
sleep stories; Apple or ElevenLabs voice), Sounds (rain, ocean, brown/pink noise, forest, fire; sleep
timer with fade-out), Routines, Learn (short articles), Import (CSV and AI prompts).

### Alarms ("Wecker")
Per-weekday schedule (wake time, alarm on/off, bedtime target), one-off changes (tomorrow at …, skip
tomorrow), smart wake (window 10–30 min, minimum sleep), where it rings (Watch, iPhone, Watch with
iPhone backup, both), gentle ramp, snooze length, sound.

### Apple Watch
Home: next alarm with its switch, the night button, last night's score and time asleep; Check-in
(quality, energy, tags); Habits; Alarm (skip tomorrow, change time); the smart-alarm wake screen
("Stopp", "Schlummern") with a slow haptic ramp. Complications: next alarm, last night's score
("Letzte Nacht").

## 4. Words

German is Serena's primary language (development language `de`); every UI string is written in German
first. Code identifiers, code comments, logs and these docs stay English.

**Tone.** Informal "du" ("du hast 7 h 57 min geschlafen"), calm, short, plain standard German. Binisoft
is Austrian, but the copy avoids regional slang. No hype words, no medical claims, no blame. Write
German the way a native speaker says it, not word for word: plurals ("1 Nacht" / "2 Nächte"),
genders and cases must read right in every variant of a templated sentence. Quotes inside UI text use
„…“ ("Tippe auf „Ins Bett“"); menu commands that open a sheet end in " …" ("Nacht eintragen …").

**Numbers and times** (de_AT): decimal comma ("7,9"), durations "7 h 57 min" and "45 min", clock times
24 h ("22:54"), a space before % ("92 %"), a true minus sign ("−1 h 6 min"), German weekday and month
names ("So., 22. Nov.", "Sonntag, 22. November", Austrian "Jänner" / "Jän."), thousands with a dot
("10.000"). Units: heart rate "S/min" (Schläge pro Minute), breathing "Atemzüge/min", HRV "ms",
temperature "°C". The formatters use fixed German names instead of locale data, so iPhone, Watch and the
Linux tests produce the same text (`SerenaFormat`; `AlarmPlanner.relativeDay` uses its `dayTitle`).

**Word list** – use exactly these:

| Sleep | German |
|---|---|
| Sleep score | Schlafwert |
| Recovery / recovery score | Erholung / Erholungswert |
| Sleep need | Schlafbedarf |
| Sleep debt | Schlafschuld |
| Sleep bank | Schlafkonto |
| Time in bed | Zeit im Bett |
| Time asleep | Geschlafen (tile) / Schlafdauer |
| Deep / REM / Core sleep | Tiefschlaf / REM-Schlaf / Kernschlaf |
| Awake / In bed / Asleep (unspecified) | Wach / Im Bett / Schlaf |
| Efficiency | Schlafeffizienz |
| Continuity | Durchschlafen |
| Latency, time to fall asleep | Einschlafzeit |
| Timing | Schlafzeitpunkt |
| Night / Nap | Nacht / Nickerchen |
| Chronotype | Chronotyp |
| Social jetlag | Sozialer Jetlag |
| Regularity | Regelmäßigkeit |
| Body clock / Mid-sleep | innere Uhr / Schlafmitte |
| Awakening(s) | Wachphase(n) |
| Average | Durchschnitt (not "Schnitt") |

| Body | German |
|---|---|
| Heart-rate dip | Herzfrequenz-Absenkung |
| HRV | HRV |
| Resting heart rate | Ruhepuls |
| Sleeping heart rate | Schlafpuls |
| Respiratory rate | Atemfrequenz |
| Blood oxygen | Blutsauerstoff |
| Wrist temperature | Handgelenkstemperatur |
| Strain / load | Belastung |
| Energy | Energie |

| Evening and waking | German |
|---|---|
| Wind-down | Abendroutine ("Abendroutine ab 22:10") |
| Lights out | Licht aus |
| Bedtime / Target bedtime | Schlafenszeit / Ziel-Schlafenszeit |
| Wake time | Aufwachzeit |
| Alarm / Alarm time | Wecker / Weckzeit |
| Smart wake / Smart window | Smartes Wecken / Weckfenster |
| Snooze | Schlummern |
| Backup alarm (iPhone) | Reserve ("iPhone als Reserve") |
| Going to bed / I'm up (night button) | Ins Bett / Ich bin wach |
| Morning check-in | Morgen-Check-in |
| Diary | Schlaftagebuch |
| Night sounds | Nachtgeräusche |
| Snoring / Coughing / Talking | Schnarchen / Husten / Sprechen |

| Ratings and status | German |
|---|---|
| Excellent / Good / Fair / Poor | Ausgezeichnet / Gut / Mittel / Schwach |
| Typical range | Typischer Bereich |
| Above normal / Within normal / Below normal | Über normal / Im Normalbereich / Unter normal |
| Calibrating | Lernt noch |
| Insights | Erkenntnisse ("Was deinen Schlaf beeinflusst") |
| Early hint / Likely / Clear pattern | Erster Hinweis / Wahrscheinlich / Klares Muster |
| Locked | Noch zu wenige Nächte |
| Trends | Trends |

| App | German |
|---|---|
| Tabs: Tonight · Sleep · Recovery · Library | Heute Nacht · Schlaf · Erholung · Bibliothek |
| Add (the + sheet) | Neu |
| Program / Guide / Audio guide | Programm / Anleitung / Audio-Anleitung |
| Routine / Habit | Routine / Gewohnheit |
| Settings | Einstellungen |
| Done / Cancel | Fertig / Abbrechen |
| Import / Row (import issues) | Importieren / Zeile |
| Today / Yesterday / Tomorrow / Tonight | Heute / Gestern / Morgen / Heute Nacht |
| Toasts after the night button | Gute Nacht / Guten Morgen |

**Thalia exchange.** The strings Serena hands to Binisoft's Thalia are a fixed contract, not UI copy:
fact ids, metric ids, the unit "Uhrzeit", the habit titles "Rechtzeitig im Bett", "Schlafziel erreicht",
"Abendroutine erledigt", file names and JSON keys. Rewording the UI never changes them.
