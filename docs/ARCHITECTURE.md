# Serena – architecture

The full description – targets, data, services and the contracts between them – is in
[APP_ARCHITECTURE.md](APP_ARCHITECTURE.md). In short:

```
Packages/SerenaCore    sleep science and logic without Apple frameworks: scores, recovery, smart wake,
                       stories, insights, CSV import, Thalia exchange, tour catalog. Swift Testing, Linux CI.
Vendor/BinisoftKit     shared Binisoft building blocks (sync status, log, tour coach, import, theme).
Shared/                models and views compiled into the iPhone app and the watch app.
App/Sources            iPhone/iPad app: Heute Nacht, Schlaf, Erholung, Bibliothek; sheets; tour.
Watch/Sources          watch app: night button, smart alarm, check-in, habits.
Widgets/Sources        Home and Lock Screen widgets.
WatchWidgets/Sources   complications.
```

## Launch arguments (screenshots in CI)

`-Demo` (sample data in memory) with
`-DemoScreen tonight|sleep|night|night-vitals|trends|insights|recovery|library|alarms|check-in|create|import|settings`,
`-Tour`, `-TourStep <id>`, `-ResetTour`. Sheets open once the window is up (and, for a night, once the
analysis has one). The screens CI captures are listed in `Config/ci.env`.
