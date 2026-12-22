import Foundation
import Testing
@testable import SerenaCore

/// Binisoft exchange: the values Serena sends beyond Thalia 1.17's four metrics – `sleep_latency_min`,
/// `awake_min`, `morning_energy`, `sleep_debt_h`, `bedtime_spread_min` and program days (`habit.done`,
/// `program-<uuid>`). Only from Serena's own diary and programs. Neutral example data only.
@Suite("Thalia exchange: extras")
struct ThaliaExtrasTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func at(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// "2026-11-21T23:20" in Vienna (November: +01:00).
    func t(_ text: String) -> Date { at(text + ":00+01:00") }

    func settings(goalMinutes: Int = 420) -> SerenaSettings {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = goalMinutes
        settings.enabledHabits = []
        return settings
    }

    /// A night from going to bed to the wake-up.
    func night(_ wakeDay: String, bed: String, up: String, awake: Double? = nil, origin: NightOrigin = .tapped) -> NightLog {
        NightLog(wakeDay: wakeDay, inBedAt: t(bed), wokeAt: t(up), awakeMinutes: awake, origin: origin, modifiedAt: t(up))
    }

    /// The night of Thalia's v18 fixture: 21 → 22 Nov. 2026, 23:20–06:50, 6 minutes awake, rated 4.
    func fixtureNight() -> NightLog {
        NightLog(id: UUID(uuidString: "6F1A2C00-0000-4000-8000-000000000001")!, wakeDay: "2026-11-22",
                 inBedAt: at("2026-11-21T23:20:00+01:00"), wokeAt: at("2026-11-22T06:50:00+01:00"), awakeMinutes: 6,
                 quality: 4, origin: .tapped, modifiedAt: at("2026-11-22T06:51:00+01:00"))
    }

    /// The night to the 28th: in bed 23:05, asleep 23:25, awake 03:10–03:35, up 06:55, 10 minutes awake typed in,
    /// rated 4, energy 3.
    func night28() -> NightLog {
        NightLog(wakeDay: "2026-11-28", inBedAt: t("2026-11-27T23:05"), asleepAt: t("2026-11-27T23:25"),
                 wokeAt: t("2026-11-28T06:55"),
                 parts: [NightPart(start: t("2026-11-27T23:25"), end: t("2026-11-28T03:10")),
                         NightPart(start: t("2026-11-28T03:35"), end: t("2026-11-28T06:55"))],
                 awakeMinutes: 10, quality: 4, energy: 3, origin: .manual, modifiedAt: t("2026-11-28T07:00"))
    }

    /// The week of the extras fixture: the nights to the 22nd … 27th, then the 28th.
    func week() -> [NightLog] {
        [fixtureNight(),
         night("2026-11-23", bed: "2026-11-22T23:40", up: "2026-11-23T06:40"),
         night("2026-11-24", bed: "2026-11-24T00:10", up: "2026-11-24T06:30"),
         night("2026-11-25", bed: "2026-11-24T23:00", up: "2026-11-25T06:30"),
         night("2026-11-26", bed: "2026-11-25T23:50", up: "2026-11-26T06:20"),
         night("2026-11-27", bed: "2026-11-26T23:30", up: "2026-11-27T06:10"),
         night28()]
    }

    static let programID = UUID(uuidString: "0B1C2D3E-0000-4000-8000-0000000000B1")!

    /// "Abendroutine üben", 7 days from 26 Nov.: days 1 and 2 with one task each (not ticked), day 3 with two,
    /// both ticked.
    func program(start: String? = "2026-11-26", done: Set<String>? = nil, id: UUID = programID,
                 modifiedAt: String = "2026-11-28T06:00", title: String = "Abendroutine üben") -> ThaliaFeed.ProgramInput {
        let content = SleepProgram(key: "abendroutine-ueben", title: title, category: .windDown, length: 7, startDay: start,
                                   days: [ProgramDay(day: 1, tasks: ["Licht dimmen"]),
                                          ProgramDay(day: 2, tasks: ["Handy weglegen"]),
                                          ProgramDay(day: 3, tasks: ["Licht dimmen", "Handy weglegen"]),
                                          ProgramDay(day: 5, tasks: ["Früher ins Bett"])])
        return ThaliaFeed.ProgramInput(id: id, program: content,
                                       done: done ?? ["abendroutine-ueben-d3-t1", "abendroutine-ueben-d3-t2"],
                                       modifiedAt: t(modifiedAt))
    }

    func input(_ nights: [NightLog], goalMinutes: Int = 420, programs: [ThaliaFeed.ProgramInput] = [],
               extras: ThaliaFeed.Extras = .all) -> ThaliaFeed.Input {
        ThaliaFeed.Input(nights: nights, checks: [], routines: [], settings: settings(goalMinutes: goalMinutes),
                         programs: programs, extras: extras)
    }

    /// The facts as a pass on the 28th writes them (the 28th and the 62 days before).
    func facts(_ input: ThaliaFeed.Input, today: String = "2026-11-28") -> [String: [ExchangeFact]] {
        ThaliaFeed.facts(input, days: ThaliaExchangeWriter.coveredDays(today: today), clock: clock)
    }

    func values(_ input: ThaliaFeed.Input, _ metric: String, today: String = "2026-11-28") -> [String: Double] {
        facts(input, today: today).compactMapValues { $0.first { $0.metric == metric }?.value }
    }

    func fixture(_ path: String) throws -> Data {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try Data(contentsOf: root.appendingPathComponent("exchange-extras").appendingPathComponent(path))
    }

    func makeFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("serena-extras-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Serena", isDirectory: true)
    }

    /// One pass as ThaliaDelivery runs it: day files and `source.json`.
    @discardableResult
    func pass(_ input: ThaliaFeed.Input, folder: URL, today: String, now: String) throws -> Bool {
        let facts = self.facts(input, today: today)
        var changed = try ThaliaExchangeWriter.sync(facts, source: ThaliaFeed.source, appFolder: folder, today: today,
                                                    now: at(now), timeZone: clock.timeZone)
        let refs = ThaliaFeed.refs(settings: input.settings, routines: input.routines, programs: input.programs)
        if try ThaliaExchangeWriter.writeSource(refs: refs, app: ThaliaFeed.appName, appVersion: "1.0.0", appFolder: folder,
                                                now: at(now), timeZone: clock.timeZone) {
            changed = true
        }
        return changed
    }

    // (a) The v18 fixture's night with every extra: the same facts plus exactly `awake_min` 6.
    @Test func theFixtureNightGainsOnlyItsTimeAwake() throws {
        let tick = HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:40:00+01:00"))
        var goal = SerenaSettings()
        goal.sleepGoalMinutes = 420
        let v18 = ThaliaFeed.Input(nights: [fixtureNight()], checks: [tick], routines: [], settings: goal, extras: [])
        var all = v18
        all.extras = .all
        let before = try #require(ThaliaFeed.facts(v18, days: ["2026-11-22"], clock: clock)["2026-11-22"])
        let after = try #require(ThaliaFeed.facts(all, days: ["2026-11-22"], clock: clock)["2026-11-22"])
        #expect(before.count == 7)
        #expect(after.filter { $0.metric != "awake_min" } == before)
        #expect(after.filter { $0.metric == "awake_min" }
            == [ExchangeFact(id: "awake_min-2026-11-22", kind: "value", ref: "awake_min", value: 6, unit: "min",
                             metric: "awake_min", at: "2026-11-22T06:50:00+01:00")])
        // The default is every extra.
        #expect(ThaliaFeed.Input(nights: [], checks: [], routines: [], settings: goal).extras == .all)
    }

    // (b) Einschlafdauer: only with both times, in order, before the end; a night in parts: its first part.
    @Test func latencyOnlyWithBothTimes() throws {
        var typed = night("2026-11-28", bed: "2026-11-27T23:05", up: "2026-11-28T06:55", origin: .manual)
        typed.asleepAt = t("2026-11-27T23:25")
        #expect(ThaliaFeed.latencyMinutes(typed) == 20)
        let fact = try #require(facts(input([typed]))["2026-11-28"]?.first { $0.metric == "sleep_latency_min" })
        #expect(fact.value == 20)
        #expect(fact.unit == "min")
        #expect(fact.at == "2026-11-27T23:25:00+01:00")

        // Seconds round to whole minutes.
        var seconds = typed
        seconds.asleepAt = t("2026-11-27T23:25").addingTimeInterval(40)
        #expect(ThaliaFeed.latencyMinutes(seconds) == 21)

        // Only "Ins Bett" known (the tap): nothing.
        let tapped = night("2026-11-28", bed: "2026-11-27T23:05", up: "2026-11-28T06:55")
        #expect(ThaliaFeed.latencyMinutes(tapped) == nil)
        #expect(values(input([tapped]), "sleep_latency_min").isEmpty)
        // Falling asleep before going to bed, or not before the end: nothing.
        var before = typed
        before.asleepAt = t("2026-11-27T22:50")
        #expect(ThaliaFeed.latencyMinutes(before) == nil)
        var after = typed
        after.asleepAt = t("2026-11-28T07:00")
        #expect(ThaliaFeed.latencyMinutes(after) == nil)

        // Two records of one night (back in bed after more than three hours): the first part's.
        var first = night("2026-11-22", bed: "2026-11-21T23:00", up: "2026-11-22T01:00", origin: .manual)
        first.asleepAt = t("2026-11-21T23:30")
        let second = night("2026-11-22", bed: "2026-11-22T04:30", up: "2026-11-22T07:00")
        #expect(values(input([second, first]), "sleep_latency_min") == ["2026-11-22": 30])

        // Still in bed, falling asleep typed in already: known, so sent.
        var open = typed
        open.wokeAt = nil
        #expect(values(input([open]), "sleep_latency_min") == ["2026-11-28": 20])

        // A CSV row with `asleep` (imported nights are diary nights).
        var imported = typed
        imported.origin = .imported
        #expect(values(input([imported]), "sleep_latency_min") == ["2026-11-28": 20])

        // A nap has no times, so no latency.
        var nap = typed
        nap.inBedAt = t("2026-11-28T13:00")
        nap.asleepAt = t("2026-11-28T13:10")
        nap.wokeAt = t("2026-11-28T13:40")
        #expect(facts(input([nap])).isEmpty)
    }

    // (c) Wach in der Nacht: breaks between the parts plus typed time awake, once the night is over.
    @Test func awakeAddsBreaksAndTypedTime() throws {
        // Typed only.
        #expect(ThaliaFeed.awakeMinutes(fixtureNight()) == 6)
        // Up in the night and back to bed (the flow's parts): the break.
        var split = NightFlow.startNight(at: t("2026-11-21T23:00"), wakeDay: "2026-11-22")
        split = NightFlow.wakeUp(split, at: t("2026-11-22T03:00"), clock: clock)
        split = NightFlow.continueNight(split, at: t("2026-11-22T03:30"))
        // Back in bed, not up yet: the night isn't over – nothing.
        #expect(values(input([split]), "awake_min").isEmpty)
        split = NightFlow.wakeUp(split, at: t("2026-11-22T06:42"), clock: clock)
        #expect(values(input([split]), "awake_min") == ["2026-11-22": 30])
        // Up for more than three hours (two records): the whole break counts, 4.5 h asleep.
        let first = night("2026-11-22", bed: "2026-11-21T23:00", up: "2026-11-22T01:00")
        let second = night("2026-11-22", bed: "2026-11-22T04:30", up: "2026-11-22T07:00")
        #expect(values(input([first, second]), "awake_min") == ["2026-11-22": 210])
        #expect(values(input([second, first]), "sleep_h") == ["2026-11-22": 4.5])
        let fact = try #require(facts(input([first, second]))["2026-11-22"]?.first { $0.metric == "awake_min" })
        #expect(fact.at == "2026-11-22T07:00:00+01:00")
        // Nothing known: nothing.
        #expect(values(input([night("2026-11-22", bed: "2026-11-21T23:00", up: "2026-11-22T07:00")]), "awake_min").isEmpty)
        // A typed 0 (a CSV's `awake_min` 0) is known.
        let none = night("2026-11-22", bed: "2026-11-21T23:00", up: "2026-11-22T07:00", awake: 0, origin: .imported)
        #expect(values(input([none]), "awake_min") == ["2026-11-22": 0])
        // Breaks and typed time add up (the 28th: 25 + 10).
        #expect(ThaliaFeed.awakeMinutes(night28()) == 35)

        // Asleep plus awake is the night from its start to its end.
        for nights in [[fixtureNight()], [split], [first, second], [night28()], [none]] {
            let merged = try #require(NightFlow.nights(nights, clock: clock).values.first)
            let start = try #require(merged.sleepStart)
            let end = try #require(merged.sleepEnd)
            let asleep = try #require(merged.sleepMinutes)
            let awake = try #require(ThaliaFeed.awakeMinutes(merged))
            #expect(abs(asleep + Double(awake) - end.timeIntervalSince(start) / 60) < 0.5)
        }
    }

    // (d) Energie am Morgen: 1–5, only when rated; without a known night no `at`.
    @Test func energyOnlyWhenRated() throws {
        func energy(_ value: Int?) -> [Double] {
            var rated = fixtureNight()
            rated.energy = value
            return facts(input([rated]))["2026-11-22"]?.filter { $0.metric == "morning_energy" }.compactMap(\.value) ?? []
        }
        #expect(energy(nil).isEmpty)
        #expect(energy(0).isEmpty)
        #expect(energy(1) == [1])
        #expect(energy(3) == [3])
        #expect(energy(9) == [5])
        let fact = try #require(facts(input([night28()]))["2026-11-28"]?.first { $0.metric == "morning_energy" })
        #expect(fact.unit == nil)
        #expect(fact.at == "2026-11-28T06:55:00+01:00")

        // The morning check-in on a day without a diary night, or on a nap's record: the rating, no `at`.
        let checkIn = NightLog(wakeDay: "2026-11-22", energy: 4, origin: .manual)
        #expect(facts(input([checkIn]))["2026-11-22"]?.map(\.id) == ["morning_energy-2026-11-22"])
        #expect(facts(input([checkIn]))["2026-11-22"]?.first?.at == nil)
        var nap = night("2026-11-22", bed: "2026-11-22T11:30", up: "2026-11-22T12:30")
        nap.energy = 2
        #expect(facts(input([nap]))["2026-11-22"]?.map(\.id) == ["morning_energy-2026-11-22"])
        #expect(facts(input([nap]))["2026-11-22"]?.first?.at == nil)
    }

    // (e) Schlafschuld: 14 diary nights against the sleep goal, from the 7th night on, the day's night known.
    @Test func debtFromSevenDiaryNights() throws {
        let debt = values(input(week()), "sleep_debt_h")
        // Six nights up to the 27th: not yet. Seven up to the 28th: 56 min → 0.9 h.
        #expect(debt == ["2026-11-28": 0.9])
        let fact = try #require(facts(input(week()))["2026-11-28"]?.first { $0.metric == "sleep_debt_h" })
        #expect(fact.unit == "h")
        #expect(fact.at == "2026-11-28T06:55:00+01:00")
        // The same as Serena's own debt for these nights and that need.
        let nights = NightFlow.nights(week(), clock: clock)
        let totals = nights.values.compactMap { night in night.sleepMinutes.map { SleepTotal(wakeDay: night.wakeDay, asleepMinutes: $0) } }
        let own = SleepDebt.compute(totals, needMinutes: 420, through: "2026-11-28")
        #expect(abs(own.minutes - 56.35) < 0.01)
        #expect(own.nightsCounted == 7)
        // A goal of 8 h: 6.5 h.
        #expect(values(input(week(), goalMinutes: 480), "sleep_debt_h") == ["2026-11-28": 6.5])

        // Every night at or above the goal: 0.
        let rested = (0..<7).map { age -> NightLog in
            let day = clock.day("2026-11-28", adding: -age)
            return night(day, bed: clock.day(day, adding: -1) + "T22:30", up: day + "T06:30")
        }
        #expect(values(input(rested), "sleep_debt_h") == ["2026-11-28": 0])

        // A long night repays at most 2 h: six nights of 6 h, then 12 h.
        var short = (1..<7).map { age -> NightLog in
            let day = clock.day("2026-11-28", adding: -age)
            return night(day, bed: clock.day(day, adding: -1) + "T23:30", up: day + "T05:30")
        }
        short.append(night("2026-11-28", bed: "2026-11-27T19:00", up: "2026-11-28T07:00"))
        #expect(values(input(short), "sleep_debt_h") == ["2026-11-28": 2.8])

        // The day's night missing, or not over yet: nothing for that day.
        #expect(ThaliaFeed.debtHours(day: "2026-11-29", nights: nights, goalMinutes: 420) == nil)
        var open = night28()
        open.wokeAt = nil
        open.parts = []
        let withOpen = facts(input(Array(week().dropLast()) + [open]))["2026-11-28"] ?? []
        #expect(!withOpen.contains { $0.metric == "sleep_debt_h" })
        #expect(withOpen.contains { $0.metric == "bedtime_spread_min" })

        // Naps and Health never count: only the diary's nights, without naps.
        var napped = week()
        napped.append(night("2026-11-28", bed: "2026-11-28T13:00", up: "2026-11-28T14:30"))
        #expect(values(input(napped), "sleep_debt_h") == ["2026-11-28": 0.9])
    }

    // (e) A new sleep goal rewrites the days whose debt changes, and only those.
    @Test func aNewGoalRewritesTheDebtDays() throws {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try pass(input(week()), folder: folder, today: "2026-11-28", now: "2026-11-28T07:05:00+01:00")
        func file(_ day: String) throws -> Data {
            try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: day))
        }
        let day27 = try file("2026-11-27")
        #expect(try pass(input(week(), goalMinutes: 480), folder: folder, today: "2026-11-28",
                         now: "2026-11-28T09:00:00+01:00"))
        let day28 = try ExchangeReader.dayFile(file("2026-11-28")).get().file
        #expect(day28.generatedAt == "2026-11-28T09:00:00+01:00")
        #expect(day28.facts.first { $0.metric == "sleep_debt_h" }?.value == 6.5)
        #expect(try file("2026-11-27") == day27)
    }

    // (f) Streuung der Einschlafzeit: the last 7 bedtimes, from the 4th on, across midnight.
    @Test func bedtimeSpreadFromFourNights() throws {
        let spread = values(input(week()), "bedtime_spread_min")
        // Three nights up to the 24th: not yet. From the 25th on, a value every day.
        #expect(spread.keys.sorted() == ["2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28"])
        #expect(spread["2026-11-28"] == 22)
        let day = try #require(facts(input(week()))["2026-11-28"])
        let fact = try #require(day.first { $0.metric == "bedtime_spread_min" })
        #expect(fact.unit == "min")
        #expect(fact.at == day.first { $0.metric == "bedtime" }?.at)
        // The bedtimes it uses are the `bedtime` facts of that week.
        let bedtimes = facts(input(week())).filter { $0.key >= "2026-11-22" && $0.key <= "2026-11-28" }.values
            .compactMap { $0.first { $0.metric == "bedtime" }?.value }.map { Int($0) }
        #expect(bedtimes.count == 7)
        #expect(Int(try #require(ClockMinutes.spread(bedtimes)).rounded()) == 22)

        // Around midnight: 23:50, 00:10, 23:55, 00:05 → 9 min.
        let midnight = [night("2026-11-25", bed: "2026-11-24T23:50", up: "2026-11-25T07:00"),
                        night("2026-11-26", bed: "2026-11-26T00:10", up: "2026-11-26T07:00"),
                        night("2026-11-27", bed: "2026-11-26T23:55", up: "2026-11-27T07:00"),
                        night("2026-11-28", bed: "2026-11-28T00:05", up: "2026-11-28T07:00")]
        #expect(values(input(midnight), "bedtime_spread_min") == ["2026-11-28": 9])
        #expect(values(input(Array(midnight.dropLast())), "bedtime_spread_min").isEmpty)
        // An eighth night back is outside the window.
        let eight = [night("2026-11-20", bed: "2026-11-19T21:00", up: "2026-11-20T05:00")] + Array(midnight.dropLast())
        #expect(values(input(eight), "bedtime_spread_min").isEmpty)
    }

    // (g) Program days: done when the day has tasks and all are ticked; in the file of its calendar day.
    @Test func programDaysWhenEveryTaskIsTicked() throws {
        let ref = "program-0b1c2d3e-0000-4000-8000-0000000000b1"
        #expect(ThaliaFeed.programRef(Self.programID) == ref)
        let day = try #require(facts(input([], programs: [program()]))["2026-11-28"])
        #expect(day == [ExchangeFact(id: ref + "-2026-11-28", kind: "habit.done", ref: ref, refTitle: "Abendroutine üben",
                                     title: "Tag 3 von 7")])
        #expect(facts(input([], programs: [program()])).keys.sorted() == ["2026-11-28"])

        // One of two tasks: not done.
        #expect(facts(input([], programs: [program(done: ["abendroutine-ueben-d3-t1"])])).isEmpty)
        // A day without tasks never counts (day 4), and ticks of another program don't either.
        #expect(facts(input([], programs: [program(done: ["abendroutine-ueben-d4-t1", "other-d1-t1"])])).isEmpty)
        // A day ticked ahead (day 5 = 30 Nov.) shows up once it is in the covered days.
        let ahead = program(done: ["abendroutine-ueben-d5-t1"])
        #expect(facts(input([], programs: [ahead])).isEmpty)
        #expect(facts(input([], programs: [ahead]), today: "2026-11-30")["2026-11-30"]?.map(\.title) == ["Tag 5 von 7"])
        // Not started or stopped: no fact, no ref.
        for start in [nil, ""] as [String?] {
            #expect(facts(input([], programs: [program(start: start)])).isEmpty)
            #expect(ThaliaFeed.refs(settings: settings(), routines: [], programs: [program(start: start)]).isEmpty)
        }
        // Restarted on the 28th (the earlier run's ticks are cleared): the old day 3 is gone, day 1 is new.
        let restarted = program(start: "2026-11-28", done: ["abendroutine-ueben-d1-t1"])
        let again = facts(input([], programs: [restarted]))
        #expect(again.keys.sorted() == ["2026-11-28"])
        #expect(again["2026-11-28"]?.map(\.title) == ["Tag 1 von 7"])
        // No program days without the extra.
        #expect(facts(input([], programs: [program()], extras: [.awake])).isEmpty)
        // A program without a name goes by its key.
        #expect(facts(input([], programs: [program(title: "")]))["2026-11-28"]?.first?.refTitle == "abendroutine-ueben")
    }

    // (g) Two records of one program (two devices, before they synced): one, the same on every device.
    @Test func oneProgramPerKeyOnEveryDevice() throws {
        let other = UUID(uuidString: "0B1C2D3E-0000-4000-8000-0000000000A1")!
        let older = program(id: other, modifiedAt: "2026-11-27T06:00")
        let newer = program()
        #expect(ThaliaFeed.deduplicated([older, newer]) == [newer])
        #expect(ThaliaFeed.deduplicated([newer, older]) == [newer])
        // Changed at the same moment: the smaller id.
        let tie = program(id: other)
        #expect(ThaliaFeed.deduplicated([newer, tie]) == [tie])
        #expect(ThaliaFeed.deduplicated([tie, newer]) == [tie])
        let refs = ThaliaFeed.refs(settings: settings(), routines: [], programs: [newer, tie])
        #expect(refs == [ExchangeRef(id: "program-0b1c2d3e-0000-4000-8000-0000000000a1", title: "Abendroutine üben",
                                     kind: "habit")])
        #expect(ThaliaFeed.refs(settings: settings(), routines: [], programs: [tie, newer]) == refs)
        // The newest record says the program is stopped: no facts, no ref.
        let stopped = program(start: nil, id: other, modifiedAt: "2026-11-28T07:00")
        #expect(facts(input([], programs: [newer, stopped])).isEmpty)
        #expect(ThaliaFeed.refs(settings: settings(), routines: [], programs: [stopped, newer]).isEmpty)

        // Records, nights and programs in any order: the same facts.
        let all = facts(input(week(), programs: [newer, older]))
        #expect(facts(input(Array(week().reversed()), programs: [older, newer])) == all)
    }

    // (g) source.json lists started programs next to the habits, sorted by id; nothing while delivering is off.
    @Test func sourceListsStartedPrograms() throws {
        var habits = settings()
        habits.enabledHabits = ["wind_down", "sleep_goal"]
        let refs = ThaliaFeed.refs(settings: habits, routines: [], programs: [program()])
        #expect(refs.map(\.id) == ["program-0b1c2d3e-0000-4000-8000-0000000000b1", "sleep_goal", "wind_down"])
        #expect(refs.allSatisfy { $0.kind == "habit" })
        habits.thaliaDeliver = false
        #expect(ThaliaFeed.refs(settings: habits, routines: [], programs: [program()]).isEmpty)
        var off = input(week(), programs: [program()])
        off.settings.thaliaDeliver = false
        #expect(ThaliaFeed.facts(off, days: ["2026-11-28"], clock: clock).isEmpty)
    }

    // (h) The extras fixture (the 28th): it reads without complaints, and Serena writes it byte for byte.
    @Test func theExtrasFixtureIsSerenasOwnFile() throws {
        let read = try ExchangeReader.dayFile(fixture("Serena/exchange/days/2026-11-28.json"), folder: "Serena",
                                              fileName: "2026-11-28.json").get()
        #expect(read.skipped.isEmpty)
        let expected = read.file
        #expect(expected.facts.map(\.id) == [
            "program-0b1c2d3e-0000-4000-8000-0000000000b1-2026-11-28", "bedtime-2026-11-28", "bedtime_spread_min-2026-11-28",
            "sleep_latency_min-2026-11-28", "awake_min-2026-11-28", "morning_energy-2026-11-28", "sleep_debt_h-2026-11-28",
            "sleep_h-2026-11-28", "sleep_quality-2026-11-28", "wake_time-2026-11-28",
        ])
        let source = try ExchangeReader.source(fixture("Serena/exchange/source.json"), folder: "Serena").get()

        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try pass(input(week(), programs: [program()]), folder: folder, today: "2026-11-28", now: "2026-11-28T07:05:00+01:00")
        let dayURL = BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-28")
        let sourceURL = BinisoftExchange.exchangeFolder(appFolder: folder).appendingPathComponent(BinisoftExchange.sourceFileName)
        let own = try ExchangeReader.dayFile(Data(contentsOf: dayURL), folder: "Serena", fileName: "2026-11-28.json").get()
        #expect(own.skipped.isEmpty)
        // Thalia 1.18 knows every fact of the night, the five extras included.
        #expect(own.file.facts.allSatisfy { $0.isKnown })
        #expect(own.file == expected)
        #expect(try ExchangeReader.source(Data(contentsOf: sourceURL), folder: "Serena").get() == source)
        #expect(try Data(contentsOf: dayURL) == expected.encoded())
        #expect(try Data(contentsOf: sourceURL) == BinisoftExchange.encode(source))
    }

    // (i) Every extra: origin "app", ref = the metric, id = ref + day, dates without fractions – on every device.
    @Test func extrasHaveIdsRefsAndDates() throws {
        // Taps carry fractions of a second; the facts never do.
        var nights = week()
        nights[nights.count - 1].inBedAt = t("2026-11-27T23:05").addingTimeInterval(12.345)
        nights[nights.count - 1].wokeAt = t("2026-11-28T06:55").addingTimeInterval(0.5)
        let pattern = #/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\+\d{2}:\d{2}|-\d{2}:\d{2}|Z)$/#
        let metrics = Set(ThaliaFeed.extraMetrics.map(\.id))
        var seen: Set<String> = []
        for (day, list) in facts(input(nights, programs: [program()])) {
            for fact in list {
                #expect(fact.origin == ExchangeOrigin.app.rawValue)
                #expect(fact.id == fact.ref + "-" + day)
                if let stamp = fact.at { #expect(stamp.wholeMatch(of: pattern) != nil) }
                if let metric = fact.metric {
                    #expect(fact.kind == "value")
                    #expect(fact.ref == metric)
                    #expect(fact.refTitle.isEmpty)
                    if let mine = ThaliaFeed.extraMetrics.first(where: { $0.id == metric }) {
                        #expect(fact.unit == (mine.unit.isEmpty ? nil : mine.unit))
                        seen.insert(metric)
                    }
                    #expect(fact.value?.isFinite == true)
                } else {
                    #expect(fact.kind == "habit.done")
                    #expect(fact.ref.hasPrefix("program-"))
                    #expect(fact.at == nil)
                }
            }
        }
        #expect(seen == metrics)
    }

    // (j) The extra metrics next to Thalia's table (ExchangeFormat.swift from Thalia 1.18, copied unchanged): every
    //     one is listed there with the same agg, unit and title.
    @Test func extraMetricsFitThaliasTable() {
        #expect(ThaliaFeed.extraMetrics.map(\.id) == ["sleep_latency_min", "awake_min", "morning_energy", "sleep_debt_h",
                                                     "bedtime_spread_min"])
        #expect(Set(ThaliaFeed.extraMetrics.map(\.id)).count == ThaliaFeed.extraMetrics.count)
        for mine in ThaliaFeed.extraMetrics {
            #expect(mine.agg == .last)
            #expect(!mine.title.isEmpty)
            let theirs = ExchangeMetric.named(mine.id)
            #expect(theirs != nil, "Thalia's table lists \(mine.id)")
            #expect(theirs?.agg == mine.agg)
            #expect(theirs?.unit == mine.unit)
            #expect(theirs?.title == mine.title)
        }
        #expect(ThaliaFeed.Extras.all.rawValue == 0b11_1111)
    }
}
