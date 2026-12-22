# Bericht: Serena liefert Thalia Schlaf-Daten (Auftrag §12)

Stand: Serena 1.0.0 (8), TestFlight. Die ausführliche Beschreibung steht in [THALIA.md](THALIA.md).

## Was gebaut ist und wo

- **Core** (`Packages/SerenaCore/Sources/SerenaCore/`)
  - `ExchangeFormat.swift`: Thalias Referenzdatei (Stand 1.17.0), unverändert kopiert.
  - `ThaliaFeed.swift`: Tatsachen je Aufwachtag und die refs aus Serenas Tagebuch und Programmen, dazu die fünf
    zusätzlichen Kennzahlen und die Programmtage.
  - `NightFlow.swift`: `NightFlow.nights`, die eine Nachtregel für Tagebuch, Analyse und Thalia. Behandelt
    Nickerchen, offene Nächte, Nächte in Teilen und Kopien von zwei Geräten.
  - `ThaliaExchangeWriter.swift`: Tagesdateien und `source.json`. Schreibt nur geänderte Tage, atomar, mit
    sortierten Schlüsseln und ohne `\/`. Ein Tag ohne Tatsachen bekommt `"facts":[]`, Dateien älter als 62 Tage
    werden gelöscht. Kann eine Tagesdatei nicht geschrieben werden, laufen die anderen Tage trotzdem weiter.
- **App**
  - `App/Sources/Services/ThaliaDelivery.swift`: Anstöße (eigenes Speichern 2 s entprellt, Ende des
    CloudKit-Imports, Vordergrund, Tageswechsel, Einstellungen, Start). Schreibt abseits des Main-Threads, danach
    einmal `at.binisoft.exchange.changed`. Fehler gehen ins Protokoll.
  - `App/Sources/AppModel.swift`: geschrieben wird nur aus dem echten Speicher, nie aus Demo-, Test- oder
    In-Memory-Speichern. Nie auf der Watch (`#if !os(watchOS)`).
  - `App/Sources/SettingsView.swift`: Abschnitt „Thalia“ mit „An Thalia liefern“ (Standard an, über iCloud
    synchronisiert) und „Zuletzt geschrieben: …“.
- **Tests**: `ThaliaExchangeTests.swift`, `ThaliaFactsTests.swift`, `ThaliaFilesTests.swift`,
  `ThaliaExtrasTests.swift`, `DiaryNightsTests.swift`, `Fixtures/exchange/` und `Fixtures/exchange-extras/`.
- **Entitlements**: unverändert, `Config/iOS/Serena.entitlements` hatte die Gruppe schon.

## Version

`1.0.0`, nicht erhöht (entschieden): 1.0 ist noch nicht im App Store, Thalia ist Teil von 1.0. `source.json`
meldet `appVersion` „1.0.0“, das Format bleibt `v: 1`.

## Tests und Prüfungen

- SerenaCore unter Linux: **392 Tests in 53 Suiten bestanden** (Stand nach dem App-Umbau), davon 50 für Thalia und die Nachtregel. Sie
  decken §10.1–10.9 ab, dazu Sommerzeit, Nickerchen, Nacht in Teilen, offene Nacht, zwei Geräte, eine
  fehlerhafte Tagesdatei, die zusätzlichen Kennzahlen und die Programmtage.
- Serenas Tagesdatei und `source.json` für die Beispielnacht sind **byte-gleich** mit Thalias Testdateien (in
  der kompakten Form des Austauschs). Dasselbe gilt für eine ganze Woche mit allen zusätzlichen Werten
  (`Fixtures/exchange-extras/`, Tag 2026-11-28). Alle Testdateien lesen sich mit `ExchangeReader`.
- Die App kompiliert am Mac (CI grün). Build 1.0.0 (8) mit diesem Stand ist in TestFlight, und die signierte
  `Serena.app` hat die App Group (Prüfung im TestFlight-Lauf).
- **Nicht geprüft** (braucht ein Gerät): der App-Group-Ordner auf dem iPhone, ob die Darwin-Benachrichtigung
  Thalia erreicht, der Sync des Schalters und ob Thalia 1.17.0 die Dateien übernimmt.

## Bundle-IDs mit der App Group `group.at.binisoft.shared`

- `at.binisoft.serena`: die einzige, die für Thalia schreibt.
- `at.binisoft.serena.widgets`, `at.binisoft.serena.watchkitapp` und `at.binisoft.serena.watchkitapp.widgets`
  haben die Gruppe schon für die Widgets; für Thalia ist dort nichts nötig.

## refs in `source.json`

Nur Art `"habit"`: die eingeschalteten eingebauten Gewohnheiten (Standard 3, höchstens 9) plus 1 je aktive eigene
Routine und 1 je gestartetes Programm (`program-<uuid>`). Kennzahlen haben keinen ref.

## Was Bini tun muss

- In Serena nichts: „An Thalia liefern“ ist standardmäßig an.
- Thalia (ab 1.17.0) auf jedem iPhone mit Serena einmal öffnen.
- Zeigt Serena unter Einstellungen → Thalia „Gemeinsamer App-Ordner fehlt“, bitte melden.
- Die Nachricht an Thalia weitergeben: Thalia nimmt die fünf neuen Kennzahlen in ihre Tabelle auf und schickt
  Serena die neue `ExchangeFormat.swift`. Bis dahin zeigt Thalia sie als „nicht verwendet“.

## Woher Serenas Nächte kommen

Nur aus Serenas eigenem Tagebuch: „Ins Bett“ / „Ich bin wach“ auf iPhone oder Watch, Stoppen des Serena-Weckers,
der Nacht-Editor, der Morgen-Check-in (nur die Bewertung) und der CSV-Import. **Nichts aus Apple Health**: Die
Health-Nächte liegen nur auf dem Gerät und werden nie gelesen, auch nicht, was Sleep Cycle oder andere Apps in
Apple Health schreiben. Eine Nacht, die man selbst als Datei importiert, gehört zum eigenen Tagebuch und kommt mit.
Der Nacht-Editor übernimmt keine Health-Zeiten mehr; an einem Tag, den nur Apple Health kennt, öffnet
„Bearbeiten“ den Check-in, der keine Zeiten schreibt.

## Kennzahlen und Gewohnheiten

- **Alle vier Kennzahlen**, jeweils nur, wenn Serena sie kennt: `sleep_h`, `bedtime`, `wake_time`,
  `sleep_quality`. Eine Nacht in Teilen ergibt eine `sleep_h` mit der Summe. Eine offene Nacht liefert nur
  `bedtime`, bis das Aufwachen bekannt ist. Ein Nickerchen (Ende zwischen 12 und 18 Uhr) liefert nichts.
- **Gewohnheiten** (`habit.done`), nur eingeschaltete und nur an Tagen, an denen sie erfüllt sind:
  - automatisch: `in_bed_on_time` „Rechtzeitig im Bett“, `sleep_goal` „Schlafziel erreicht“,
    `consistent_wake` „Pünktlich aufgestanden“ (standardmäßig aus)
  - abgehakt: `wind_down` „Abendroutine erledigt“, `screens_off`, `no_late_caffeine`, `no_alcohol`,
    `morning_light`, `cool_dark_room`
  - eigene Routinen: `routine-<uuid>` mit ihrem Namen
  - standardmäßig an: `wind_down`, `in_bed_on_time`, `sleep_goal`
- **Zusätzlich**, jeweils nur, wenn Serena den Wert kennt: `sleep_latency_min`, `awake_min`, `morning_energy`,
  `sleep_debt_h` (14 Tagebuch-Nächte gegen das Schlafziel, ab 7 Nächten), `bedtime_spread_min` (7 Nächte, ab 4)
  und erledigte Programmtage (`habit.done`, `program-<uuid>`, „Tag 3 von 7“). Genaueres in [THALIA.md](THALIA.md).

## `bedtime`

Das Einschlafen, wenn Serena es kennt (Editor mit „Einschlafzeit bekannt“ oder CSV-Spalte `asleep`), sonst „ins
Bett gegangen“. Beim Tippen auf „Ins Bett“, dem häufigsten Weg, ist es immer „ins Bett gegangen“.

## Schlafqualität

Keine Umrechnung: Serena bewertet schon mit 1–5 (5 = sehr gut). Der Wert geht unverändert durch, auf 1–5 begrenzt.
Ohne Bewertung gibt es keine Tatsache.

## Entscheidungen (Dezember 2026)

1. **Nächte aus dem CSV-Import:** werden weiter geliefert, sie stehen in Serenas Tagebuch.
2. **Version:** bleibt 1.0.0.
3. **Tagebuch und Thalia:** Das Tagebuch nutzt dieselbe Nachtregel wie Thalia (`NightFlow.nights`). Ein
   Nickerchen über 12 Uhr ersetzt die Nacht nicht mehr; zwei Schlafblöcke mit mehr als 3 h Pause sind eine Nacht.
4. **Mehr Werte an Thalia:** ja, alle fünf Kennzahlen und die Programmtage (Tabelle unten).

Erledigt: Die frühere Frage „Health-Zeiten im Nacht-Editor“ ist mit Variante A umgesetzt (siehe oben).

## Was Serena Thalia zusätzlich schickt

Die neuen Kennzahlen muss Thalia noch in ihre Tabelle aufnehmen. Programmtage (`habit.done`) versteht Thalia schon.

| Was | Kennzahl | Einheit | Stand |
|---|---|---|---|
| Einschlafdauer | `value` `sleep_latency_min` (last) | min | **geliefert** |
| Wach in der Nacht | `value` `awake_min` (last) | min | **geliefert** |
| Energie am Morgen (Check-in) | `value` `morning_energy` (last) | 1–5 | **geliefert** |
| Schlafschuld | `value` `sleep_debt_h` (last) | h | **geliefert**, nur aus Serenas eigenen Nächten |
| Regelmäßigkeit (Streuung der Einschlafzeit, 7 Tage) | `value` `bedtime_spread_min` (last) | min | **geliefert** |
| Programm-Tag erledigt | `habit.done`, ref `program-<uuid>` | – | **geliefert** |
| Entspannungsminuten | vorhandene Kennzahl `mindful_min` (sum) | min | nicht geliefert: Serena zeichnet das Abspielen nicht auf |
| Sanft geweckt | `habit.done`, ref `smart_wake` | – | nicht geliefert: bräuchte Binis OK |
| Schnarchminuten | `value` `snore_min` (sum) | min | nicht geliefert: Aufnahmen verlassen das Gerät nicht |
| HRV, Schlafwert | `value` `sleep_score` | Punkte | nein: aus Apple Health abgeleitet (§11) |
| Erholung | – | – | nein: Erholung gehört jetzt zu Hera, nicht zu Serena |
