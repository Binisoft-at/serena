# Serena – tour

The interactive tour runs Serena's real screens on a practice store (in memory, six weeks of made-up
nights, never synced) with a coach card on top. Each step says why the feature is there and ticks itself
off once the practice page shows it was done. The catalog is
`Packages/SerenaCore/Sources/SerenaCore/SerenaTour.swift`; the coach card comes from BinisoftKit.

- Opens by itself **once after install**; after an update that added steps it shows only those as
  **„Neu in Serena“**; otherwise never by itself.
- Replay: Einstellungen → Serena-Tour.
- Buttons: „Los geht’s“ on the first step, „Überspringen“ until a step is done, then „Weiter“; „Fertig“
  on the last step.

## Steps

Tour version 2 (the tabs Heute · Nächte · Routine · Wecker). People who took version 1 see only
„Deine Abendroutine“ as „Neu in Serena“.

| id | Title | Since | Ticks off when (`SerenaTourSnapshot`) |
|---|---|---|---|
| welcome | Willkommen bei Serena | 1 | „Los geht’s“ |
| need | Dein Plan für heute Nacht | 1 | the sleep-need breakdown is open (`isNeedOpen`) |
| evening-routine | Deine Abendroutine | 2 | the evening routine is on screen: the „Abendroutine“ sheet, or the Routine tab with it on top (`isEveningRoutineOpen`) |
| bed | Ins Bett | 1 | a night was started (`nightStarted`) |
| alarm | Ein sanfter, smarter Wecker | 1 | the Wecker tab is shown (`isAlarmsOpen`) |
| night | Deine Nacht, erklärt | 1 | a night's detail is open (`isNightOpen`) |
| check-in | Ein Check-in in 20 Sekunden | 1 | a night got a morning rating (`checkIns` grew) |
| insights | Was deinen Schlaf beeinflusst | 1 | the insights sheet is open (`isInsightsOpen`) |
| library | Zur Ruhe kommen | 1 | the Routine tab is shown (`onLibrary`) |
| everywhere | Überall dabei | 1 | „Weiter“ |
| finish | Alles bereit | – | „Fertig“ |

The step ids stay stable across versions; the texts name the current tabs. The step „Bereit für den Tag?“
(recovery) is gone with version 2 – Serena no longer has an Erholung tab.

## Adding a step for a new feature

1. Add a `TourStep` with `since: SerenaTour.version + 1` at the end of its topic, with a German `body`
   and a goal over `SerenaTourSnapshot` (add a field there if needed and fill it in `TourView`).
2. Bump `SerenaTour.version`.
3. Run the SerenaCore tests – they check the catalog.
4. People who took the tour before see only the new steps as „Neu in Serena“.
