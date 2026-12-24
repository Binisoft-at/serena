import Foundation
import BinisoftKitCore

/// What the tour's practice page looks like right now (built from the practice store and the open
/// screen after every change).
public struct SerenaTourSnapshot: Equatable, Sendable {
    /// The sleep-need breakdown is open.
    public var isNeedOpen = false
    /// The evening routine is on screen: the „Abendroutine“ sheet, or the Routine tab with it on top.
    public var isEveningRoutineOpen = false
    /// A night is in progress ("Going to bed" tapped).
    public var nightStarted = false
    /// The Wecker tab is shown.
    public var isAlarmsOpen = false
    /// A night's detail is open.
    public var isNightOpen = false
    /// Nights with a morning rating.
    public var checkIns = 0
    /// The insights sheet is open.
    public var isInsightsOpen = false
    /// The Routine tab is shown (`AppTab.library`).
    public var onLibrary = false

    public init() {}
}

/// Serena's interactive tour: hands on, on a practice store with six weeks of made-up nights. Each step
/// says why the feature is there, not just where it is. To teach a new feature: add a step with
/// `since: version + 1` and bump `version`; people who took the tour get just the new steps.
public enum SerenaTour {
    /// 2: the tabs Heute · Nächte · Routine · Wecker and the step „Deine Abendroutine“.
    public static let version = 2

    public static let catalog = TourCatalog<SerenaTourSnapshot>(
        version: version,
        // The standard welcome / What's new / finish steps (same ids as `TourCatalog.standard`), in German.
        welcome: TourStep(
            id: "welcome", symbol: "hand.wave", title: "Willkommen bei Serena",
            body: "Zwei Minuten zum Ausprobieren. Das ist eine Übungsseite – nichts, was du hier tust, verändert deine echten Nächte. Jeder Schritt hakt sich von selbst ab, sobald du ihn ausprobiert hast."
        ),
        whatsNew: TourStep(
            id: "whats-new", symbol: "sparkles", title: "Neu in Serena",
            body: "Ein paar neue Dinge zum Ausprobieren, auf einer Übungsseite. Nichts hier verändert deine echten Nächte."
        ),
        finish: TourStep(
            id: "finish", symbol: "checkmark.seal", title: "Alles bereit",
            body: "Du kannst die Tour jederzeit unter Einstellungen → Serena-Tour wiederholen. Neue Funktionen zeigt dir Serena hier als kurze Tour \u{201E}Neu in Serena\u{201C}."
        ),
        steps: [
            TourStep(
                id: "need", symbol: "moon.stars", title: "Dein Plan für heute Nacht",
                body: "Serena berechnet, wie viel Schlaf du heute Nacht brauchst – deinen Grundbedarf, dazu ein Plus nach hartem Training oder kurzen Nächten, abzüglich Nickerchen – und wann dafür das Licht ausgehen sollte. Tippe unter \u{201E}Heute\u{201C} auf \u{201E}Schlafbedarf heute Nacht\u{201C}, um zu sehen, wie er sich zusammensetzt.",
                macBody: "Klicke unter \u{201E}Heute\u{201C} auf \u{201E}Schlafbedarf heute Nacht\u{201C}, um zu sehen, wie sich dein Bedarf zusammensetzt.",
                goal: .isTrue(\.isNeedOpen)
            ),
            TourStep(
                id: "evening-routine", since: 2, symbol: "moon.haze", title: "Deine Abendroutine",
                body: "Öffne deine Abendroutine – abends unter \u{201E}Heute\u{201C} mit \u{201E}Abendroutine öffnen\u{201C} oder jederzeit oben im Tab \u{201E}Routine\u{201C}. Dort findest du die Schritte für deinen Abend, eine ruhige Anleitung und Klänge mit Timer. Nimm dir, was dir heute guttut; was du erledigt hast, hakst du einfach ab.",
                macBody: "Öffne deine Abendroutine unter \u{201E}Heute\u{201C} oder oben in \u{201E}Routine\u{201C}: die Schritte für deinen Abend, eine ruhige Anleitung und Klänge mit Timer.",
                goal: .isTrue(\.isEveningRoutineOpen)
            ),
            TourStep(
                id: "bed", symbol: "bed.double", title: "Ins Bett",
                body: "Tippe auf \u{201E}Ins Bett\u{201C}, wenn du das Licht ausmachst. Deine Uhr kann nicht unterscheiden, ob du wach liegst oder schläfst – erst durch dieses Tippen misst Serena, wie lange du zum Einschlafen brauchst. Am Morgen tippst du auf \u{201E}Ich bin wach\u{201C} (oder stellst den Wecker ab).",
                macBody: "Klicke auf \u{201E}Ins Bett\u{201C}, wenn du das Licht ausmachst – dann misst Serena, wie lange du zum Einschlafen brauchst.",
                goal: .isTrue(\.nightStarted)
            ),
            TourStep(
                id: "alarm", symbol: "alarm", title: "Ein sanfter, smarter Wecker",
                body: "Öffne den Tab \u{201E}Wecker\u{201C}: Dort stellst du deine Weckzeit. Im Weckfenster davor weckt dich Serena früher, wenn deine Uhr Bewegung oder einen steigenden Puls bemerkt – mit einem sanften Tippen am Handgelenk, das langsam stärker wird, und spätestens zur Weckzeit. Kann die Uhr dich nicht wecken, klingelt zur Sicherheit dein iPhone.",
                macBody: "Öffne \u{201E}Wecker\u{201C}: Im Weckfenster vor deiner Weckzeit weckt dich Serena sanft, wenn deine Uhr Bewegung oder einen steigenden Puls bemerkt – spätestens zur Weckzeit.",
                goal: .isTrue(\.isAlarmsOpen)
            ),
            TourStep(
                id: "night", symbol: "chart.bar.xaxis", title: "Deine Nacht, erklärt",
                body: "Öffne den Tab \u{201E}Nächte\u{201C} und tippe auf den Ring mit deinem Schlafwert. Jeder Teil der Nacht – Schlafdauer, Tief- und REM-Schlaf, Herzfrequenz-Absenkung, Wachphasen – wird an deinem eigenen typischen Bereich gemessen, mit der Begründung gleich daneben.",
                macBody: "Öffne \u{201E}Nächte\u{201C} und klicke auf den Ring mit deinem Schlafwert – dort siehst du jeden Teil der Nacht bewertet, mit Begründung.",
                goal: .isTrue(\.isNightOpen)
            ),
            TourStep(
                id: "check-in", symbol: "sun.max", title: "Ein Check-in in 20 Sekunden",
                body: "Bewerte eine Nacht und füge Tags wie spätes Koffein, Alkohol oder Stress hinzu (Tab \u{201E}Nächte\u{201C} → eine Nacht → \u{201E}Deine Notizen\u{201C}). Serena lernt, welche davon deinen Schlaf verändern – je mehr du einträgst, desto klarer wird das Bild.",
                macBody: "Bewerte eine Nacht und füge Tags hinzu (\u{201E}Nächte\u{201C} → eine Nacht → \u{201E}Deine Notizen\u{201C}) – Serena lernt, welche davon deinen Schlaf verändern.",
                goal: .increased(\.checkIns)
            ),
            TourStep(
                id: "insights", symbol: "sparkles", title: "Was deinen Schlaf beeinflusst",
                body: "Tippe im Tab \u{201E}Nächte\u{201C} auf \u{201E}Was deinen Schlaf beeinflusst\u{201C}. Dort siehst du, wie sich deine Gewohnheiten und Tags auf deinen Schlafwert auswirken – sobald es genug Nächte mit und ohne gibt, um sicher zu sein.",
                macBody: "Klicke in \u{201E}Nächte\u{201C} auf \u{201E}Was deinen Schlaf beeinflusst\u{201C}, um zu sehen, wie sich deine Gewohnheiten und Tags auf deinen Schlafwert auswirken.",
                goal: .isTrue(\.isInsightsOpen)
            ),
            TourStep(
                id: "library", symbol: "headphones", title: "Zur Ruhe kommen",
                body: "Im Tab \u{201E}Routine\u{201C} findest du außerdem Anleitungen zum Entspannen, ruhige Klänge mit Timer, Schlafprogramme und deine eigenen Routinen. Lass dir von einer KI deiner Wahl ein Programm schreiben und importiere es.",
                macBody: "In \u{201E}Routine\u{201C} findest du Anleitungen, Klänge, Programme und deine eigenen Routinen.",
                goal: .isTrue(\.onLibrary)
            ),
            TourStep(
                id: "everywhere", symbol: "applewatch", title: "Überall dabei",
                body: "Dein Schlaftagebuch, deine Routinen und Programme werden über deine iCloud mit Apple Watch und iPad synchronisiert. Alles, was Serena aus Apple Health liest, bleibt auf deinen Geräten. Widgets zeigen deine Schlafenszeit für heute Nacht; die Uhr weckt dich, hakt Gewohnheiten ab und nimmt deinen Morgen-Check-in entgegen.",
                macBody: "Dein Schlaftagebuch wird über iCloud synchronisiert; Health-Daten bleiben auf deinem iPhone.",
                goal: .none
            ),
        ]
    )
}
