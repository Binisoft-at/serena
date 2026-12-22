# Serena – import and export

Import & Export lives in Settings, in the "+" sheet and behind the empty states ("Meine Daten
importieren"). It reads one CSV file that can hold diary nights, habit ticks, routines, programs
with their days, audio guides, settings and coach notes.

- **The format:** [CSV_FORMAT.md](CSV_FORMAT.md): every row type, column, value rule, the stable
  keys that make a second import of the same file change nothing, and a full example
  ([samples/serena-import-example.csv](../samples/serena-import-example.csv)).
- **Let an AI write it:** [AI_PROMPT.md](AI_PROMPT.md): the prompts the app copies ("Meine Daten
  importieren", "Ein Programm erstellen", "Eine Anleitung schreiben"), how to paste them into any AI and import the answer.
- **Preview first:** "3 neu · 1 geändert · 5 unverändert · 2 Einstellungen geändert · 1 übersprungen",
  the settings that change (old → new) and every problem with its spreadsheet row number. Nothing
  is saved before "Importieren".
- **Export** writes the same format, so a file can be edited in Numbers, Excel or by an AI and
  imported again.
- Everything is read on the device; Serena itself never talks to an AI in 1.0.

Code: `Packages/SerenaCore/Sources/SerenaCore/SerenaCSV*.swift` (parsing, preview, export) and
`AIPrompts.swift`; the app side is `App/Sources/ImportView.swift`, `App/Sources/AIPromptView.swift`
and `App/Sources/Import/`.
