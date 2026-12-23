# Serena's message about the night

A few minutes after waking, Serena can post one calm local notification on the iPhone: the sleep score, how long
and when you slept, and the sleep bank. Hera sends the one morning message in the normal case (agreed with Hera
on 23 Dec. 2026, [HERA.md](HERA.md)). Serena sends hers only when Hera's `morning.json` says Hera won't, and only
about sleep.

The wake-up it follows is described in [HERA.md](HERA.md#waking-up-wakejson): which signs count, the guards
against false wake-ups, the clears, the iPhone alarm's stop intent and the launch before the first unlock. The
rules here are pure Core code (`NightMessagePlan.decide`, `NightMessageText.make`), tested on Linux. The app
(`NightMessenger`) only fills their input from the app and iOS and applies the decision with
`UNUserNotificationCenter`.

## Who sends

Serena's own message needs all of these:

- **Hera doesn't send**: `HeraMorningReader.read` says `.serenaSends` (the decision table is in
  [HERA.md](HERA.md#heras-morningjson)). When Hera sends, Serena withdraws a pending message and plans none. When
  Hera's file is there but can't be read yet, Serena waits: nothing new, a pending request stays.
- **The setting** "Mitteilung zur Nacht" is on.
- **An iPhone**: an iPad would post a second message next to the phone's. The watch posts nothing; iOS mirrors the
  iPhone's notification to the watch when the iPhone is locked.
- **A real store**: never in the demo (`-Demo`), the tour's practice page, previews, tests, an in-memory store or
  a launch before the first unlock. Those don't touch the notification centre at all.
- **Permission**: notifications authorized, provisional or ephemeral.
- **A scored night for the day**: score, metrics and need of the analysed night whose wake day is today, never a
  cached older night. Without one nothing is planned; the next pass with data plans at once.

## When it goes out

The day is the calendar day of now. `deliverAt` (`NightMessagePlan.deliverAt`):

| The morning | `deliverAt` |
|---|---|
| A wake sign at `awakeAt`, Apple Health is the usual source | `awakeAt` + 30 min, the cap, until a Health read after the sign has found today's Health night: then the time of that read, so it goes out at once (nil trigger) with the new figures. A Health night read only before the sign (a glance at the phone in the night) doesn't count. |
| A wake sign at `awakeAt`, a diary user | `awakeAt` + 5 min, or + 20 min when today's Health night ended more than 40 min before `awakeAt` (Hera's rule) |
| No sign, but today's Apple Health night, ended from `morningStart` on | Health's final wake-up + 20 min, always quiet. Serena's own trigger only, never written to `wake.json`. A Health night that ended earlier (a partial read at a night-time unlock) gets no message. |
| The sign was cleared (watch snooze, back in bed within 3 h, "Widerrufen") | Nothing |

- **Apple Health is the usual source** when at least 3 of the 7 wake days before today have a Health night
  (`NightMessagePlan.healthIsUsual`). Then a first message with diary figures, which a later silent update
  would change, would make no sense: at the alarm stop the iPhone is usually locked and Health can't be read.
- **Never before `morningStart`** (`WakeRules.morningStart`: the alarm's smart window start or wake time, else
  the later of 05:00 and the plan's wake time − 60 min), also when a sign or Health says the night ended early.
- **Never earlier than now**: a past `deliverAt` means a nil trigger, delivered at once. Otherwise
  `UNTimeIntervalNotificationTrigger`, at least 1 s, counted from the moment the request is added.
- **The first delivery only before 14:00**, and only on the day's own date. Never for a nap: a nap has no night
  for the day.
- **At most one delivery per day**. After it only silent replacements follow.

### Loud or quiet

No sound, no badge, never `.timeSensitive`. The interruption level is `.passive` unless there is evidence the
person is up (`NightMessagePlan.isQuiet`):

- a sign that isn't an alarm stop (`button`, `checkIn`, `opened`);
- a successful Apple Health read after the sign (`AnalysisStore.lastSuccessfulRead`, when the read began). Health
  answers only while the iPhone is unlocked;
- Apple Health's final wake-up within 10 min after the sign (Health saw the person awake after it). A Health night
  that ended before the sign says nothing about after it.

Then it is `.active`: it lights the lock screen once. Someone who stopped the alarm and dozed off again isn't
woken by the screen and a tap on the wrist; a `.passive` message still waits in the lock screen's list. Without a
sign it is always `.passive`, and so is every silent replacement.

## The text

German as written in Austria, calm (`NightMessageText.make`):

```text
Schlafwert 82 · Gut
7 h 17 min geschlafen, Bedarf 8 h 15 min
23:12–06:49 · Apple Watch
Schlafkonto −2 h 28 min
```

- **Title**: "Schlafwert" with the score and its word (Ausgezeichnet / Gut / Mittel / Schwach).
- **Line 1**: time asleep and the night's need.
- **Line 2**: falling asleep to the final wake-up, and the source; "Schlaftagebuch" for a diary-only night.
- **Line 3**: the sleep bank as a plain signed amount with the typographic minus ("Schlafkonto −2 h 28 min",
  "Schlafkonto +25 min"), "Schlafkonto ausgeglichen" within ±15 min. Left out when the bank has no data.
- **Not in it**: "!", stages, light-sleep or smart-wake claims, recovery, coaching, "Schuld" or warnings. The need
  is the only target it names.

The text holds Apple Health values, so it lives only in the request iOS keeps on the device (and the paired
watch's mirror). Serena stores no copy and no hash of it.

## Identifiers, thread, category

| What | Value |
|---|---|
| Request identifier | `serena.night.<wakeDay>` (`NightMessage.identifier(day:)`): one per morning, so adding it again replaces the pending or delivered one instead of posting a second |
| Thread | `serena.night` (`NightMessage.threadIdentifier`) |
| Category | `serena.night`: no actions, `hiddenPreviewsBodyPlaceholder` "Deine Nacht", no options, so without previews the title, which holds the score, is hidden too. Registered next to any other categories. |
| userInfo | `wakeDay` (String, the wake day) and `deliverAt` (Double, seconds since 1970: the planned time, so the next pass can tell whether the pending request still goes out at the right time). A silent replacement carries `firstDeliveredAt` instead (Double: the day's first delivery, because iOS dates the replacement anew). |
| Sound, badge | none |

## Passes

There are no timers and no background fetch. Whenever Serena runs – the alarm's stop intent, a watch event, a
HealthKit delivery, an iCloud push, an opening – a pass schedules the request ahead with the best content at that
moment, and every later pass decides again.

- **Triggers**, each after 0.5 s of quiet: a wake sign or clear (`.serenaWakeChanged`), every recompute of the
  analysis (`.serenaAnalysisChanged`: Health, the diary, settings), every settings change, Serena coming to the
  front, and the day change.
- One pass at a time; a trigger during a pass runs another one after it. In the background a pass holds the
  background task "Night message" until it is done.
- **A pass**:
  1. reads Hera's `morning.json` off the main thread, only while the setting is on (without the App Group:
     Serena sends);
  2. asks iOS for the permission status, the day's pending request (title, body, interruption level, the planned
     time from userInfo) and the day's delivered notification (title, body, date);
  3. asks for provisional permission, which shows no prompt, when the status is undecided and there is
     something to send (the setting on, Hera not sending, a scored night today);
  4. fills `NightMessageInput` with the wake state of the day, the night, whether Health is the usual source, the
     last Health read, `morningStart`, `seenAt` and the record, and lets `NightMessagePlan.decide` choose;
  5. applies the decision, and removes pending night messages of other days (a clock or time-zone change): a
     message about an old night never comes late.

### The rules, in order

The first that applies decides (`NightMessagePlan.decide`):

1. A record of another day counts as none.
2. Learn what iOS did: a request that is no longer pending went out; one in Notification Center went out.
3. Not on (setting off, no iPhone, not a real store, notifications not allowed), Hera sends, or the day isn't
   today: withdraw what is pending, nothing new. Withdrawing is always safe.
4. **Seen** (below): before the delivery, withdraw and nothing more that day; after it, the silent replacements
   end. Without a sign: no message without a sign that day, but a sign later still plans it.
5. **Cleared** (watch snooze, back in bed within 3 h, "Widerrufen"): withdraw what is pending. A message that went
   out stays, and there are no more updates that day.
6. Hera's file can't be read: leave everything as it is until a pass can read it.
7. No scored night for the day: nothing.
8. **Gone out**: still in Notification Center with a different title or body → replace it silently. Swiped away
   or tapped → nothing; it never comes again.
9. **First delivery** at `deliverAt` (never before now), `.passive` unless the person is up, and only before
   14:00. A pending request with the same title, body, level and time (within 1 s, after the round trip through
   userInfo) stays; anything else is added again under the same identifier, which replaces it.

### Replacing and withdrawing

- **Pending**: re-added with the same identifier whenever the content, the level or the time changed (a Health
  read, a diary edit, a new score).
- **Silent replacement** of the delivered notification: the same identifier, a nil trigger, `.passive`, no sound.
  Only while it is still in Notification Center and its title or body differ, at most 6 times, within 3 h of the
  first delivery and before 18:00. Hourly heart-rate deliveries would otherwise keep re-posting it. iOS dates
  each replacement anew, so the replacement carries the first delivery in userInfo (`firstDeliveredAt`).
- **Never a second delivery**: a delivered message is never taken back. After the delivery a clear removes only
  what is pending and stops the updates; withdrawing and sending again would make two messages.
- **Withdrawn** (pending only): the setting off, notifications off, Hera sends, seen before the delivery, cleared
  before the delivery. Pending messages of other days are removed by every pass.

### Seen in Serena

If the person has the night in front of them in Serena, a message about it only repeats what they saw:

- At the first touch in Serena (a tap or a scroll, in front with the window up) the app calls
  `NightMessenger.markSeen(day:at:)`. Time in front alone never counts: the shortest Auto-Lock is 30 s, and
  "Nie" exists. Until Serena resigns active, every pass while Serena is in front and the day's scored night
  exists sets `seenAt` to now. So it also counts when the night is scored only after the opening (the opening
  ended the diary night, Health was read).
- **Before the delivery**: `seenAt` at or after the sign → the pending message is withdrawn and the day is marked
  seen: no message later that day. Opening Serena in the morning, which may itself be the wake sign `opened`,
  therefore means no message that day once the night is scored.
- **Without a sign**: `seenAt` after Health's wake-up and from `morningStart` on means no Health-only message
  (`seenWithoutSign`). It doesn't count once a sign comes – the person may have gone back to sleep – so the sign
  still plans the message.
- **After the delivery**: `seenAt` after the first delivery ends the silent replacements.
- `seenAt` itself is kept in memory only; the record keeps the result (`seen`, `seenWithoutSign`).

## What Serena keeps

`NightMessageRecord` in UserDefaults.standard (`serena.nightMessage.state.v1`), device-only, never the synced
settings: `day`, `scheduled`, `delivered`, `replaceCount`, `seen` and `seenWithoutSign`. Flags and a counter only: no text, no hash
of it, and no time, because a planned time can be Apple Health's wake-up + 20 min and the device backup must not
carry Health values. The times a pass needs come from iOS each time (the pending request's userInfo, the
delivered notification's date).

- `.schedule` and `.replaceDelivered`: the record is saved only after the request was added. When adding fails,
  the old one stays, so the next pass tries again.
- `.withdrawPending`: the record is saved first, then the request is removed. A crash in between leaves it
  pending, and the next pass decides again.
- Otherwise it is saved when it changed. It decodes leniently, so an older build's record still reads.

Logs (category `notifications`) name the day and the action, never a value or a time of the night.

## The setting

Einstellungen → Morgen → **Mitteilung zur Nacht** (`SerenaSettings.nightMessage`), iPhone only, on by default.
It is a preference, synced in the settings JSON through iCloud key-value storage like `heraDeliver`; the message
and its record never leave the iPhone. CSV key `night_message` (`yes`/`no`). An older build that rewrites the
synced settings drops the key, and newer builds then read the default, on.

Footer on the iPhone (after the check-in's text):

> Kurz nach dem Aufwachen schickt dir Serena eine Mitteilung zu deiner Nacht: Schlafwert, wie lange du geschlafen
> hast und wie viel Schlaf du brauchst, wann du geschlafen hast und dein Schlafkonto. Hast du dir die Nacht davor
> schon in Serena angesehen, kommt keine. Ist in Hera die Morgen-Mitteilung eingeschaltet, kommt sie von Hera –
> Serena schickt dann keine eigene.

The check-in's text before it on the iPhone (the iPad keeps "Nach „Ich bin wach“ fragt dich Serena kurz, …"):

> Nach dem Aufwachen – mit „Ich bin wach“, dem Wecker oder wenn du Serena am Morgen öffnest – fragt dich Serena
> einmal kurz, wie du geschlafen hast und wie fit du dich fühlst.

Status line under the switch while it is on (`NightMessenger.statusText`; none when there is nothing to say):

- "Hera schickt dir die Mitteilung zu deiner Nacht."
- "Mitteilungen für Serena sind in den iOS-Einstellungen ausgeschaltet."
- "Die Mitteilung kommt leise in die Mitteilungszentrale. Erlaube Mitteilungen, damit sie auch auf dem
  Sperrbildschirm erscheint." (undecided or provisional), with the button **Mitteilungen erlauben** below it
  (`NightMessenger.mayAskForFullPermission`, `requestFullPermission()`): the switch is on by default, so the
  prompt needs a way other than turning it off and on.
- "Zuletzt: heute, 06:54" – only while a delivered message is still in Notification Center: Serena keeps no time
  of her own.
- In the demo: "In der Demo kommt keine Mitteilung."
- On an iPhone whose store fell back to memory: "Ohne festen Speicher kommt keine Mitteilung."

## Permission

- Turning the switch on, or **Mitteilungen erlauben**, while the status is undecided or provisional asks for
  `[.alert, .sound]` (`NightMessenger.requestFullPermission()`).
- `AlarmService.requestAuthorization()` asks for notifications when the wind-down reminder or the night message
  is on.
- A pass asks only for provisional permission, which needs no prompt and delivers quietly into Notification
  Center, and only once there is something to send. The status line says so.

## Tap and foreground

- **Tap**: `NotificationRouter` routes the thread `serena.night` to `AppModel.openNightDetail(day)`, which opens
  the night detail (`.nightDetail(day)`) of the message's own wake day. The router takes the day as a plain
  String (userInfo `wakeDay`, else the identifier) before it hops to the main actor. A tap that launched the app
  waits for the window (`pendingNightDetail`), also across the reopen after a launch before the first unlock.
  Without a day it opens the latest night; while the tour is open it opens nothing.
- **Foreground**: `willPresent` returns `[.list]` for the night thread (Serena is already in front; a banner would
  repeat what it shows) and `[.banner, .list]` for everything else.

## Background launches

The stop intent, a watch message, a HealthKit delivery or an iCloud push can launch Serena in the background.
The services that need no window start right after launch (`AppModel`), so such a launch does the whole update:
the sign, the diary close, one Health read, `wake.json` and the night message. Each part holds its own background
task ("Wake", "Health", "Health observer", "Hera", "Thalia", "Night message", "Night sounds"); they share iOS's
budget of about 30 s per background launch. While the iPhone is locked the Health read fails: the recompute runs
on the diary and the cache, and the unlock, the next opening or the next delivery read again.

## Code

| Where | What |
|---|---|
| `Packages/SerenaCore/Sources/SerenaCore/NightMessage.swift` | `NightMessage` (identifiers, thread, category, userInfo keys), `NightMessageText`, `NightMessageRecord`, `NightMessageInput`, `NightMessageAction`, `NightMessagePlan` |
| `Packages/SerenaCore/Sources/SerenaCore/HeraMorningReader.swift` | Who sends (`morning.json`) |
| `Packages/SerenaCore/Sources/SerenaCore/WakeSignals.swift` | The wake sign the message follows, `WakeRules.morningStart` |
| `App/Sources/Services/NightMessenger.swift` | The passes, iOS, the record, the category, the status line, permission |
| `App/Sources/Services/NotificationRouter.swift` | The tap route and `[.list]` in the foreground |
| `App/Sources/AppModel.swift` | Creates and starts it; `openNightDetail(_:)`; `markSeen` at the first touch |
| `App/Sources/SettingsView.swift` (`SettingsMorningSection`) | The switch, its footer, the status line and "Mitteilungen erlauben" |
| `App/Sources/Services/AnalysisStore.swift` | `lastSuccessfulRead`, `refreshForWake(at:)` |

## Tests (Core)

`swift test --package-path Packages/SerenaCore`, clock Europe/Vienna:

- "Night message text": the exact title and body of the fixture night (7 h 17 min, 8 h 15 min, 23:12–06:49,
  −2 h 28 min with the typographic minus); "Schlaftagebuch", +25 min, ausgeglichen, no bank; nothing without
  score, metrics or need; calm (no banned phrases, no "!", none of Leichtschlaf, Tiefschlaf, REM, Erholung); the
  identifiers.
- "Night message timing": + 5 / + 20 / the + 30 cap, Health-only + 20, never before `morningStart`; `.active` only
  with evidence of being up; the trigger delay; when Health is the usual source.
- "Night message plan": ahead or when due; who sends; only for the day's scored night; nothing new from 14:00; a
  pending request replaced only when something changed; Health users wait for their Health night; the
  Health-only morning; silent replacement, its limits and 18:00; the 3 h from the first delivery; gone from
  Notification Center never comes again; seen before and after the message; seen before any sign doesn't cancel
  the day; cleared before and after the message; a record of another day; never a second delivery; the record
  stores no text and no time.
- "Settings decoding": `nightMessage` defaults to on; the JSON and CSV round trips of `night_message`.

## Device checks

No app test target: these are checked by hand on a device. Note the result and the date here.

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Serena force-quit, iPhone locked: stop the AlarmKit alarm on the lock screen | The intent runs (log categories `alarms`, `wake`); the alert stops once; the diary night ends at the stop time; `wake.json` appears within seconds with `"by":"alarmPhone"`; the Darwin notification is posted. `isDiscoverable = false` doesn't block the intent. Also when stopped from the Apple Watch's mirror of the iPhone alarm. | not run yet |
| 2 | Restart overnight, don't unlock, stop the iPhone alarm (B1); also a first launch ever before any unlock | The alert stops; no service starts; no alarm is cancelled or rescheduled; the sign waits in the inbox. After the unlock and opening Serena: the night ends at the stop time and `wake.json` follows. | not run yet |
| 3 | A slow or throwing `perform()` (B2); does AlarmKit call the intent again when the app calls `stop(id:)` itself? | The alert stops anyway; a second call is a harmless duplicate | not run yet |
| 4 | Alarms armed by the build before `configVersion` 2 | Armed again once in the foreground with the stop intent, only rings more than 30 min ahead; the log line "iPhone alarms with the stop intent: …" | not run yet |
| 5 | Let an iPhone alarm ring out untouched; press the side or volume button while it rings | A system timeout or a silenced alert must not count as a sign | not run yet |
| 6 | Watch alarm stopped with the iPhone locked and Serena not running; also through the system alarm alert with the watch app not in front | `sendMessage` wakes Serena in the background (or `transferUserInfo` at the next launch): the iPhone backup is cancelled, `wake.json` has `"by":"alarmWatch"` | not run yet |
| 7 | Serena force-quit: a watch `sendMessage` or a HealthKit delivery | Does it still launch Serena? | not run yet |
| 8 | Locked iPhone at the stop | The Health read fails; diary user: the message at + 5 min; Health user: it waits up to + 30 min and goes out once Health is read after the unlock (or is silently replaced); Health-only morning: after the unlock | not run yet |
| 9 | Notifications | No sound; the first delivery lights the lock screen only with evidence of being up; the update is passive, keeps its place and appears on the watch while the iPhone is locked; with previews off "Deine Nacht" and no title; a silent replacement keeps `firstDeliveredAt`, so no replacement comes more than 3 h after the first delivery | not run yet |
| 10 | Tap on the message, also from a cold start and right after a launch before the first unlock | The night detail of that day; in the foreground only in the list | not run yet |
| 11 | `morning.json`: `sends:true` from Hera; the file deleted; `writtenAt` 4 days old; Hera's protection while locked | No Serena message; Serena's message; Serena's message; readable in a locked background launch once Hera uses "until the first unlock" | not run yet |
| 12 | Unlock at 05:30 straight into Serena with an open night and put the phone down (B3); also Auto-Lock 30 s and "Nie" | No sign and no "seen" without a touch in Serena, none before `morningStart`; scrolling and tapping still work as before (the touch observer takes part in no gesture) | not run yet |
| 13 | "opened" at 06:00 on a weekend with a plan of 06:30 and no alarm | Toast "Guten Morgen – Nacht um 06:00 beendet" with "Widerrufen"; the undo reopens the night and clears `awakeAt` | not run yet |
| 14 | "Ins Bett" for a nap at 10:30 (B4) | `awakeAt` and a delivered message stay | not run yet |
| 15 | Snooze on the watch; a snooze delivered by `transferUserInfo` after the stop (B5) | `awakeAt` is removed from `wake.json`, `nextAlarm` is the snooze end, the pending message is withdrawn; the late snooze is ignored | not run yet |
| 16 | Sleep Focus active at `deliverAt`; Low Power Mode; the iPhone off the charger | The message still comes (quietly) | not run yet |
| 17 | Watch haptic for the `.active` iPhone notification without a sound; the `.passive` replacement on the watch | – | not run yet |
| 18 | Provisional permission asked from a background launch | Quiet delivery into Notification Center; the status line says so | not run yet |
| 19 | "An Hera liefern" off, or the `<group>/Hera` folder removed; an iPad | Both files are gone; the iPad writes no `wake.json` and posts no message | not run yet |
| 20 | Hera deleted while another Binisoft app keeps the App Group (I7) | `morning.json` stays; Serena sends again after 3 days | not run yet |
| 21 | Demo (`-Demo`) and the tour | Nothing written, nothing scheduled | not run yet |
| 22 | A locked launch that iOS keeps alive after the unlock without a window | At the unlock (`protectedDataDidBecomeAvailable`), the next activation or the next stop intent the model is opened on the real store without a window: the inbox is drained, `wake.json` follows. Check that UserDefaults read the real values in that same process (else a fresh process is needed). | not run yet |
| 23 | Simulator | `cat "$(xcrun simctl get_app_container booted at.binisoft.serena group.at.binisoft.shared)/Serena/hera/wake.json"` shows the file | not run yet |

## Known limits

- A pending request can fire between a pass reading it and adding new content. Right before the add the pass
  checks again that it is still pending; if it went out, nothing is added and another pass decides. What is left
  is the moment between that check and the add.
- If a sign comes after a clear that followed the delivery, the delivered text isn't corrected.
- HealthKit may stay readable for a moment after the iPhone is locked; a read right after a lock-screen stop then
  counts as being up, and the message is `.active`.
- "Zuletzt: …" disappears once the person clears the message from Notification Center.
