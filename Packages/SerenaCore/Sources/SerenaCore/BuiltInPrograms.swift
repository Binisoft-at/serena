import Foundation

/// The programs Serena ships with: short, one small step a day, each day saying why it helps.
///
/// - Reset your rhythm: a fixed wake-up time is the strongest anchor of the body clock, and regular
///   sleep goes with better health and mood (Phillips et al. 2017, Sleep Regularity Index); morning
///   light shifts the clock earlier (Khalsa et al. 2003); caffeine even 6 hours before bed costs sleep
///   (Drake et al. 2013); "bed only for sleep" is stimulus control (Bootzin 1972).
/// - Wind down better: lowering pre-sleep arousal (Harvey 2002) with a to-do list (Scullin et al.
///   2018), slow breathing (Zaccaro et al. 2018) and a warm shower 1–2 hours before bed
///   (Haghayegh et al. 2019 meta-analysis).
/// - Jet lag east: shift sleep earlier before the flight with morning light and dim evenings, then
///   live on local time (Eastman & Burgess 2009; Waterhouse et al. 2007). 30 minutes a day is
///   gentle enough without a light box.
public enum BuiltInPrograms {
    public static let resetRhythmKey = "reset-rhythm"
    public static let windDownKey = "wind-down-better"
    public static let jetLagEastKey = "jet-lag-east"

    public static func program(_ key: String) -> SleepProgram? { all.first { $0.key == key } }

    public static let all: [SleepProgram] = [resetRhythm, windDownBetter, jetLagEast]

    public static let resetRhythm = SleepProgram(
        key: resetRhythmKey, title: "Rhythmus neu einstellen – 14 Tage",
        summary: "Zwei Wochen, um deine innere Uhr zu festigen: jeden Tag dieselbe Aufwachzeit, Tageslicht am Morgen, ein ruhigerer Abend – und eine Schlafenszeit, die sich von selbst ergibt.",
        goal: "Jeden Tag zur selben Zeit aufwachen und zu einer regelmäßigen Uhrzeit müde werden.",
        category: .sleep, symbol: "sunrise.fill", length: 14,
        days: [
            ProgramDay(day: 1, title: "Wähle deinen Anker",
                       instructions: "Wähle eine Aufwachzeit, die du an allen sieben Tagen halten kannst – auch am Wochenende. Eine feste Aufwachzeit ist das stärkste Signal für deine innere Uhr; deine Schlafenszeit folgt ihr.",
                       tasks: ["Eine Aufwachzeit für jeden Tag wählen", "Den Wecker darauf stellen, auch am Wochenende",
                               "Höchstens 30 Minuten danach aufstehen"],
                       habits: [HabitCatalog.consistentWake]),
            ProgramDay(day: 2, title: "Morgenlicht",
                       instructions: "Tageslicht in der ersten Stunde nach dem Aufwachen stellt deine innere Uhr früher und sorgt dafür, dass die Müdigkeit am Abend rechtzeitig kommt. Licht im Freien ist viel heller als Licht drinnen, sogar an einem bewölkten Tag.",
                       tasks: ["In der ersten Stunde nach dem Aufwachen 10–30 Minuten ins Freie", "Am Fenster frühstücken"],
                       habits: ["morning_light", HabitCatalog.consistentWake]),
            ProgramDay(day: 3, title: "Koffein nur bis 14 Uhr",
                       instructions: "Koffein bleibt stundenlang in deinem Körper: Sogar ein Kaffee sechs Stunden vor dem Schlafengehen kann dich Schlaf kosten. Trink Koffein deshalb nur am Vormittag und am frühen Nachmittag.",
                       tasks: ["Letzter Kaffee, Schwarztee oder Energydrink vor 14:00", "Den Nachmittagskaffee gegen Wasser oder entkoffeinierten tauschen"],
                       habits: ["no_late_caffeine"]),
            ProgramDay(day: 4, title: "Finde deine Abendroutine",
                       instructions: "Die letzten 30–60 Minuten vor dem Schlafengehen bestimmen, wie schnell du einschläfst. Dimm das Licht, leg die Arbeit weg und mach etwas Ruhiges.",
                       tasks: ["Eine Stunde vor dem Schlafengehen das Licht dimmen", "Die Anleitung „Sanfte Abendroutine“ anhören"],
                       guide: BuiltInGuides.windDownKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 5, title: "Das Bett ist zum Schlafen da",
                       instructions: "Geh ins Bett, wenn du schläfrig bist, nicht nur müde. Wenn du gefühlt 20 Minuten wach liegst, steh auf, mach bei gedämpftem Licht etwas Ruhiges und komm zurück, sobald du schläfrig bist. So lernt dein Gehirn wieder: Bett heißt Schlaf.",
                       tasks: ["Erst ins Bett gehen, wenn du schläfrig bist", "Nach etwa 20 Minuten wach: aufstehen, bis du wieder schläfrig bist"],
                       habits: [HabitCatalog.inBedOnTime]),
            ProgramDay(day: 6, title: "Der Wochenend-Test",
                       instructions: "Am Wochenende auszuschlafen fühlt sich gut an, verschiebt deine innere Uhr aber wie ein kleiner Jetlag. Bleib bei deiner Aufwachzeit – höchstens eine Stunde später. Wenn du müde bist, ist ein kurzes Nickerchen die bessere Lösung.",
                       tasks: ["Höchstens eine Stunde nach deiner Ankerzeit aufstehen", "Bei Müdigkeit höchstens 20 Minuten Nickerchen, vor 15:00"],
                       habits: [HabitCatalog.consistentWake, "morning_light"]),
            ProgramDay(day: 7, title: "Rückblick",
                       instructions: "Eine Woche geschafft. Sieh dir deine Nächte in Serena an: Wie nah lagen deine Aufwachzeiten beieinander? Achte darauf, was die Morgen leichter gemacht hat.",
                       tasks: ["Die Aufwachzeiten dieser Woche in Serena ansehen", "Eine Sache aufschreiben, die geholfen hat"],
                       habits: [HabitCatalog.consistentWake]),
            ProgramDay(day: 8, title: "Kühl, dunkel, ruhig",
                       instructions: "Ein kühles Zimmer (etwa 17–19 °C), echte Dunkelheit und Ruhe erleichtern den Tiefschlaf. Kleine Änderungen zählen: dickere Vorhänge, eine Schlafmaske, Ohrstöpsel.",
                       tasks: ["Die Heizung im Schlafzimmer herunterdrehen", "Das Zimmer so dunkel wie möglich machen"],
                       habits: ["cool_dark_room"]),
            ProgramDay(day: 9, title: "Bildschirme weg",
                       instructions: "Es ist weniger das Licht des Bildschirms als das, was darauf läuft: Chats, Nachrichten und Serien halten das Gehirn beschäftigt. Gib deinem Handy einen Platz außerhalb des Betts.",
                       tasks: ["Eine Stunde vor dem Schlafengehen keine Bildschirme", "Das Handy weg vom Bett laden"],
                       habits: ["screens_off"]),
            ProgramDay(day: 10, title: "Bewegung bei Tageslicht",
                       instructions: "Aktivität am Tag vertieft den Schlaf in der Nacht. Ein Spaziergang draußen bringt dir Licht und Bewegung zugleich. Intensives Training ist in Ordnung – beende es mindestens eine Stunde vor dem Schlafengehen.",
                       tasks: ["Draußen spazieren gehen", "Intensives Training spätestens 1 Stunde vor dem Schlafengehen beenden"],
                       habits: ["morning_light"]),
            ProgramDay(day: 11, title: "Getränke und Abendessen",
                       instructions: "Alkohol macht müde, stört aber die zweite Hälfte der Nacht. Ein schweres, spätes Essen hält deinen Körper beschäftigt. Halte bei beidem etwas Abstand zur Schlafenszeit.",
                       tasks: ["Kein Alkohol in den letzten 3 Stunden vor dem Schlafengehen", "Das Abendessen 2–3 Stunden vor dem Schlafengehen beenden"],
                       habits: ["no_alcohol"]),
            ProgramDay(day: 12, title: "Gedanken parken",
                       instructions: "In einer Studie schliefen Menschen schneller ein, wenn sie vor dem Schlafengehen ihre To-do-Liste für morgen schrieben: Die Liste hält fest, was dein Kopf sonst immer weiter wälzen würde.",
                       tasks: ["Fünf Minuten lang die To-do-Liste für morgen schreiben"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 13, title: "Lass deinen Körper ruhen",
                       instructions: "Probier heute Abend den Body-Scan im Bett. Er lenkt deine Aufmerksamkeit weg von den Gedanken und hin zum Körper, langsam und freundlich.",
                       tasks: ["Den Body-Scan im Bett anhören"],
                       guide: BuiltInGuides.bodyScanKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 14, title: "Behalte, was wirkt",
                       instructions: "Zwei Wochen mit einem gleichmäßigeren Rhythmus. Behalte deine Aufwachzeit und die zwei oder drei Gewohnheiten, die am meisten geholfen haben – den Rest kannst du weglassen.",
                       tasks: ["Die Gewohnheiten wählen, die am meisten geholfen haben", "Diese Gewohnheiten in den Einstellungen einschalten",
                               "Deine Aufwachzeit beibehalten"],
                       habits: [HabitCatalog.consistentWake]),
        ]
    )

    public static let windDownBetter = SleepProgram(
        key: windDownKey, title: "Bessere Abendroutine – 7 Tage",
        summary: "Eine Woche, um dir eine ruhige letzte Stunde aufzubauen, die deinem Körper sagt, dass der Tag vorbei ist – damit Einschlafen keine Arbeit mehr ist.",
        goal: "Mit einer ruhigen, wiederholbaren Routine vor dem Schlafengehen leichter einschlafen.",
        category: .windDown, symbol: "moon.stars.fill", length: 7,
        days: [
            ProgramDay(day: 1, title: "Das Signal setzen",
                       instructions: "Eine Routine beginnt mit einem Auslöser. Lass dich von Serena 45–60 Minuten vor deiner Schlafenszeit erinnern; wenn die Erinnerung kommt, dimm das Licht und fang an, langsamer zu werden.",
                       tasks: ["Die Erinnerung an die Abendroutine einschalten", "Das Licht dimmen, wenn sie kommt"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 2, title: "Gedanken parken",
                       instructions: "Schreib auf, was für morgen noch offen ist. Steht es auf Papier, muss dein Kopf es nicht mehr durchspielen.",
                       tasks: ["Die To-do-Liste für morgen schreiben", "Die Liste dorthin legen, wo du sie morgens siehst"],
                       habits: [HabitCatalog.windDown]),
            ProgramDay(day: 3, title: "Langsamer atmen",
                       instructions: "Langsames Atmen mit einem langen Ausatmen beruhigt den Körper. Probier die 4-7-8-Atmung im Bett – vier Runden reichen.",
                       tasks: ["Die Anleitung „4-7-8-Atmung“ im Bett machen"],
                       guide: BuiltInGuides.breathing478Key, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 4, title: "Warm duschen, kühl schlafen",
                       instructions: "Eine warme Dusche oder ein Bad ein bis zwei Stunden vor dem Schlafengehen hilft dir, schneller einzuschlafen: Danach kühlt dein Körper ab, und das ist ein natürliches Signal für den Schlaf.",
                       tasks: ["1–2 Stunden vor dem Schlafengehen warm duschen", "Das Schlafzimmer kühl halten"],
                       habits: ["cool_dark_room", HabitCatalog.windDown]),
            ProgramDay(day: 5, title: "Bildschirme aus",
                       instructions: "Heute Abend ist die letzte Stunde bildschirmfrei. Lies etwas auf Papier, dehn dich, unterhalte dich oder hör etwas Ruhiges.",
                       tasks: ["Eine Stunde vor dem Schlafengehen keine Bildschirme", "Stattdessen ein Buch auf Papier oder ruhige Musik"],
                       habits: ["screens_off", HabitCatalog.windDown]),
            ProgramDay(day: 6, title: "Lass deinen Körper ruhen",
                       instructions: "Probier den Body-Scan, sobald du im Bett liegst. Du musst nicht wach bleiben, bis er zu Ende ist.",
                       tasks: ["Den Body-Scan im Bett anhören"],
                       guide: BuiltInGuides.bodyScanKey, habits: [HabitCatalog.windDown]),
            ProgramDay(day: 7, title: "Mach sie zu deiner eigenen",
                       instructions: "Wähle die drei oder vier Schritte, die sich diese Woche am besten angefühlt haben, und mach daraus deine eigene Routine – dieselben Schritte in derselben Reihenfolge, jeden Abend.",
                       tasks: ["Deine Routine in 3–4 Schritten aufschreiben", "Die Routine in der Bibliothek unter „Routinen“ anlegen"],
                       guide: BuiltInGuides.windDownKey, habits: [HabitCatalog.windDown]),
        ]
    )

    public static let jetLagEast = SleepProgram(
        key: jetLagEastKey, title: "Jetlag nach Osten – 5 Tage",
        summary: "Für Flüge nach Osten über drei oder mehr Zeitzonen. Fang drei Tage vor dem Flug an: Jeden Tag gehst du 30 Minuten früher ins Bett und stehst 30 Minuten früher auf, mit hellem Licht am Morgen und gedämpften Abenden. Ab der Landung lebst du nach Ortszeit.",
        goal: "Mit einer inneren Uhr ankommen, die sich schon zum Teil auf die neue Zeitzone eingestellt hat.",
        category: .jetLag, symbol: "airplane", length: 5,
        days: [
            ProgramDay(day: 1, title: "30 Minuten früher",
                       instructions: "Drei Tage vor deinem Flug. Steh 30 Minuten früher auf als sonst und hol dir gleich helles Licht – am besten draußen. Geh heute Abend 30 Minuten früher ins Bett und halte den Abend gedämpft.",
                       tasks: ["Gleich nach dem Aufwachen helles Licht tanken", "Am Abend das Licht dimmen", "30 Minuten früher ins Bett gehen"],
                       shiftMinutes: -30, habits: ["morning_light"]),
            ProgramDay(day: 2, title: "Eine Stunde früher",
                       instructions: "Noch einmal 30 Minuten: eine Stunde früher auf als sonst, gleich Licht, ein gedämpfter Abend und eine Stunde früher ins Bett.",
                       tasks: ["Gleich nach dem Aufwachen helles Licht tanken", "Ab Mittag kein Koffein", "Eine Stunde früher ins Bett gehen"],
                       shiftMinutes: -60, habits: ["morning_light", "no_late_caffeine"]),
            ProgramDay(day: 3, title: "90 Minuten früher",
                       instructions: "Der Tag vor deinem Flug. 90 Minuten früher auf, Licht am Morgen, 90 Minuten früher ins Bett. Pack rechtzeitig, damit der Abend ruhig bleibt.",
                       tasks: ["Gleich nach dem Aufwachen helles Licht tanken", "Vor dem Abendessen packen", "90 Minuten früher ins Bett gehen"],
                       shiftMinutes: -90, habits: ["morning_light", "no_late_caffeine"]),
            ProgramDay(day: 4, title: "Reisetag",
                       instructions: "Stell deine Uhr beim Einsteigen auf die Zeit am Ziel. Schlaf im Flugzeug nur, wenn dort Nacht ist. Trink Wasser, lass den Alkohol weg und trink Koffein nur am Morgen der Zielzeit. Wenn du an Melatonin denkst, frag vorher in der Arztpraxis oder in der Apotheke nach.",
                       tasks: ["Beim Einsteigen auf die Zeit am Ziel umstellen", "Im Flugzeug nur schlafen, wenn am Ziel Nacht ist",
                               "Wasser statt Alkohol"],
                       habits: ["no_alcohol"]),
            ProgramDay(day: 5, title: "Nach Ortszeit leben",
                       instructions: "Steh zu deiner gewohnten Zeit auf, nach Ortszeit. Hol dir ab dem späten Vormittag Licht im Freien – nach vielen Zeitzonen kann sehr frühes Licht deine Uhr in die falsche Richtung schieben. Mach höchstens 20 Minuten Nickerchen, vor 15:00, und geh zu deiner gewohnten Schlafenszeit nach Ortszeit ins Bett.",
                       tasks: ["Zur gewohnten Zeit aufstehen, nach Ortszeit", "Ab dem späten Vormittag Licht im Freien tanken",
                               "Höchstens 20 Minuten Nickerchen, vor 15:00", "Zur gewohnten Schlafenszeit ins Bett, nach Ortszeit"],
                       habits: [HabitCatalog.consistentWake, "morning_light"]),
        ]
    )
}
