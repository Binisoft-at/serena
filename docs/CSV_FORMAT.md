# Serena CSV format (v1)

One CSV file can hold everything Serena can import: diary nights, habit ticks, your own routines,
programs with their days, audio guides, settings and coach notes. Serena **exports the same
format**, so you can export, edit in Numbers or Excel (or let an AI edit it) and import again.
Another AI can write it too – see [AI_PROMPT.md](AI_PROMPT.md).

A complete example with every row type: [samples/serena-import-example.csv](../samples/serena-import-example.csv).
The code is in `Packages/SerenaCore/Sources/SerenaCore/SerenaCSV*.swift` (`SerenaCSV.fields` is the
column list the prompts are built from).

## How an import works

1. Serena reads the file and shows a **preview**: "12 neu · 2 geändert · 30 unverändert · 3 Einstellungen
   geändert · 1 übersprungen", the settings that will change (old → new), and every problem with its row
   number and reason ("Zeile 4: quality 7 liegt außerhalb von 1–5 – auf 5 gesetzt"). Column names, row
   types and values stay English in these messages, as they are written in the file. Rows are numbered as a spreadsheet shows them: the header is row 1, blank rows
   count, a cell with line breaks stays in one row. Nothing is saved before you tap Import.
2. Every record has a **stable key**, so importing the same file twice changes nothing, and a
   changed file updates instead of duplicating:

   | Row type | Matched by |
   |---|---|
   | `night` | `wake_day` (one diary night per morning) |
   | `routine` | `key` (without a key: the title) |
   | `habit_check` | `habit` + `wake_day` |
   | `program` | `key`; its `program_day` rows by `program` + `day` |
   | `guide` | `key` |
   | `note` | `key` (without a key: made from the title) |
   | `setting` | `key` |

3. **An empty cell keeps what is there.** An import adds and changes, it never deletes. To remove
   something, delete it in Serena.
4. Times are compared to the minute (a CSV has no seconds): a night you tapped at 23:10:41 stays
   unchanged when the file says 23:10.
5. New nights get the origin "Imported". Nights, routines and the rest that already exist keep
   their id and origin – only the values in the file change.
6. **Errors** skip their row (the preview says why). **Warnings** import the row with a small fix,
   e.g. "quality 7 is outside 1–5 – set to 5".

## Reading rules (lenient on purpose)

- The first line is the header. Column order doesn't matter, upper/lower case and spaces don't
  matter ("Wake Day" = `wake_day`), unknown columns are ignored (the preview names them), missing
  columns are empty.
- Many other names work as well: `date` → `wake_day`, `lights off` → `in_bed`, `fell asleep` →
  `asleep`, `notes` / `script` / `instructions` / `summary` / `body` → `text`, `tasks` → `steps`,
  `soundscape` → `ambience`, `icon` → `symbol` … (`SerenaCSV.aliases`).
- Separator: comma, semicolon, tab or `|` – detected from the header line. UTF-8, UTF-16 and the
  Excel encodings are read. Quote a cell with commas, quotes or line breaks: `"Hello, world"`; a
  quote inside a cell is doubled: `""`.
- A ```` ```csv ```` code fence and chatter around it (as AIs like to add, also an answer cut off
  before its closing fence), Excel's `sep=;` line and lines starting with `#` before the header are
  removed. Without a fence, lines before the first line that names two of Serena's columns are
  skipped. Rows whose `type` starts with `#` are comments.
- Without a `type` column (or with an empty type) Serena guesses the type from the filled columns
  and says so.

### Values

| Kind | Write | Also understood |
|---|---|---|
| Date | `2026-11-22` | `2026-1-5`, `22.11.2026`, `2026/11/22`, the date part of a timestamp |
| Time | `23:10`, `06:50` (24 h) | `6:50`, `23.10`, `2310`, `11:10 pm` |
| Moment | `2026-11-22T06:50:00+01:00` (ISO 8601 with offset) | `2026-11-22T06:50+01:00`, `…Z`, Apple Health's `2026-11-22 06:50:00 +0100`; without an offset (`2026-11-22 06:50`, `22.11.2026 06:50`) the local time |
| Yes/no | `yes`, `no` | `true/false`, `1/0`, `on/off`, `ja/nein`, `x` |
| Number | `12.5` | German decimal comma `12,5` (quote it in a comma file), `12 min` |
| List | `a\|b\|c` | for tags also `a;b` or `a, b`; `none` = an empty list (settings) |

## Row types and their columns

Every row has a `type`: `night`, `routine`, `habit_check`, `program`, `program_day`, `guide`,
`setting` or `note`. Columns a type doesn't use stay empty.

### night – a night of your diary

| Column | Meaning |
|---|---|
| `wake_day` | **Required.** Date of the morning the night ended (Monday night to Tuesday = Tuesday). May be empty when `woke` is a full timestamp – then Serena takes the date from it. |
| `in_bed` | Went to bed / lights out. |
| `asleep` | Fell asleep. |
| `woke` | Final wake-up. |
| `out_of_bed` | Got up. |
| `awake_min` | Minutes awake during the night, not counting the time to fall asleep. |
| `quality` | How the night felt, 1–5 (5 = very good). |
| `energy` | Morning energy, 1–5. |
| `tags` | Factor tags separated by `\|`: Serena's tag ids (`caffeine_late`, `alcohol`, `late_meal`, `nicotine`, `sleep_aid`, `late_workout`, `sick`, `pain`, `nap`, `stress`, `screens_late`, `worry`, `meditated`, `reading`, `noise`, `warm_room`, `light`, `partner`, `travel`, `dreams`, `nightmare`, `bathroom`), their titles, or your own words ("late dinner" becomes a tag of its own). |
| `text` | The night's note. |

**Which day a clock time belongs to** (Serena's rule: a night belongs to the morning it ends):
`in_bed` and `asleep` from 12:00 on are on the evening before `wake_day`, earlier times on
`wake_day` itself (`00:20` = after midnight). `woke` and `out_of_bed` before 18:00 are on
`wake_day`. For anything unusual (a day sleeper falling asleep at 09:00 the day before) write the
full moment `2026-11-21T09:10:00+01:00` – Serena's export does that by itself. Clock times are
clock times also on the nights daylight saving time starts or ends: `06:50` is 06:50 on that
morning's clock.

A night must have at least one time, rating, tag or note, and its times must be in order
(in bed ≤ asleep < woke ≤ out of bed, at most 20 hours).

### routine – your own routine (shows up as a habit)

| Column | Meaning |
|---|---|
| `key` | **Required** (or a title). Stable id such as `evening-journal`. Serena's export writes `routine-<id>`. |
| `title` | **Required** for a new routine. |
| `symbol` | SF Symbol name (`book.closed`, `moon.stars` …); default `sparkles`. |
| `timing` | `evening` (before the night, default) or `morning` (after it). |
| `steps` | The steps, separated by `\|`. |
| `active` | `yes`/`no` – whether it shows as a habit (default yes). |

### habit_check – a habit you ticked for a night

| Column | Meaning |
|---|---|
| `habit` | **Required.** A built-in habit id (`wind_down`, `in_bed_on_time`, `sleep_goal`, `consistent_wake`, `screens_off`, `no_late_caffeine`, `no_alcohol`, `morning_light`, `cool_dark_room`), its title, or a routine's key (from this file or already in Serena). |
| `wake_day` | **Required.** The night it counts for (the morning after). |
| `time` | When you did it. Evening habits: from 12:00 on = the evening before `wake_day`. Morning habits: before 18:00 = on `wake_day` (a walk at 12:30 still counts for that morning). Empty = 21:00 the evening before for evening habits, 08:00 for morning habits. Without `wake_day`, a full moment decides the night by the same rule. |

A `habit_check` of a routine with steps stands for the whole routine: Serena ticks its steps for that night too,
so it counts as done (a routine with steps is done exactly when all its steps are). The export writes no step
ticks, only the routine's own tick.

### program – a program (a few days to a few weeks of daily steps)

| Column | Meaning |
|---|---|
| `key` | **Required.** Stable id, e.g. `steady-mornings-7`. Task ids are made from it (`steady-mornings-7-d2-t1` = day 2, task 1), so keep it when you revise a program. |
| `title` | **Required** for a new program. |
| `category` | `sleep`, `recovery`, `jet_lag`, `shift_work`, `performance`, `wind_down` or `custom`. |
| `goal` | One sentence: what it is for. |
| `days` | Length in days (default: the highest day number). |
| `start_day` | First day (`YYYY-MM-DD`). Empty = you start it in Serena. |
| `symbol` | SF Symbol name (optional; default from the category). |
| `text` | Summary for the program's card. |

### program_day – one day of a program

| Column | Meaning |
|---|---|
| `program` | **Required.** The program's key (`key` works too). |
| `day` | **Required.** Day number; 1 = the start day. |
| `title` | Short title of the day. |
| `text` | Instructions (line breaks allowed). |
| `steps` | Checklist tasks, separated by `\|`. |
| `bedtime` | Tonight's target bedtime, `HH:MM`. |
| `wake` | This morning's target wake-up, `HH:MM`. |
| `shift_min` | Instead of fixed times: move today's wake-up and tonight's bedtime by this many minutes against your own schedule (`-30` = 30 minutes earlier). |
| `guide` | Key of a guide for the day (from this file, your guides or the built-in ones). |
| `habit` | Habits to focus on: built-in ids or routine keys, separated by `\|`. |

While a program runs its targets **override your schedule** for the alarm and the bedtime
reminder: the wake-up of a morning comes from that day's row, the bedtime of a night from the row
of the day before (the evening). A one-off alarm change you make in Serena still wins. Serena
warns when `shift_min` jumps more than 60 minutes from one day to the next – the body clock
follows about 30–60 minutes a day at most – and when one day's `bedtime` and the next day's `wake`
leave less than 7 hours in bed (adults need 7–9 hours; sleep restriction belongs to a clinician).

### guide – an audio guide

| Column | Meaning |
|---|---|
| `key` | **Required.** Stable id, e.g. `lake-evening`. |
| `title` | **Required** for a new guide. |
| `kind` | `wind_down`, `sleep_story`, `breathing`, `body_scan`, `morning` or `nap`. |
| `voice` | Empty = your default voice; `apple` = an Apple voice; anything else = an ElevenLabs voice id. |
| `ambience` | Background sound: `rain`, `ocean`, `brown_noise`, `pink_noise`, `forest`, `fire` or `none`. |
| `duration_min` | Intended length in minutes. Serena estimates the real length from the script and warns when they differ by more than 30 % (at least 2 minutes). |
| `text` | **Required.** The script, with the markup below. |

**Script markup**

- Plain sentences are spoken. Serena estimates about **130 words per minute** (calm narration).
- `[pause 5s]`, `[pause 1m]`, `[pause 1m30s]`, `[pause]` (2 s) – silence; at most 10 minutes each.
- `[breathe in 4 hold 7 out 8 x4]` – paced breathing: seconds per phase and `x4` rounds. Phases
  are `in`, `hold`, `out` and a second `hold` (after breathing out, e.g. box breathing
  `in 4 hold 4 out 4 hold 4 x6`). Also `in 4 out 6 for 2m` (as many rounds as fit) and
  `4 times`. Serena turns each phase into a timed step with its cue.
- `[bell]` – a soft bell (4 s).
- `[ambience rain]` – switches the background sound.
- `[fade out]` or `[fade out 30s]` – fades out (default 20 s).
- Anything else in square brackets is left out with a warning.

For the voice, the spoken text is cut into pieces of at most **2,500 characters** at sentence ends;
each piece has a content hash, so its audio is generated once and reused until its words change.

### setting – one setting

`key` and `value`. Weekday keys name the **morning** you wake up, as Serena's schedule does:
`wake.mon` is Monday's wake-up, `bedtime.mon` the bedtime on Sunday evening before it. Instead of a
weekday you can write `weekdays`, `weekend` or `all` (`wake.weekdays`, `alarm.weekend`).

| Key | Value |
|---|---|
| `sleep_goal_min` | Sleep goal in minutes (240–720); `7.5h` or `7:30` also work. |
| `wake.<day>` | Wake-up time `HH:MM`. |
| `bedtime.<day>` | Target bedtime `HH:MM` (the evening before that morning). |
| `alarm.<day>` | `yes`/`no`: the alarm rings that morning. |
| `smart_wake` | `yes`/`no`. |
| `smart_window_min` | Smart window before the wake-up time, 0–45 minutes. |
| `smart_min_sleep_min` | No smart wake before this much sleep, 0–720 minutes. |
| `alarm_devices` | `watch`, `phone`, `watch_with_phone_backup` or `both`. |
| `backup_delay_min` | The iPhone backup rings this long after the watch, 1–30 minutes. |
| `snooze_min` | Snooze length, 1–30 minutes. |
| `wind_down_reminder` | `yes`/`no`. |
| `wind_down_min` | Wind-down reminder this long before bedtime, 0–180 minutes. |
| `bedtime_grace_min` | Bedtime still counts as on time this long after the target, 0–120 minutes. |
| `morning_check_in` | `yes`/`no`. |
| `night_message` | `yes`/`no`. Serena's own message about the night (iPhone only; only when Hera doesn't send one). |
| `habits` | The built-in habits that are on, ids separated by `\|` (custom routines are `routine` rows); `none` turns all off. |
| `workdays` | Workdays, e.g. `mon\|tue\|wed\|thu\|fri`; `none` for no workdays. |

The preview lists only settings whose value really changes. A setting that can't be read is an
error for its row; the other settings still apply.

### note – a coach note or tip

| Column | Meaning |
|---|---|
| `key` | Stable id (empty = made from the title). |
| `title` | **Required.** Short headline. |
| `category` | `tip`, `science`, `plan`, `habit`, `recovery`, `health` (talk-to-a-doctor hints) or `encouragement`. |
| `wake_day` | The day it is about (optional). |
| `text` | **Required.** The note. |

## Export

Serena's export writes all of the above in this format (UTF-8, comma, every column, in the order
of `SerenaCSV.columns`): settings, routines, programs with their days, guides, nights, habit checks,
notes. Times are written as `HH:MM` when the import puts them back on the same minute, otherwise as
full ISO timestamps. An untouched export imports as "all unchanged". Nights from Apple Health are
not part of it – only Serena's own diary.

## Example

```csv
type,key,title,wake_day,in_bed,asleep,woke,quality,tags,habit,time,program,day,steps,shift_min,kind,ambience,duration_min,value,text
setting,wake.weekdays,,,,,,,,,,,,,,,,,06:45,
routine,evening-journal,Evening journal,,,,,,,,,,,Three good things|Tomorrow's first task,,,,,,
night,,,2026-11-22,22:30,22:50,07:05,4,alcohol|late dinner,,,,,,,,,,,One glass of wine with dinner.
habit_check,,,2026-11-22,,,,,,evening-journal,22:15,,,,,,,,,
program,steady-mornings-7,Steady mornings – 7 days,,,,,,,,,,,,,,,,,One week of the same wake-up time.
program_day,,A little earlier,,,,,,,consistent_wake,,steady-mornings-7,3,Last coffee before 14:00,-15,,,,,Move today's wake-up and tonight's bedtime 15 minutes earlier.
guide,short-rest,Short rest,,,,,,,,,,,,,breathing,ocean,2,,"Let's rest for a moment. [breathe in 4 out 6 x6] Good. [bell]"
note,light-first,Light comes first,2026-11-22,,,,,,,,,,,,,,,,Step outside in the morning – even on grey days.
```
