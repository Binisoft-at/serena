# Serena – architecture

The full description – targets, data, navigation, services and the contracts between them – is in
[APP_ARCHITECTURE.md](APP_ARCHITECTURE.md). In short:

```
Packages/SerenaCore    sleep science and logic without Apple frameworks: the sleep score and its coach,
                       need and debt, rhythm and today's energy, smart wake, stories, insights, Buddy
                       messages, CSV import, Thalia exchange, the Hera files (sleep, wake-up) and the reader
                       of Hera's morning file, the wake-up signs, the night message, tour catalog. Swift
                       Testing, Linux CI.
Vendor/BinisoftKit     shared Binisoft building blocks (sync status, log, tour coach, import, toasts,
                       theme). Synced from the handbook; not edited here.
Shared/                models, the store, settings and the theme, compiled into the iPhone app and the
                       watch app.
App/Sources            iPhone/iPad app: the tabs Heute · Nächte · Routine · Wecker; sheets (Abendroutine,
                       Schlafnotiz, night detail, …); the Buddy tile; Thalia and Hera delivery; the
                       wake-up detection, the alarm's stop intent and Serena's message about the night
                       (iPhone); the notification router; tour.
Watch/Sources          watch app: last night's Schlafwert (reads its own sleep from Apple Health and scores
                       the night with the iPhone's score basis: WatchScoreEngine), night button, smart
                       alarm, check-in, habits; tells the iPhone about "Ich bin wach", check-ins and
                       "Ins Bett". No Buddy, no notifications.
Widgets/Sources        Home and Lock Screen widgets.
WatchWidgets/Sources   complications.
```

| Data | Where |
|---|---|
| Your own entries (diary, habits, routines, programs, guides) | SwiftData, private iCloud database |
| Settings | iCloud key-value store |
| Apple Health cache, night recordings | device-only, never iCloud |
| Watch: its Health reads; the iPhone's brief, the score bases and its own night | memory only; watch UserDefaults (device-only), never iCloud |
| Thalia exchange | App Group `…/Serena/exchange/` – only Serena's own diary, habits and programs |
| Hera sleep file | App Group `…/Serena/hera/sleep.json` – device-only, excluded from backup ([HERA.md](HERA.md)) |
| Hera wake-up file | App Group `…/Serena/hera/wake.json` – iPhone only, times of signs and the alarm plan, no Health value |
| Hera's morning file | App Group `…/Hera/morning.json` – Hera writes it, Serena only reads it |
| Wake-up state, the stop intent's inbox, the night message's record | device-only (UserDefaults, Application Support), never iCloud |
| Widget/watch brief | App Group `…/Serena/brief.json` – slimmed (`forWidgets`), excluded from backup |

Tapping the wind-down reminder (thread `serena.winddown`) opens the evening routine through
`NotificationRouter`. Tapping Serena's message about the night (thread `serena.night`, iPhone,
[NIGHT-MESSAGE.md](NIGHT-MESSAGE.md)) opens that night's detail; while Serena is open it goes only into the
list. There is no URL scheme; opened files go to the CSV import.

## Launch arguments (screenshots in CI)

`-Demo` (sample data in memory) with
`-DemoScreen tonight|tonight-evening|tonight-morning|tonight-night|tonight-empty|sleep|night|night-vitals|trends|insights|routine|alarms|evening-routine|sleep-note|check-in|create|import|settings`.
`library` is an alias for `routine`, `today` and `recovery` (old CI arguments) for `tonight`. `alarms` shows
the Wecker tab. Also `-Tour`, `-TourStep <id>`, `-ResetTour`. Sheets open once the window is up (and, for
a night, once the analysis has one). The screens CI captures are listed in `Config/ci.env`.
