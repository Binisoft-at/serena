import Foundation
import Testing
@testable import SerenaCore

/// Binisoft exchange (Auftrag §10 – 3, 4, 5, 8, 9; §5, §6): day files and `source.json` in a temporary
/// folder, written the way ThaliaDelivery runs a pass. Neutral example data only.
@Suite("Thalia exchange: files")
struct ThaliaFilesTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func at(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// `<tmp>/serena-files-<uuid>/Serena` – not created here: the writer makes the folders it needs.
    func makeFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("serena-files-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Serena", isDirectory: true)
    }

    func remove(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    /// One pass as ThaliaDelivery runs it: the facts of today and the 62 days before, the changed day files,
    /// `source.json` while delivering is on. True when something on disk changed.
    @discardableResult
    func pass(_ input: ThaliaFeed.Input, folder: URL, today: String, now: String, appVersion: String = "1.0.0") throws -> Bool {
        let facts = ThaliaFeed.facts(input, days: ThaliaExchangeWriter.coveredDays(today: today), clock: clock)
        var changed = try ThaliaExchangeWriter.sync(facts, source: ThaliaFeed.source, appFolder: folder, today: today,
                                                    now: at(now), timeZone: clock.timeZone)
        if input.settings.thaliaDeliver {
            let refs = ThaliaFeed.refs(settings: input.settings, routines: input.routines, programs: input.programs)
            if try ThaliaExchangeWriter.writeSource(refs: refs, app: ThaliaFeed.appName, appVersion: appVersion,
                                                    appFolder: folder, now: at(now), timeZone: clock.timeZone) {
                changed = true
            }
        }
        return changed
    }

    func dayURL(_ folder: URL, _ day: String) -> URL {
        BinisoftExchange.dayFileURL(appFolder: folder, day: day)
    }

    func sourceURL(_ folder: URL) -> URL {
        BinisoftExchange.exchangeFolder(appFolder: folder).appendingPathComponent(BinisoftExchange.sourceFileName)
    }

    /// The day file as Thalia reads it (folder and file name checked, nothing skipped); nil without a file.
    func dayFile(_ folder: URL, _ day: String) throws -> ExchangeDayFile? {
        let url = dayURL(folder, day)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let read = try ExchangeReader.dayFile(Data(contentsOf: url), folder: "Serena",
                                              fileName: BinisoftExchange.dayFileName(day)).get()
        #expect(read.skipped.isEmpty)
        return read.file
    }

    func source(_ folder: URL) throws -> ExchangeSourceInfo {
        try ExchangeReader.source(Data(contentsOf: sourceURL(folder)), folder: "Serena").get()
    }

    /// Everything in `exchange/days`, sorted.
    func dayNames(_ folder: URL) -> [String] {
        let path = BinisoftExchange.daysFolder(appFolder: folder).path
        return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted()
    }

    func fixture(_ path: String) throws -> Data {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try Data(contentsOf: root.appendingPathComponent("exchange").appendingPathComponent(path))
    }

    /// The night of the fixture: 21 → 22 Nov. 2026, 23:20–06:50, 6 minutes awake, rated 4.
    func fixtureNight() -> NightLog {
        NightLog(id: UUID(uuidString: "6F1A2C00-0000-4000-8000-000000000001")!, wakeDay: "2026-11-22",
                 inBedAt: at("2026-11-21T23:20:00+01:00"), wokeAt: at("2026-11-22T06:50:00+01:00"), awakeMinutes: 6,
                 quality: 4, origin: .tapped, modifiedAt: at("2026-11-22T06:51:00+01:00"))
    }

    func goalSettings() -> SerenaSettings {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 420
        return settings
    }

    /// The fixture's night and wind-down, without the extras (Thalia's v18 fixture knows the four metrics only).
    func fixtureInput() -> ThaliaFeed.Input {
        let windDown = HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:40:00+01:00"))
        return ThaliaFeed.Input(nights: [fixtureNight()], checks: [windDown], routines: [], settings: goalSettings(),
                                extras: [])
    }

    // 5. Every test file of the Auftrag reads, and Serena's own files for the same night are the fixture files.
    @Test func fixturesReadAndOwnFilesMatchThem() throws {
        for (folder, count) in [("Serena", 7), ("Theo", 4), ("George", 3)] {
            let read = try ExchangeReader.dayFile(fixture("\(folder)/exchange/days/2026-11-22.json"), folder: folder,
                                                  fileName: "2026-11-22.json").get()
            #expect(read.skipped.isEmpty)
            #expect(read.file.facts.count == count)
            #expect(read.file.facts.allSatisfy { $0.isKnown })
        }
        // George's workout from Apple Health is read, but it is the one fact Thalia never uses.
        let george = try ExchangeReader.dayFile(fixture("George/exchange/days/2026-11-22.json"), folder: "George").get()
        #expect(george.file.facts.filter { !$0.isFromApp }.map(\.id) == ["wo-HK01"])
        for folder in ["Serena", "Theo"] {
            let info = try ExchangeReader.source(fixture("\(folder)/exchange/source.json"), folder: folder).get()
            #expect(info.app == folder)
            #expect(!info.refs.isEmpty)
        }
        let catalog = try ExchangeReader.catalog(fixture("Thalia/exchange/catalog.json")).get()
        #expect(catalog.source == "thalia")
        #expect(catalog.week == "2026-W47")
        #expect(catalog.segment?.id == "seg-2")
        let sizes: [Int] = [catalog.goals.count, catalog.categories.count, catalog.measures.count, catalog.results.count]
        #expect(sizes == [4, 4, 4, 4])
        #expect(catalog.results.compactMap(\.source) == ["list:buch", "app:finn:net_worth", "app:finn:account_balance=acc-giro"])

        // Written at the fixture's moment: the same day file and the same source.json.
        let folder = makeFolder()
        defer { remove(folder) }
        try pass(fixtureInput(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:05:00+01:00")
        #expect(dayNames(folder) == ["2026-11-22.json"])
        let expectedDay = try ExchangeReader.dayFile(fixture("Serena/exchange/days/2026-11-22.json")).get().file
        #expect(try dayFile(folder, "2026-11-22") == expectedDay)
        let expectedSource = try ExchangeReader.source(fixture("Serena/exchange/source.json")).get()
        #expect(try source(folder) == expectedSource)
        // Byte for byte: the fixtures in the exchange's own form (compact, keys sorted) are Serena's files.
        #expect(try Data(contentsOf: dayURL(folder, "2026-11-22")) == expectedDay.encoded())
        #expect(try Data(contentsOf: sourceURL(folder)) == BinisoftExchange.encode(expectedSource))

        // The same form: compact, keys sorted, numbers as JSON numbers, slashes not escaped.
        let text = try String(decoding: Data(contentsOf: dayURL(folder, "2026-11-22")), as: UTF8.self)
        #expect(text.hasPrefix(#"{"day":"2026-11-22","facts":[{"at":"2026-11-21T22:40:00+01:00","id":"wind_down-2026-11-22","#))
        #expect(text.hasSuffix(#"],"generatedAt":"2026-11-22T07:05:00+01:00","source":"serena","v":1}"#))
        #expect(!text.contains("\n"))
        #expect(!text.contains("\\/"))
        for number in [#""value":1400}"#, #""value":410}"#, #""value":7.4}"#, #""value":4}"#] {
            #expect(text.contains(number))
        }
        let sourceText = try String(decoding: Data(contentsOf: sourceURL(folder)), as: UTF8.self)
        #expect(sourceText.hasPrefix(#"{"app":"Serena","appVersion":"1.0.0","generatedAt":"2026-11-22T07:05:00+01:00","refs":["#))
        #expect(sourceText.hasSuffix(#"],"source":"serena","v":1}"#))
    }

    // 4. Rules 4 and 8: unchanged facts in any order leave the file alone, an emptied day is written once,
    //    only today and the 62 days before are written, older day files go, other files stay.
    @Test func filesChangeOnlyWhenTheirFactsDo() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        let facts = ThaliaFeed.facts(fixtureInput(), days: ["2026-11-22"], clock: clock)
        let url = dayURL(folder, "2026-11-22")
        #expect(try ThaliaExchangeWriter.sync(facts, source: "serena", appFolder: folder, today: "2026-11-22",
                                              now: at("2026-11-22T07:05:00+01:00"), timeZone: clock.timeZone))
        let written = try Data(contentsOf: url)

        // The same facts in another order: the same file, nothing written, generatedAt stays.
        var reversed = facts
        reversed["2026-11-22"]?.reverse()
        #expect(try !ThaliaExchangeWriter.sync(reversed, source: "serena", appFolder: folder, today: "2026-11-22",
                                               now: at("2026-11-22T09:00:00+01:00"), timeZone: clock.timeZone))
        #expect(try Data(contentsOf: url) == written)
        #expect(try dayFile(folder, "2026-11-22")?.generatedAt == "2026-11-22T07:05:00+01:00")

        // Emptied: "facts":[] once – later passes leave the empty file as it is.
        #expect(try ThaliaExchangeWriter.sync([:], source: "serena", appFolder: folder, today: "2026-11-22",
                                              now: at("2026-11-22T09:01:00+01:00"), timeZone: clock.timeZone))
        let empty = try Data(contentsOf: url)
        #expect(String(decoding: empty, as: UTF8.self).contains(#""facts":[]"#))
        #expect(try !ThaliaExchangeWriter.sync([:], source: "serena", appFolder: folder, today: "2026-11-22",
                                               now: at("2026-11-22T09:02:00+01:00"), timeZone: clock.timeZone))
        #expect(try Data(contentsOf: url) == empty)

        // 62 days: on the 21st the 20 Sep. is still written; on the 22nd it is too old and removed (and not
        // written again), 21 Sep. stays. A dotfile and a file that is no day file are never touched.
        let old = ["2026-09-20": [ExchangeFact(id: "sleep_h-2026-09-20", kind: "value", ref: "sleep_h", value: 8,
                                               unit: "h", metric: "sleep_h", at: "2026-09-20T07:00:00+02:00")],
                   "2026-09-21": [ExchangeFact(id: "sleep_h-2026-09-21", kind: "value", ref: "sleep_h", value: 7,
                                               unit: "h", metric: "sleep_h", at: "2026-09-21T07:00:00+02:00")]]
        #expect(ThaliaExchangeWriter.coveredDays(today: "2026-11-21").last == "2026-09-20")
        try ThaliaExchangeWriter.sync(old, source: "serena", appFolder: folder, today: "2026-11-21",
                                      now: at("2026-11-21T09:00:00+01:00"), timeZone: clock.timeZone)
        let days = BinisoftExchange.daysFolder(appFolder: folder)
        try Data("{}".utf8).write(to: days.appendingPathComponent(".x.json"))
        try Data("x".utf8).write(to: days.appendingPathComponent("notes.txt"))
        #expect(dayNames(folder) == [".x.json", "2026-09-20.json", "2026-09-21.json", "2026-11-22.json", "notes.txt"])
        #expect(try ThaliaExchangeWriter.sync(old, source: "serena", appFolder: folder, today: "2026-11-22",
                                              now: at("2026-11-22T09:03:00+01:00"), timeZone: clock.timeZone))
        #expect(dayNames(folder) == [".x.json", "2026-09-21.json", "2026-11-22.json", "notes.txt"])
        #expect(try dayFile(folder, "2026-09-21")?.facts.map(\.id) == ["sleep_h-2026-09-21"])
    }

    // 4./9. No day in the future: the wind-down ticked tonight belongs to tomorrow's file, written once it is today.
    //       A night lands only in the file of its wake-up day; a nap gives no file.
    @Test func aNightLandsInTheFileOfItsWakeUpDay() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        var nights: [NightLog] = []
        var checks: [HabitCheck] = []
        func input() -> ThaliaFeed.Input {
            ThaliaFeed.Input(nights: nights, checks: checks, routines: [], settings: goalSettings())
        }

        // Evening of the 21st: wind-down ticked at 22:40, "Ins Bett" at 23:20.
        let windDown = try #require(HabitCatalog.builtIn("wind_down"))
        let tick = at("2026-11-21T22:40:00+01:00")
        checks.append(HabitCheck(habit: "wind_down", wakeDay: HabitCatalog.wakeDay(for: windDown, doneAt: tick, clock: clock),
                                 doneAt: tick))
        let bed = at("2026-11-21T23:20:00+01:00")
        #expect(NightFlow.bedAction(at: bed, nights: nights, clock: clock) == .start(wakeDay: "2026-11-22"))
        nights.append(NightFlow.startNight(at: bed, wakeDay: "2026-11-22"))

        // Still the 21st: the 22nd lies in the future – no day file yet (source.json is there).
        try pass(input(), folder: folder, today: "2026-11-21", now: "2026-11-21T23:25:00+01:00")
        #expect(dayNames(folder).isEmpty)
        #expect(FileManager.default.fileExists(atPath: sourceURL(folder).path))

        // Day change: the night so far – the wind-down, bedtime and "in bed on time"; no wake-up, no hours yet.
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T00:05:00+01:00"))
        #expect(try dayFile(folder, "2026-11-22")?.facts.map(\.id)
            == ["wind_down-2026-11-22", "bedtime-2026-11-22", "in_bed_on_time-2026-11-22"])

        // "Ich bin wach" at 06:50: the whole night in the file of the 22nd, none for the 21st.
        nights[0] = NightFlow.wakeUp(nights[0], at: at("2026-11-22T06:50:00+01:00"), clock: clock)
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T06:55:00+01:00"))
        #expect(dayNames(folder) == ["2026-11-22.json"])
        let day = try #require(try dayFile(folder, "2026-11-22"))
        #expect(day.facts.map(\.id) == ["wind_down-2026-11-22", "bedtime-2026-11-22", "in_bed_on_time-2026-11-22",
                                        "sleep_goal-2026-11-22", "sleep_h-2026-11-22", "wake_time-2026-11-22"])
        #expect(day.facts.first { $0.metric == "bedtime" }?.value == 1400)
        #expect(day.facts.first { $0.metric == "wake_time" }?.value == 410)
        #expect(day.facts.first { $0.metric == "sleep_h" }?.value == 7.5)
        #expect(day.facts.first { $0.ref == "wind_down" }?.at == "2026-11-21T22:40:00+01:00")
        let written = try Data(contentsOf: dayURL(folder, "2026-11-22"))

        // A nap that afternoon: no facts, no file for the 23rd, the 22nd as it was.
        let napStart = at("2026-11-22T14:00:00+01:00")
        #expect(NightFlow.bedAction(at: napStart, nights: nights, clock: clock) == .start(wakeDay: "2026-11-23"))
        nights.append(NightFlow.wakeUp(NightFlow.startNight(at: napStart, wakeDay: "2026-11-23"),
                                       at: at("2026-11-22T14:40:00+01:00"), clock: clock))
        try pass(input(), folder: folder, today: "2026-11-23", now: "2026-11-23T00:05:00+01:00")
        #expect(dayNames(folder) == ["2026-11-22.json"])
        #expect(try Data(contentsOf: dayURL(folder, "2026-11-22")) == written)
    }

    // 8. `value` facts: a changed, a moved, a deleted night and nights from another device land right.
    @Test func changedMovedDeletedAndSyncedNights() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        var nights = [NightLog(wakeDay: "2026-11-21", inBedAt: at("2026-11-20T23:00:00+01:00"),
                               wokeAt: at("2026-11-21T07:00:00+01:00"), origin: .tapped,
                               modifiedAt: at("2026-11-21T07:00:00+01:00")),
                      fixtureNight()]
        func input(_ list: [NightLog]? = nil) -> ThaliaFeed.Input {
            ThaliaFeed.Input(nights: list ?? nights, checks: [], routines: [], settings: goalSettings())
        }
        try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:05:00+01:00")
        #expect(dayNames(folder) == ["2026-11-21.json", "2026-11-22.json"])
        let day21 = try Data(contentsOf: dayURL(folder, "2026-11-21"))

        // Changed: up at 07:20 instead – the 22nd follows, the 21st is not touched.
        nights[1].wokeAt = at("2026-11-22T07:20:00+01:00")
        nights[1].modifiedAt = at("2026-11-22T07:21:00+01:00")
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:00:00+01:00"))
        let changed = try #require(try dayFile(folder, "2026-11-22"))
        #expect(changed.generatedAt == "2026-11-22T08:00:00+01:00")
        #expect(changed.facts.first { $0.metric == "wake_time" }?.value == 440)
        #expect(changed.facts.first { $0.metric == "sleep_h" }?.value == 7.9)
        #expect(try Data(contentsOf: dayURL(folder, "2026-11-21")) == day21)

        // Moved to another wake day (edited): both days are written.
        nights[0].wakeDay = "2026-11-20"
        nights[0].inBedAt = at("2026-11-19T23:00:00+01:00")
        nights[0].wokeAt = at("2026-11-20T07:00:00+01:00")
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:10:00+01:00"))
        #expect(try dayFile(folder, "2026-11-21")?.facts == [])
        #expect(try dayFile(folder, "2026-11-20")?.facts.first { $0.metric == "sleep_h" }?.value == 8)

        // Deleted: its day keeps a file without facts.
        nights.removeAll { $0.wakeDay == "2026-11-20" }
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:20:00+01:00"))
        #expect(try dayFile(folder, "2026-11-20")?.facts == [])

        // From another device (arrived by sync): its own day. A second copy of the 22nd (both devices started
        // the night) gives one set of facts – the newer copy's values.
        let other = NightLog(wakeDay: "2026-11-19", inBedAt: at("2026-11-18T22:30:00+01:00"),
                             wokeAt: at("2026-11-19T06:30:00+01:00"), origin: .alarm,
                             modifiedAt: at("2026-11-19T06:30:00+01:00"))
        let copy = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:25:00+01:00"), quality: 2, origin: .tapped,
                            modifiedAt: at("2026-11-21T23:25:00+01:00"))
        #expect(try pass(input(nights + [other, copy]), folder: folder, today: "2026-11-22", now: "2026-11-22T08:30:00+01:00"))
        #expect(try dayFile(folder, "2026-11-19")?.facts.first { $0.metric == "wake_time" }?.value == 390)
        let merged = try #require(try dayFile(folder, "2026-11-22"))
        #expect(merged.facts.filter { $0.metric == "bedtime" }.map(\.value) == [1400])
        #expect(merged.facts.filter { $0.metric == "sleep_quality" }.map(\.value) == [4])
        #expect(merged.generatedAt == "2026-11-22T08:00:00+01:00")

        // Whatever order the store returns the records in, the files stay byte for byte the same.
        let before = dayNames(folder).map { try? Data(contentsOf: BinisoftExchange.daysFolder(appFolder: folder).appendingPathComponent($0)) }
        #expect(try !pass(input([copy, other] + nights.reversed()), folder: folder, today: "2026-11-22",
                          now: "2026-11-22T08:40:00+01:00"))
        let after = dayNames(folder).map { try? Data(contentsOf: BinisoftExchange.daysFolder(appFolder: folder).appendingPathComponent($0)) }
        #expect(before == after)
        #expect(dayNames(folder) == ["2026-11-19.json", "2026-11-20.json", "2026-11-21.json", "2026-11-22.json"])
    }

    // 8. `habit.done` facts: ticks from two devices, an untick, a renamed and a switched-off routine, a habit
    //    switched off and "An Thalia liefern" off – in the day files and in source.json.
    @Test func habitsTicksRoutinesAndSwitches() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        var settings = goalSettings()
        settings.enabledHabits = ["wind_down", "in_bed_on_time", "sleep_goal", "morning_light"]
        var routine = CustomRoutine(id: UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000000B")!, title: "Tee am Abend")
        var checks = [HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:40:00+01:00")),
                      HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:45:00+01:00")),
                      HabitCheck(habit: routine.ref, wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:10:00+01:00")),
                      HabitCheck(habit: "morning_light", wakeDay: "2026-11-22", doneAt: at("2026-11-22T07:30:00+01:00"))]
        func input() -> ThaliaFeed.Input {
            ThaliaFeed.Input(nights: [fixtureNight()], checks: checks, routines: [routine], settings: settings, extras: [])
        }
        func habits() throws -> [String] {
            try (dayFile(folder, "2026-11-22")?.facts ?? []).filter { $0.kind == ExchangeKind.habitDone.rawValue }.map(\.ref)
        }

        try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:35:00+01:00")
        // Ticked on two devices: one fact, at the first tick.
        #expect(try habits() == [routine.ref, "wind_down", "in_bed_on_time", "sleep_goal", "morning_light"])
        let day = try #require(try dayFile(folder, "2026-11-22"))
        #expect(day.facts.first { $0.ref == "wind_down" }?.at == "2026-11-21T22:40:00+01:00")
        #expect(day.facts.first { $0.ref == routine.ref }?.refTitle == "Tee am Abend")
        #expect(try source(folder).refs.map(\.id) == ["in_bed_on_time", "morning_light", routine.ref, "sleep_goal", "wind_down"])
        #expect(try source(folder).refs.allSatisfy { $0.kind == "habit" })

        // Unticked (every tick of it deleted): gone from the file.
        checks.removeAll { $0.habit == "morning_light" }
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:40:00+01:00"))
        #expect(try !habits().contains("morning_light"))

        // Routine renamed: the new name in the day file and, at once, in source.json.
        routine.title = "Kräutertee"
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:45:00+01:00"))
        #expect(try dayFile(folder, "2026-11-22")?.facts.first { $0.ref == routine.ref }?.refTitle == "Kräutertee")
        #expect(try source(folder).refs.first { $0.id == routine.ref }?.title == "Kräutertee")

        // Routine switched off: no fact, no ref.
        routine.isActive = false
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:50:00+01:00"))
        #expect(try !habits().contains(routine.ref))
        #expect(try !source(folder).refs.contains { $0.id == routine.ref })

        // A habit switched off counts as never there: the day without it, its ref gone; the metrics stay.
        settings.enabledHabits.removeAll { $0 == "sleep_goal" }
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T07:55:00+01:00"))
        #expect(try habits() == ["wind_down", "in_bed_on_time"])
        #expect(try source(folder).refs.map(\.id) == ["in_bed_on_time", "morning_light", "wind_down"])
        #expect(try dayFile(folder, "2026-11-22")?.facts.compactMap(\.metric)
            == ["bedtime", "sleep_h", "sleep_quality", "wake_time"])

        // "An Thalia liefern" off: the day files keep no facts, no new day file, source.json stays.
        settings.thaliaDeliver = false
        checks.append(HabitCheck(habit: "wind_down", wakeDay: "2026-11-21", doneAt: at("2026-11-20T22:40:00+01:00")))
        let sourceBefore = try Data(contentsOf: sourceURL(folder))
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:00:00+01:00"))
        #expect(try dayFile(folder, "2026-11-22")?.facts == [])
        #expect(dayNames(folder) == ["2026-11-22.json"])
        #expect(try Data(contentsOf: sourceURL(folder)) == sourceBefore)
        #expect(try !pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:01:00+01:00"))

        // On again: everything is back.
        settings.thaliaDeliver = true
        #expect(try pass(input(), folder: folder, today: "2026-11-22", now: "2026-11-22T08:05:00+01:00"))
        #expect(dayNames(folder) == ["2026-11-21.json", "2026-11-22.json"])
        #expect(try habits() == ["wind_down", "in_bed_on_time"])
    }

    // §6: source.json at once when the refs or the app version change, otherwise once a day (heartbeat).
    @Test func sourceJSONHeartbeat() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        let refs = ThaliaFeed.refs(settings: SerenaSettings(), routines: [])
        #expect(refs.map(\.id) == ["in_bed_on_time", "sleep_goal", "wind_down"])
        func write(_ refs: [ExchangeRef], version: String = "1.0.0", now: String) throws -> Bool {
            try ThaliaExchangeWriter.writeSource(refs: refs, app: ThaliaFeed.appName, appVersion: version,
                                                 appFolder: folder, now: at(now), timeZone: clock.timeZone)
        }
        #expect(try write(refs, now: "2026-11-22T07:05:00+01:00"))
        let first = try Data(contentsOf: sourceURL(folder))

        // Same refs (in any order), same version, same day: nothing written.
        #expect(try !write(Array(refs.reversed()), now: "2026-11-22T21:00:00+01:00"))
        #expect(try Data(contentsOf: sourceURL(folder)) == first)

        // A new ref: at once.
        let more = refs + [ExchangeRef(id: "morning_light", title: "Morgenlicht getankt", kind: "habit")]
        #expect(try write(more, now: "2026-11-22T21:05:00+01:00"))
        #expect(try source(folder).refs.map(\.id) == ["in_bed_on_time", "morning_light", "sleep_goal", "wind_down"])

        // A new app version: at once.
        #expect(try write(more, version: "1.1.0", now: "2026-11-22T21:10:00+01:00"))
        #expect(try source(folder).appVersion == "1.1.0")

        // Nothing new: once a day.
        #expect(try !write(more, version: "1.1.0", now: "2026-11-22T23:59:00+01:00"))
        #expect(try write(more, version: "1.1.0", now: "2026-11-23T00:01:00+01:00"))
        #expect(try !write(more, version: "1.1.0", now: "2026-11-23T12:00:00+01:00"))
        let info = try source(folder)
        #expect(info.generatedAt == "2026-11-23T00:01:00+01:00")
        #expect(info.v == 1)
        #expect(info.source == "serena")
        #expect(info.app == "Serena")
    }

    // §5 rule 9: a day file that can't be written (here a folder sits where the file belongs) doesn't stop
    //            the others – they are written, old files still go, and the error comes last.
    @Test func aFailingDayFileDoesNotStopTheOthers() throws {
        let folder = makeFolder()
        defer { remove(folder) }
        let days = BinisoftExchange.daysFolder(appFolder: folder)
        try FileManager.default.createDirectory(at: dayURL(folder, "2026-11-22"), withIntermediateDirectories: true)
        try BinisoftExchange.write(Data("{}".utf8), to: dayURL(folder, "2026-09-01"))
        let facts = ThaliaFeed.facts(fixtureInput(), days: ["2026-11-22"], clock: clock)
        var both = facts
        both["2026-11-21"] = [ExchangeFact(id: "sleep_h-2026-11-21", kind: "value", ref: "sleep_h", value: 7,
                                           unit: "h", metric: "sleep_h", at: "2026-11-21T07:00:00+01:00")]
        do {
            try ThaliaExchangeWriter.sync(both, source: "serena", appFolder: folder, today: "2026-11-22",
                                          now: at("2026-11-22T07:05:00+01:00"), timeZone: clock.timeZone)
            Issue.record("the folder in place of the day file should fail")
        } catch let failure as ThaliaExchangeWriter.SyncFailure {
            #expect(failure.changed)
        }
        #expect(try dayFile(folder, "2026-11-21")?.facts.map(\.id) == ["sleep_h-2026-11-21"])
        #expect(!FileManager.default.fileExists(atPath: days.appendingPathComponent("2026-09-01.json").path))

        // Once the way is free, the next pass writes the missing day.
        try FileManager.default.removeItem(at: dayURL(folder, "2026-11-22"))
        #expect(try ThaliaExchangeWriter.sync(both, source: "serena", appFolder: folder, today: "2026-11-22",
                                              now: at("2026-11-22T07:06:00+01:00"), timeZone: clock.timeZone))
        #expect(try dayFile(folder, "2026-11-22")?.facts == ThaliaFeed.sorted(facts["2026-11-22"] ?? []))
    }
}
