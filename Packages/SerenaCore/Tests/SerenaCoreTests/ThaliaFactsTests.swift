import Foundation
import Testing
@testable import SerenaCore

/// Binisoft exchange (Auftrag §10 – 1, 2, 6, 9): the facts Serena builds from its own diary, the way the
/// "Ins Bett" / "Ich bin wach" flow records nights. Neutral example data only.
@Suite("Thalia exchange: facts")
struct ThaliaFactsTests {
    struct FlowError: Error {
        let message: String
    }

    let vienna = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    let utc = DayClock(timeZone: TimeZone(identifier: "UTC")!)

    func at(_ text: String) -> Date { ExchangeDate.parse(text)! }

    func settings(goalMinutes: Int = 420) -> SerenaSettings {
        var settings = SerenaSettings()
        settings.sleepGoalMinutes = goalMinutes
        return settings
    }

    func facts(_ nights: [NightLog], checks: [HabitCheck] = [], routines: [CustomRoutine] = [],
               settings: SerenaSettings? = nil, clock: DayClock? = nil) -> [String: [ExchangeFact]] {
        let input = ThaliaFeed.Input(nights: nights, checks: checks, routines: routines,
                                     settings: settings ?? self.settings())
        return ThaliaFeed.facts(input, days: ["2026-11-20", "2026-11-21", "2026-11-22", "2026-11-23"],
                                clock: clock ?? vienna)
    }

    /// A night as "Ins Bett" at `bed` and "Ich bin wach" at `up` record it.
    func tapped(bed: String, up: String, nights: [NightLog] = []) throws -> NightLog {
        let start = at(bed)
        guard case .start(let wakeDay) = NightFlow.bedAction(at: start, nights: nights, clock: vienna) else {
            throw FlowError(message: "\"Ins Bett\" at \(bed) should start a new night")
        }
        return NightFlow.wakeUp(NightFlow.startNight(at: start, wakeDay: wakeDay), at: at(up), clock: vienna)
    }

    // 1. Ids only from synced values: two devices, each with its own record ids, build the same facts.
    //    Kinds and metrics a v1 reader knows, `ref`/`refTitle`, origin "app", dates without fractions.
    @Test func factsAreTheSameOnEveryDevice() throws {
        let routine = CustomRoutine(id: UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000000A")!, title: "Tee am Abend")
        func onDevice(clock: DayClock? = nil) -> [ExchangeFact] {
            let night = NightLog(id: UUID(), wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:20:00+01:00"),
                                 wokeAt: at("2026-11-22T06:50:00+01:00"), quality: 4, origin: .tapped,
                                 modifiedAt: at("2026-11-22T06:50:00+01:00"))
            let ticks = [HabitCheck(id: UUID(), habit: "wind_down", wakeDay: "2026-11-22",
                                    doneAt: at("2026-11-21T22:40:00+01:00")),
                         HabitCheck(id: UUID(), habit: routine.ref, wakeDay: "2026-11-22",
                                    doneAt: at("2026-11-21T22:10:00+01:00"))]
            return facts([night], checks: ticks, routines: [routine], clock: clock)["2026-11-22"] ?? []
        }
        let first = onDevice()
        #expect(first == onDevice())
        #expect(first.map(\.id) == ["routine-0a1b2c3d-0000-4000-8000-00000000000a-2026-11-22", "wind_down-2026-11-22",
                                    "bedtime-2026-11-22", "in_bed_on_time-2026-11-22", "sleep_goal-2026-11-22",
                                    "sleep_h-2026-11-22", "sleep_quality-2026-11-22", "wake_time-2026-11-22"])

        let pattern = #/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\+\d{2}:\d{2}|-\d{2}:\d{2}|Z)$/#
        for fact in first {
            #expect(fact.origin == ExchangeOrigin.app.rawValue)
            #expect(fact.isKnown)
            #expect(fact.id == fact.ref + "-2026-11-22")
            let stamp = try #require(fact.at)
            #expect(stamp.wholeMatch(of: pattern) != nil)
            switch fact.knownKind {
            case .value?:
                let metric = try #require(fact.knownMetric)
                #expect(fact.ref == metric.id)
                #expect(fact.unit == (metric.id == "sleep_quality" ? nil : metric.unit))
                let value = try #require(fact.value)
                #expect(value.isFinite)
            case .habitDone?:
                #expect(!fact.refTitle.isEmpty)
                #expect(fact.value == nil && fact.metric == nil && fact.unit == nil)
            default:
                Issue.record("unexpected kind \(fact.kind)")
            }
        }
        #expect(first.first { $0.ref == routine.ref }?.refTitle == "Tee am Abend")
        #expect(first.first { $0.ref == "wind_down" }?.refTitle == "Abendroutine erledigt")
        #expect(first.first { $0.metric == "sleep_h" }?.unit == "h")
        #expect(first.first { $0.metric == "bedtime" }?.unit == "Uhrzeit")
        #expect(first.first { $0.metric == "wake_time" }?.unit == "Uhrzeit")

        // In UTC the same moments end in "Z".
        let inUTC = onDevice(clock: utc)
        #expect(!inUTC.isEmpty)
        #expect(inUTC.allSatisfy { $0.at?.hasSuffix("Z") == true })
        #expect(inUTC.first { $0.metric == "wake_time" }?.at == "2026-11-22T05:50:00Z")

        // Taps carry fractions of a second; the facts never do.
        let fractional = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:20:59.876+01:00"),
                                  wokeAt: at("2026-11-22T06:50:00.500+01:00"), origin: .tapped)
        let stamps = (facts([fractional])["2026-11-22"] ?? []).compactMap(\.at)
        #expect(!stamps.isEmpty)
        #expect(stamps.allSatisfy { $0.wholeMatch(of: pattern) != nil })
        #expect(stamps.contains("2026-11-21T23:20:59+01:00"))
    }

    // 2. The device's time zone decides the day – and what counts as a night.
    @Test func timeZoneDecidesTheDay() throws {
        let event = at("2026-11-22T23:30:00Z")
        #expect(ExchangeDate.day(event, timeZone: vienna.timeZone) == "2026-11-23")
        #expect(ExchangeDate.day(event, timeZone: utc.timeZone) == "2026-11-22")
        #expect(vienna.stamp(event) == "2026-11-23T00:30:00+01:00")

        // A short night ending at that moment belongs to the 23rd in Vienna, stamped in local time.
        let night = try tapped(bed: "2026-11-22T21:00:00Z", up: "2026-11-22T23:30:00Z")
        #expect(night.wakeDay == "2026-11-23")
        let wake = try #require(facts([night])["2026-11-23"]?.first { $0.metric == "wake_time" })
        #expect(wake.value == 30)
        #expect(wake.at == "2026-11-23T00:30:00+01:00")

        // A habit ticked at that moment counts for the 23rd as well.
        let windDown = try #require(HabitCatalog.builtIn("wind_down"))
        #expect(HabitCatalog.wakeDay(for: windDown, doneAt: event, clock: vienna) == "2026-11-23")

        // Waking up at 11:30 UTC is 12:30 in Vienna: a nap there (no facts), the night of the 22nd in UTC.
        let late = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-22T03:00:00Z"), wokeAt: at("2026-11-22T11:30:00Z"))
        #expect(facts([late]).isEmpty)
        #expect(facts([late], clock: utc)["2026-11-22"]?.first { $0.metric == "wake_time" }?.value == 690)
    }

    // 6. Nothing from Apple Health: the feed only knows Serena's own diary.
    @Test func nothingFromAppleHealth() throws {
        // A night only Apple Health knows has no diary record: no facts for that day.
        #expect(facts([]).isEmpty)

        // The morning check-in on such a day keeps only Serena's own rating – never Health's times.
        let rated = NightLog(wakeDay: "2026-11-22", quality: 3, origin: .manual)
        #expect(facts([rated])["2026-11-22"]?.map(\.id) == ["sleep_quality-2026-11-22"])

        // Every way a night gets into the diary is Serena's own; none of them is Apple Health.
        #expect(!NightOrigin.allCases.map(\.rawValue).contains(ExchangeOrigin.health.rawValue))
        for origin in NightOrigin.allCases {
            let night = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:20:00+01:00"),
                                 wokeAt: at("2026-11-22T06:50:00+01:00"), origin: origin)
            let built = try #require(facts([night])["2026-11-22"])
            #expect(built.allSatisfy { $0.origin == ExchangeOrigin.app.rawValue })
        }
    }

    // 9. Serena's nights as the flow records them: the wake-up day, falling asleep vs. going to bed, naps.
    @Test func nightsAsTheFlowRecordsThem() throws {
        // 23:20 → 06:50: only the wake-up day, 1400 / 410 / 7.5.
        let night = try tapped(bed: "2026-11-21T23:20:00+01:00", up: "2026-11-22T06:50:00+01:00")
        let all = facts([night])
        #expect(Array(all.keys) == ["2026-11-22"])
        let day = try #require(all["2026-11-22"])
        #expect(day.first { $0.metric == "bedtime" }?.value == 1400)
        #expect(day.first { $0.metric == "wake_time" }?.value == 410)
        #expect(day.first { $0.metric == "sleep_h" }?.value == 7.5)

        // "Ins Bett" only at 00:40: still the night that ends that morning, bedtime 40.
        let late = try tapped(bed: "2026-11-22T00:40:00+01:00", up: "2026-11-22T06:50:00+01:00")
        #expect(late.wakeDay == "2026-11-22")
        #expect(facts([late])["2026-11-22"]?.first { $0.metric == "bedtime" }?.value == 40)

        // A nap after noon starts the coming night and ends 12:00–18:00: no facts, the night stays as it was.
        let nap = try tapped(bed: "2026-11-22T14:00:00+01:00", up: "2026-11-22T14:40:00+01:00", nights: [night])
        #expect(nap.wakeDay == "2026-11-23")
        let withNap = facts([night, nap])
        #expect(Array(withNap.keys) == ["2026-11-22"])
        #expect(withNap["2026-11-22"] == day)

        // Falling asleep known: bedtime is falling asleep, the hours count from there.
        let asleep = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:00:00+01:00"),
                              asleepAt: at("2026-11-21T23:20:00+01:00"), wokeAt: at("2026-11-22T06:50:00+01:00"))
        #expect(!asleep.bedtimeIsInBed)
        let asleepDay = try #require(facts([asleep])["2026-11-22"])
        #expect(asleepDay.first { $0.metric == "bedtime" }?.value == 1400)
        #expect(asleepDay.first { $0.metric == "bedtime" }?.at == "2026-11-21T23:20:00+01:00")
        #expect(asleepDay.first { $0.metric == "sleep_h" }?.value == 7.5)
        // Only "Ins Bett" known: that time (23:00 → 1380), 7 h 50 min → 7.8.
        let inBed = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:00:00+01:00"),
                             wokeAt: at("2026-11-22T06:50:00+01:00"))
        #expect(inBed.bedtimeIsInBed)
        #expect(facts([inBed])["2026-11-22"]?.first { $0.metric == "bedtime" }?.value == 1380)
        #expect(facts([inBed])["2026-11-22"]?.first { $0.metric == "sleep_h" }?.value == 7.8)

        // The night daylight saving time ends (Vienna, 25 Oct. 2026): 9 real hours, each time in its own offset.
        let dst = NightLog(wakeDay: "2026-10-25", inBedAt: at("2026-10-24T23:00:00+02:00"),
                           wokeAt: at("2026-10-25T07:00:00+01:00"))
        let dstDay = try #require(ThaliaFeed.facts(ThaliaFeed.Input(nights: [dst], checks: [], routines: [],
                                                                    settings: settings()),
                                                   days: ["2026-10-25"], clock: vienna)["2026-10-25"])
        #expect(dstDay.first { $0.metric == "sleep_h" }?.value == 9)
        #expect(dstDay.first { $0.metric == "bedtime" }?.value == 1380)
        #expect(dstDay.first { $0.metric == "bedtime" }?.at == "2026-10-24T23:00:00+02:00")
        #expect(dstDay.first { $0.metric == "wake_time" }?.value == 420)
        #expect(dstDay.first { $0.metric == "wake_time" }?.at == "2026-10-25T07:00:00+01:00")
    }

    // 9. Rating and goals: sleep_quality only when rated, a whole number 1–5; habits only when met.
    @Test func ratingAndHabitsOnlyWhenThere() throws {
        let base = NightLog(wakeDay: "2026-11-22", inBedAt: at("2026-11-21T23:20:00+01:00"),
                            wokeAt: at("2026-11-22T06:50:00+01:00"))
        func quality(_ rating: Int?) -> [Double] {
            var night = base
            night.quality = rating
            return (facts([night])["2026-11-22"] ?? []).filter { $0.metric == "sleep_quality" }.compactMap(\.value)
        }
        #expect(quality(nil).isEmpty)
        #expect(quality(0).isEmpty)
        #expect(quality(1) == [1])
        #expect(quality(4) == [4])
        #expect(quality(9) == [5])

        // Sleep goal: 7.5 h meets 7 h and 7 h 30 min, not 8 h.
        func refs(goalMinutes: Int) -> [String] {
            (facts([base], settings: settings(goalMinutes: goalMinutes))["2026-11-22"] ?? []).filter {
                $0.kind == ExchangeKind.habitDone.rawValue
            }.map(\.ref)
        }
        #expect(refs(goalMinutes: 420).contains("sleep_goal"))
        #expect(refs(goalMinutes: 450).contains("sleep_goal"))
        #expect(!refs(goalMinutes: 480).contains("sleep_goal"))

        // Not ticked: no fact. Ticked but switched off in Serena: no fact either.
        #expect(!refs(goalMinutes: 420).contains("wind_down"))
        var off = settings()
        off.enabledHabits = ["sleep_goal"]
        let tick = HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: at("2026-11-21T22:40:00+01:00"))
        #expect(facts([base], checks: [tick], settings: off)["2026-11-22"]?.contains { $0.ref == "wind_down" } == false)

        // A morning habit ticked after getting up counts for that morning's file.
        let morningLight = try #require(HabitCatalog.builtIn("morning_light"))
        let morning = at("2026-11-22T07:30:00+01:00")
        #expect(HabitCatalog.wakeDay(for: morningLight, doneAt: morning, clock: vienna) == "2026-11-22")
        var withMorning = settings()
        withMorning.enabledHabits.append("morning_light")
        let ticked = HabitCheck(habit: "morning_light", wakeDay: "2026-11-22", doneAt: morning)
        let fact = facts([base], checks: [ticked], settings: withMorning)["2026-11-22"]?.first { $0.ref == "morning_light" }
        #expect(fact?.id == "morning_light-2026-11-22")
        #expect(fact?.refTitle == "Morgenlicht getankt")
        #expect(fact?.at == "2026-11-22T07:30:00+01:00")

        // source.json: every habit that is on – built-in and own routines – once, kind "habit", no metrics.
        var everything = settings()
        everything.enabledHabits = HabitCatalog.builtIn.map(\.id)
        let routines = [CustomRoutine(id: UUID(uuidString: "11111111-2222-4333-8444-555555555555")!, title: "Lesen"),
                        CustomRoutine(id: UUID(uuidString: "66666666-7777-4888-9999-AAAAAAAAAAAA")!, title: "Dehnen",
                                      isActive: false)]
        let sourceRefs = ThaliaFeed.refs(settings: everything, routines: routines)
        #expect(sourceRefs.count == HabitCatalog.builtIn.count + 1)
        #expect(Set(sourceRefs.map(\.id)).count == sourceRefs.count)
        #expect(sourceRefs.allSatisfy { $0.kind == "habit" && !$0.title.isEmpty })
        #expect(sourceRefs.contains(ExchangeRef(id: "routine-11111111-2222-4333-8444-555555555555", title: "Lesen",
                                                kind: "habit")))
        #expect(!sourceRefs.contains { ["sleep_h", "bedtime", "wake_time", "sleep_quality"].contains($0.id) })
        #expect(sourceRefs.map(\.id) == sourceRefs.map(\.id).sorted())
    }

    // §2: "An Thalia liefern" is on by default – also in settings saved by a build that didn't know it – and
    // travels with the synced settings JSON, so every device follows the same switch.
    @Test func deliverSwitchIsOnByDefaultAndSynced() throws {
        #expect(SerenaSettings().thaliaDeliver)
        #expect(SerenaSettings.decoded(Data(#"{"sleepGoalMinutes":450}"#.utf8))?.thaliaDeliver == true)
        var off = SerenaSettings()
        off.thaliaDeliver = false
        let synced = try #require(SerenaSettings.decoded(off.encoded()))
        #expect(!synced.thaliaDeliver)
        #expect(ThaliaFeed.refs(settings: synced, routines: []).isEmpty)
    }

    // 9. Back in bed after getting up in the night: until "Ich bin wach" only the start is known – no wake-up,
    //    no hours yet. Afterwards both parts add up to one fact.
    @Test func openSecondPartWaitsForTheWakeUp() throws {
        var split = NightFlow.startNight(at: at("2026-11-21T23:00:00+01:00"), wakeDay: "2026-11-22")
        split = NightFlow.wakeUp(split, at: at("2026-11-22T03:00:00+01:00"), clock: vienna)
        split = NightFlow.continueNight(split, at: at("2026-11-22T03:30:00+01:00"))
        let open = try #require(facts([split])["2026-11-22"])
        #expect(open.map(\.id) == ["bedtime-2026-11-22", "in_bed_on_time-2026-11-22"])
        split = NightFlow.wakeUp(split, at: at("2026-11-22T06:42:00+01:00"), clock: vienna)
        let done = try #require(facts([split])["2026-11-22"])
        #expect(done.filter { $0.metric == "sleep_h" }.map(\.value) == [7.2])
        #expect(done.first { $0.metric == "wake_time" }?.value == 402)
    }

    // 9. Two records of one wake day that don't overlap – up for more than three hours, back to sleep before
    //    noon – are two parts of one night: one sleep_h with their sum, bedtime from the first part, the
    //    wake-up from the last. While the second part is still going on, only the first counts.
    @Test func separateSleepsOfOneWakeDayAddUp() throws {
        let night = try tapped(bed: "2026-11-21T23:20:00+01:00", up: "2026-11-22T06:50:00+01:00")
        let back = at("2026-11-22T10:00:00+01:00")
        #expect(NightFlow.bedAction(at: back, nights: [night], clock: vienna) == .start(wakeDay: "2026-11-22"))
        let open = NightFlow.startNight(at: back, wakeDay: "2026-11-22")
        let first = try #require(facts([night])["2026-11-22"])
        #expect(facts([night, open])["2026-11-22"] == first)

        let second = NightFlow.wakeUp(open, at: at("2026-11-22T10:40:00+01:00"), clock: vienna)
        let both = try #require(facts([night, second])["2026-11-22"])
        #expect(both.filter { $0.metric == "sleep_h" }.map(\.value) == [8.2])
        #expect(both.first { $0.metric == "bedtime" }?.value == 1400)
        #expect(both.first { $0.metric == "wake_time" }?.value == 640)
        #expect(facts([second, night])["2026-11-22"] == both)
    }

    // 1./8. Two copies of one night changed at the same moment: every device merges them alike, whatever
    //       order its store returns them in.
    @Test func copiesMergeAlikeOnEveryDevice() throws {
        let changed = at("2026-11-22T07:00:00+01:00")
        let one = NightLog(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, wakeDay: "2026-11-22",
                           inBedAt: at("2026-11-21T23:00:00+01:00"), wokeAt: at("2026-11-22T06:00:00+01:00"),
                           modifiedAt: changed)
        let two = NightLog(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, wakeDay: "2026-11-22",
                           inBedAt: at("2026-11-21T22:30:00+01:00"), wokeAt: at("2026-11-22T07:00:00+01:00"),
                           modifiedAt: changed)
        let day = try #require(facts([one, two])["2026-11-22"])
        #expect(facts([two, one])["2026-11-22"] == day)
        #expect(day.filter { $0.metric == "bedtime" }.count == 1)
        #expect(day.filter { $0.metric == "sleep_h" }.count == 1)
    }

    // 9. A nap that starts before noon and ends after it shares the night's wake day: it never replaces
    //    the night, while it lasts or after. A rating on such a record is still the day's rating.
    @Test func aLateMorningNapNeverReplacesTheNight() throws {
        let night = try tapped(bed: "2026-11-21T23:20:00+01:00", up: "2026-11-22T06:50:00+01:00")
        let start = at("2026-11-22T11:30:00+01:00")
        #expect(NightFlow.bedAction(at: start, nights: [night], clock: vienna) == .start(wakeDay: "2026-11-22"))
        let alone = try #require(facts([night])["2026-11-22"])
        let open = NightFlow.startNight(at: start, wakeDay: "2026-11-22")
        #expect(facts([night, open])["2026-11-22"] == alone)
        var nap = NightFlow.wakeUp(open, at: at("2026-11-22T12:30:00+01:00"), clock: vienna)
        #expect(nap.wakeDay == "2026-11-22")
        #expect(facts([night, nap])["2026-11-22"] == alone)
        #expect(facts([nap, night])["2026-11-22"] == alone)

        nap.quality = 2
        #expect(facts([nap])["2026-11-22"]?.map(\.id) == ["sleep_quality-2026-11-22"])
        #expect(facts([nap])["2026-11-22"]?.first?.at == nil)
    }

    // 9. Up at 01:00 and back in bed only at 04:30 (more than three hours: a second record): still one night,
    //    4.5 h, bedtime from the first part, the wake-up from the second, in any record order.
    @Test func aLongBreakStillGivesOneNight() throws {
        let first = try tapped(bed: "2026-11-21T23:00:00+01:00", up: "2026-11-22T01:00:00+01:00")
        let back = at("2026-11-22T04:30:00+01:00")
        #expect(NightFlow.bedAction(at: back, nights: [first], clock: vienna) == .start(wakeDay: "2026-11-22"))
        let second = NightFlow.wakeUp(NightFlow.startNight(at: back, wakeDay: "2026-11-22"),
                                      at: at("2026-11-22T07:00:00+01:00"), clock: vienna)
        let day = try #require(facts([first, second])["2026-11-22"])
        #expect(day.filter { $0.metric == "sleep_h" }.map(\.value) == [4.5])
        #expect(day.first { $0.metric == "bedtime" }?.value == 1380)
        #expect(day.first { $0.metric == "wake_time" }?.value == 420)
        #expect(facts([second, first])["2026-11-22"] == day)
    }
}
