import Foundation
import Testing
@testable import SerenaCore

/// Binisoft exchange (Auftrag §10): facts, days, files, fixtures – neutral example data only.
@Suite("Thalia exchange")
struct ThaliaExchangeTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func at(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// The night of the fixture: 21 → 22 Nov. 2026, 23:20–06:50, 6 minutes awake, rated 4. Without the extras
    /// (Thalia's v18 fixture knows the four metrics only; the extras: `ThaliaExtrasTests`).
    func fixtureInput() -> ThaliaFeed.Input {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 420
        let night = NightLog(id: UUID(uuidString: "6F1A2C00-0000-4000-8000-000000000001")!, wakeDay: "2026-11-22",
                             inBedAt: at("2026-11-21T23:20:00+01:00"), wokeAt: at("2026-11-22T06:50:00+01:00"),
                             awakeMinutes: 6, quality: 4, origin: .tapped, modifiedAt: at("2026-11-22T06:51:00+01:00"))
        let windDown = HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:40:00+01:00"))
        return ThaliaFeed.Input(nights: [night], checks: [windDown], routines: [], settings: settings, extras: [])
    }

    func fixtureURL(_ path: String) throws -> URL {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return root.appendingPathComponent("exchange").appendingPathComponent(path)
    }

    func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("serena-exchange-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.appendingPathComponent("Serena", isDirectory: true)
    }

    // 1. Facts: kind, stable id, ref, refTitle, origin, date form.
    @Test func factsHaveKindsIdsRefsAndDates() throws {
        let input = fixtureInput()
        let first = ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)
        let second = ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)
        #expect(first == second)
        let facts = try #require(first["2026-11-22"])
        #expect(facts.count == 7)
        let pattern = #/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\+\d{2}:\d{2}|Z)$/#
        for fact in facts {
            #expect(fact.origin == "app")
            #expect(fact.id.hasSuffix("-2026-11-22"))
            let stamp = try #require(fact.at)
            #expect(stamp.wholeMatch(of: pattern) != nil)
        }
        let windDown = try #require(facts.first { $0.ref == "wind_down" })
        #expect(windDown.kind == "habit.done")
        #expect(windDown.refTitle == "Abendroutine erledigt")
        let sleep = try #require(facts.first { $0.metric == "sleep_h" })
        #expect(sleep.kind == "value")
        #expect(sleep.ref == "sleep_h")
        #expect(sleep.unit == "h")
    }

    // 2. The day follows the device's time zone.
    @Test func dayFollowsTimeZone() {
        #expect(clock.day(at("2026-11-22T23:30:00Z")) == "2026-11-23")
        #expect(DayClock(timeZone: TimeZone(identifier: "UTC")!).day(at("2026-11-22T23:30:00Z")) == "2026-11-22")
    }

    // 3. Written files read back without complaints.
    @Test func writtenFilesReadBack() throws {
        let folder = temporaryFolder()
        let facts = ThaliaFeed.facts(fixtureInput(), days: ["2026-11-22"], clock: clock)
        try ThaliaExchangeWriter.sync(facts, source: "serena", appFolder: folder, today: "2026-11-22",
                                      now: at("2026-11-22T07:05:00+01:00"), timeZone: clock.timeZone)
        let data = try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22"))
        guard case .success(let read) = ExchangeReader.dayFile(data, folder: "Serena", fileName: "2026-11-22.json") else {
            Issue.record("day file refused")
            return
        }
        #expect(read.skipped.isEmpty)
        #expect(read.file.facts.count == 7)

        let refs = ThaliaFeed.refs(settings: fixtureInput().settings, routines: [])
        try ThaliaExchangeWriter.writeSource(refs: refs, app: "Serena", appVersion: "1.0.0", appFolder: folder,
                                             now: at("2026-11-22T07:05:00+01:00"), timeZone: clock.timeZone)
        let sourceURL = BinisoftExchange.exchangeFolder(appFolder: folder).appendingPathComponent("source.json")
        guard case .success(let info) = ExchangeReader.source(try Data(contentsOf: sourceURL), folder: "Serena") else {
            Issue.record("source.json refused")
            return
        }
        #expect(info.source == "serena")
        #expect(info.app == "Serena")
    }

    // 4. Sync in a temporary folder.
    @Test func syncWritesOnlyChangesAndCleansUp() throws {
        let folder = temporaryFolder()
        let input = fixtureInput()
        let facts = ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)
        let url = BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22")

        #expect(try ThaliaExchangeWriter.sync(facts, source: "serena", appFolder: folder, today: "2026-11-22",
                                              now: at("2026-11-22T07:05:00+01:00"), timeZone: clock.timeZone))
        let firstBytes = try Data(contentsOf: url)

        // Unchanged facts: same bytes, same generatedAt.
        let again = try ThaliaExchangeWriter.sync(facts, source: "serena", appFolder: folder, today: "2026-11-22",
                                                  now: at("2026-11-22T09:00:00+01:00"), timeZone: clock.timeZone)
        #expect(!again)
        #expect(try Data(contentsOf: url) == firstBytes)

        // A removed fact is gone from the file.
        var fewer = facts
        fewer["2026-11-22"]?.removeAll { $0.ref == "wind_down" }
        try ThaliaExchangeWriter.sync(fewer, source: "serena", appFolder: folder, today: "2026-11-22",
                                      now: at("2026-11-22T09:01:00+01:00"), timeZone: clock.timeZone)
        let reread = try #require(try? ExchangeReader.dayFile(Data(contentsOf: url)).get())
        #expect(!reread.file.facts.contains { $0.ref == "wind_down" })
        #expect(reread.file.generatedAt == "2026-11-22T09:01:00+01:00")

        // A day without facts and without a file gets no file.
        #expect(!FileManager.default.fileExists(atPath: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-21").path))

        // A day with a file and now without facts: "facts":[].
        try ThaliaExchangeWriter.sync([:], source: "serena", appFolder: folder, today: "2026-11-22",
                                      now: at("2026-11-22T09:02:00+01:00"), timeZone: clock.timeZone)
        let empty = try String(contentsOf: url, encoding: .utf8)
        #expect(empty.contains("\"facts\":[]"))

        // Old files go.
        #expect(BinisoftExchange.expiredDayFiles(["2026-09-20.json", "2026-09-21.json", "2026-11-22.json", ".x.json"],
                                                 today: "2026-11-22") == ["2026-09-20.json"])
        let days = BinisoftExchange.daysFolder(appFolder: folder)
        for name in ["2026-09-20.json", "2026-09-21.json"] {
            try Data("{}".utf8).write(to: days.appendingPathComponent(name))
        }
        try ThaliaExchangeWriter.sync([:], source: "serena", appFolder: folder, today: "2026-11-22",
                                      now: at("2026-11-22T09:03:00+01:00"), timeZone: clock.timeZone)
        let left = try FileManager.default.contentsOfDirectory(atPath: days.path).sorted()
        #expect(left == ["2026-09-21.json", "2026-11-22.json"])
    }

    // 5. Thalia's fixtures read, and Serena writes the same content for the same night.
    @Test func fixturesReadAndMatchOwnOutput() throws {
        let dayData = try Data(contentsOf: fixtureURL("Serena/exchange/days/2026-11-22.json"))
        guard case .success(let fixture) = ExchangeReader.dayFile(dayData, folder: "Serena", fileName: "2026-11-22.json") else {
            Issue.record("fixture day file refused")
            return
        }
        #expect(fixture.skipped.isEmpty)
        let own = try #require(ThaliaFeed.facts(fixtureInput(), days: ["2026-11-22"], clock: clock)["2026-11-22"])
        #expect(own == fixture.file.facts)

        let sourceData = try Data(contentsOf: fixtureURL("Serena/exchange/source.json"))
        guard case .success(let source) = ExchangeReader.source(sourceData, folder: "Serena") else {
            Issue.record("fixture source refused")
            return
        }
        #expect(ThaliaFeed.refs(settings: fixtureInput().settings, routines: []) == source.refs)

        let catalogData = try Data(contentsOf: fixtureURL("Thalia/exchange/catalog.json"))
        guard case .success(let catalog) = ExchangeReader.catalog(catalogData) else {
            Issue.record("catalog refused")
            return
        }
        #expect(!catalog.categories.isEmpty)

        // Same form: compact, sorted keys, no escaped slashes.
        let ownFile = ExchangeDayFile(source: "serena", day: "2026-11-22", generatedAt: fixture.file.generatedAt, facts: own)
        let encoded = try String(decoding: ownFile.encoded(), as: UTF8.self)
        #expect(encoded.hasPrefix("{\"day\":\"2026-11-22\",\"facts\":["))
        #expect(!encoded.contains("\\/"))
        #expect(!encoded.contains("\n"))
    }

    // 6. Nothing from Apple Health: only Serena's own diary feeds the exchange.
    @Test func healthNightsGiveNoFacts() {
        // A night Serena only knows from Apple Health never becomes a NightLog, so with no diary night
        // and no ticks the feed is empty – even though the person slept.
        let input = ThaliaFeed.Input(nights: [], checks: [], routines: [], settings: SerenaSettings())
        #expect(ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock).isEmpty)
        // Every fact Serena writes says it was recorded in Serena.
        let facts = ThaliaFeed.facts(fixtureInput(), days: ["2026-11-22"], clock: clock).values.flatMap { $0 }
        #expect(facts.allSatisfy { $0.origin == ExchangeOrigin.app.rawValue })
    }

    // 7. FNV-1a 64.
    @Test func fnvHashes() {
        #expect(ExchangeHash.hex("") == "cbf29ce484222325")
        #expect(ExchangeHash.hex("a") == "af63dc4c8601ec8c")
        #expect(ExchangeHash.hex("foobar") == "85944171f73967e8")
    }

    // 8. Changed, deleted and synced-from-another-device nights; switched-off things give nothing.
    @Test func changesDeletionsOtherDevicesAndSwitches() throws {
        var input = fixtureInput()
        // Changed: the night got a new wake-up time.
        input.nights[0].wokeAt = at("2026-11-22T07:20:00+01:00")
        input.nights[0].modifiedAt = at("2026-11-22T08:00:00+01:00")
        var facts = try #require(ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)["2026-11-22"])
        #expect(facts.first { $0.metric == "wake_time" }?.value == 440)

        // Another device's copy of the same night (older, with a rating only): merged, one set of facts.
        let otherDevice = NightLog(wakeDay: "2026-11-22", quality: 2, energy: 3, origin: .manual,
                                   modifiedAt: at("2026-11-22T07:00:00+01:00"))
        input.nights.append(otherDevice)
        facts = try #require(ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)["2026-11-22"])
        #expect(facts.filter { $0.metric == "sleep_quality" }.count == 1)
        #expect(facts.first { $0.metric == "sleep_quality" }?.value == 4)

        // A night recorded on another device for the 21st shows up in its own day.
        let earlier = NightLog(wakeDay: "2026-11-21", inBedAt: at("2026-11-20T23:00:00+01:00"),
                               wokeAt: at("2026-11-21T07:00:00+01:00"), origin: .alarm)
        input.nights.append(earlier)
        let both = ThaliaFeed.facts(input, days: ["2026-11-21", "2026-11-22"], clock: clock)
        #expect(both["2026-11-21"]?.first { $0.metric == "sleep_h" }?.value == 8)

        // Deleted: gone from the input, gone from the facts.
        input.nights.removeAll { $0.id == earlier.id }
        #expect(ThaliaFeed.facts(input, days: ["2026-11-21"], clock: clock)["2026-11-21"] == nil)

        // A habit switched off gives no fact, and its ticks don't either.
        input.settings.enabledHabits = ["sleep_goal"]
        facts = try #require(ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)["2026-11-22"])
        #expect(!facts.contains { $0.ref == "wind_down" || $0.ref == "in_bed_on_time" })
        #expect(ThaliaFeed.refs(settings: input.settings, routines: []).map(\.id) == ["sleep_goal"])

        // "An Thalia liefern" off: nothing at all.
        input.settings.thaliaDeliver = false
        #expect(ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock).isEmpty)
        #expect(ThaliaFeed.refs(settings: input.settings, routines: []).isEmpty)
    }

    // 9. Serena's nights.
    @Test func nightsCountForTheWakeUpDay() throws {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = 420
        func facts(_ nights: [NightLog], checks: [HabitCheck] = []) -> [String: [ExchangeFact]] {
            ThaliaFeed.facts(ThaliaFeed.Input(nights: nights, checks: checks, routines: [], settings: settings),
                             days: ["2026-11-21", "2026-11-22", "2026-11-23"], clock: clock)
        }

        // 23:20 → 06:50: the wake-up day, bedtime 1400, wake_time 410, 7.5 h.
        let start = at("2026-11-21T23:20:00+01:00")
        let end = at("2026-11-22T06:50:00+01:00")
        #expect(clock.wakeDay(forNightEndingAt: end) == "2026-11-22")
        let night = NightLog(wakeDay: "2026-11-22", inBedAt: start, wokeAt: end, origin: .tapped)
        let day = try #require(facts([night])["2026-11-22"])
        #expect(day.first { $0.metric == "bedtime" }?.value == 1400)
        #expect(day.first { $0.metric == "wake_time" }?.value == 410)
        #expect(day.first { $0.metric == "sleep_h" }?.value == 7.5)
        #expect(day.first { $0.metric == "bedtime" }?.at == "2026-11-21T23:20:00+01:00")

        // Falling asleep only at 00:40: bedtime 40, still the day of waking up.
        let late = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-22T00:40:00+01:00"), wokeAt: end, origin: .tapped)
        #expect(facts([late])["2026-11-22"]?.first { $0.metric == "bedtime" }?.value == 40)

        // Two parts, 4.0 h and 3.2 h: one fact of 7.2 h.
        var split = NightFlow.startNight(at: at("2026-11-21T23:00:00+01:00"), wakeDay: "2026-11-22")
        split = NightFlow.wakeUp(split, at: at("2026-11-22T03:00:00+01:00"), clock: clock)
        #expect(NightFlow.bedAction(at: at("2026-11-22T03:30:00+01:00"), nights: [split], clock: clock) == .continueNight(split.id))
        split = NightFlow.continueNight(split, at: at("2026-11-22T03:30:00+01:00"))
        split = NightFlow.wakeUp(split, at: at("2026-11-22T06:42:00+01:00"), clock: clock)
        let splitFacts = try #require(facts([split])["2026-11-22"])
        #expect(splitFacts.filter { $0.metric == "sleep_h" }.map(\.value) == [7.2])

        // A nap in the afternoon: nothing.
        let nap = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-22T14:00:00+01:00"),
                           wokeAt: at("2026-11-22T14:40:00+01:00"), origin: .tapped)
        #expect(clock.wakeDay(forNightEndingAt: nap.wokeAt!) == nil)
        #expect(facts([nap]).isEmpty)

        // A habit that wasn't met: no fact (bed at 00:40 is after the 23:30 target).
        let lateFacts = try #require(facts([late])["2026-11-22"])
        #expect(!lateFacts.contains { $0.ref == "in_bed_on_time" })

        // The wind-down of the evening of the 21st belongs to the file of the 22nd.
        let evening = at("2026-11-21T22:40:00+01:00")
        let windDown = try #require(HabitCatalog.builtIn("wind_down"))
        #expect(HabitCatalog.wakeDay(for: windDown, doneAt: evening, clock: clock) == "2026-11-22")
        let check = HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: evening)
        #expect(facts([], checks: [check])["2026-11-22"]?.map(\.id) == ["wind_down-2026-11-22"])

        // source.json: one ref per habit, kind habit – a custom routine too.
        let routine = CustomRoutine(id: UUID(uuidString: "11111111-2222-4333-8444-555555555555")!, title: "Lesen im Bett")
        let refs = ThaliaFeed.refs(settings: settings, routines: [routine])
        #expect(refs.allSatisfy { $0.kind == "habit" })
        #expect(refs.contains(ExchangeRef(id: "routine-11111111-2222-4333-8444-555555555555", title: "Lesen im Bett", kind: "habit")))
        #expect(refs.count == 4)
    }
}
