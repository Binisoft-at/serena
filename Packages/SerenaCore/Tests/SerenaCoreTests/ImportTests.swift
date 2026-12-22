import BinisoftKitCore
import Foundation
import Testing
@testable import SerenaCore

/// Shared data for the import, program and guide tests (Vienna in November: always +01:00).
struct ImportTestKit {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func t(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// samples/serena-import-example.csv at the repository root.
    func sampleCSV() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("samples/serena-import-example.csv"))
        return CSV.decode(data)
    }

    func importing(_ csv: String, into existing: SerenaRecords = SerenaRecords()) -> SerenaImport {
        SerenaImport(csv: csv, existing: existing, clock: clock)
    }

    func messages(_ plan: SerenaImport) -> [String] { plan.issues.map(\.text) }

    /// Records in a fixed order, so two imports of the same data compare equal.
    func importSorted(_ records: SerenaRecords) -> SerenaRecords {
        var sorted = records
        sorted.nights.sort { $0.wakeDay < $1.wakeDay }
        sorted.routines.sort { $0.id.uuidString < $1.id.uuidString }
        sorted.habitChecks.sort { ($0.wakeDay, $0.habit) < ($1.wakeDay, $1.habit) }
        sorted.programs.sort { $0.key < $1.key }
        sorted.guides.sort { $0.key < $1.key }
        sorted.notes.sort { $0.key < $1.key }
        return sorted
    }
}

@Suite("Import: the sample file")
struct ImportSampleTests {
    let kit = ImportTestKit()

    @Test func sampleImportsWithoutErrors() throws {
        let plan = kit.importing(try kit.sampleCSV())
        #expect(plan.errors.isEmpty, "\(kit.messages(plan))")
        #expect(plan.warnings.isEmpty, "\(kit.messages(plan))")
        #expect(plan.nights.creates == 4)
        #expect(plan.routines.creates == 2)
        #expect(plan.habitChecks.creates == 3)
        #expect(plan.programs.creates == 1)
        #expect(plan.guides.creates == 1)
        #expect(plan.notes.creates == 1)
        #expect(plan.updates == 0)
        #expect(plan.hasChanges)
        #expect(plan.summary.hasPrefix("12 neu · 0 geändert · 0 unverändert"))
        #expect(plan.counts.map(\.type) == [.night, .routine, .habitCheck, .program, .guide, .note, .setting])
    }

    @Test func eveningTimesBelongToTheEveningBefore() throws {
        let plan = kit.importing(try kit.sampleCSV())
        let nights = Dictionary(uniqueKeysWithValues: plan.records.nights.map { ($0.wakeDay, $0) })
        let busy = try #require(nights["2026-11-20"])
        #expect(busy.inBedAt == kit.t("2026-11-19T23:40:00+01:00"))
        #expect(busy.asleepAt == kit.t("2026-11-20T00:20:00+01:00"))
        #expect(busy.wokeAt == kit.t("2026-11-20T06:45:00+01:00"))
        #expect(abs((busy.awakeMinutes ?? 0) - 12.5) < 0.001)
        #expect(busy.tags == ["stress", "caffeine_late", "custom:late dinner"])
        #expect(busy.quality == 2)
        #expect(busy.origin == .imported)
        #expect(busy.note == "Coffee at 16:00, long day.")
        let iso = try #require(nights["2026-11-21"])
        #expect(iso.inBedAt == kit.t("2026-11-20T23:15:00+01:00"))
        #expect(iso.outOfBedAt == kit.t("2026-11-21T08:20:00+01:00"))
        #expect(abs((iso.sleepMinutes ?? 0) - 495) < 0.001)
    }

    @Test func habitChecksPointToRoutinesAndBuiltIns() throws {
        let plan = kit.importing(try kit.sampleCSV())
        let journal = try #require(plan.records.routines.first { $0.title == "Evening journal" })
        #expect(journal.id == SerenaCSV.routineID(forKey: "evening-journal"))
        #expect(journal.steps.count == 3)
        #expect(journal.timing == .evening)
        let checks = plan.records.habitChecks
        let journalCheck = try #require(checks.first { $0.habit == journal.ref })
        #expect(journalCheck.wakeDay == "2026-11-22")
        #expect(journalCheck.doneAt == kit.t("2026-11-21T22:15:00+01:00"))
        let light = try #require(checks.first { $0.habit == "morning_light" })
        #expect(light.doneAt == kit.t("2026-11-22T07:20:00+01:00"))
        // No time: evening habits count at 21:00 the evening before.
        let windDown = try #require(checks.first { $0.habit == "wind_down" })
        #expect(windDown.doneAt == kit.t("2026-11-20T21:00:00+01:00"))
        // Program days resolve routine keys to the routine's habit id.
        let program = try #require(plan.records.programs.first)
        #expect(program.programDay(3)?.habits == ["no_late_caffeine", journal.ref])
    }

    @Test func settingsFromTheSample() throws {
        let plan = kit.importing(try kit.sampleCSV())
        let settings = plan.settings
        #expect(settings.sleepGoalMinutes == 465)
        #expect(settings.scheduleDay(weekday: 3).wake == 6 * 60 + 45)
        #expect(settings.scheduleDay(weekday: 1).bedtime == 22 * 60 + 45)
        #expect(settings.scheduleDay(weekday: 6).wake == 7 * 60 + 30)
        #expect(settings.scheduleDay(weekday: 7).alarmOn == false)
        #expect(settings.smartWindowMinutes == 20)
        #expect(settings.windDownMinutes == 45)
        #expect(settings.enabledHabits == ["wind_down", "in_bed_on_time", "morning_light", "no_late_caffeine"])
        let keys = plan.settingChanges.map(\.key)
        #expect(keys.contains("bedtime.mon"))
        #expect(keys.contains("wake.sat"))
        #expect(keys.contains("sleep_goal_min"))
        // Values that stay as they were (06:45 on Monday, smart wake on) are not listed.
        #expect(!keys.contains("wake.mon"))
        #expect(!keys.contains("smart_wake"))
        let goal = try #require(plan.settingChanges.first { $0.key == "sleep_goal_min" })
        #expect(goal.text == "Schlafziel: 480 → 465")
    }

    /// The preview shows the CSV values as the app does; the change itself keeps the CSV values.
    @Test func settingValuesReadLikeTheApp() {
        #expect(SerenaSettings.settingValueText("sleep_goal_min", "480") == "8 h")
        #expect(SerenaSettings.settingValueText("sleep_goal_min", "465") == "7 h 45 min")
        #expect(SerenaSettings.settingValueText("snooze_min", "9") == "9 min")
        #expect(SerenaSettings.settingValueText("smart_wake", "yes") == "An")
        #expect(SerenaSettings.settingValueText("alarm.sun", "no") == "Aus")
        #expect(SerenaSettings.settingValueText("wake.mon", "06:45") == "06:45")
        #expect(SerenaSettings.settingValueText("alarm_devices", "watch_with_phone_backup") == AlarmDevices.watchWithPhoneBackup.title)
        #expect(SerenaSettings.settingValueText("workdays", "mon|tue|wed") == "Mo, Di, Mi")
        #expect(SerenaSettings.settingValueText("workdays", "none") == "Keine")
        #expect(SerenaSettings.settingValueText("habits", "no_alcohol|morning_light") == "Kein Alkohol · Tageslicht am Morgen")
        #expect(SerenaSettings.settingValueText("habits", "none") == "Keine")
        #expect(SerenaSettings.settingValueText("smart_min_sleep_min", "") == "")
        #expect(SerenaSettings.settingTitle("smart_min_sleep_min") == "Mindestens geschlafen")
    }
}

@Suite("Import: round trip and re-import")
struct ImportRoundTripTests {
    let kit = ImportTestKit()

    @Test func reimportingTheSameFileChangesNothing() throws {
        let csv = try kit.sampleCSV()
        let first = kit.importing(csv)
        let second = kit.importing(csv, into: first.records)
        #expect(second.creates == 0)
        #expect(second.updates == 0)
        #expect(second.unchanged == 12)
        #expect(second.settingChanges.isEmpty)
        #expect(!second.hasChanges)
        #expect(second.summary == "0 neu · 0 geändert · 12 unverändert")
    }

    @Test func exportThenImportIsUnchanged() throws {
        let records = kit.importing(try kit.sampleCSV()).records
        let exported = SerenaCSV.export(records, clock: kit.clock)
        let back = kit.importing(exported, into: records)
        #expect(back.errors.isEmpty, "\(kit.messages(back))")
        #expect(back.creates == 0)
        #expect(back.updates == 0)
        #expect(back.unchanged == 12)
        #expect(back.settingChanges.isEmpty)
    }

    @Test func exportImportsIntoAnEmptyAppAsTheSameRecords() throws {
        let records = kit.importing(try kit.sampleCSV()).records
        let exported = SerenaCSV.export(records, clock: kit.clock)
        let fresh = kit.importing(exported)
        #expect(fresh.errors.isEmpty, "\(kit.messages(fresh))")
        #expect(kit.importSorted(fresh.records) == kit.importSorted(records))
        // And the export of the result is byte for byte the same file.
        let again = SerenaCSV.export(fresh.records, clock: kit.clock)
        #expect(again == exported)
    }

    @Test func secondsAndManualOriginSurviveAnImport() throws {
        let existing = NightLog(id: UUID(), wakeDay: "2026-11-22", inBedAt: kit.t("2026-11-21T22:30:41+01:00"),
                                wokeAt: kit.t("2026-11-22T07:05:12+01:00"), quality: 3, tags: ["alcohol"],
                                note: "Typed in the morning", origin: .manual)
        let csv = "type,wake_day,in_bed,woke,quality\nnight,2026-11-22,22:30,07:05,4\n"
        let plan = kit.importing(csv, into: SerenaRecords(nights: [existing]))
        #expect(plan.nights.updates == 1)
        let night = try #require(plan.nights.entries.first?.record)
        #expect(night.id == existing.id)
        #expect(night.origin == .manual)
        #expect(night.inBedAt == existing.inBedAt)
        #expect(night.wokeAt == existing.wokeAt)
        #expect(night.quality == 4)
        // Empty cells keep what is there.
        #expect(night.tags == ["alcohol"])
        #expect(night.note == "Typed in the morning")
        let stamped = plan.nightsToSave(modifiedAt: kit.t("2026-11-22T08:00:00+01:00"))
        #expect(stamped.first?.modifiedAt == kit.t("2026-11-22T08:00:00+01:00"))
    }

    @Test func exportWritesIsoWhenAClockTimeWouldLandElsewhere() throws {
        // A day sleeper: asleep at 09:10 on the day before the wake day can't be written as "09:10".
        let night = NightLog(wakeDay: "2026-11-22", asleepAt: kit.t("2026-11-21T09:10:00+01:00"),
                             wokeAt: kit.t("2026-11-21T19:00:00+01:00"), origin: .manual)
        let row = SerenaCSV.row(night: night, clock: kit.clock)
        #expect(row["asleep"] == "2026-11-21T09:10:00+01:00")
        #expect(row["woke"] == "19:00")
        let back = kit.importing(SerenaCSV.export(SerenaRecords(nights: [night]), clock: kit.clock, types: [.night]),
                                 into: SerenaRecords(nights: [night]))
        #expect(back.unchanged == 1)
    }

    @Test func customTagsKeepTheirSpelling() throws {
        let night = NightLog(wakeDay: "2026-11-22", wokeAt: kit.t("2026-11-22T07:00:00+01:00"),
                             tags: ["custom:Late dinner", "alcohol"], origin: .manual)
        let csv = SerenaCSV.export(SerenaRecords(nights: [night]), clock: kit.clock, types: [.night])
        #expect(csv.contains("Late dinner|alcohol"))
        let back = kit.importing(csv, into: SerenaRecords(nights: [night]))
        #expect(back.unchanged == 1)
    }
}

@Suite("Import: row errors and leniency")
struct ImportRowErrorTests {
    let kit = ImportTestKit()

    @Test func badRowsAreSkippedWithAReason() throws {
        let csv = """
        type,key,title,wake_day,in_bed,asleep,woke,quality,habit,program,day,value,text
        nap,,,2026-11-22,,,,,,,,,
        night,,,22.13.2026,23:00,,07:00,,,,,,
        night,,,2026-11-22,23:00,23:30,23:10,,,,,,
        night,,,2026-11-21,23:00,,07:00,7,,,,,
        habit_check,,,2026-11-22,,,,,yoga_flow,,,,
        program_day,,,,,,,,,missing-program,,,
        guide,silent-guide,,,,,,,,,,,
        setting,bed_time_everyday,,,,,,,,,,22:00,
        setting,wake.mon,,,,,,,,,,7 o'clock,
        night,,,2026-11-20,,,,,,,,,
        """
        let plan = kit.importing(csv)
        let byRow = Dictionary(grouping: plan.issues, by: \.row)
        #expect(byRow[2]?.first?.message.hasPrefix("Unbekannter type „nap“") == true)
        #expect(byRow[3]?.first?.message.contains("ist kein Datum") == true)
        #expect(byRow[4]?.first?.message == "woke liegt nicht nach dem Beginn der Nacht")
        #expect(byRow[5]?.first?.severity == .warning)
        #expect(byRow[5]?.first?.message == "quality 7 liegt außerhalb von 1–5 – auf 5 gesetzt")
        #expect(byRow[6]?.first?.message.hasPrefix("Unbekannte Gewohnheit „yoga_flow“") == true)
        #expect(byRow[7]?.first?.message == "day fehlt (1 = der Starttag)")
        #expect(byRow[8]?.first?.message == "Die Anleitung silent-guide ist neu und braucht title und ein Skript (text)")
        #expect(byRow[9]?.first?.message == "Unbekannte Einstellung „bed_time_everyday“")
        #expect(byRow[10]?.first?.message == "wake.mon: „7 o'clock“ ist keine Uhrzeit (HH:MM)")
        #expect(byRow[11]?.first?.message == "Die Nacht 2026-11-20 hat weder Zeiten noch Bewertungen, Tags oder Notiz")
        #expect(plan.skipped == 9)
        #expect(plan.nights.creates == 1)
        #expect(plan.nights.entries.first?.record.quality == 5)
        #expect(plan.issues.first?.text.hasPrefix("Zeile 2: ") == true)
        #expect(plan.nights.skipped.count == 3)
        #expect(plan.summary == "1 neu · 0 geändert · 0 unverändert · 9 übersprungen")
    }

    @Test func emptyFileIsExplained() {
        let plan = kit.importing("type,wake_day\n")
        #expect(plan.issues.map(\.text) == ["Die Datei hat unter der Kopfzeile keine Zeilen"])
        #expect(!plan.hasChanges)
    }

    @Test func semicolonsAliasesFencesAndDecimalCommas() throws {
        let csv = """
        Here is your file:
        ```csv
        \u{FEFF}Type;Wake Day;Lights Off;Woke Up;Awake;Rating;Notes;Mood Ring
        Night;2026-11-22;23:10;6:50;7,5;4;Slept fine;blue
        ```
        Let me know if you need anything else.
        """
        let plan = kit.importing(csv)
        #expect(plan.errors.isEmpty, "\(kit.messages(plan))")
        #expect(plan.warnings.map(\.message) == ["Ignorierte Spalte: Mood Ring"])
        let night = try #require(plan.nights.entries.first?.record)
        #expect(night.inBedAt == kit.t("2026-11-21T23:10:00+01:00"))
        #expect(night.wokeAt == kit.t("2026-11-22T06:50:00+01:00"))
        #expect(abs((night.awakeMinutes ?? 0) - 7.5) < 0.001)
        #expect(night.note == "Slept fine")
        #expect(night.quality == 4)
    }

    @Test func ratingWithSlashIsRejected() throws {
        // "4/5" isn't a number: the night is skipped rather than guessed.
        let plan = kit.importing("type,wake_day,woke,quality\nnight,2026-11-22,06:50,4/5\n")
        #expect(plan.errors.first?.message == "quality „4/5“ ist keine Zahl – erlaubt sind 1 bis 5")
    }

    @Test func wakeDayFromAFullTimestamp() throws {
        let plan = kit.importing("""
        type,wake_day,asleep,woke
        night,,2026-11-21T23:40:00+01:00,2026-11-22T06:30:00+01:00
        night,,,2026-11-22T14:10:00+01:00
        """)
        #expect(plan.nights.entries.first?.key == "2026-11-22")
        #expect(plan.errors.map(\.message) == ["woke 2026-11-22T14:10:00+01:00 liegt zwischen 12:00 und 18:00 – das ist ein Nickerchen, keine Nacht"])
    }

    @Test func noTypeColumnIsGuessed() throws {
        let plan = kit.importing("wake_day,in_bed,woke,tags\n2026-11-22,23:00,07:00,alcohol\n")
        #expect(plan.nights.creates == 1)
        #expect(plan.warnings.map(\.message) == ["Keine Spalte type – die Art jeder Zeile wird aus ihren Spalten erraten"])
    }

    @Test func valueReaders() {
        #expect(SerenaValue.clock("6:50") == 410)
        #expect(SerenaValue.clock("23.10") == 1390)
        #expect(SerenaValue.clock("2310") == 1390)
        #expect(SerenaValue.clock("11:15 pm") == 1395)
        #expect(SerenaValue.clock("12:05 am") == 5)
        #expect(SerenaValue.clock("25:00") == nil)
        #expect(SerenaValue.day("22.11.2026") == "2026-11-22")
        #expect(SerenaValue.day("2026-11-22T06:50:00+01:00") == "2026-11-22")
        #expect(SerenaValue.day("2026-02-30") == nil)
        #expect(SerenaValue.bool("Ja") == true)
        #expect(SerenaValue.bool("0") == false)
        #expect(SerenaValue.bool("maybe") == nil)
        #expect(SerenaValue.number("1.234,5") == 1234.5)
        #expect(SerenaValue.number("12 min") == 12)
        #expect(SerenaValue.list("a|b||c ") == ["a", "b", "c"])
        #expect(SerenaValue.list("a;b, c", loose: true) == ["a", "b", "c"])
        #expect(SerenaRowType.parse("Coach Note") == .note)
        #expect(SerenaRowType.parse("habit-check") == .habitCheck)
        #expect(SerenaCSV.column(forHeader: "Fell Asleep") == "asleep")
        #expect(SerenaCSV.slug("Why light matters!") == "why-light-matters")
    }

    @Test func stableIDsAreStable() {
        let a = SerenaCSV.stableUUID("night|2026-11-22")
        #expect(a == SerenaCSV.stableUUID("night|2026-11-22"))
        #expect(a != SerenaCSV.stableUUID("night|2026-11-23"))
        #expect(a.uuidString.dropFirst(14).first == "5")
        let id = UUID()
        #expect(SerenaCSV.routineID(forKey: HabitCatalog.routineRef(id)) == id)
        #expect(SerenaCSV.routineID(forKey: "Evening Journal") == SerenaCSV.routineID(forKey: "evening-journal"))
    }
}

@Suite("Import: settings rows")
struct ImportSettingsTests {
    let kit = ImportTestKit()

    @Test func rowsApplyToTheSettings() throws {
        let entries = [
            SettingEntry(key: "Wake.Weekdays", value: "6:30"),
            SettingEntry(key: "bedtime_sun", value: "22:15"),
            SettingEntry(key: "alarm.weekend", value: "off"),
            SettingEntry(key: "sleep_goal_min", value: "7,5h"),
            SettingEntry(key: "smart_wake", value: "no"),
            SettingEntry(key: "alarm_devices", value: "iPhone"),
            SettingEntry(key: "habits", value: "wind_down|morning_light"),
            SettingEntry(key: "workdays", value: "mon|tue|wed|thu"),
            SettingEntry(key: "habits", value: "wind_down|yoga"),
            SettingEntry(key: "smart_window_min", value: "120"),
        ]
        let result = SerenaSettings().applying(entries)
        let settings = result.settings
        #expect(settings.scheduleDay(weekday: 1).wake == 390)
        #expect(settings.scheduleDay(weekday: 5).wake == 390)
        #expect(settings.scheduleDay(weekday: 6).wake == 480)
        #expect(settings.scheduleDay(weekday: 7).bedtime == 22 * 60 + 15)
        #expect(settings.scheduleDay(weekday: 6).alarmOn == false)
        #expect(settings.sleepGoalMinutes == 450)
        #expect(settings.smartWake == false)
        #expect(settings.alarmDevices == .phone)
        #expect(settings.enabledHabits == ["wind_down", "morning_light"])
        #expect(settings.workdays == [1, 2, 3, 4])
        #expect(result.problems.map(\.entry) == [8, 9])
        #expect(result.problems.first?.message == "habits: unbekannte Gewohnheit yoga – nimm eingebaute IDs")
        #expect(result.problems.last?.message == "smart_window_min muss zwischen 0 und 45 Minuten liegen")
        let wake = try #require(result.changes.first { $0.key == "wake.mon" })
        #expect(wake.text == "Aufwachzeit Montag: 06:45 → 06:30")
        let bedtime = try #require(result.changes.first { $0.key == "bedtime.sun" })
        #expect(bedtime.title == "Schlafenszeit vor Sonntag")
    }

    @Test func entriesRoundTrip() {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 435
        settings.alarmDevices = .both
        settings.snoozeMinutes = 7
        settings.workdays = [2, 3, 4, 5, 6]
        settings.enabledHabits = ["sleep_goal", "cool_dark_room"]
        var day = settings.scheduleDay(weekday: 3)
        day.wake = 5 * 60 + 50
        day.alarmOn = false
        settings.schedule[2] = day
        let back = SerenaSettings().applying(settings.csvEntries)
        #expect(back.problems.isEmpty)
        #expect(back.settings == settings)
        #expect(back.settings.changes(to: settings).isEmpty)
    }
}

@Suite("Import: the format's definition")
struct ImportFormatTests {
    let kit = ImportTestKit()

    @Test func everyFieldIsAColumnAndEveryColumnIsUsed() {
        let columns = Set(SerenaCSV.columns)
        #expect(columns.count == SerenaCSV.columns.count)
        var used: Set<String> = ["type"]
        for type in SerenaRowType.allCases {
            for field in SerenaCSV.fields(type) {
                #expect(columns.contains(field.column), "\(type.rawValue).\(field.column)")
                used.insert(field.column)
            }
        }
        #expect(used == columns)
        #expect(SerenaCSV.aliases.values.allSatisfy(columns.contains))
        #expect(Set(SerenaCSV.aliases.keys).isDisjoint(with: columns))
        #expect(SerenaCSV.header(for: [.guide]) == ["type", "key", "title", "kind", "voice", "ambience", "duration_min", "text"])
    }

    @Test func textsWithOuterWhitespaceStayUnchanged() throws {
        let guide = SleepGuide(key: "spaced", title: "Spaced", script: "\nHello there.\n")
        let note = CoachNote(key: "n", title: "N", body: "Body text \n")
        let records = SerenaRecords(guides: [guide], notes: [note])
        let back = kit.importing(SerenaCSV.export(records, clock: kit.clock, types: [.guide, .note]), into: records)
        #expect(back.unchanged == 2)
        #expect(back.updates == 0)
    }
}
