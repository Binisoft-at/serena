# Serena – design

How Serena looks, feels and is laid out. The app layer follows this file; the logic behind every number
lives in SerenaCore ([SCORE.md](SCORE.md) explains the sleep score and its coach). Serena speaks German
first: the UI copy quoted below is the German text the app shows, and §8 lists the words to use.

**Design basis.** The Unison Buddy handoff for Serena, v1.0 (Binisoft, 22 Dec 2026). It is not in this
repo; its tokens are copied into §2, its Buddy rules into §3 and its microcopy into §8. The owner's
decisions of 22 Dec 2026 narrow it for Serena 1.0:

- The Buddy is the approved app icon, shown only as that tile.
- Recovery belongs to Hera, so Serena has no Erholung screen.
- The four tabs are Heute · Nächte · Routine · Wecker.

## 1. Principles

- **A calm close of the day.** Serena helps you wind down and understand your sleep. A value describes
  one measured aspect of a night, not the worth of the day or of the person.
- **One clear action in the evening.** The core action is **„Abendroutine öffnen“**. Direct capture is
  **„Schlafnotiz hinzufügen“** (for last night). Both are on Heute in reach, without any Buddy interaction.
- **No pressure before sleep.** In the evening Serena names no sleep debt, no points and no score. Sleep
  debt is never dramatised; it shows in the daytime as a neutral row.
- **Honest about the evidence.** The watch notices movement and the pulse; Serena never says it detects
  light sleep or a sleep phase. Unmeasured parts say „nicht gemessen“, estimates say they are estimates,
  and a missing value is left out or named as missing, never shown as 0.
- **Quiet at night.** Night views are static: no repeating pulses, glows or bright celebration after
  lights-out.
- **Explained where shown.** Every number links to why it is what it is (a rule, your typical range,
  one sentence on how to change it). Serena's own rules write the texts, so they work offline.

Reference apps for the sleep analysis: the sleep modules of the leading sleep apps (Rise, Sleep Cycle,
Oura, Bevel). Serena covers a quality ring, a written night story, contributor ratings, stages against
your typical range, overnight sleep vitals, trends with a normal band, a sleep bank, a bedtime planner and
behaviour impact. It also measures time to fall asleep (the „Ins Bett“ tap or the smart alarm), wakes you
with a watch alarm with an iPhone backup, hears snoring if you want, and turns AI-written programs into a
plan.

## 2. Look

Plain, warm surfaces in light mode, deep indigo in dark mode, one lavender-indigo accent. The night-sky
headers, wave shapes, moon glows and the old teal accent are gone. **Gradients exist only inside the Buddy
tile** (the artwork itself). Liquid Glass stays where the system provides it: tab bar, toolbars, the
bottom accessory and floating pills (`GlassPill`).

### Colour tokens

`Palette` in `Shared/Theme/SerenaTheme.swift`, built with `Color(night:dawn:)`. On watchOS the dark values
apply. The old names stay as aliases with the new values (`card` = `surface`, `cardRaised` =
`surfaceRaised`, `ink` = `textPrimary`, `inkSoft` = `textSecondary`, `hairline` = `divider`, `moon` =
`accent`); new code uses the token names.

| `Palette` | Handoff token | Light | Dark | Use |
|---|---|---|---|---|
| `background` | background | `#F8F7F4` | `#111727` | screen background (`serenaScreen()`), solid |
| `surface` | surface | `#FFFFFF` | `#1B2438` | cards |
| `surfaceRaised` | surface_raised | `#EFEEE9` | `#25314A` | inner tiles, pressed rows |
| `textPrimary` | text_primary | `#17213B` | `#F5F7FC` | text |
| `textSecondary` | text_secondary | `#526078` | `#B8C2D6` | secondary text, neutral status |
| `divider` | divider | `#D8DDE5` | `#3C4860` | separators, ring tracks (decorative only) |
| `controlBorder` | control_border | `#6D7890` | `#9AA9C2` | outlines of interactive controls (chips, checkboxes) |
| `focus` | focus | `#2459AE` | `#A8C8FF` | keyboard focus ring (iPad, Mac) |
| `successText` | success_text | `#17653F` | `#8DDAB0` | positive status as text |
| `warningText` | warning_text | `#825500` | `#F1CD79` | attention as text |
| `errorText` | error_text | `#AD2636` | `#FFABB4` | errors ("Das Speichern hat nicht geklappt …") |
| `brand` | brand | `#4D46A6` | `#4D46A6` | brand marks only; never text or icons in dark mode (2.0:1) |
| `accent` | accent_text | `#4D46A6` | `#BEB5FF` | links, icons, selected states, the excellent band |
| `actionFill` | action_fill | `#4D46A6` | `#BEB5FF` | fill of the primary action |
| `actionForeground` | action_foreground | `#FFFFFF` | `#17213B` | text and icons on `actionFill`, always |
| `subtleSurface` | subtle_surface | `#F0ECEF` | `#25314A` | quiet highlights (selected day chip, hint rows) |
| `onSubtle` | on_subtle | `#17213B` | `#F5F7FC` | text on `subtleSurface` |

The asset `AccentColor` follows `accent` (light `#4D46A6`, dark `#BEB5FF`; the watch `#BEB5FF`), so
BinisoftKit's sheets, toasts and tour coach match.

**Contrast** (handoff, opaque pairs): primary text 14.9–16.7:1, secondary text 5.9–10.0:1, accent text on
surface 7.7:1 (light) and 8.3:1 (dark), action foreground on action fill 7.7:1 and 8.5:1, status texts on
surface 6.5–10.1:1. All are at least 4.5:1. Two traps: white on the dark action fill is only 1.9:1, so text
there is always `actionForeground`; `brand` on a dark surface is 2.0:1.

**Character colours** (body `#B7AEF2`, highlight `#E8E3FF`, shadow `#776AC8`, face `#17213B`) exist only in
the artwork. The app code never uses them, and the figure is never placed touching a prominent button (the
dark accent is nearly the same lavender).

**Data colours** are for chart marks only, never for text (several fail 4.5:1 on white):

| `Palette` | Light | Dark | Marks |
|---|---|---|---|
| `deep` | `#4656E0` | `#5B6CFF` | deep sleep |
| `core` | `#6A86F0` | `#7F9CFF` | core sleep, timing |
| `rem` | `#8E6FE8` | `#B79CFF` | REM |
| `awake` | `#E8793F` | `#FF9F6B` | awake |
| `good` | `#2F9E62` | `#6FD39A` | normal range marks |
| `heart` | `#E0507E` | `#FF7AA2` | heart rate, heart-rate dip |
| `hrv` | `#1FA190` | `#5FD6C4` | HRV |
| `breath` | `#8B5CF0` | `#B58CFF` | respiratory rate |
| `oxygen` | `#1E9AD6` | `#5CC8FF` | SpO₂ |
| `temperature` | `#D99A2B` | `#FFC56B` | warm marks (daylight, energy dots); Serena reads no wrist temperature |

**Status colours** (`Palette.rating`, `Palette.score`, `Palette.tone`): excellent → `accent`, good →
`successText`, fair and poor → `warningText`. There is no red for a night. The word ("Ausgezeichnet",
"Im Normalbereich" …) is always shown as well; colour never carries a meaning alone.

### Spacing, shape, motion

| `Spacing` | pt | | `Radius` | pt | | `Motion` | s |
|---|---|---|---|---|---|---|---|
| `tight` | 8 | | `card` | 24 | | `fast` | 0.16 |
| `item` | 12 | | `small` | 16 | | `standard` | 0.24 |
| `cardPadding` | 20 | | `button` | 16 | | `gesture` | 0.6 |
| `page` | 20 | | | | | `celebrationMax` | 0.9 |
| `section` | 24 | | | | | | |
| `touch` | 44 | | | | | | |

The handoff's spacing scale is 4, 8, 12, 16, 20, 24, 32, 40, 48, 64; Serena uses these steps. Page margin
20, card padding 20, sections 24 apart. System components keep their native radii. Avoid cards nested in
cards; an inner surface uses `surfaceRaised` and `Radius.small`.

### Type

- The native system font (SF Pro) everywhere. There is no `.rounded` design; the Binisoft brand font is a
  brand resource, not a UI font, and is not used in the app.
- Text styles only (`.body`, `.headline`, `.caption` …), so everything follows Dynamic Type. Large values
  scale with `@ScaledMetric`. No fixed heights.
- Values use tabular numerals (`monospacedDigit()`); the unit sits right after the value, smaller and in
  `textSecondary` ("7 h 57 min", "58,1 S/min", "92 %"). Captions sit above values with a small SF Symbol.

### Components

- **Cards**: `serenaCard(padding:raised:)` – `surface` with a 1 pt `divider` outline (or `surfaceRaised`
  without one), continuous radius 24, padding 20. **Screens**: `serenaScreen()` – solid `background`.
- **Buttons**: `serenaPrimaryAction()` – bordered prominent, tint `actionFill`, text `actionForeground`,
  radius 16, large, at least 44 pt high. `serenaSecondaryAction()` – bordered, tint `accent`. At most one
  primary action per card. Labels are verb and object ("Abendroutine öffnen",
  "Details ansehen"). A save confirms only after it really succeeded; a double tap never saves twice.
- **Rings**: `ScoreRing` – a solid round-capped 14 pt arc in the score's colour on a `divider` track, no
  gradient. It fills once on appearance (`Motion.gesture`), and is static under Reduce Motion. `ScoreDial`
  puts the number and the word inside; at accessibility sizes the word moves below the ring. Stage tiles
  carry small `ShareRing`s with a tick for the typical range.
- **Ratings** (contributors): "Ausgezeichnet" / "Gut" / "Mittel" / "Schwach" with a short bar
  (`RatingBar`). A part the source didn't record shows "Nicht gemessen" without word or bar.
- **Status** under trend values (`StatusLabel`): "Über normal", "Im Normalbereich", "Unter normal",
  "Später als üblich" / "Früher als üblich", "Schlafschuld", "Guthaben", "Ausgeglichen", and "Lernt
  noch" while the typical range is calibrating.
- **Charts**: each has an accessibility label („Schlafphasen“) and a text summary of its values; axes in
  German formats.
- **Toasts**: BinisoftKit's (vendored, unchanged). "Gute Nacht" with its undo keeps its haptic.

Both appearances follow the system unless Einstellungen → Darstellung says otherwise. Light and dark are
designed together; the watch is always dark.

## 3. The Buddy

### What it is

Serena's approved Buddy artwork is the app icon: a lavender crescent moon that opens to the right, with
closed arc eyes, hugging a small cloud, a single warm star, on an indigo tile
([design/app-icon/README.md](../design/app-icon/README.md)). In the app it appears **only as that tile**:

- `BuddyFigure(size:)` – `Image(.serenaBuddy)` (200 pt art), for 80 pt and up;
- `BuddyAvatar(size:)` – `Image(.serenaBuddySmall)` (64 pt art), for empty states and small places.

Both clip the art to a continuous rounded rectangle with a corner radius of 22.5 % of the size, like the
icon. The art is never redrawn, recoloured, cropped out of its tile or mirrored (the tile keeps a
left-to-right layout even in right-to-left languages). It is decorative: hidden from VoiceOver, and the
text next to it carries the meaning. The image sets exist only in the iPhone app's catalog, so Buddy code
lives in `App/Sources/Buddy/` and never in `Shared/`.

### Where it appears

At most **one Buddy anchor per screen**:

- the Buddy row on the Heute card;
- empty states (for example Nächte without any night).

Never in sheets (Abendroutine, Schlafnotiz, night detail, settings …), the tab bar, the bottom accessory,
the Wecker tab and alarm screens, the player, the watch, widgets or complications. It is never placed
over numbers or charts.

**Sizes.** 80 pt in the Buddy row; 64 pt at xxLarge and xxxLarge; hidden at the accessibility sizes, where
the text needs the width. Empty states use the 64 pt avatar. The text beside it grows freely.

### The Buddy row (Heute)

Figure, one or two sentences in body text, at most one action (a `BuddyAction` title), and a close button
„Hinweis ausblenden“ (xmark, 44 pt). Closing hides the row for this part of the day on this device; the
card's own content and actions stay. After the third close within seven days the row shows once: „Du
kannst die Buddy-Hinweise jederzeit leiser stellen.“ with „Einstellungen“. This memory is device-only
(`BuddyMemory`, UserDefaults; the demo and the tour use an in-memory copy).

What it says comes from Core (`BuddyMessage.message(for:presence:)` over a `BuddyContext`), the first that
applies:

1. **Night** (an open night; after lights-out until a wake-up, at most 12 h and only until the next 05:00;
   before 05:00): nothing.
2. **Not current** (Apple Health not read for 12 h; unknown counts as fine): „Die angezeigten Daten sind
   noch nicht aktuell. Den letzten Stand findest du bei der Quelle.“ → „Datenstand ansehen“.
3. **Morning** (a wake-up in the last 12 h, before 12:00):
   - with last night complete: „Die Nacht ist erfasst. Möchtest du den Verlauf ansehen oder eine kurze
     Notiz ergänzen?“ → „Details ansehen“;
   - with only time in bed: „Für diese Nacht liegt nur die Zeit im Bett vor (Quelle) – ohne Schlafzeit
     gibt es keinen Schlafwert.“ → „Angaben ergänzen“;
   - otherwise: „Für diese Nacht liegt noch keine vollständige Aufzeichnung vor.“ → „Angaben ergänzen“.
4. **Re-entry** (the app wasn't opened for 3 days or more): „Du kannst heute wieder mit einer kleinen
   Abendroutine beginnen.“ → „Abendroutine öffnen“.
5. **Evening** (from an hour before the wind-down, 18:00 without a plan, until lights-out): one calm action
   line with a time from the score coach (`ScoreCoaching.eveningText`, no points, no debt), or „Deine
   Abendroutine ist bereit, wann immer du magst.“ → „Abendroutine öffnen“. Nothing once the routine is
   ticked off. A line that mentions debt, the bank or points is replaced by the default
   (`BuddyCopy.isCalmForEvening`).
6. **Day**: without nights the empty state; with „Ausführlich“ a one-line preview („Heute Abend:
   Abendroutine ab 21:45 · Licht aus 22:30.“); with „Kompakt“ nothing.

### Presence: „Buddy-Hinweise“

Einstellungen → „Buddy-Hinweise“ (`SerenaSettings.buddyPresence`, synced with the other settings):

| Setting | Figure | Proactive text | Functions |
|---|---|---|---|
| Ausführlich | yes | every state above, including the daytime preview | all |
| Kompakt (default) | yes | every state above, no daytime preview | all |
| Leise | no | none | all |

Footer: „Leise blendet den Buddy aus. Alle Funktionen bleiben gleich.“ In „Leise“ the screens keep their
own texts: the empty state („Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt.“), an
incomplete night and every save result appear as normal UI text without the figure.

### Motion

- **No idle loop.** The figure is still.
- **One tilt on appearance**, at most 4°, in the daytime only (morning and day), once per session and not
  again within 30 minutes.
- **One gesture after a confirmed save** (e.g. the store confirmed a sleep note): a scale 1.0 → 1.04 →
  1.0 within 900 ms. Never at night (the night phase, an open night, or after lights-out), never before
  the save is confirmed, never twice for the same event.
- **Reduce Motion**: static, no tilt, no scale. The confirmation stays as text.
- **Night views** stay static: the „Gute Nacht“ card shows a still symbol, no pulse, no glow, no Buddy.

## 4. Navigation

Tab bar (Liquid Glass, minimises on scroll; a sidebar on iPad, `.sidebarAdaptable`):

| Tab | View | Symbol | `AppTab` |
|---|---|---|---|
| **Heute** | `TonightView` | `moon.stars` | `.tonight` |
| **Nächte** | `SleepView` | `bed.double` | `.sleep` |
| **Routine** | `LibraryView` (the evening routine on top) | `moon.haze` | `.library` |
| **Wecker** | `AlarmsView` | `alarm` | `.alarms` |

- **Bottom accessory** on every tab: the next alarm ("Wecker 06:45", or "Im Bett seit 22:41" during a
  night; tap → Wecker tab) and the night button („Ins Bett“ / „Ich bin wach“). Its text stops growing at
  xxxLarge and offers the large content viewer; on iPad (regular width) the Heute card repeats „Ins
  Bett“ in case the accessory is hidden.
- **Toolbar**: the settings gear („Einstellungen“) on the leading side of every tab. „+“ („Neu“) only on
  Heute, trailing. Nächte has „Alle Nächte“ (calendar) trailing.
- **„Neu“** (the create sheet): „Ins Bett“ / „Ich bin wach“ and „Schlafnotiz“ featured, then
  „Morgen-Check-in“, „Nacht eintragen“, „Abendroutine“, „Neue Routine“, „Wecker“ (switches to the tab),
  „Programm mit einer KI erstellen“, „Datei importieren“.
- **Sheets** (`AppSheet`, each with its own navigation stack and „Fertig“ or „Abbrechen“):
  Einstellungen, Neu, Abendroutine, Schlafnotiz, Morgen-Check-in, Nacht eintragen/bearbeiten, night
  detail, trend detail, insights, sleep need, import, AI prompt, routine editor, Apple Health.
  The Wecker is a tab, not a sheet.
- **Keyboard** (iPad, Mac): ⌘1–⌘4 the tabs, ⌘N Neu, ⇧⌘N Nacht eintragen, ⌥⌘N Schlafnotiz hinzufügen,
  ⇧⌘R Abendroutine öffnen, ⌥⌘A Wecker stellen, ⇧⌘I Importieren.
- **Notifications**: tapping the wind-down reminder opens the evening routine. The alarm itself belongs to
  AlarmKit and the watch.
- Navigation never drops typed input: while the Schlafnotiz, the check-in, the night editor, the routine
  editor, the import or the AI prompt is open, a tab changes behind it and another sheet waits until it is
  closed.
- No deep links, URL scheme or App Shortcuts in 1.0. Opening a file goes to the CSV import.

## 5. Screens

### Heute (home)

One card for now (`TonightNowCard`), on a plain surface. The part of the day comes from Core
(`BuddyPhase`), so all cards on Heute agree:

| Phase | Title and line | Actions |
|---|---|---|
| Evening | „Abendroutine ab 21:10“ or „Zeit für deine Abendroutine“; „Licht aus 22:30 · Wecker 06:45“ | **Abendroutine öffnen**, Schlafnotiz hinzufügen |
| Evening, routine done | „Abendroutine erledigt“; „Licht aus 22:30“ | Abendroutine öffnen (secondary), Schlafnotiz hinzufügen |
| Open night | „Gute Nacht“; „Im Bett seit 22:41 · 25 min“ | **Ich bin wach**. Static, no Buddy |
| Night | „Zeit zu schlafen“; „Licht aus 22:30 · Wecker 06:45“ | Abendroutine öffnen, Schlafnotiz hinzufügen. No Buddy |
| Morning | the night story's headline (or „Guten Morgen“); „23:12–06:49 · Apple Watch“ | **Details ansehen**, Schlafnotiz hinzufügen |
| Morning, incomplete | „Guten Morgen“ and the incomplete text | **Angaben ergänzen**, Schlafnotiz hinzufügen |
| Day | „Heute Abend“; „Abendroutine ab 21:10 · Licht aus 22:30“ | Abendroutine öffnen, Schlafnotiz hinzufügen |
| No nights yet | „Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt.“ | **Abendroutine öffnen**, Nacht eintragen |

- The Buddy row (§3) sits in the card, hidden in „Leise“ and at night.
- „Angaben ergänzen“ opens the check-in when the diary has the night's times, else the night editor for
  that morning. The editor starts from the plan, never from Apple Health's times (those stay on the device).
- After a confirmed note the card shows „Deine Schlafnotiz ist gespeichert.“ with „Ansehen“ (opens the
  night). The toast stays the vendored one.

Below the card, in order: the Apple Health hint (until asked); in the morning last night first; tonight's
plan (`TonightPlanCard`: the 24-hour dial with lights-out, wake-up, the wind-down tick and the smart
window („Weckfenster“), „Aufwachen um 06:45 ›“ → Wecker tab, „Schlafbedarf heute Nacht 8 h 1 min ›“ → the
need breakdown, and in the daytime a neutral row „Schlafschuld (14 Nächte)“ in `textSecondary` with a
neutral icon, hidden in the evening phase); last night at a glance (score ring, time asleep, the story's
headline; opens the night detail) in the morning and the daytime only – in the evening and at night it
waits on Nächte, so the evening has fewer charts and no rating word before sleep; tonight's habits; today's
program step. Score rings show their value at once at night (no sweep). When Apple Health wasn't read for
over 12 hours, the card says so itself in every presence („Die angezeigten Daten sind noch nicht aktuell …“
with „Datenstand ansehen“), never at night; the Buddy row then doesn't repeat it.

### Nächte (nights)

- Title „Nächte“; a day strip to pick a night, swipe left and right to move between nights; „Alle Nächte“
  (history) in the toolbar.
- **Hero**: the score ring („88“ and „Ausgezeichnet“), „Zeit im Bett“ and „Geschlafen“ tiles with an
  arrow against your typical range.
- A night with only time in bed shows: „Für diese Nacht liegt nur die Zeit im Bett vor (Quelle) – ohne
  Schlafzeit gibt es keinen Schlafwert.“
- **Night story** (SerenaCore `NightStory`): a headline and three to five sentences comparing the night
  with the night before and your typical range; „Nacht öffnen ›“. The sleep debt and tonight's lights-out
  („Etwas Schlafschuld ist noch offen (1 h 20 min). Licht aus um 22:30 wäre heute ein guter Zeitpunkt.“,
  `NightStory.tonightHint`) show in the morning and daytime only. The tab follows the clock each minute, so
  the daytime-only parts leave at the evening start.
- „Was deinen Schlaf beeinflusst ›“ (insights), the stages preview (opens the night detail).
- **„Energie heute“** – today's energy curve (SerenaCore `EnergyForecast`: grogginess, peak, afternoon
  dip, second wind, wind-down window, „Jetzt“ marked), only for last night and only today. Subtitle „Aus
  deiner letzten Nacht und deinem Rhythmus“.
- **„Heute Nacht“** – tonight's wind-down, lights-out and wake-up.
- **„Was deinen Schlafwert hebt“** – in the morning and daytime only (`ScoreCoach`): the headline, at
  most two levers (the part's title and the day text, which may name the points), then „Wenn du noch nicht
  müde bist, darf es auch etwas später werden.“ Nothing with fewer than three scored nights, and never in
  the evening or at night.
- **Trends**: one card per metric – „Schlafwert“, „Schlafdauer“, „REM-Schlaf“, „Tiefschlaf“,
  „Herzfrequenz-Absenkung“, „Schlafkonto“, „Schlafenszeit“, „Aufwachzeit“, „Einschlafzeit“,
  „Schlafeffizienz“, „Schlafpuls“, „HRV im Schlaf“, „Atemfrequenz“ – with the value, its status and a
  sparkline of the last 14 nights over the band of your typical range.
- **History** („Alle Nächte“): all nights by week or month; filter by source, tag, score band, weekday;
  search notes; swipe to edit or delete diary nights.
- **Empty state**: the 64 pt Buddy tile (not in „Leise“), „Hier erscheint deine Nacht, sobald eine
  Aufzeichnung vorliegt.“, „Abendroutine öffnen“.

### Night detail (sheet)

Title: the night's date ("So., 22. Nov."). Then, top to bottom:

1. „Schlafwert“ with a small ring, the word and a one-line summary. When a source wrote one unbroken
   block: „93 % Schlafeffizienz · Wachphasen nicht gemessen“. Without a score: „Für diese Nacht gibt es
   keinen Schlafwert.“
2. Sleep period „22:54–07:01“, „Zeit im Bett“, „Schlafdauer“.
3. **Contributor grid** (2 columns): „Schlafdauer“, „Herzfrequenz-Absenkung“, „REM-Schlaf“,
   „Tiefschlaf“, „Schlafeffizienz“, „Durchschlafen“, „Einschlafzeit“, „Schlafzeitpunkt“, grouped
   Ausgezeichnet → Schwach, then „Nicht gemessen“. Tap → the value, the rule („7–9 h für Erwachsene“),
   your typical range and one sentence on how to change it.
4. Source line, e.g. „Gemessen mit Apple Watch · Zubettgehen aus deinem Tagebuch“, or „Von dir im
   Tagebuch eingetragen“. Apple's devices by type, other apps by their name („Gemessen mit Sleep Cycle“),
   never a device's or a person's name.
5. **Night story** (full).
6. **Sleep stages**: hypnogram (awake on top, then REM, core, deep), start and end, „Typischer Bereich“;
   tiles „Wach“ (or „nicht gemessen“) / „REM-Schlaf“ / „Kernschlaf“ / „Tiefschlaf“ with duration, share
   and a small ring with the typical range.
7. „Schlafbedarf“ (→ need breakdown).
8. „Einschlafzeit“ on a fast · normal · slow scale. Without a lights-out time: „Tippe heute Abend auf „Ins
   Bett“, wenn du das Licht ausmachst – dann misst Serena, wie lange du zum Einschlafen brauchst.“
9. **„Vitalwerte in der Nacht“** (sleep vitals): one chart with a segmented switch „Puls“, „HRV“,
   „Atmung“, „SpO₂“ (only what the night has), the average in large type („58,1 S/min“, „Durchschnitt“),
   against your typical band. Serena reads no wrist temperature.
10. Smart wake result: „Sanft geweckt um 06:38, 12 min vor deiner Weckzeit“ and what the watch noticed,
    never a sleep stage („Deine Uhr hat Bewegung bemerkt.“, „Dein Puls ist gestiegen.“, „Im Weckfenster
    hat deine Uhr keine Bewegung bemerkt, darum zur geplanten Zeit.“), and the snoozes. „Nachtgeräusche“
    when recorded.
11. **„Deine Notizen“**: quality and energy (1–5), tags, note – editable here.

A floating glass pill at the bottom repeats the headline; tapping it scrolls to the story.

### Trend detail and insights

- **Trend detail**: range „7 Tage“ · „30 Tage“ · „90 Tage“ · „1 Jahr“; a chart with the typical band
  („Typischer Bereich“), the rolling average and the selected night; the average, the change against the
  period before, the best value; „Was das bedeutet“ with „Was es ist“, „Warum es zählt“, „Was hilft“.
- **Insights** („Was deinen Schlaf beeinflusst“, subtitle „Wie deine Tage und Gewohnheiten mit deinem
  Schlafwert zusammenhängen.“): each behaviour with its impact in % as text and a bar from the centre;
  tiers „Erster Hinweis“, „Wahrscheinlich“, „Klares Muster“; „Noch gesperrt“ for behaviours with fewer than
  5 nights with and 5 without; weekday pattern, what your best nights have in common, streaks.
  Associations, never causes.

### Routine

Title „Routine“, searchable. At the top the evening routine (`EveningRoutineSummaryCard`): tonight's
times and „Abendroutine öffnen“. Below: programs (built in and imported; progress, today's tasks), guides
(wind-down, breathing, body scan, sleep stories; Apple or ElevenLabs voice), sounds (rain, ocean,
brown/pink noise, forest, fire; sleep timer with fade-out), your own routines, Learn (short articles),
„Eigene Inhalte“ (import and AI prompts). The name collides with the object „Routine“ (your own routines);
the tab means the whole evening routine and what helps it.

### Abendroutine (sheet)

Title „Abendroutine“, „Fertig“ (`EveningRoutineView`). Tonight's times in tabular numerals (wind-down,
lights-out, wake-up); the evening habits and the steps of your evening routines to tick off, with a way
to create a routine when there is none; a calm guide and a sound with a sleep timer; at the end
„Abendroutine erledigt“, which ticks the habit „Abendroutine“ only when it isn't ticked yet and confirms
quietly (no celebration after lights-out). Opened from Heute, the Routine tab, „Neu“, ⇧⌘R and the
wind-down reminder. No Buddy.

### Schlafnotiz (sheet)

Title „Schlafnotiz“, „Abbrechen“ / „Speichern“. A header with the night in de_AT („Nacht auf Mittwoch,
23. Dezember“), a multi-line note, optional tags under „Was war los?“. It is for last night (the latest
diary or analysed night, never the night in progress) and saves into the diary record that holds the
night's times, keeping its rating and energy. On success the sheet closes with „Deine Schlafnotiz ist
gespeichert.“; on failure it stays with the text and shows „Das Speichern hat nicht geklappt. Deine Eingabe
ist noch da.“ with „Erneut speichern“. With a change, swiping down doesn't close it and „Abbrechen“ asks
„Notiz verwerfen?“ („Verwerfen“ / „Weiter bearbeiten“). No Buddy.

### Wecker (tab)

Per-weekday schedule (wake time, alarm on/off, bedtime target), one-off changes (tomorrow at …, skip
tomorrow), smart wake (window 10–30 min, minimum sleep), where it rings (Watch, iPhone, Watch with iPhone
backup, both), gentle ramp, snooze length, sound. Time and on/off state are visible at once; no figure on
the time picker, and no promise of a sleep phase: „Im Weckfenster vor deiner Weckzeit weckt dich Serena,
sobald deine Uhr Bewegung oder einen steigenden Puls bemerkt – spätestens zur Weckzeit.“

### Einstellungen

Sleep, schedule, waking, evening, morning, habits, night sounds, Apple Health, voice, Thalia („An Thalia
liefern“), Hera („An Hera liefern“, with its status and the footer from [HERA.md](HERA.md)), appearance,
„Buddy-Hinweise“, sync, help (Serena-Tour), about.

### Apple Watch, widgets, complications

Dark tokens, solid backgrounds, no Buddy, no decorative animation; rings and gauges show their value at once.
Serena's number is always called „Schlafwert“, so it isn't taken for the sleep score watchOS shows itself.

**What shows when.** The watch's home and its complications follow one Core table, `BriefFace`
(`SerenaBrief.face(at:clock:)`, on `BuddyPhase`), so an old night is never shown as last night and nothing
shows a number from the evening start (§1):

| Moment | Face | Shows |
|---|---|---|
| Morning, this morning's night is in | `.score` | the Schlafwert of this morning's night |
| Morning, not yet | `.pending` | „Wird ausgewertet …“ – also while a diary-only night waits for Apple Health until 12:00, when Health is your usual source |
| Day, this morning's night is in | `.score` | the Schlafwert |
| Day, no night this morning | `.missing` | „Keine Messung“ (on the complications „Kein Schlafwert“); a night of the last 7 days only with its day („Zuletzt: Mo., 21. Dez. · 78“) |
| Evening start until lights-out | `.evening` | lights-out and the alarm; no number, word or debt |
| In bed, after lights-out, or before 05:00 | `.night` | „Gute Nacht“ and the alarm |
| No night at all (morning or day) | `.empty` | the empty text |

An open night („Ins Bett“) that nobody closed with „Ich bin wach“ ends for the faces once this morning's measured
night woke up after it began (from 05:00; `endsOpenNight`): a weekend without Serena's alarm shows the number, not
„Gute Nacht“ until the afternoon. A night begun after that wake-up (back to bed, a nap) is night again.

**Watch home** (`WatchHomeView`, one list the Digital Crown scrolls), score first:

- *Morning and day*:
  1. The hero, which opens the night detail: the caption „Letzte Nacht · Schlafwert“ (accent); a still ring
     (76 pt, `@ScaledMetric`) with the number; the word in the score colour, „7 h 12 min“, „geschlafen“; one
     line on why: „Am meisten gekostet: Schlafzeitpunkt“ when the weakest part scored under 70, else the
     iPhone's headline. VoiceOver reads it as one element („Letzte Nacht: Schlafwert 82, Gut, 7 Stunden
     12 Minuten geschlafen. Am meisten gekostet: …“, hint „Zeigt, was den Wert ausmacht.“). Ring and text stack
     at the accessibility sizes.
     - Pending: ring „–“, „Wird ausgewertet …“, „Sobald die Nacht ausgewertet ist, steht hier dein Schlafwert.“
       The number replaces it as soon as the watch has it, with no haptic.
     - Missing: ring „–“, „Keine Messung“, „Für letzte Nacht hat Serena keinen Schlaf gefunden.“, and the older
       night's row („Zuletzt: Mo., 21. Dez. · 78“), which opens that night.
     - Pending or missing while the watch has the night but no basis from the iPhone to score it: ring „–“,
       „Nacht gemessen“, „Für den Schlafwert braucht Serena einmal dein iPhone. Öffne Serena dort kurz.“
  2. While the watch hasn't shown Apple Health's permission form yet: the card „Schlafwert auf der Uhr“ –
     „Erlaube Serena, deinen Schlaf auf der Uhr zu lesen. Dann siehst du deinen Wert gleich nach dem
     Aufwachen – auch ohne iPhone.“ with **Erlauben** (the system's form on the watch). It takes the hero's
     place; when a score is already there (from the iPhone) the hero still shows below it. Never in demo launches
     and previews.
  3. One prompt row at most: „Wie hast du geschlafen?“ → the check-in, while the morning check-in is on and the
     night isn't rated. After „Stopp“ or „Ich bin wach“ no sheet covers the score any more.
  4. The night button („Ins Bett“ / „Ich bin wach“).
- *Evening*: „Heute Nacht“ with „Licht aus 22:30“ (or „Ruhiger Abend“ without a plan) and „Wecker 06:30“ or
  „Kein Wecker“; then the night button.
- *Night*: the night button first („Ich bin wach · Im Bett seit 22:41“), then „Gute Nacht“ with the alarm. A night
  just started with „Ins Bett“ switches to this layout at once.
- *Always*, below: the alarm as a **read-only row** – „Wecker“, „Morgen 06:30“ or „Aus“ (with „Morgen kein
  Wecker – übersprungen“ and the like), the alarm's status (warning colour when it warns) – that opens the
  alarm screen (hint „Öffnet den Wecker.“). No switch on the home can turn the alarm by accident. Then
  „Morgen-Check-in“ and „Gewohnheiten“.
- When the app comes to the front with a score you haven't seen today, an open page closes, so the hero is what
  you see – except this morning's check-in and the alarm screen, whose input isn't saved yet; the hero is right
  behind them.
- Demo launches and previews show the sample night pinned to 07:30, so the CI screenshot of the home shows the
  hero.

**Night detail** (`WatchNightView`; „Letzte Nacht“, an older night titled with its day): a 56 pt ring, the word,
„7 h 12 min geschlafen“, „23:12–06:49“ and the why line; „Was den Wert ausmacht“ – the score's parts, most points
lost first, each with its title, a 0–100 gauge in the score colour, its value („7 h 32 min von 7 h 50 min“),
„Hat 9 Punkte gekostet“ / „Hat 1 Punkt gekostet“ / „Volle Punkte“ and one sentence; „Schlafschuld · 45 min“ for
this morning's night from 15 min (the iPhone's value; a night the watch scored itself has none); where it comes
from: „Gemessen mit Apple Watch · auf der Uhr berechnet. Sobald dein iPhone die Nacht ausgewertet hat, zeigt
Serena seinen Wert.“ (with a basis of an earlier night: „… · auf der Uhr geschätzt. Dein iPhone rechnet genauer:
Sobald es die Nacht ausgewertet hat, zeigt Serena seinen Wert.“), „… · vom iPhone berechnet.“, or „Aus deinem
Schlaftagebuch · …“; and, only when WidgetKit
reports no Serena complication, „Tipp: Leg die Komplikation „Schlafwert“ auf dein Zifferblatt. Dann steht dein
Wert dort, sobald die Nacht ausgewertet ist.“ From the evening start it says only „Deinen nächsten Schlafwert
siehst du am Morgen.“ A brief from an older build without the parts shows the header and the source.

**The rest of the watch**: the check-in (quality, energy, tags); habits; the alarm screen – the one place on the
watch where the alarm changes: the wake time for that morning in 5-minute steps, applied only with „Um 06:30
wecken“, „Wie im Wochenplan“, the „Wecker an“ switch, and the footer „Weckzeiten für jeden Tag und das smarte
Wecken stellst du am iPhone im Tab „Wecker“ ein.“; the wake screen („Stopp“, „Schlummern“) with a slow haptic
ramp.

**Complications** (watch face and Smart Stack, no Buddy). „Schlafwert“ (`serena.brief`):

| Face | Circular | Corner | Inline | Rectangular |
|---|---|---|---|---|
| score | gauge 0–100 with the number | the number, curved, gauge label „Schlafwert“ | „Schlafwert 82 · Gut“ (or „Schlafwert 82“) | „Schlafwert“ / „82 Gut“ / „7 h 12 min geschlafen“ |
| pending | „–“ | moon, „Schlafwert folgt“ | „Schlafwert folgt“ | „Schlafwert“ / „Wird ausgewertet …“ / „Wecker 06:30“ |
| missing | moon | „Kein Schlafwert“ | „Kein Schlafwert“ | „Schlafwert“ / „Kein Schlafwert“ / „Zuletzt 78 · Mo.“ (or the alarm) |
| evening | moon | „Licht aus 22:30“ | „Licht aus 22:30“ | „Heute Nacht“ / „Licht aus 22:30“ / „Wecker 06:30“ |
| night | moon | „Gute Nacht“ | „Gute Nacht“ | „Heute Nacht“ / „Gute Nacht“ / „Wecker 06:30“ (without one „Im Bett seit 22:41“) |
| empty | moon | „Schlafwert“ | „Noch kein Schlafwert“ | „Schlafwert“ / „Noch keine Aufzeichnung“ / the alarm |

The rectangular's last row says „Kein Wecker“ without an alarm.

„Wecker“ (`serena.watch.alarm`) shows this morning's number in the first 3 hours after the wake-up (after the
stop the next alarm is a day away), otherwise the alarm while one is ahead; without one, the number only on
`.score`, otherwise „Kein Wecker“ with the moon.

- The number, the gauge, the time asleep and an older night's line are `.privacySensitive()`. In Always On the
  gauge turns white and dimmer; nothing animates.
- Timeline: one entry now and one at each face change of the next 24 hours (`faceChanges`), plus the alarm and
  lights-out (+ 60 s), at least 5 minutes apart; rebuilt at the first face change, or after 6 hours when nothing
  changes. The watch app reloads them whenever the brief it publishes has changed.
- Smart Stack relevance: highest in the 3 hours after waking with the score, then around the alarm (± 45 min),
  while the score is on its way, in the evening.

**Widgets** (iPhone): last night, next alarm, bedtime; the most important job only, no Buddy. Widgets and
complications read the same slimmed brief (`SerenaBrief.forWidgets()`, [APP_ARCHITECTURE.md](APP_ARCHITECTURE.md)).

## 6. States

| State | What the screen shows |
|---|---|
| Empty | „Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt.“ with „Abendroutine öffnen“ (and „Nacht eintragen“ on Heute). No invented data |
| Incomplete night | „Für diese Nacht liegt noch keine vollständige Aufzeichnung vor.“ → „Angaben ergänzen“ |
| Only time in bed | „Für diese Nacht liegt nur die Zeit im Bett vor (Quelle) – ohne Schlafzeit gibt es keinen Schlafwert.“ |
| Not measured | „Nicht gemessen“ / „Wachphasen nicht gemessen“ instead of a rating |
| Not current | the last values with their time; the Buddy's data-status line |
| Calibrating | „Lernt noch“ while the typical range is still being learned |
| No Health access | the purpose explained; the diary works without it |
| Saved | the result after the store confirmed it („Deine Schlafnotiz ist gespeichert.“) |
| Save failed | „Das Speichern hat nicht geklappt. Deine Eingabe ist noch da.“ → „Erneut speichern“ |
| Night | static; „Gute Nacht“, „Ich bin wach“; no Buddy, no celebration |

## 7. Accessibility

- **Dynamic Type** everywhere: text styles, `@ScaledMetric` for large values, no fixed heights; rows and
  button pairs stack vertically at the accessibility sizes; the Buddy shrinks to 64 pt and then hides.
- **VoiceOver**: the Buddy tile is hidden; every custom graphic has a label or is hidden; charts carry a
  text summary; a value is read with its unit and period as one element; status is always text as well
  as colour; „Hinweis ausblenden“ is labelled.
- **Touch targets** at least 44 × 44 pt (`Spacing.touch`).
- **Reduce Motion**: rings and charts appear in their final state; no tilt, no scale; transitions off.
- **Contrast**: text at least 4.5:1 on its surface (the token pairs in §2); data colours never as text;
  text on `actionFill` is `actionForeground`.
- **Keyboard and focus** (iPad, Mac): the shortcuts in §4; the focus ring uses `focus`.
- **Haptics**: light on taps that change data; none in the night views beyond the vendored „Gute Nacht“
  toast.

## 8. Words

German is Serena's primary language (development language `de`); every UI string is written in German
first. Code identifiers, code comments, logs and these docs stay English.

**Tone.** Informal "du", calm, warm, short, concrete verbs. Austrian formats (de_AT) in plain standard
German without regional slang. No hype words, no medical claims, no guilt, no invented familiarity, no
routine emojis. Write German the way a native speaker says it: plurals ("1 Nacht" / "2 Nächte"), genders
and cases must read right in every variant of a templated sentence. Quotes inside UI text use „…“ ("Tippe
auf „Ins Bett“"); menu commands that open a sheet end in " …" ("Nacht eintragen …").

**Numbers and times** (de_AT): decimal comma ("7,9"), durations "7 h 57 min" and "45 min", clock times 24 h
("22:54"), a space before % ("92 %"), a true minus sign ("−1 h 6 min"), German weekday and month names
("So., 22. Nov.", "Sonntag, 22. November", Austrian "Jänner" / "Jän."), thousands with a dot ("10.000").
Units: heart rate "S/min" (Schläge pro Minute), breathing "Atemzüge/min", HRV "ms". The formatters use fixed
German names instead of locale data, so iPhone, Watch and the Linux tests produce the same text
(`SerenaFormat`; `AlarmPlanner.relativeDay` uses its `dayTitle`).

**Sensitive content.** No sleep guarantee, no diagnosis of a sleep disorder, no medication advice.
Persistent problems are put in context with a suggestion to seek professional advice. A score never
becomes an instruction to act against how you feel („Wenn du noch nicht müde bist, darf es auch etwas
später werden.“).

### Microcopy (handoff)

| Occasion | Text | Action | Where |
|---|---|---|---|
| Empty view | Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt. | Abendroutine öffnen | Heute, Nächte |
| Re-entry | Du kannst heute wieder mit einer kleinen Abendroutine beginnen. | Abendroutine öffnen | Buddy row |
| Missing data | Für diese Nacht liegt noch keine vollständige Aufzeichnung vor. | Angaben ergänzen | Heute (morning) |
| Confirmed success | Deine Schlafnotiz ist gespeichert. | Ansehen | Heute card after a note |
| Offer an explanation | Die Nacht ist erfasst. Möchtest du den Verlauf ansehen oder eine kurze Notiz ergänzen? | Details ansehen | Buddy row (morning) |
| Stale data | Die angezeigten Daten sind noch nicht aktuell. Den letzten Stand findest du bei der Quelle. | Datenstand ansehen | Buddy row |
| Input kept | Das Speichern hat nicht geklappt. Deine Eingabe ist noch da. | Erneut speichern | Schlafnotiz, check-in, night editor |
| Fewer hints | Du kannst die Buddy-Hinweise jederzeit leiser stellen. | Einstellungen | Buddy row, once |
| Correction | Danke, ich verwende die korrigierte Angabe. | – | in Core for a later confirmed correction; not shown in 1.0 |
| Evening (Serena) | Deine Abendroutine ist bereit, wann immer du magst. | Abendroutine öffnen | Buddy row (evening) |
| Presence footer (Serena) | Leise blendet den Buddy aus. Alle Funktionen bleiben gleich. | – | Einstellungen |

The handoff's onboarding sentence („Begleitet einen ruhigen Tagesabschluss und hilft, den eigenen Schlaf
nachvollziehbar einzuordnen.“) describes the product; its "Buddy not reachable" text is not used, because
Serena 1.0 has no in-app AI. Core keeps these texts in `BuddyCopy` and tests them.

**Never say** (`BuddyCopy.bannedPhrases`, checked in tests): „Du hast mich enttäuscht“, „Schon wieder
versagt“, „Du musst für mich weitermachen“, „Garantiert klappt das“, „Ich weiß genau, wie du dich fühlst“.
Also never:

- dramatise sleep debt, or add pressure before sleep: no debt, bank or points in the evening
  (`BuddyCopy.isCalmForEvening`);
- claim a light sleep phase or a reliable wake moment the watch can't show. Smart wake says what the watch
  noticed: movement or a rising pulse;
- celebrate loudly or brightly at night;
- confirm anything before it is saved.

### Word list – use exactly these

| Sleep | German |
|---|---|
| Sleep score | Schlafwert |
| Sleep need | Schlafbedarf ("Schlafbedarf heute Nacht") |
| Sleep debt (≥ 0) | Schlafschuld ("Schlafschuld (14 Nächte)"); verbs: ausgleichen, not abbauen or zurückzahlen |
| Sleep bank (signed) | Schlafkonto – only for the signed bank |
| Time in bed | Zeit im Bett |
| Time asleep | Geschlafen (tile) / Schlafdauer |
| Deep / REM / Core sleep | Tiefschlaf / REM-Schlaf / Kernschlaf |
| Awake / In bed / Asleep (unspecified) | Wach / Im Bett / Schlaf |
| Efficiency | Schlafeffizienz |
| Continuity | Durchschlafen |
| Latency, time to fall asleep | Einschlafzeit |
| Timing | Schlafzeitpunkt |
| Night / Nap | Nacht / Nickerchen |
| Not measured | Nicht gemessen ("Wachphasen nicht gemessen") |
| Chronotype | Chronotyp |
| Social jetlag | Sozialer Jetlag |
| Regularity | Regelmäßigkeit |
| Body clock / Mid-sleep | innere Uhr / Schlafmitte |
| Awakening(s) | Wachphase(n) |
| Average | Durchschnitt as a label (not "Schnitt"); "im Schnitt" is fine in a sentence |
| What raises the score | Was deinen Schlafwert hebt |

| Body | German |
|---|---|
| Heart-rate dip | Herzfrequenz-Absenkung |
| HRV | HRV ("HRV im Schlaf") |
| Resting heart rate | Ruhepuls |
| Sleeping heart rate | Schlafpuls |
| Respiratory rate | Atemfrequenz |
| Blood oxygen | Blutsauerstoff (SpO₂) |
| Strain / load | Belastung |
| Energy / today's energy curve | Energie / Energie heute |

| Evening and waking | German |
|---|---|
| Wind-down, evening routine | Abendroutine ("Abendroutine ab 22:10", "Abendroutine öffnen", "Abendroutine erledigt") |
| Sleep note | Schlafnotiz ("Schlafnotiz hinzufügen") |
| Lights out | Licht aus |
| Bedtime / Target bedtime | Schlafenszeit / Ziel-Schlafenszeit |
| Wake time | Aufwachzeit |
| Alarm / Alarm time | Wecker / Weckzeit |
| Smart wake / Smart window | Smartes Wecken / Weckfenster |
| Snooze | Schlummern |
| Backup alarm (iPhone) | Reserve ("iPhone als Reserve") |
| Going to bed / I'm up (night button) | Ins Bett / Ich bin wach |
| Morning check-in | Morgen-Check-in |
| Your notes (night detail) | Deine Notizen |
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
| Locked (insights) | Noch gesperrt |
| Not enough nights yet | Noch zu wenige Nächte |
| Trends | Trends |
| Data status | Datenstand ("Datenstand ansehen") |

| App | German |
|---|---|
| Tabs | Heute · Nächte · Routine · Wecker |
| Add (the + sheet) | Neu |
| Buddy hints setting | Buddy-Hinweise: Ausführlich / Kompakt / Leise |
| Hide a hint | Hinweis ausblenden |
| Program / Guide / Audio guide | Programm / Anleitung / Audio-Anleitung |
| Routine / Habit | Routine / Gewohnheit |
| Settings | Einstellungen |
| Done / Cancel / Save | Fertig / Abbrechen / Speichern |
| Import / Row (import issues) | Importieren / Zeile |
| Today / Yesterday / Tomorrow / Tonight | Heute / Gestern / Morgen / Heute Nacht |
| Toasts after the night button | Gute Nacht / Guten Morgen |
| Deliver to Thalia / Hera | An Thalia liefern / An Hera liefern |

Serena has no recovery: "Erholung" appears only as an import category for programs and coach notes, and
in the Hera footer, where it is Hera's.

**Thalia exchange.** The strings Serena hands to Binisoft's Thalia are a fixed contract, not UI copy:
fact ids, metric ids, the unit "Uhrzeit", the habit titles "Rechtzeitig im Bett", "Schlafziel erreicht",
"Abendroutine erledigt", file names and JSON keys. Rewording the UI never changes them. The same holds for
the Hera file's keys ([HERA.md](HERA.md)).

## 9. Acceptance checklist

From the handoff, for every release that touches the UI (light, dark, large text, Reduce Motion,
VoiceOver, iPad sidebar):

- [ ] The Buddy is the approved tile: not redrawn, not mirrored, the crescent opens to the right, corners
      at 22.5 %; decorative for VoiceOver.
- [ ] At most one Buddy anchor per screen; none in sheets, tab bar, accessory, alarm screens, player,
      watch, widgets or complications.
- [ ] „Abendroutine öffnen“ is reachable directly on Heute and on the Routine tab.
- [ ] „Schlafnotiz hinzufügen“ works without any Buddy interaction.
- [ ] Data status, units and estimates are understandable; unmeasured parts say so.
- [ ] Active inputs, timers and key values stay free of the figure.
- [ ] „Leise“, Reduce Motion and the accessibility text sizes checked.
- [ ] No success gesture before a confirmed save; none at night.
- [ ] No dramatised sleep debt and no pressure before sleep (no debt, bank or points in the evening).
- [ ] No claim of a light sleep phase or a reliable wake moment.
- [ ] No loud or bright celebration at night; night views static.
- [ ] Text contrast at least 4.5:1; touch targets at least 44 pt.
