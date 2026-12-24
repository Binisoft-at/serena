# Serena – architecture

The full description – targets, data, navigation, services and the contracts between them – is in
[APP_ARCHITECTURE.md](APP_ARCHITECTURE.md). In short:

```
Packages/SerenaCore    sleep science and logic without Apple frameworks: the sleep score and its coach,
                       Heute's score texts (HomeScore, NightTopics, ScoreOverview), need and debt, rhythm and
                       today's energy, smart wake, stories, insights, Buddy messages, reports and short
                       questions (TrendReports, BuddyQuestions, QuestionLog), the routine checklist, the
                       one-morning alarm draft, CSV import, Thalia exchange, the Hera files (sleep, wake-up)
                       and the reader of Hera's morning file, the wake-up signs, the night message, tour
                       catalog. Swift Testing, Linux CI.
Vendor/BinisoftKit     shared Binisoft building blocks (sync status, log, tour coach, import, toasts,
                       theme). Synced from the handbook; not edited here.
Shared/                models, the store, settings and the theme, compiled into the iPhone app and the
                       watch app.
App/Sources            iPhone/iPad app: the tabs Heute · Nächte · Routine · Wecker (the only place alarms
                       change); sheets (Abendroutine with steps to tick, Schlafnotiz, night detail, Bericht,
                       a morning's alarm, …); the Buddy tile, its report and short questions; Thalia and
                       Hera delivery; the wake-up detection, the alarm's stop intent and Serena's message
                       about the night (iPhone); the notification router; tour.
Watch/Sources          watch app: last night's Schlafwert (reads its own sleep from Apple Health and scores
                       the night with the iPhone's score basis: WatchScoreEngine), night button, smart
                       alarm, check-in, habits with routine steps, the Buddy's short question and „Deine
                       Woche“ (texts from the iPhone's brief); tells the iPhone about "Ich bin wach",
                       check-ins, "Ins Bett" and answers. No Buddy figure, no notifications.
Widgets/Sources        Home and Lock Screen widgets.
WatchWidgets/Sources   complications.
```

| Data | Where |
|---|---|
| Your own entries (diary, habits, routines, programs, guides) | SwiftData, private iCloud database |
| Settings (incl. „Kurze Fragen“, muted questions, the report day) | iCloud key-value store |
| The Buddy's question log, report and notice days, Heute's „Verlauf“ segment | iPhone UserDefaults, device-only |
| Apple Health cache, night recordings | device-only, never iCloud |
| Watch: its Health reads; the iPhone's brief (with the Buddy's question and week), the score bases, its own night, the question answered there | memory only; watch UserDefaults (device-only), never iCloud |
| Thalia exchange | App Group `…/Serena/exchange/` – only Serena's own diary, habits and programs |
| Hera sleep file | App Group `…/Serena/hera/sleep.json` – device-only, excluded from backup ([HERA.md](HERA.md)) |
| Hera wake-up file | App Group `…/Serena/hera/wake.json` – iPhone only, times of signs and the alarm plan, no Health value |
| Hera's morning file | App Group `…/Hera/morning.json` – Hera writes it, Serena only reads it |
| Wake-up state, the stop intent's inbox, the night message's record | device-only (UserDefaults, Application Support), never iCloud |
| Widget/watch brief | App Group `…/Serena/brief.json` – slimmed (`forWidgets`, never the Buddy's part), excluded from backup |

Tapping the wind-down reminder (thread `serena.winddown`) opens the evening routine through
`NotificationRouter`. Tapping Serena's message about the night (thread `serena.night`, iPhone,
[NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)) opens that night's detail; while Serena is open it goes only into the
list. There is no URL scheme; opened files go to the CSV import.

## Launch arguments (screenshots in CI)

`-Demo` (sample data in memory) with
`-DemoScreen tonight|tonight-evening|tonight-morning|tonight-night|tonight-empty|tonight-trend|sleep|night|night-vitals|trends|insights|routine|alarms|alarm-edit|evening-routine|sleep-note|check-in|create|import|settings|report`.
`library` is an alias for `routine`, `today` and `recovery` (old CI arguments) for `tonight`. `alarms` shows
the Wecker tab, `alarm-edit` one morning's alarm over it, `tonight-trend` Heute scrolled to „Verlauf“,
`report` the 7-day Bericht. Also `-Tour`, `-TourStep <id>`, `-ResetTour`. Sheets open once the window is up
(and, for a night, once the analysis has one). The screens CI captures are listed in `Config/ci.env`
(`SCREENSHOT_SCREENS`, with `tonight-trend`; the watch's `home` in `WATCH_SCREENS`).
