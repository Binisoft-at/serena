import SwiftUI
import SerenaCore

/// A short article in "Wissen".
struct LibraryArticle: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let symbol: String
    /// Reading time in minutes.
    let minutes: Int
    let summary: String
    let paragraphs: [String]
    /// The research it rests on, by author and year.
    let sources: String
}

/// "Wissen": what Serena measures and why, in short, plain articles with their sources.
enum LibraryLearn {
    static func article(_ id: String) -> LibraryArticle? { all.first { $0.id == id } }

    /// "Schlafdauer zählt 40": a score part with its weight, straight from Core so the article can't drift.
    private static func weight(_ factor: SleepScore.Factor) -> String {
        "\(factor.title) zählt \(Int(factor.weight.rounded()))"
    }

    static let all: [LibraryArticle] = [
        LibraryArticle(
            id: "two-process",
            title: "Schlafdruck und innere Uhr",
            symbol: "clock.arrow.circlepath",
            minutes: 3,
            summary: "Zwei Kräfte bestimmen, wann du müde wirst: der Schlafdruck und deine innere Uhr.",
            paragraphs: [
                "Schlafforscher beschreiben das Einschlafen seit den 1980er-Jahren mit dem Zwei-Prozess-Modell. Prozess S ist der Schlafdruck: Je länger du wach bist, desto stärker wird er. Ein Grund dafür ist der Botenstoff Adenosin, der sich während der Wachzeit im Gehirn ansammelt. Im Schlaf baut sich der Druck wieder ab, im Tiefschlaf am schnellsten.",
                "Prozess C ist deine innere Uhr. Sie sitzt im Zwischenhirn und läuft in einem Rhythmus von etwas mehr als 24 Stunden. Tageslicht, vor allem am Morgen, stellt sie jeden Tag neu. Die Uhr hält dich tagsüber wach, am stärksten in den Stunden vor deiner gewohnten Schlafenszeit, und öffnet in der Nacht das Tor zum Schlaf.",
                "Am besten schläfst du, wenn beides zusammenpasst: hoher Schlafdruck und eine Uhr, die auf Nacht steht. Ein langes Nickerchen am späten Nachmittag senkt den Schlafdruck, Koffein blockiert die Wirkung von Adenosin, und helles Licht am Abend schiebt die Uhr nach hinten. Alle drei können das Einschlafen verzögern.",
                "Was das für dich heißt: Steh möglichst jeden Tag zur ähnlichen Zeit auf, geh morgens ins Helle und dämpfe abends das Licht. Dann weiß deine innere Uhr, wann Nacht ist.",
            ],
            sources: "Borbély 1982; Lavie 1986; Porkka-Heiskanen et al. 1997; Czeisler et al. 1999; Borbély et al. 2016"
        ),
        LibraryArticle(
            id: "stages",
            title: "Schlafphasen",
            symbol: "waveform.path.ecg",
            minutes: 3,
            summary: "Leichter Schlaf, Tiefschlaf und REM wechseln sich in Zyklen von etwa 90 Minuten ab.",
            paragraphs: [
                "Eine Nacht besteht aus mehreren Schlafzyklen von etwa 90 Minuten, meist zwischen 70 und 120. In jedem Zyklus wechselst du zwischen leichtem Schlaf, Tiefschlaf und REM-Schlaf. Vier bis sechs Zyklen pro Nacht sind typisch.",
                "Leichter Schlaf (N1 und N2) macht ungefähr die Hälfte der Nacht aus. Er ist kein schlechter Schlaf: In N2 verarbeitet das Gehirn unter anderem, was du tagsüber gelernt hast.",
                "Tiefschlaf (N3) kommt vor allem in der ersten Nachthälfte. Puls und Atmung werden langsam und gleichmäßig, der Körper erholt sich, und der Schlafdruck sinkt. Bei Erwachsenen sind etwa 13 bis 23 % Tiefschlaf üblich. Mit dem Alter wird es langsam weniger.",
                "REM-Schlaf nimmt gegen Morgen zu. Das Gehirn ist dann sehr aktiv, die meisten lebhaften Träume entstehen hier, und die Muskeln sind fast ganz entspannt. Üblich sind etwa 20 bis 25 %.",
                "Kurze Wachphasen zwischen den Zyklen sind normal. An die meisten erinnerst du dich am Morgen nicht.",
                "Eine Uhr misst die Phasen nicht direkt, sie schätzt sie aus Bewegung und Herzschlag. Schlaf- und Wachphasen erkennt sie gut, die einzelnen Schlafphasen nur mäßig genau. Deshalb zählen die Phasen in Serenas Schlafwert nur wenig.",
            ],
            sources: "Ohayon et al. 2004; Fogel & Smith 2011; Carskadon & Dement 2017; de Zambotti et al. 2019; Chinoy et al. 2021"
        ),
        LibraryArticle(
            id: "sleep-score",
            title: "Wie Serena deinen Schlafwert berechnet",
            symbol: "gauge.with.dots.needle.67percent",
            minutes: 4,
            summary: "Fünf Teile, offen gewichtet: Schlafdauer, Durchschlafen, Schlafzeitpunkt, Tief- & REM-Schlaf und Einschlafzeit.",
            paragraphs: [
                "Dein Schlafwert von 0 bis 100 fasst eine Nacht in einer Zahl zusammen. Er besteht aus fünf Teilen, die du in der Ansicht der Nacht einzeln siehst. Jeder Teil bekommt selbst 0 bis 100 Punkte und zählt unterschiedlich viel.",
                "\(weight(.duration)) von 100: wie lange du geschlafen hast, gemessen an deinem Schlafbedarf für diese Nacht. Zu wenig Schlaf wirkt sich am stärksten auf den nächsten Tag aus, deshalb zählt die Dauer am meisten.",
                "\(weight(.continuity)): wie viel der Zeit im Bett du wirklich geschlafen hast, wie lange du nach dem Einschlafen wach warst und wie oft du aufgewacht bist. Es zählt nur, was gemessen wurde. Schreibt eine Quelle nur einen durchgehenden Schlafblock mit einer Zeit im Bett davor oder danach, steht bei der Nacht „Wachphasen nicht gemessen“, und hier zählt nur, wie viel der Zeit im Bett du geschlafen hast. Gibt es nur den Schlafblock selbst, steht „Nicht gemessen“, und dieser Teil fällt weg. Trägst du deine Wachzeit im Tagebuch als Summe ein, zählen Schlafeffizienz und Wachzeit, nicht wie oft du aufgewacht bist.",
                "\(weight(.timing)): ob die Mitte deiner Nacht nahe an deiner üblichen Schlafmitte lag und ob du ungefähr zu deiner gewohnten Zeit aufgewacht bist. Beim Aufwachen hast du 15 Minuten Spielraum. Üblich heißt: wie in deinen Nächten der zwei Wochen davor. Wenn du eine Zeit fürs Licht-aus festgelegt hast, zählt auch, ob du sie eingehalten hast.",
                "Früher ins Bett zu gehen kostet nie Punkte: Bist du zur gewohnten Zeit aufgewacht, zählt eine frühere Schlafmitte als pünktlich.",
                "\(weight(.depth)): deine Anteile an Tief- und REM-Schlaf im Vergleich zu üblichen Bereichen für dein Alter, Tiefschlaf zählt dabei etwas mehr. Im Tiefschlaf erholt sich vor allem der Körper, im REM-Schlaf der Kopf. Liegt ein Anteil deutlich darunter, kostet das schnell viele Punkte. Eine Uhr schätzt die Phasen nur, eine einzelne Nacht ist darum ungenauer als dein Verlauf über mehrere Wochen.",
                "\(weight(.latency)): 5 bis 20 Minuten bis zum Einschlafen sind ideal. Deutlich länger kann auf Unruhe hindeuten, sofortiges Einschlafen auf hohen Schlafdruck.",
                "Fehlt ein Teil, etwa die Phasen ohne Uhr, verteilt Serena sein Gewicht auf die anderen. Ab 85 Punkten heißt die Nacht „\(ScoreLabel.excellent.title)“, ab 70 „\(ScoreLabel.good.title)“, ab 55 „\(ScoreLabel.fair.title)“, darunter „\(ScoreLabel.poor.title)“.",
                "Serena rechnet auch deine früheren Nächte immer mit der aktuellen Formel. Ändert sich die Gewichtung, verschieben sich ältere Werte darum mit.",
                "Ab drei bewerteten Nächten in den letzten zwei Wochen kann dir Serena tagsüber unter „Nächte“ zeigen, was deinen Schlafwert am ehesten hebt – höchstens zwei Dinge, jeweils mit einem kleinen Schritt. \(ScoreCoach.selfDetermination)",
            ],
            sources: "Van Dongen et al. 2003; Ohayon et al. 2004; Ohayon et al. 2017; Phillips et al. 2017; Chinoy et al. 2021; Windred et al. 2024"
        ),
        LibraryArticle(
            id: "hrv-night",
            title: "HRV und Puls im Schlaf",
            symbol: "heart.text.square",
            minutes: 2,
            summary: "Dein Herz verrät viel darüber, wie ruhig deine Nacht war.",
            paragraphs: [
                "HRV steht für Herzfrequenzvariabilität: die kleinen Unterschiede in den Abständen zwischen zwei Herzschlägen. Ein ausgeruhter Körper hat meist eine höhere HRV, weil der Vagusnerv, der Nerv der Ruhe, den Herzschlag fein steuert. Stress, hartes Training, Alkohol oder eine beginnende Krankheit senken sie oft.",
                "HRV ist sehr persönlich. Ein Wert, der für dich gut ist, kann für jemand anderen niedrig sein. Serena vergleicht deshalb jede Nacht mit deinem eigenen typischen Bereich aus bis zu 30 früheren Nächten, nie mit anderen Menschen. Diesen Bereich zeigt Serena ab 5 Nächten.",
                "Auch dein Puls im Schlaf zeigt, wie ruhig die Nacht war. Normalerweise sinkt er 10 bis 25 % unter deinen Wert am Tag. Bleibt er höher, war die Nacht oft belastet, etwa durch spätes Essen, Alkohol, spätes Training oder eine beginnende Erkältung.",
                "Ein einzelner niedriger Wert ist kein Grund zur Sorge. Aussagekräftig ist der Verlauf über mehrere Tage. Und wie du dich fühlst, zählt genauso.",
            ],
            sources: "Task Force of the ESC and NASPE 1996; Plews et al. 2012; Pietilä et al. 2018"
        ),
        LibraryArticle(
            id: "sleep-debt",
            title: "Schlafschuld",
            symbol: "hourglass",
            minutes: 2,
            summary: "Kurze Nächte summieren sich, oft ohne dass du es merkst.",
            paragraphs: [
                "Schläfst du weniger, als dein Körper braucht, entsteht eine Schlafschuld. In einer bekannten Studie schliefen Menschen zwei Wochen lang nur sechs Stunden pro Nacht. Danach schnitten sie in Aufmerksamkeitstests ähnlich ab wie nach einer durchwachten Nacht, fühlten sich aber nur ein bisschen müde.",
                "Serena rechnet die letzten 14 Nächte zusammen: Schlaf mit Nickerchen minus Schlafbedarf. Die letzte Nacht zählt voll, ältere immer weniger, die von vor zwei Wochen noch ein Viertel. Die Schuld fällt nie unter null. Vorschlafen auf Vorrat geht also nicht.",
                "Eine lange Nacht zahlt höchstens 2 Stunden zurück. Besser als ein langer Ausschlaftag am Wochenende sind ein paar Nächte, in denen du 30 bis 60 Minuten früher ins Bett gehst.",
                "Unter 2 Stunden ist die Schuld gering, 2 bis 5 Stunden sind mittel, über 5 Stunden hoch.",
            ],
            sources: "Belenky et al. 2003; Van Dongen et al. 2003; Kitamura et al. 2016"
        ),
        LibraryArticle(
            id: "caffeine-alcohol",
            title: "Koffein und Alkohol",
            symbol: "cup.and.saucer.fill",
            minutes: 3,
            summary: "Der Nachmittagskaffee wirkt länger, als du denkst, und Alkohol stört die zweite Nachthälfte.",
            paragraphs: [
                "Koffein blockiert die Wirkung von Adenosin, dem Stoff, der dich abends müde macht. Seine Halbwertszeit liegt bei etwa 5 Stunden, je nach Mensch zwischen 2 und 10. Von einem Kaffee um 16 Uhr ist um 21 Uhr also noch ungefähr die Hälfte im Körper.",
                "Sechs Stunden vor dem Schlafengehen getrunken, verkürzte Koffein in einer Studie den Schlaf um rund eine Stunde, oft ohne dass die Teilnehmenden es bemerkten. Eine gute Faustregel: der letzte Kaffee etwa 8 Stunden vor dem Schlafengehen. Auch Schwarztee, Cola, Energydrinks und dunkle Schokolade enthalten Koffein.",
                "Alkohol macht zwar schneller müde, stört aber die zweite Nachthälfte: Er unterdrückt den REM-Schlaf, und während der Körper ihn abbaut, wachst du öfter auf. Nach Alkohol ist dein Puls im Schlaf oft deutlich höher und deine HRV niedriger.",
                "Wenn du trinkst, dann lieber früher am Abend, wenig und mit Wasser dazwischen.",
            ],
            sources: "Drake et al. 2013; Ebrahim et al. 2013; Pietilä et al. 2018; Gardiner et al. 2023"
        ),
        LibraryArticle(
            id: "light-temperature",
            title: "Licht und Temperatur",
            symbol: "sun.max.fill",
            minutes: 3,
            summary: "Helles Licht am Morgen, gedämpftes am Abend und ein kühles Schlafzimmer.",
            paragraphs: [
                "Licht ist der wichtigste Taktgeber deiner inneren Uhr. Helles Licht am Morgen holt sie nach vorn, sodass du abends früher müde wirst. Schon 20 bis 30 Minuten draußen helfen. Auch an bewölkten Tagen ist es draußen viel heller als drinnen.",
                "Am Abend wirkt Licht umgekehrt: Es schiebt die Uhr nach hinten und bremst das Schlafhormon Melatonin. Dimm in der letzten Stunde vor dem Schlafen das Licht, nimm warmes Licht und leg Bildschirme weg oder stell sie dunkel.",
                "Zum Einschlafen sinkt deine Körpertemperatur ein wenig. Ein kühles Schlafzimmer mit etwa 17 bis 19 °C hilft dabei. Auch ein warmes Bad oder eine warme Dusche 1 bis 2 Stunden vor dem Schlafen hilft: Danach gibt der Körper Wärme ab, und du schläfst oft schneller ein.",
                "Warme Füße sind übrigens gut. Über Hände und Füße gibt der Körper Wärme ab, deshalb können Socken im Bett das Einschlafen erleichtern.",
            ],
            sources: "Kräuchi et al. 1999; Gooley et al. 2011; Okamoto-Mizuno & Mizuno 2012; Chang et al. 2015; Haghayegh et al. 2019"
        ),
        LibraryArticle(
            id: "smart-wake",
            title: "Smartes Wecken",
            symbol: "alarm.waves.left.and.right.fill",
            minutes: 3,
            summary: "Serena weckt dich im Weckfenster, wenn deine Uhr Bewegung oder einen steigenden Puls bemerkt – spätestens zu deiner Weckzeit.",
            paragraphs: [
                "Aus dem Tiefschlaf geweckt zu werden, fühlt sich oft schwer an. Diese Benommenheit heißt Schlafträgheit. Aus leichtem Schlaf oder einer kurzen Wachphase fällt das Aufstehen meist leichter.",
                "Deshalb kann Serena in einem Weckfenster vor deiner Weckzeit wecken, standardmäßig in den letzten 30 Minuten. In dieser Zeit achtet deine Uhr auf Bewegung und Puls: eine kurze Bewegung nach einer ruhigen Phase, einen Puls, der mindestens eine Minute lang deutlich über deinem Wert zu Beginn des Fensters liegt, oder anhaltende Bewegung, weil du schon wach bist.",
                "Bewegung und ein steigender Puls kommen in leichteren Phasen und kurzen Wachphasen häufiger vor. Sicher erkennen lässt sich die Schlafphase damit aber nicht: Smartes Wecken ist eine Schätzung, keine Messung deiner Schlafphase.",
                "Eine Bewegung zählt erst, wenn sie im Vergleich zu deinen ersten Minuten im Fenster auffällt. So löst nicht jedes Umdrehen den Wecker aus.",
                "Eine Mindestschlafdauer, standardmäßig 5 Stunden, schützt kurze Nächte: Vorher weckt Serena nie früher. Und egal, was die Sensoren sagen: Spätestens zu deiner Weckzeit klingelt der Wecker.",
                "Am Morgen zeigt dir Serena, wann und warum sie dich geweckt hat.",
            ],
            sources: "Wilde-Frenz & Schulz 1983; Cole et al. 1992; Sforza et al. 2000; Tassi & Muzet 2000"
        ),
        LibraryArticle(
            id: "naps",
            title: "Nickerchen",
            symbol: "powersleep",
            minutes: 2,
            summary: "Kurz und früh am Nachmittag: so hilft ein Nickerchen, ohne die Nacht zu stören.",
            paragraphs: [
                "Ein kurzes Nickerchen von 10 bis 20 Minuten macht viele Menschen für ein bis drei Stunden wacher, ohne dass sie danach benommen sind. Ab etwa 30 Minuten steigt die Chance, aus dem Tiefschlaf aufzuwachen. Dann fühlst du dich erst einmal schlechter.",
                "Die beste Zeit ist das Tief nach Mittag, etwa zwischen 13 und 15 Uhr. Später am Nachmittag senkt ein Nickerchen den Schlafdruck für die Nacht, und das Einschlafen fällt schwerer.",
                "Ein Trick aus der Forschung: ein Kaffee direkt vor einem Nickerchen von 15 Minuten. Das Koffein wirkt ungefähr dann, wenn du aufwachst.",
                "Wenn du nachts schlecht schläfst, lass Nickerchen eher weg. Der Schlafdruck, der sich über den Tag aufbaut, hilft dir am Abend.",
                "Serena zählt Nickerchen mit: Sie senken deinen Schlafbedarf für die folgende Nacht um höchstens 90 Minuten und zählen bei der Schlafschuld mit.",
            ],
            sources: "Hayashi et al. 2003; Brooks & Lack 2006; Dhand & Sohal 2006; Lovato & Lack 2010"
        ),
        LibraryArticle(
            id: "wind-down",
            title: "Abendroutine",
            symbol: "moon.stars.fill",
            minutes: 2,
            summary: "30 bis 60 ruhige Minuten sagen deinem Gehirn, dass der Tag vorbei ist.",
            paragraphs: [
                "Eine ruhige, immer ähnliche Abendroutine zeigt deinem Gehirn, dass der Tag vorbei ist. 30 bis 60 Minuten reichen.",
                "Was hilft: das Licht dimmen, Bildschirme weglegen, etwas Ruhiges lesen, eine Atemübung oder ein Body-Scan. Langsames Atmen, etwa sechs Atemzüge pro Minute, beruhigt Puls und Nervensystem.",
                "Kreisen die Gedanken, schreib sie auf. In einer Studie schliefen Menschen, die vor dem Schlafen fünf Minuten lang aufschrieben, was in den nächsten Tagen zu tun ist, schneller ein als jene, die über bereits Erledigtes schrieben.",
                "Wenn du nach etwa 20 Minuten nicht einschläfst, steh kurz auf und mach bei gedämpftem Licht etwas Ruhiges, bis du müde bist. So bleibt das Bett ein Ort zum Schlafen und nicht zum Grübeln.",
                "Im Tab „Routine“ findest du deine Abendroutine, Anleitungen dafür und Platz für eigene Routinen.",
            ],
            sources: "Bootzin 1972; Harvey 2002; Scullin et al. 2018; Zaccaro et al. 2018"
        ),
    ]
}

// MARK: - Views

/// "Wissen" in the Routine tab: the articles as rows.
struct LibraryLearnSection: View {
    let articles: [LibraryArticle]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Wissen", subtitle: "Kurz erklärt, mit Quellen")
            VStack(spacing: 0) {
                ForEach(articles) { article in
                    NavigationLink(value: LibraryRoute.article(article.id)) {
                        LibraryRow(symbol: article.symbol, tint: Palette.accent, title: article.title,
                                   subtitle: article.summary) {
                            HStack(spacing: Spacing.tight) {
                                Text("\(article.minutes) min")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.textSecondary)
                                    .accessibilityLabel("\(article.minutes) Minuten Lesezeit")
                                LibraryChevron()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    if article.id != articles.last?.id {
                        Divider().overlay(Palette.divider)
                    }
                }
            }
            .serenaCard(padding: Spacing.item + 4)
        }
        .librarySection()
    }
}

/// One article.
struct LibraryArticleView: View {
    let id: String

    var body: some View {
        Group {
            if let article = LibraryLearn.article(id) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.item + 4) {
                        HStack(spacing: 14) {
                            LibrarySymbolTile(symbol: article.symbol, tint: Palette.accent, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(article.title)
                                    .font(.title2.weight(.bold))
                                    .accessibilityAddTraits(.isHeader)
                                Text("\(article.minutes) min Lesezeit")
                                    .font(.footnote)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        }
                        Text(article.summary)
                            .font(.headline)
                            .foregroundStyle(Palette.accent)
                        ForEach(Array(article.paragraphs.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.body)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            CaptionLabel(title: "Quellen", symbol: "books.vertical")
                            Text(article.sources)
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                                .textSelection(.enabled)
                        }
                        .serenaCard(padding: Spacing.item + 4)
                        Text("Serena ersetzt keine ärztliche Beratung. Wenn du über Wochen schlecht schläfst, tagsüber sehr müde bist oder jemand nächtliche Atemaussetzer bemerkt, sprich mit einer Ärztin oder einem Arzt.")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Spacing.page)
                    .padding(.vertical, Spacing.item)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView("Artikel nicht gefunden", systemImage: "book")
            }
        }
        .serenaScreen()
        .navigationTitle("Wissen")
        .inlineNavigationTitle()
    }
}
