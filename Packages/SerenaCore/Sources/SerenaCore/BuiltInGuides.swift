import Foundation

/// The guides Serena ships with, in German (the app's voice is de-AT / de-DE). Written for a calm voice
/// at about 130 words a minute, with long pauses: at bedtime the silence matters as much as the words.
/// Markup stays English (`[pause 3s]`), as the parser and the AI prompts expect.
///
/// - Body scan: attention moved slowly through the body lowers pre-sleep arousal, the main thing that
///   keeps people awake (Harvey 2002; mindfulness for insomnia, Ong et al. 2014).
/// - 4-7-8 breathing: a slow pattern with a long exhale; slow breathing raises vagal tone and calms
///   (Zaccaro et al. 2018 review). Four rounds at a time, as it is usually taught.
/// - Morning: movement, a few brisk breaths and – most of all – daylight, which sets the body clock
///   earlier (Khalsa et al. 2003 phase-response curve).
/// - Wind-down: breathing, parking tomorrow's tasks (Scullin et al. 2018: a to-do list at bedtime
///   helped people fall asleep faster) and a calm review of the day.
public enum BuiltInGuides {
    public static let bodyScanKey = "body-scan-sleep"
    public static let breathing478Key = "breathing-478"
    public static let morningKey = "morning-wake-up"
    public static let windDownKey = "gentle-wind-down"

    public static func guide(_ key: String) -> SleepGuide? { all.first { $0.key == key } }

    public static let all: [SleepGuide] = [bodyScan, breathing478, morning, windDown]

    public static let bodyScan = SleepGuide(
        key: bodyScanKey, title: "Body-Scan zum Einschlafen", kind: .bodyScan, ambience: .rain, durationMinutes: 10,
        script: """
        Willkommen. Das ist ein Body-Scan zum Einschlafen. Hier musst du nichts gut machen und nichts richtig machen. Du nimmst nur wahr und lässt los.
        [pause 3s]
        Leg dich auf den Rücken oder auf die Seite, wie es sich heute am leichtesten anfühlt. Lass deinen Kopf ins Kissen sinken. Lass die Matratze dein Gewicht tragen.
        [pause 5s]
        Atme langsam durch die Nase ein, und lass den Atem durch den Mund wieder gehen, ein wenig länger als beim Einatmen.
        [breathe in 4 out 6 x3]
        Gut. Jetzt lass deinen Atem sein eigenes Tempo finden. Du musst ihn nicht mehr lenken.
        [pause 10s]
        Richte deine Aufmerksamkeit auf deine Füße. Spür deine Zehen, die Fußsohlen, die Fersen. Vielleicht fühlen sie sich warm an, vielleicht kühl, vielleicht spürst du gar nichts. Auch das ist in Ordnung.
        [pause 8s]
        Stell dir vor, deine Füße werden schwer und weich, als würden sie ein wenig tiefer ins Bett sinken.
        [pause 15s]
        Lass diese Schwere hinauf in deine Knöchel und Waden wandern.
        [pause 15s]
        Deine Knie. Die Vorderseite deiner Oberschenkel, die Rückseite deiner Oberschenkel. Lass die großen Muskeln deiner Beine locker werden.
        [pause 20s]
        Jetzt deine Hüften und dein unterer Rücken. Wenn dort etwas Spannung ist, musst du sie nicht wegschieben. Atme einfach zu ihr hin aus, und lass das Bett ein wenig mehr von deinem Gewicht tragen.
        [pause 20s]
        Dein Bauch hebt und senkt sich von selbst. Lass ihn weich sein.
        [pause 15s]
        Deine Brust. Dein oberer Rücken, zwischen den Schulterblättern. Lass mit jedem Ausatmen deine Schultern ein Stück nach unten gleiten, weg von den Ohren.
        [pause 20s]
        Deine Arme. Oberarme, Ellbogen, Unterarme. Deine Hände, bis in die Fingerspitzen. Schwer, warm und still.
        [pause 20s]
        Dein Nacken. Lass deinen Kopf ganz vom Kissen halten, sodass dein Nacken nichts mehr zu tun hat.
        [pause 15s]
        Dein Kiefer. Lass die Zähne ein wenig auseinandergehen, und lass deine Zunge ruhen.
        [pause 10s]
        Deine Wangen, die kleinen Muskeln um deine Augen, deine Stirn. Lass dein Gesicht ganz glatt werden.
        [pause 20s]
        Spür jetzt deinen ganzen Körper auf einmal, vom Scheitel bis zu den Füßen. Schwer. Warm. Ruhend.
        [pause 30s]
        Wenn ein Gedanke kommt, ist das in Ordnung. Lass ihn vorbeiziehen wie eine Wolke, und kehr zurück zum Gefühl deines Körpers, der im Bett ruht.
        [pause 30s]
        Du musst nicht bis zum Ende dieser Anleitung wach bleiben. Lass den Schlaf kommen, wann immer er möchte.
        [pause 45s]
        Ruh dich jetzt aus. Heute Nacht gibt es nichts mehr zu tun.
        [pause 1m]
        [fade out 30s]
        """
    )

    public static let breathing478 = SleepGuide(
        key: breathing478Key, title: "4-7-8-Atmung", kind: .breathing, ambience: .ocean, durationMinutes: 6,
        script: """
        Willkommen zur Vier-Sieben-Acht-Atmung. Dieser langsame Rhythmus hilft deinem Körper, von Anspannung auf Ruhe umzuschalten, und viele Menschen nutzen ihn zum Einschlafen.
        [pause 2s]
        So geht es. Du atmest leise durch die Nase ein, während ich bis vier zähle. Du hältst den Atem für sieben. Dann atmest du langsam durch den Mund aus, für acht, mit einem sanften, rauschenden Geräusch.
        [pause 2s]
        Wenn dir sieben zu lang sind, halte nur so lange, wie es angenehm ist. Und wenn dir irgendwann schwindlig wird, atme einfach wieder ganz normal.
        [pause 3s]
        Atme zu Beginn einmal vollständig durch den Mund aus.
        [pause 4s]
        Jetzt folge dem Rhythmus. Vier Runden.
        [bell]
        [breathe in 4 hold 7 out 8 x4]
        [bell]
        Gut gemacht. Lass deinen Atem für einen Moment natürlich fließen, und spür, wie sich dein Körper jetzt anfühlt.
        [pause 20s]
        Wir machen noch vier Runden, aber nur, wenn es sich gut anfühlt.
        [breathe in 4 hold 7 out 8 x4]
        [bell]
        Das war's. Lass deinen Atem zu seinem eigenen Tempo zurückfinden. Lass die Schultern sinken, den Kiefer weich werden, die Hände ruhen.
        [pause 15s]
        Du kannst heute Nacht jederzeit zu diesem Rhythmus zurückkehren, leise in deinem Kopf. Ein für vier, halten für sieben, aus für acht.
        [pause 20s]
        Schlaf gut.
        [fade out]
        """
    )

    public static let morning = SleepGuide(
        key: morningKey, title: "Sanft in den Morgen", kind: .morning, ambience: .forest, durationMinutes: 4,
        script: """
        Guten Morgen. Bevor du zum Handy greifst, schenk dir diese paar Minuten.
        [pause 3s]
        Bleib noch einen Moment, wo du bist. Nimm das Licht im Raum wahr, die Geräusche um dich herum, die Luft auf deinem Gesicht.
        [pause 8s]
        Atme lang und tief ein, und lass den Atem mit einem Seufzer gehen.
        [breathe in 4 out 4 x5]
        Jetzt weck deinen Körper sanft auf. Beweg deine Zehen und deine Finger. Mach kleine Kreise mit deinen Fußgelenken und deinen Handgelenken.
        [pause 15s]
        Streck deine Arme über den Kopf, so lang du kannst, und streck die Zehen. Halte die Dehnung. Und lass los.
        [pause 10s]
        Zieh ein Knie zur Brust, dann das andere. Roll deinen Kopf langsam von einer Seite zur anderen.
        [pause 15s]
        Wenn du so weit bist, setz dich auf die Bettkante und stell beide Füße auf den Boden. Spür den Boden unter dir.
        [pause 8s]
        Drei kurze, frische Atemzüge, um deine Energie einzuschalten. Durch die Nase ein, durch den Mund aus.
        [breathe in 2 out 2 x3]
        Das Hilfreichste, was du heute Morgen tun kannst: Hol dir Tageslicht in die Augen. Öffne die Vorhänge, tritt auf den Balkon oder mach einen kurzen Spaziergang draußen. Zehn bis dreißig Minuten Morgenlicht sagen deiner inneren Uhr, dass der Tag begonnen hat, und helfen dir, heute Abend rechtzeitig müde zu werden.
        [pause 3s]
        Trink auch ein Glas Wasser. Dein Körper war die ganze Nacht ohne.
        [pause 3s]
        Und denk an eine kleine Sache, auf die du dich heute freust.
        [pause 10s]
        Das war's. Hab einen schönen Tag.
        [bell]
        [fade out 10s]
        """
    )

    public static let windDown = SleepGuide(
        key: windDownKey, title: "Sanfte Abendroutine", kind: .windDown, ambience: .rain, durationMinutes: 7,
        script: """
        Das ist deine Zeit, um den Tag loszulassen. Du hast heute genug getan. Was noch offen ist, kann bis morgen warten.
        [pause 4s]
        Mach es dir bequem. Dimm das Licht, falls du es noch nicht getan hast, und leg dein Handy mit dem Bildschirm nach unten, solange diese Anleitung läuft.
        [pause 6s]
        Wir beginnen mit ein paar langsamen Atemzügen, beim Ausatmen etwas länger als beim Einatmen. Langsames Ausatmen ist einer der schnellsten Wege, deinem Körper zu sagen, dass er sich ausruhen darf.
        [breathe in 4 out 6 x6]
        Gut. Jetzt lass deinen Atem zu seinem eigenen Rhythmus zurückfinden.
        [pause 10s]
        Denk an deinen Tag zurück, ohne ihn zu bewerten. Wie einen Film, den du aus der Ferne siehst. Den Morgen. Die Mitte des Tages. Diesen Abend.
        [pause 20s]
        Wenn noch etwas zu erledigen ist, stell dir vor, du schreibst es auf einen Zettel und legst ihn für morgen auf den Tisch. Dort ist es gut aufgehoben. Du musst es heute Nacht nicht mit dir tragen.
        [pause 20s]
        Spür jetzt nach, wo du noch Spannung hältst. Oft sind es die Stirn, der Kiefer oder die Schultern.
        [pause 8s]
        Atme ein, und lass diese Stelle beim Ausatmen weicher werden, nur ein kleines bisschen.
        [pause 15s]
        Noch einmal. Atme ein, und lass los.
        [pause 15s]
        Lass deine Hände schwer werden. Lass deine Arme und deine Beine schwer werden. Du musst jetzt nirgendwo mehr hin.
        [pause 20s]
        Denk an drei kleine Dinge von heute, die gut waren. Ein Geschmack, ein freundliches Wort, ein ruhiger Moment. Bleib bei jedem für einen oder zwei Atemzüge.
        [pause 30s]
        Wenn der Tag mit etwas Gutem endet, fällt das Loslassen leichter.
        [pause 10s]
        Wenn du so weit bist, geh ins Bett, und lass das Licht auf dem Weg dorthin gedämpft. Und wenn du schon im Bett liegst, lass dich vom Rauschen des Regens tragen.
        [pause 30s]
        Gute Nacht.
        [fade out 30s]
        """
    )
}
