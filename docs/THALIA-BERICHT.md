# Bericht: Serena liefert Thalia Schlaf-Daten (Auftrag §12)

Stand: Serena 1.0.0 (8), TestFlight. Die ausführliche Beschreibung steht in [THALIA.md](THALIA.md).

## Was gebaut ist und wo

- **Core** (`Packages/SerenaCore/Sources/SerenaCore/`)
  - `ExchangeFormat.swift`: Thalias Referenzdatei (Stand 1.17.0), unverändert kopiert.
  - `ThaliaFeed.swift`: Tatsachen je Aufwachtag und die refs aus Serenas Tagebuch. Behandelt Nickerchen, offene
    Nächte, Nächte in Teilen und Kopien von zwei Geräten.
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
- **Tests**: `ThaliaExchangeTests.swift`, `ThaliaFactsTests.swift`, `ThaliaFilesTests.swift` und
  `Fixtures/exchange/`.
- **Entitlements**: unverändert, `Config/iOS/Serena.entitlements` hatte die Gruppe schon.

## Version

`1.0.0`, nicht erhöht: 1.0 ist noch nicht im App Store, Thalia ist Teil von 1.0. `source.json` meldet
`appVersion` „1.0.0“.

## Tests und Prüfungen

- SerenaCore unter Linux: **315 Tests in 44 Suiten bestanden**, davon 27 für Thalia. Sie decken §10.1–10.9 ab,
  dazu Sommerzeit, Nickerchen, Nacht in Teilen, offene Nacht, zwei Geräte und eine fehlerhafte Tagesdatei.
- Serenas Tagesdatei und `source.json` für die Beispielnacht sind **byte-gleich** mit den Testdateien. Alle
  Testdateien lesen sich mit `ExchangeReader`.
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
Routine. Die vier Kennzahlen haben keinen ref.

## Was Bini tun muss

- In Serena nichts: „An Thalia liefern“ ist standardmäßig an.
- Thalia (ab 1.17.0) auf jedem iPhone mit Serena einmal öffnen.
- Zeigt Serena unter Einstellungen → Thalia „Gemeinsamer App-Ordner fehlt“, bitte melden.
- Die offenen Fragen unten entscheiden.

## Woher Serenas Nächte kommen

Nur aus Serenas eigenem Tagebuch: „Ins Bett“ / „Ich bin wach“ auf iPhone oder Watch, Stoppen des Serena-Weckers,
der Nacht-Editor, der Morgen-Check-in (nur die Bewertung) und der CSV-Import. **Nichts aus Apple Health**: Die
Health-Nächte liegen nur auf dem Gerät und werden nie gelesen. Der Nacht-Editor übernimmt keine Health-Zeiten mehr;
an einem Tag, den nur Apple Health kennt, öffnet „Bearbeiten“ den Check-in, der keine Zeiten schreibt.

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

## `bedtime`

Das Einschlafen, wenn Serena es kennt (Editor mit „Einschlafzeit bekannt“ oder CSV-Spalte `asleep`), sonst „ins
Bett gegangen“. Beim Tippen auf „Ins Bett“, dem häufigsten Weg, ist es immer „ins Bett gegangen“.

## Schlafqualität

Keine Umrechnung: Serena bewertet schon mit 1–5 (5 = sehr gut). Der Wert geht unverändert durch, auf 1–5 begrenzt.
Ohne Bewertung gibt es keine Tatsache.

## Offene Fragen

1. **Nächte aus dem CSV-Import an Thalia?** Sie können auch der Export einer anderen App sein.
   **A:** weiter liefern, sie stehen in Serenas Tagebuch (Empfehlung). **B:** nicht liefern.
2. **Version.** **A:** 1.0.0 bleibt (Empfehlung). **B:** 1.1.0.
3. **Tagebuch und Thalia in Randfällen gleich machen** (Nickerchen über 12 Uhr, zwei Schlafblöcke mit mehr als
   3 h Pause). **A:** Das Tagebuch nutzt dieselbe Regel wie Thalia, als kleiner Schritt nach 1.0 (Empfehlung).
   **B:** so lassen.
4. **Mehr Werte an Thalia** (siehe unten). Braucht auch eine Änderung in Thalia.

Erledigt: Die frühere Frage „Health-Zeiten im Nacht-Editor“ ist mit Variante A umgesetzt (siehe oben).

## Was Serena Thalia zusätzlich schicken könnte

Neue Kennzahlen müssen in Thalias Tabelle aufgenommen werden. Die `habit.done`-Vorschläge funktionieren schon heute.

| Was | Vorschlag | Einheit | Erlaubt? |
|---|---|---|---|
| Einschlafdauer | `value` `sleep_latency_min` (last) | min | ja, eigene Eingabe |
| Wach in der Nacht | `value` `awake_min` (last) | min | ja, eigene Eingabe |
| Energie am Morgen (Check-in) | `value` `morning_energy` (last) | 1–5 | ja, eigene Bewertung |
| Schlafschuld | `value` `sleep_debt_h` (last) | h | ja, nur aus Serenas eigenen Nächten |
| Regelmäßigkeit (Streuung der Einschlafzeit, 7 Tage) | `value` `bedtime_spread_min` (last) | min | ja |
| Programm-Tag erledigt | `habit.done`, ref `program-<uuid>` | – | ja |
| Entspannungsminuten | vorhandene Kennzahl `mindful_min` (sum) | min | ja, aber Serena zeichnet das Abspielen heute nicht auf; ein neues Feld wäre eine Schema-Frage |
| Sanft geweckt | `habit.done`, ref `smart_wake` | – | teilweise: braucht Binis OK, weil die Watch aus Bewegung und Herzfrequenz entscheidet |
| Schnarchminuten | `value` `snore_min` (sum) | min | nur mit Binis OK: Serena verspricht, dass Aufnahmen das Gerät nicht verlassen |
| Erholung, HRV, Schlafwert | `value` `recovery` / `sleep_score` | Punkte | nein: aus Apple Health abgeleitet (§11) |
