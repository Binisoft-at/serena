import BinisoftKitCore
import Foundation
import Testing
@testable import SerenaCore

// Edge cases of the import, programs and guides: huge numbers, daylight saving time, row numbers,
// AI chatter, empty lists, key spelling, and values from synced records that are out of range.

@Suite("Import: edge cases of values and files")
struct ImportEdgeValueTests {
    let kit = ImportTestKit()

    @Test func hugeNumbersAreReportedNotCrashed() throws {
        let csv = """
        type,key,wake_day,woke,quality,energy,awake_min,value,days,program,day,shift_min,duration_min,title,text
        night,,2026-11-22,07:00,1e30,-1e30,,,,,,,,,
        night,,2026-11-23,07:00,,,1e30,,,,,,,,
        setting,snooze_min,,,,,,1e30,,,,,,,
        setting,sleep_goal_min,,,,,,1e300h,,,,,,,
        program,big,,,,,,,1e30,,,,,Big,
        program_day,,,,,,,,,big,1e30,,,,
        program_day,,,,,,,,,big,1,1e30,,,
        guide,huge,,,,,,,,,,,1e30,Huge,Rest now.
        """
        let plan = kit.importing(csv)
        let byRow = Dictionary(grouping: plan.issues, by: \.row).mapValues { $0.map(\.message) }
        #expect(byRow[2] == ["quality 1e30 liegt außerhalb von 1–5 – auf 5 gesetzt", "energy -1e30 liegt außerhalb von 1–5 – auf 1 gesetzt"])
        #expect(byRow[3] == ["awake_min „1e30“ ist keine Minutenzahl (0–720)"])
        #expect(byRow[4] == ["snooze_min: „1e30“ ist keine Minutenzahl"])
        #expect(byRow[5] == ["sleep_goal_min: „1e300h“ ist keine Dauer (Minuten, 7.5h oder 7:30)"])
        #expect(byRow[6] == ["days „1e30“ ist keine Anzahl von Tagen (1–365) – ignoriert"])
        #expect(byRow[7] == ["day „1e30“ ist keine Tagesnummer (1–365)"])
        #expect(byRow[8] == ["shift_min „1e30“ muss eine Minutenzahl zwischen -240 und 240 sein – ignoriert"])
        #expect(byRow[9] == ["duration_min „1e30“ liegt nicht bei 1–180 Minuten – ignoriert"])
        #expect(plan.nights.entries.first?.record.quality == 5)
        #expect(plan.nights.entries.first?.record.energy == 1)
        #expect(SerenaValue.int("1e30") == nil)
        #expect(SerenaValue.int("12,6") == 13)
        #expect(SerenaValue.minutesText(.infinity) == "")
        #expect(SerenaValue.minutesText(12.5) == "12.5")
        #expect(SerenaValue.minutesText(15) == "15")
        // Minutes have two digits: hours of sleep in a time column are not a clock time.
        #expect(SerenaValue.clock("7.5") == nil)
        #expect(SerenaValue.clock("6:5") == nil)
        #expect(SerenaValue.clock("06:05:30") == 365)
        let slug = SerenaCSV.slug(String(repeating: "a", count: 59) + " b")
        #expect(slug == String(repeating: "a", count: 59))
    }

    @Test func timestampsWithoutSecondsAndAppleHealthStamps() throws {
        let clock = kit.clock
        #expect(SerenaValue.time("2026-11-22T06:50+01:00", clock: clock) == .moment(kit.t("2026-11-22T06:50:00+01:00")))
        #expect(SerenaValue.time("2026-11-22T05:50Z", clock: clock) == .moment(kit.t("2026-11-22T06:50:00+01:00")))
        #expect(SerenaValue.time("2026-11-22 06:50:00 +0100", clock: clock) == .moment(kit.t("2026-11-22T06:50:00+01:00")))
        #expect(SerenaValue.time("2026-11-22 01:50:00 -0400", clock: clock) == .moment(kit.t("2026-11-22T06:50:00+01:00")))
        #expect(SerenaValue.time("2026-11-22T06:50:30", clock: clock) == .moment(kit.t("2026-11-22T06:50:30+01:00")))
        #expect(SerenaValue.time("22.11.2026 06:50", clock: clock) == .moment(kit.t("2026-11-22T06:50:00+01:00")))
        #expect(SerenaValue.time("2026-11-22T25:50+01:00", clock: clock) == nil)
        #expect(SerenaValue.time("2026-11-22T06:50+25:00", clock: clock) == nil)
        #expect(SerenaValue.day("2026-1-5") == "2026-01-05")
        #expect(SerenaValue.day("2026/11/22") == "2026-11-22")
        #expect(SerenaValue.day("22.11.2026 23:10") == "2026-11-22")
        #expect(SerenaValue.day("2026-11-22T06:50:00+01:00") == "2026-11-22")
        #expect(SerenaValue.day("2026-13-01") == nil)
        #expect(SerenaValue.day("tomorrow") == nil)

        let plan = kit.importing("type,wake_day,asleep,woke\nnight,,2026-11-21 23:40:00 +0100,2026-11-22T06:30+01:00\n")
        #expect(plan.issues.isEmpty, "\(kit.messages(plan))")
        let night = try #require(plan.nights.entries.first?.record)
        #expect(night.wakeDay == "2026-11-22")
        #expect(night.asleepAt == kit.t("2026-11-21T23:40:00+01:00"))
    }

    @Test func clockTimesKeepTheirHourWhenDaylightSavingTimeChanges() throws {
        // Vienna: summer time starts on 2026-03-29 (02:00 → 03:00) and ends on 2026-10-25 (03:00 → 02:00).
        let clock = kit.clock
        #expect(clock.date(day: "2026-03-29", minutes: 410) == kit.t("2026-03-29T06:50:00+02:00"))
        #expect(clock.date(day: "2026-03-29", minutes: 150) == kit.t("2026-03-29T03:30:00+02:00"))
        #expect(clock.date(day: "2026-10-25", minutes: 410) == kit.t("2026-10-25T06:50:00+01:00"))
        #expect(clock.date(day: "2026-11-22", minutes: -360) == kit.t("2026-11-21T18:00:00+01:00"))
        #expect(clock.date(day: "2026-11-22", minutes: 1500) == kit.t("2026-11-23T01:00:00+01:00"))
        #expect(clock.date(day: "2026-11-22", minutes: -1440) == kit.t("2026-11-21T00:00:00+01:00"))
        #expect(clock.date(day: "2026-11-31", minutes: 0) == nil)
        #expect(clock.date(day: "2026-11-22", minutes: Int.max) == nil)
        #expect(clock.date(day: "2026-11-22", minutes: Int.min) == nil)

        let plan = kit.importing("""
        type,wake_day,in_bed,woke
        night,2026-03-29,23:00,06:50
        night,2026-10-25,23:00,06:50
        """)
        #expect(plan.issues.isEmpty, "\(kit.messages(plan))")
        let nights = Dictionary(uniqueKeysWithValues: plan.records.nights.map { ($0.wakeDay, $0) })
        let spring = try #require(nights["2026-03-29"])
        #expect(spring.inBedAt == kit.t("2026-03-28T23:00:00+01:00"))
        #expect(spring.wokeAt == kit.t("2026-03-29T06:50:00+02:00"))
        // An hour less in bed, as the clocks went forward.
        #expect(abs((spring.sleepMinutes ?? 0) - 410) < 0.001)
        let autumn = try #require(nights["2026-10-25"])
        #expect(autumn.wokeAt == kit.t("2026-10-25T06:50:00+01:00"))
        #expect(abs((autumn.sleepMinutes ?? 0) - 530) < 0.001)

        // The export writes them back as clock times, and they import unchanged.
        let records = plan.records
        let csv = SerenaCSV.export(records, clock: clock, types: [.night])
        #expect(csv.contains("2026-03-29,23:00,,06:50"))
        #expect(kit.importing(csv, into: records).unchanged == 2)

        // The alarm of that morning rings at 06:45 on the clock.
        let night = NightPlan(wakeDay: "2026-03-29", wake: 405, bedtime: 22 * 60 + 30, alarmOn: true, smartWindow: 0)
        #expect(night.wakeDate(clock: clock) == kit.t("2026-03-29T06:45:00+02:00"))
        #expect(night.bedtimeDate(clock: clock) == kit.t("2026-03-28T22:30:00+01:00"))
    }

    @Test func rowNumbersCountBlankRowsAndKeepMultilineCellsInOneRow() {
        let csv = """
        type,wake_day,woke,quality,text
        night,2026-11-20,07:00,4,"Line one
        line two"

        night,2026-11-21,07:00,9,
        night,bad-date,07:00,4,
        """
        let plan = kit.importing(csv)
        #expect(plan.issues.map(\.text) == [
            "Zeile 4: quality 9 liegt außerhalb von 1–5 – auf 5 gesetzt",
            "Zeile 5: wake_day „bad-date“ ist kein Datum – schreib JJJJ-MM-TT",
        ])
        #expect(plan.nights.entries.first?.record.note == "Line one\nline two")
        #expect(plan.rowCount == 3)
    }

    @Test func chatterWithoutAFenceAndACutOffFenceAreSkipped() {
        let chatter = kit.importing("""
        Sure! Here is your file, with the nights you sent:

        type,wake_day,woke,quality
        night,2026-11-22,07:00,4
        """)
        #expect(chatter.issues.isEmpty, "\(kit.messages(chatter))")
        #expect(chatter.nights.creates == 1)
        #expect(chatter.issues.isEmpty)

        let cutOff = kit.importing("""
        Here you go:
        ```csv
        type,wake_day,woke
        night,2026-11-22,07:00
        """)
        #expect(cutOff.issues.isEmpty, "\(kit.messages(cutOff))")
        #expect(cutOff.nights.creates == 1)

        let closingOnly = kit.importing("type,wake_day,woke\nnight,2026-11-22,07:00\n```\nAnything else?\n")
        #expect(closingOnly.issues.isEmpty, "\(kit.messages(closingOnly))")
        #expect(closingOnly.nights.creates == 1)
    }

    @Test func morningHabitsCountForTheirMorningUntilSixPM() throws {
        let plan = kit.importing("""
        type,habit,wake_day,time
        habit_check,morning_light,2026-11-22,12:30
        habit_check,wind_down,2026-11-22,12:30
        habit_check,morning_light,,2026-11-22T19:00:00+01:00
        habit_check,wind_down,,2026-11-22T19:00:00+01:00
        """)
        #expect(plan.issues.isEmpty, "\(kit.messages(plan))")
        let checks = plan.records.habitChecks
        #expect(checks.map(\.wakeDay) == ["2026-11-22", "2026-11-22", "2026-11-23", "2026-11-23"])
        #expect(checks[0].doneAt == kit.t("2026-11-22T12:30:00+01:00"))
        #expect(checks[1].doneAt == kit.t("2026-11-21T12:30:00+01:00"))
        // The same rule as a check-off in the app.
        let light = try #require(HabitCatalog.builtIn("morning_light"))
        #expect(HabitCatalog.wakeDay(for: light, doneAt: checks[2].doneAt, clock: kit.clock) == checks[2].wakeDay)

        // A morning routine's check at 12:30 exports as a clock time and comes back unchanged.
        let routine = CustomRoutine(id: SerenaCSV.routineID(forKey: "stretch"), title: "Stretch", timing: .morning)
        let check = HabitCheck(habit: routine.ref, wakeDay: "2026-11-22", doneAt: kit.t("2026-11-22T12:30:00+01:00"))
        let records = SerenaRecords(routines: [routine], habitChecks: [check, checks[0]])
        let csv = SerenaCSV.export(records, clock: kit.clock, types: [.routine, .habitCheck])
        #expect(csv.contains("\(routine.ref),12:30,"))
        #expect(csv.contains("morning_light,12:30,"))
        let back = kit.importing(csv, into: records)
        #expect(back.issues.isEmpty, "\(kit.messages(back))")
        #expect(back.unchanged == 3)
    }

    @Test func emptyHabitAndWorkdayListsRoundTrip() {
        var settings = SerenaSettings()
        settings.enabledHabits = []
        settings.workdays = []
        let entries = settings.csvEntries
        #expect(entries.first { $0.key == "habits" }?.value == "none")
        #expect(entries.first { $0.key == "workdays" }?.value == "none")
        let back = SerenaSettings().applying(entries)
        #expect(back.problems.isEmpty)
        #expect(back.settings == settings)

        let records = SerenaRecords(settings: settings)
        let plan = kit.importing(SerenaCSV.export(records, clock: kit.clock, types: [.setting]), into: records)
        #expect(plan.issues.isEmpty, "\(kit.messages(plan))")
        #expect(plan.settingChanges.isEmpty)
        #expect(!plan.hasChanges)
    }

    @Test func smartWindowStaysWithinWhatAnAlarmCanUse() {
        var settings = SerenaSettings()
        #expect(settings.apply(SettingEntry(key: "smart_window_min", value: "45")) == nil)
        #expect(settings.smartWindowMinutes == 45)
        #expect(settings.apply(SettingEntry(key: "smart_window_min", value: "60")) == "smart_window_min muss zwischen 0 und 45 Minuten liegen")
        #expect(settings.smartWindowMinutes == 45)
    }
}

@Suite("Import: edge cases of keys, issues and order")
struct ImportEdgeKeyTests {
    let kit = ImportTestKit()

    @Test func keysWithOtherSpellingMatchTheExistingRecords() {
        let program = SleepProgram(key: "Evening-Plan", title: "Evening plan",
                                   days: [ProgramDay(day: 1, title: "One", tasks: ["Dim the lights"], guide: "Calm Night")])
        let guide = SleepGuide(key: "Calm Night", title: "Calm night", script: "Rest now.")
        let note = CoachNote(key: "Light-First", title: "Light first", body: "Go outside.")
        let records = SerenaRecords(programs: [program], guides: [guide], notes: [note])
        let csv = SerenaCSV.export(records, clock: kit.clock, types: [.program, .programDay, .guide, .note])
        let back = kit.importing(csv, into: records)
        #expect(back.issues.isEmpty, "\(kit.messages(back))")
        #expect(back.creates == 0)
        #expect(back.updates == 0)
        #expect(back.unchanged == 3)
        #expect(back.programs.entries.first?.record.key == "Evening-Plan")
    }

    @Test func theSameProblemTwiceInOneRowIsListedOnce() {
        let plan = kit.importing("type,key,title,text\nguide,odd,Odd,Hello. [laugh] There. [laugh] [sigh]\n")
        #expect(plan.warnings.map(\.message) == ["Unbekannte Markierung [laugh] – weggelassen", "Unbekannte Markierung [sigh] – weggelassen"])
        #expect(Set(plan.issues.map(\.id)).count == plan.issues.count)
        // The preview may be built in the background and handed to the UI.
        let sendable: any Sendable = plan
        #expect(sendable is SerenaImport)
    }

    @Test func issuesKeepTheOrderTheyWereFoundIn() {
        let issues = (0..<40).map { SerenaImportIssue(row: 2, severity: .warning, message: "Warning \($0)") }
            + [SerenaImportIssue(row: 2, severity: .error, message: "The error"),
               SerenaImportIssue(row: 1, severity: .warning, message: "Header")]
        let ordered = SerenaImport.ordered(issues)
        #expect(ordered.map(\.message) == ["Header", "The error"] + (0..<40).map { "Warning \($0)" })
    }

    @Test func routinesWithTheSameTitleExportInTheSameOrder() {
        let a = CustomRoutine(id: SerenaCSV.stableUUID("a"), title: "Stretch")
        let b = CustomRoutine(id: SerenaCSV.stableUUID("b"), title: "stretch", timing: .morning)
        let one = SerenaCSV.export(SerenaRecords(routines: [a, b]), clock: kit.clock, types: [.routine])
        let other = SerenaCSV.export(SerenaRecords(routines: [b, a]), clock: kit.clock, types: [.routine])
        #expect(one == other)
    }

    @Test func programTargetsWithLessThanSevenHoursInBedAreFlagged() {
        let csv = """
        type,key,title,program,day,bedtime,wake
        program,short-nights,Short nights,,,,
        program_day,,,short-nights,1,00:30,
        program_day,,,short-nights,2,,06:00
        program_day,,,short-nights,3,22:30,
        program_day,,,short-nights,4,08:00,06:45
        program_day,,,short-nights,5,,07:30
        """
        let plan = kit.importing(csv)
        #expect(plan.errors.isEmpty)
        #expect(plan.warnings.map(\.text) == [
            "Zeile 3: Schlafenszeit 00:30 an Tag 1 und Aufwachzeit 06:00 an Tag 2 lassen nur 5 h 30 min im Bett – plane mindestens 7 Stunden",
            "Zeile 6: Schlafenszeit 08:00 an Tag 4 und Aufwachzeit 07:30 an Tag 5 lassen keine Zeit im Bett",
        ])
        #expect(plan.programs.creates == 1)
    }
}

@Suite("Programs and guides: edge cases")
struct ProgramGuideEdgeTests {
    let kit = ImportTestKit()

    @Test func aStartDayThatIsNoDateMeansNotStarted() {
        let program = SleepProgram(key: "x", title: "X", startDay: "", days: [ProgramDay(day: 1, wake: 6 * 60)])
        #expect(program.status(on: "2026-11-22", clock: kit.clock) == .notStarted)
        #expect(program.dayNumber(on: "2026-11-22", clock: kit.clock) == nil)
        #expect(program.endDay(clock: kit.clock) == nil)
        #expect(SleepProgram.active([program], wakeDay: "2026-11-22", clock: kit.clock) == nil)
        let started = program.started(on: "2026-11-22")
        #expect(started.dayNumber(on: "not a day", clock: kit.clock) == nil)
        #expect(started.status(on: "2026-11-22", clock: kit.clock) == .running(day: 1))
    }

    @Test func aLengthBelowOneDoesNotCrash() {
        var program = SleepProgram(key: "x", title: "X", startDay: "2026-11-22")
        program.length = 0
        #expect(program.dayNumber(on: "2026-11-22", clock: kit.clock) == nil)
        #expect(program.status(on: "2026-11-22", clock: kit.clock) == .finished)
        #expect(program.endDay(clock: kit.clock) == "2026-11-22")
        program.length = -3
        #expect(program.dayNumber(on: "2026-11-22", clock: kit.clock) == nil)
    }

    @Test func targetsOutOfRangeStayOnTheClock() {
        let program = SleepProgram(key: "w", title: "W", startDay: "2026-11-23", days: [
            ProgramDay(day: 1, bedtime: -30, wake: 2000),
            ProgramDay(day: 2, shiftMinutes: Int.max),
            ProgramDay(day: 3, shiftMinutes: Int.min),
        ])
        let settings = SerenaSettings()
        let first = program.plan(wakeDay: "2026-11-23", settings: settings, clock: kit.clock)
        #expect(first.wake == 2000 - 1440)
        let second = program.plan(wakeDay: "2026-11-24", settings: settings, clock: kit.clock)
        #expect(second.bedtime == 1440 - 30)
        for day in ["2026-11-24", "2026-11-25", "2026-11-26"] {
            let plan = program.plan(wakeDay: day, settings: settings, clock: kit.clock)
            #expect((0..<1440).contains(plan.wake) && (0..<1440).contains(plan.bedtime), "\(day)")
        }
    }

    @Test func ownTasksAreFoundForARestart() {
        let reset = SleepProgram(key: "reset", title: "Reset")
        #expect(reset.ownsTask("reset-d2-t1"))
        #expect(reset.ownsTask("reset-d10-t3"))
        #expect(!reset.ownsTask("reset-d2-plan-d1-t1"))
        #expect(!reset.ownsTask("other-d1-t1"))
        #expect(!reset.ownsTask("reset-d2"))
        let plan = SleepProgram(key: "reset-d2-plan", title: "Plan")
        #expect(plan.ownsTask("reset-d2-plan-d1-t1"))
        let done: Set<String> = ["reset-d1-t1", "reset-d2-plan-d1-t1"]
        #expect(done.filter { !reset.ownsTask($0) } == ["reset-d2-plan-d1-t1"])
    }

    @Test func programDaysDecodeWithADayOfAtLeastOne() throws {
        let day = try JSONDecoder().decode(ProgramDay.self, from: Data(#"{"day":0,"title":"Zero","wake":"soon"}"#.utf8))
        #expect(day.day == 1)
        #expect(day.title == "Zero")
        #expect(day.wake == nil)
    }

    @Test func secondsAndBreathingRejectWhatCannotBeTimed() throws {
        #expect(GuideScript.seconds("1:nan") == nil)
        #expect(GuideScript.seconds("1:inf") == nil)
        #expect(GuideScript.seconds("-1:30") == nil)
        #expect(GuideScript.seconds("1:1e5") == nil)
        #expect(GuideScript.seconds("0:45") == 45)
        #expect(GuideScript.breathPattern("in 4 out 6 for 1:nan") == nil)
        #expect(GuideScript.breathPattern("in 0.001 out 0.001 x100000000") == nil)
        let endless = try #require(GuideScript.breathPattern("in 4 out 6 for 99999999999999999999h"))
        #expect(endless.cycles > 0)
        let timeline = GuideScript.timeline("[breathe in 4 out 6 for 99999999999999999999h]")
        #expect(timeline.duration <= GuideScript.maxBreathingSeconds)
        #expect(timeline.warnings.count == 1)
    }

    @Test func markupWithLineBreaksAndWordlessTextIsHandled() {
        let timeline = GuideScript.timeline("Rest here. [pause\n5s] … [bell] — [fade\tout]")
        #expect(timeline.warnings.isEmpty)
        #expect(timeline.chunks.map(\.text) == ["Rest here."])
        #expect(timeline.steps.map(\.action) == [.speak(GuideSpeechChunk(index: 0, text: "Rest here.")), .pause, .bell, .fadeOut])
        #expect(abs(timeline.steps[1].duration - 5) < 0.001)
        #expect(GuideTimeline(steps: [], startAmbience: .none, duration: .infinity, warnings: []).minutes == 0)
        #expect(GuideTimeline(steps: [], startAmbience: .none, duration: .nan, warnings: []).minutes == 0)
    }

    @Test func chunksWithATinyLimitStillEnd() {
        let pieces = GuideScript.chunks("One. Two.", limit: 0)
        #expect(pieces.allSatisfy { $0.count == 1 })
        #expect(pieces.joined() == "One.Two.")
        #expect(GuideScript.chunks("Hello there.", limit: -5).count == 11)
    }
}

@Suite("Import: the docs match the code")
struct ImportDocsTests {
    func repositoryFile(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func aiPromptDocContainsEveryPromptAsTheAppWritesIt() throws {
        let doc = try repositoryFile("docs/AI_PROMPT.md")
        for kind in AIPromptKind.allCases {
            #expect(doc.contains(AIPrompts.text(kind)), "docs/AI_PROMPT.md is out of date for \(kind.rawValue)")
        }
    }

    @Test func csvFormatDocNamesEveryColumnAndSettingKey() throws {
        let doc = try repositoryFile("docs/CSV_FORMAT.md")
        for column in SerenaCSV.columns {
            #expect(doc.contains("`\(column)`"), "\(column)")
        }
        for key in SerenaSettings.csvKeys where !key.contains(".") {
            #expect(doc.contains("`\(key)`"), "\(key)")
        }
        #expect(doc.contains("0–45 minutes"))
    }
}
