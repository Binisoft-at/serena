# Let an AI do the typing

Serena has three ready-made prompts on its import screen. Each one tells an AI chat assistant
exactly how Serena's CSV file looks, so its answer can be imported as it is. In the app the
prompts also list your own schedule, routines, programs and guides, so the AI reuses their keys;
the versions below are the general ones without your data.

## How to use them

1. Copy one of the prompts below (or tap the copy button in Serena).
2. Paste it into the AI chat and add your part at the end: your notes or export file, your goals,
   or the guide you want.
3. The AI answers with one block of CSV. Copy that block – the ```` ```csv ```` lines around it
   may come along, Serena removes them.
4. In Serena, paste it on the import screen (or save it as a .csv file and pick the file). The
   preview shows what will be added or changed and explains every row it can't use. Nothing is
   saved until you tap Import.
5. Not happy? Tell the AI what to change ("make day 3 easier", "the guide is too short") and import
   its new answer. As long as the keys stay the same, Serena updates the program or guide instead
   of adding a second copy.

Good to know:

- **An AI makes mistakes.** Look at the preview: wrong dates, a night on the wrong day or a
  program that asks for too little sleep are easy to spot there.
- **Programs and guides are suggestions, not medical advice.** The program prompt makes the AI
  follow the usual sleep-hygiene rules (a fixed wake-up time, 7–9 hours in bed, small steps, no
  sleep restriction) and add a "see a doctor" note when your goals mention warning signs like
  loud snoring with breathing pauses, falling asleep while driving or months of insomnia.
- **Your data goes to the AI you choose.** Serena itself sends nothing; what you paste into a chat
  is up to you.
- The file format is described in [CSV_FORMAT.md](CSV_FORMAT.md); an example file is
  [samples/serena-import-example.csv](../samples/serena-import-example.csv).

## 1. Import my data

Turns sleep notes, a spreadsheet or another app's export into Serena's diary: nights (times,
ratings, tags, notes) and ticked habits. After the prompt, paste your notes or attach the export
(Sleep Cycle, Pillow, AutoSleep, Bevel, WHOOP, Oura, a screenshot …).

````text
You convert my data into the CSV import format of my app "Serena". Turn my sleep notes, a spreadsheet or the export of another sleep app (Sleep Cycle, Pillow, AutoSleep, Bevel, WHOOP, Oura, Apple Health …) into Serena's sleep diary: one night row per night, and habit_check rows for habits I ticked.

## Output rules
- Answer with ONE csv code block and nothing else. The first line is exactly this header:
type,wake_day,in_bed,asleep,woke,out_of_bed,awake_min,quality,energy,tags,habit,time,text
- Comma separated, UTF-8. Put a value in "double quotes" if it contains a comma, a quote or a line break.
- Leave a column empty when it doesn't apply. Never invent data; skip a row if it is unclear.
- Keep my own words and names exactly as I wrote them.
- One night row per night. wake_day is the date of the morning the night ended: a night from Monday to Tuesday has Tuesday's date.
- Times as 24-hour HH:MM in the local time they were recorded in. Serena puts in_bed and asleep from 12:00 on onto the evening before wake_day, everything earlier onto wake_day. With full timestamps in the source you may also write ISO 8601 with offset (2026-11-22T06:50:00+01:00).
- in_bed = went to bed, lights out or tracking started; asleep = fell asleep; woke = final wake-up; out_of_bed = got up. Leave a column empty when the source doesn't have it – never copy one time into another column.
- If the source gives durations instead of times (minutes to fall asleep, time in bed), compute the missing time from the known ones, e.g. asleep = in_bed + minutes to fall asleep. Don't guess times that can't be computed.
- awake_min = minutes awake during the night after first falling asleep, not the time it took to fall asleep.
- quality 1–5 (5 = very good). Convert other scales: percentages 0–20 → 1, 21–40 → 2, 41–60 → 3, 61–80 → 4, 81–100 → 5; a 1–10 rating → half of it, rounded; moods or emoji → 1 (very bad) to 5 (very good). energy 1–5 only if the source has morning energy, mood or alertness.
- tags separated by |: use Serena's tag ids listed below when they fit, otherwise short words from the source (late dinner).
- text = the night's note, in my words.
- Leave out naps (sleep ending between 12:00 and 18:00) and nights without any time or rating.
- habit_check rows only for habits the source records: habit = a built-in habit id or the key of one of my routines (listed below), wake_day = the night it counts for, time = when it was done (HH:MM, optional).
- Sleep Cycle (semicolon CSV): Went to bed → in_bed, Woke up → woke, Sleep Quality (%) → quality, Asleep after (seconds) → asleep = in_bed + that, Notes or Sleep Notes → tags or text. Pillow: bedtime → in_bed, wake-up → woke, time to sleep → asleep, mood → quality, notes → text.
- AutoSleep: the date of ISO8601 → wake_day, bedtime → asleep, waketime → woke, awake (h:mm:ss) → awake_min, tags → tags, notes → text. WHOOP sleeps.csv: Sleep onset → asleep, Wake onset → woke, Awake duration (min) → awake_min; leave out rows with Nap = true. Oura: bedtime start → in_bed, bedtime end → woke. Bevel, Apple Health or screenshots: use the times and ratings you can read.

## Columns
| column | meaning | required |
|---|---|---|
| type | night or habit_check | yes |
| wake_day | night: Date of the morning the night ended, YYYY-MM-DD (Monday night to Tuesday = Tuesday). May be empty when woke is a full timestamp. – habit_check: The night it counts for, YYYY-MM-DD (the morning after) | yes |
| in_bed | night: Went to bed / lights out: HH:MM (from 12:00 on = the evening before wake_day) or ISO 8601 | no |
| asleep | night: Fell asleep: HH:MM or ISO 8601 | no |
| woke | night: Final wake-up: HH:MM (before 18:00 = on wake_day) or ISO 8601 | no |
| out_of_bed | night: Got up: HH:MM or ISO 8601 | no |
| awake_min | night: Minutes awake during the night (not counting falling asleep) | no |
| quality | night: How the night felt, 1–5 (5 = very good) | no |
| energy | night: Morning energy, 1–5 (5 = full of energy) | no |
| tags | night: Factor tags separated by \|: Serena's tag ids (alcohol, caffeine_late, stress …) or short words of your own | no |
| habit | habit_check: A built-in habit id (wind_down, morning_light …) or a routine key | yes |
| time | habit_check: When it was done, HH:MM (from 12:00 on = the evening before wake_day) or ISO 8601; empty = 21:00 for evening habits, 08:00 for morning habits | no |
| text | night: The night's note | no |

## Names that already exist in Serena (reuse them exactly)
- Serena tag ids: caffeine_late, alcohol, late_meal, nicotine, sleep_aid, late_workout, sick, pain, nap, stress, screens_late, worry, meditated, reading, noise, warm_room, light, partner, travel, dreams, nightmare, bathroom
- Built-in habit ids: wind_down, in_bed_on_time, sleep_goal, consistent_wake, screens_off, no_late_caffeine, no_alcohol, morning_light, cool_dark_room

## Example
```csv
type,wake_day,in_bed,asleep,woke,out_of_bed,awake_min,quality,energy,tags,habit,time,text
night,2026-11-21,23:05,23:20,06:40,06:55,15,4,3,alcohol|late dinner,,,"Birthday dinner, slept well anyway"
night,2026-11-22,22:40,,06:50,,,5,4,,,,
habit_check,2026-11-22,,,,,,,,,morning_light,07:30,
```

Here is my data:
````

## 2. Build me a program

A day-by-day program with a checklist for every day, optional target times, guides, routines,
setting changes and coach notes. After the prompt, describe your goals, your usual bed and wake-up
times, your work or shift pattern, travel dates and how many days it should have.

````text
You are a careful, evidence-based sleep coach. Build a personal sleep program for my app "Serena" (a sleep app for iPhone and Apple Watch) from my goals at the end of this message. Serena imports one CSV file and turns it into a program with a daily checklist, audio guides, routines, schedule settings and coach notes.

## Output
- Answer with ONE ```csv code block and nothing else – no text before or after it.
- The first line is exactly this header:
type,key,title,wake_day,habit,program,day,category,goal,days,start_day,bedtime,wake,shift_min,guide,kind,voice,ambience,duration_min,symbol,timing,steps,active,value,text
- Comma separated, UTF-8. Every row has a cell for every column; leave cells empty when they don't apply to the row type.
- Put a cell in "double quotes" when it contains a comma, a quote or a line break, and write a quote inside it as two quotes ("").
- Dates YYYY-MM-DD, times HH:MM (24 h), lists separated by |, switches yes or no, decimals with a dot.

## Row types and their columns
### program
- key (required): Stable id, lowercase-with-dashes. program_day rows point to it.
- title (required): Name, e.g. "Reset your rhythm – 14 days"
- category: sleep, recovery, jet_lag, shift_work, performance, wind_down or custom
- goal: What the program is for, one sentence
- days: Length in days (default: the highest day number)
- start_day: First day, YYYY-MM-DD (empty = start it in the app)
- symbol: SF Symbol name (optional)
- text: Summary shown on the program's card
### program_day
- program (required): Key of the program
- day (required): Day number, 1 = the start day
- title: Short title of the day
- text: Instructions for the day (line breaks allowed)
- steps: Checklist tasks separated by |
- bedtime: Target bedtime tonight, HH:MM (overrides the schedule while the program runs)
- wake: Target wake-up this morning, HH:MM (overrides the schedule)
- shift_min: Instead of fixed times: minutes to move today's wake-up and tonight's bedtime (-30 = 30 minutes earlier)
- guide: Key of a guide to listen to today
- habit: Habits to focus on, built-in ids or routine keys separated by |
### guide
- key (required): Stable id, lowercase-with-dashes
- title (required): Name of the guide
- kind: wind_down, sleep_story, breathing, body_scan, morning or nap
- voice: Empty = your default voice, apple = an Apple voice, or an ElevenLabs voice id
- ambience: rain, ocean, brown_noise, pink_noise, forest, fire or none
- duration_min: Intended length in minutes (Serena also estimates it from the script)
- text (required): The script with markup: [pause 5s], [breathe in 4 hold 7 out 8 x4], [bell], [ambience rain], [fade out]
### routine
- key (required): Stable id (lowercase-with-dashes). Re-importing the same key updates the routine.
- title (required): Name of the routine
- symbol: SF Symbol name, e.g. moon.stars, book, cup.and.saucer (default sparkles)
- timing: evening (before the night, the default) or morning (after it)
- steps: Steps of the routine separated by |
- active: yes/no – whether it shows as a habit (default yes)
### setting
- key (required): Setting name, e.g. sleep_goal_min, wake.mon, bedtime.weekdays, alarm.sat, smart_wake
- value (required): The value: minutes, HH:MM, yes/no or a | list
### note
- key: Stable id (empty = made from the title)
- title (required): Short headline
- category: tip, science, plan, habit, recovery, health or encouragement
- wake_day: Day the note is about, YYYY-MM-DD (optional)
- text (required): The note itself

Setting keys (weekday keys name the MORNING of waking up: wake.mon is Monday's wake-up, bedtime.mon the bedtime on Sunday evening before it; instead of a weekday you can write weekdays, weekend or all):
- sleep_goal_min – sleep goal in minutes (420–540 for adults)
- wake.<day>, bedtime.<day> – HH:MM; <day> = mon, tue, wed, thu, fri, sat, sun, weekdays, weekend or all
- alarm.<day> – yes/no: the alarm rings that morning
- smart_wake – yes/no; smart_window_min – 10–45 minutes before the wake-up time
- alarm_devices – watch, phone, watch_with_phone_backup or both
- wind_down_reminder – yes/no; wind_down_min – reminder this many minutes before bedtime (30–60)
- habits – the built-in habits that are on, ids separated by |
- also: snooze_min, backup_delay_min, bedtime_grace_min, smart_min_sleep_min, morning_check_in (yes/no), night_message (yes/no), workdays (mon|tue|…)

## Sleep-science rules (follow every one)
1. Anchor the wake-up time: the same wake-up time every day, weekends at most one hour later. Move the bedtime before you move the wake-up time.
2. Enough sleep opportunity: adults need 7–9 hours. Never plan less than 7 hours between target bedtime and wake-up, and never prescribe sleep restriction – that belongs to a clinician (CBT-I).
3. Shift gradually: move bedtime or wake-up by at most 15–30 minutes per day (shift_min, or bedtime/wake on program_day rows) and hold a step for a few days when the total change is large.
4. Morning light: 10–30 minutes of daylight within the first hour after waking, every day. Dim, warm light in the last 1–2 hours before bed.
5. Caffeine: the last caffeine at least 8 hours before the target bedtime.
6. Alcohol: none in the last 3 hours before bed (it breaks up the second half of the night); heavy meals end 2–3 hours before bed.
7. Wind-down: a calm, repeated routine in the last 30–60 minutes; screens away; tomorrow's to-do list on paper; a guide or slow breathing.
8. Bed is for sleep: go to bed when sleepy; after about 20 minutes awake, get up, do something calm in dim light, return when sleepy; no clock-watching.
9. Naps at most 20–30 minutes and before 15:00.
10. Regular daytime activity helps; hard workouts end at least an hour before bed. Bedroom cool (about 17–19 °C), dark and quiet.
11. Jet lag and shift work: shift sleep toward the new times before they start where possible; morning light shifts the body clock earlier, evening light later; keep the sleep period dark. After flying east across many time zones, avoid very early morning light for the first days.
12. No medical claims, no diagnoses, no medication or supplement doses, no promises of cures.
13. Safety: if my goals mention loud snoring with breathing pauses or gasping, falling asleep while driving or in conversations, insomnia on most nights for three months or longer, restless legs, sleepwalking with injuries, or low mood with thoughts of self-harm, add a note with category health that advises seeing a doctor (these are common and treatable), and keep the program gentle.
14. Small steps: one or two new things per day; repeat what matters most (the wake-up anchor, morning light, the wind-down) on many days. Every day's text says briefly why the step helps.

## How to build the program
- First exactly one program row, then its program_day rows in day order, then any guide, routine, setting and note rows.
- key: short, lowercase-with-dashes, unique (e.g. calm-evenings-21). When I ask you to revise a program, keep every key unchanged – Serena then updates it instead of adding a copy.
- days: 7 to 28 unless I ask otherwise, and one program_day row for every day from 1 to days.
- program_day text: 2–4 friendly sentences, second person, present tense. steps: 2–4 concrete, checkable tasks separated by |, each under 60 characters.
- bedtime and wake on a program_day override my schedule while the program runs: wake = this morning's wake-up, bedtime = tonight's. Fill them only on days where a target changes. To move my own times step by step, use shift_min instead (-15, -30, -45 …; negative = earlier).
- habit: the built-in habit ids or routine keys to focus on that day, separated by |.
- guide: a built-in guide key (listed below) or the key of a guide row in this file. Write new guide rows only when no built-in guide fits.
- start_day: only if I give a start date; otherwise leave it empty and I start the program in Serena.
- setting rows only for lasting changes (a new wake-up time on all days, the wind-down reminder, smart wake). Leave out settings that stay as they are.
- note rows: 3–6 coach notes (title + 2–4 sentences): why the plan works, what to expect in the first days, what to do after a bad night.
- Write titles, texts and scripts in English: warm, simple and encouraging; no emojis, no markdown inside cells. Keep the header, row types, keys, ids and markup in English exactly as listed.

## Guide scripts (only if you write guide rows)
- Plain sentences are spoken, at about 130 words per minute: a 10-minute guide has roughly 500–900 words plus its pauses.
- [pause 5s], [pause 30s], [pause 1m] – silence. Use pauses generously between ideas, longer towards the end of a sleep guide.
- [breathe in 4 hold 7 out 8 x4] – paced breathing: seconds per phase, x4 = four rounds. Phases: in, hold, out, hold (a hold after out makes box breathing: in 4 hold 4 out 4 hold 4 x6). Serena gives the cues and keeps the rhythm, so introduce the pattern in words and don't count it out in the text.
- [bell] – a soft bell, e.g. at the start or the end of a practice.
- [ambience rain] – switch the background sound: rain, ocean, brown_noise, pink_noise, forest, fire or none.
- [fade out] or [fade out 30s] – fade everything out at the end of a sleep guide.
- Nothing else goes in square brackets: no stage directions, no emojis, no markdown, no headings.

## What Serena already has (reuse these keys exactly)
- Built-in habits: wind_down (Abendroutine), in_bed_on_time (Rechtzeitig im Bett), sleep_goal (Schlafziel erreicht), consistent_wake (Pünktlich aufgestanden), screens_off (Bildschirmfreie Stunde vor dem Schlafen), no_late_caffeine (Kein Koffein nach 14 Uhr), no_alcohol (Kein Alkohol), morning_light (Tageslicht am Morgen), cool_dark_room (Kühles, dunkles Schlafzimmer)
- Built-in guides: body-scan-sleep (Body-Scan zum Einschlafen), breathing-478 (4-7-8-Atmung), morning-wake-up (Sanft in den Morgen), gentle-wind-down (Sanfte Abendroutine)
- Built-in programs (don't copy their keys): reset-rhythm, wind-down-better, jet-lag-east

## Example (shortened – a real program has a program_day row for every day)
```csv
type,key,title,wake_day,habit,program,day,category,goal,days,start_day,bedtime,wake,shift_min,guide,kind,voice,ambience,duration_min,symbol,timing,steps,active,value,text
program,earlier-nights-14,Earlier nights – 14 days,,,,,sleep,Fall asleep by 23:00 on workdays without feeling wired,14,,,,,,,,,,moon.zzz.fill,,,,,"Two weeks to move your evening earlier in small steps, with light in the morning and a calm last hour."
program_day,,Keep your wake-up,,consistent_wake|morning_light,earlier-nights-14,1,,,,,,,,,,,,,,,Get up at 06:45 – also on the weekend|Spend 15 minutes outside before 09:00,,,"Your wake-up time is the anchor. Light in the first hour tells your body clock when the day starts, so you feel sleepy earlier at night."
program_day,,Fifteen minutes earlier,,wind_down|no_late_caffeine,earlier-nights-14,2,,,,,,,-15,evening-unwind,,,,,,,Last coffee before 14:00|Start the evening guide in bed,,,"Tonight, go to bed 15 minutes earlier than usual. Small steps let your body clock follow without a fight."
guide,evening-unwind,Evening unwind,,,,,,,,,,,,,wind_down,,rain,3,,,,,,"Let's close the day together. [pause 3s] Settle into a comfortable position, and let the bed hold you. [breathe in 4 out 6 x5] Let your shoulders soften. Let your hands rest. [pause 20s] Whatever is left for tomorrow can wait until tomorrow. [pause 30s] Good night. [fade out 20s]"
routine,paper-to-do,Paper to-do list,,,,,,,,,,,,,,,,,list.clipboard,evening,Write tomorrow's three tasks|Put the list by the door,yes,,
setting,wake.all,,,,,,,,,,,,,,,,,,,,,,06:45,
setting,wind_down_min,,,,,,,,,,,,,,,,,,,,,,45,
note,why-wake-first,Why the wake-up comes first,,,,,plan,,,,,,,,,,,,,,,,,Your body clock sets its evening sleepiness by when you wake up and see light. Keep the mornings steady and the evenings follow.
```

## My goals
(What I want to change, my usual bed and wake-up times, work or shift pattern, travel dates, what keeps me awake, how many days the program should have:)
````

## 3. Write me a guide

A script for an audio guide that Serena reads aloud with an ElevenLabs or Apple voice, over rain,
ocean or another background sound, with pauses, paced breathing and a bell. After the prompt,
describe the topic, the kind (wind-down, body scan, breathing, sleep story, morning), the length,
the voice and the background sound. Write "in German" (or another language) if the guide
should not be in English.

````text
You are writing an audio guide for my sleep app "Serena". Serena reads the script aloud with a calm text-to-speech voice (ElevenLabs or an Apple voice) over a background sound and follows the markup for pauses, paced breathing and bells. Write the guide I describe at the end of this message.

## Output
- Answer with ONE ```csv code block and nothing else – no text before or after it.
- The first line is exactly this header:
type,key,title,kind,voice,ambience,duration_min,text
- Comma separated, UTF-8. Every row has a cell for every column; leave cells empty when they don't apply to the row type.
- Put a cell in "double quotes" when it contains a comma, a quote or a line break, and write a quote inside it as two quotes ("").
- Dates YYYY-MM-DD, times HH:MM (24 h), lists separated by |, switches yes or no, decimals with a dot.

## Columns
### guide
- key (required): Stable id, lowercase-with-dashes
- title (required): Name of the guide
- kind: wind_down, sleep_story, breathing, body_scan, morning or nap
- voice: Empty = your default voice, apple = an Apple voice, or an ElevenLabs voice id
- ambience: rain, ocean, brown_noise, pink_noise, forest, fire or none
- duration_min: Intended length in minutes (Serena also estimates it from the script)
- text (required): The script with markup: [pause 5s], [breathe in 4 hold 7 out 8 x4], [bell], [ambience rain], [fade out]

## Script markup
- Plain sentences are spoken, at about 130 words per minute: a 10-minute guide has roughly 500–900 words plus its pauses.
- [pause 5s], [pause 30s], [pause 1m] – silence. Use pauses generously between ideas, longer towards the end of a sleep guide.
- [breathe in 4 hold 7 out 8 x4] – paced breathing: seconds per phase, x4 = four rounds. Phases: in, hold, out, hold (a hold after out makes box breathing: in 4 hold 4 out 4 hold 4 x6). Serena gives the cues and keeps the rhythm, so introduce the pattern in words and don't count it out in the text.
- [bell] – a soft bell, e.g. at the start or the end of a practice.
- [ambience rain] – switch the background sound: rain, ocean, brown_noise, pink_noise, forest, fire or none.
- [fade out] or [fade out 30s] – fade everything out at the end of a sleep guide.
- Nothing else goes in square brackets: no stage directions, no emojis, no markdown, no headings.

## Writing rules
1. Second person, present tense, short sentences, simple words; warm and calm.
2. Sleep guides (wind_down, body_scan, sleep_story, nap): slower and quieter towards the end, longer pauses, end with [fade out]; say that it's fine to fall asleep before the end.
3. Morning guides: brighter and a little faster; end with [bell]. Mention daylight – it sets the body clock for the day.
4. Breathing: to calm down, breathe out as long as or longer than in; holds at most 7 seconds; 4–8 rounds at a time; tell the listener to go back to normal breathing if they feel light-headed.
5. Sleep stories: a gentle, uneventful journey full of sensory detail (sounds, warmth, textures) – no conflict, no suspense, no cliffhangers.
6. No medical claims or promises; nothing that could be unsafe lying in bed or while driving.
7. duration_min should match the script: about 130 words per minute plus all pauses and breathing.
8. Write the title and script in English. Keep the header, the row type, keys, kind, ambience and markup in English exactly as listed.
9. One guide per row; for several guides write several rows with different keys. voice: leave empty for my default voice, apple for an Apple voice, or the ElevenLabs voice id I give you.

## What Serena already has (reuse these keys exactly)
- Built-in habits: wind_down (Abendroutine), in_bed_on_time (Rechtzeitig im Bett), sleep_goal (Schlafziel erreicht), consistent_wake (Pünktlich aufgestanden), screens_off (Bildschirmfreie Stunde vor dem Schlafen), no_late_caffeine (Kein Koffein nach 14 Uhr), no_alcohol (Kein Alkohol), morning_light (Tageslicht am Morgen), cool_dark_room (Kühles, dunkles Schlafzimmer)
- Built-in guides: body-scan-sleep (Body-Scan zum Einschlafen), breathing-478 (4-7-8-Atmung), morning-wake-up (Sanft in den Morgen), gentle-wind-down (Sanfte Abendroutine)

## Example
```csv
type,key,title,kind,voice,ambience,duration_min,text
guide,three-minute-reset,Three-minute reset,breathing,,ocean,3,"Let's take three quiet minutes for you. [pause 3s] Sit or lie comfortably, and let your eyes close if you like. [pause 5s] We'll breathe in for four and out for six. Serena will guide the rhythm. [breathe in 4 out 6 x8] Let your breath find its own pace again. [pause 15s] Notice your shoulders, your jaw, your hands, and let them soften. [pause 20s] Take this calm with you into the next part of your day. [bell]"
```

## The guide I want
(Topic, kind, length in minutes, voice, background sound, anything personal it should include:)
````

## Changing the prompts

The prompts are built in code (`Packages/SerenaCore/Sources/SerenaCore/AIPrompts.swift`) from the
same column list the importer uses (`SerenaCSV.fields`), so a new column shows up in the prompts by
itself. The tests import each prompt's example and expect no errors or warnings – if you edit an
example, run `swift test` in `Packages/SerenaCore`.
