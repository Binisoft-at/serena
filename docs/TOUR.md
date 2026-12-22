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

| id | Title | Ticks off when |
|---|---|---|
| welcome | Willkommen bei Serena | „Los geht’s“ |
| need | Dein Plan für heute Nacht | the sleep-need breakdown is open |
| bed | Ins Bett | a night was started |
| alarm | Ein sanfter, smarter Wecker | the alarms sheet is open |
| night | Deine Nacht, erklärt | a night's detail is open |
| check-in | Ein Check-in in 20 Sekunden | a night got a morning rating |
| insights | Was deinen Schlaf beeinflusst | the insights sheet is open |
| recovery | Bereit für den Tag? | the Erholung tab is shown |
| library | Zur Ruhe kommen | the Bibliothek tab is shown |
| everywhere | Überall dabei | „Weiter“ |
| finish | Alles bereit | „Fertig“ |

## Adding a step for a new feature

1. Add a `TourStep` with `since: SerenaTour.version + 1` at the end of its topic, with a German `body`
   and a goal over `SerenaTourSnapshot` (add a field there if needed and fill it in `TourView`).
2. Bump `SerenaTour.version`.
3. Run the SerenaCore tests – they check the catalog.
4. People who took the tour before see only the new steps as „Neu in Serena“.
