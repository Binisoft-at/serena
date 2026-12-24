import Foundation
import Testing
@testable import SerenaCore

/// Checkable routine steps: step ids, the evening list, the routine rule (done ⇔ all steps ticked), the progress
/// texts, and that step ticks stay out of the CSV export and Thalia's facts. Neutral example data only.
@Suite("Routine checklist")
struct RoutineChecklistTests {
    let id = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000000A")!
    let otherID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    let ref = "routine-0a1b2c3d-0000-4000-8000-00000000000a"

    func routine(_ steps: [String], id: UUID? = nil, title: String = "Handy raus", timing: HabitTiming = .evening,
                 isActive: Bool = true) -> CustomRoutine {
        CustomRoutine(id: id ?? self.id, title: title, symbol: "iphone.slash", timing: timing, steps: steps,
                      isActive: isActive)
    }

    func settings(_ habits: [String]) -> SerenaSettings {
        var settings = SerenaSettings()
        settings.enabledHabits = habits
        return settings
    }

    // MARK: Step ids

    @Test func stepIdIsPinned() {
        // A future copy of ExchangeFormat.swift that changes ExchangeHash would orphan every step tick.
        let pinned = ref + "-step-3a40e7a47fef055b"
        #expect(HabitCatalog.stepRef(routine: id, key: "licht dimmen") == pinned)
        #expect(routine(["Licht dimmen"]).checklist.map(\.id) == [pinned])
        #expect(HabitCatalog.stepRef(routine: id, key: "licht dimmen#2") == ref + "-step-fdaab8a77a11306e")
    }

    @Test func stepIdsSurviveReorderCaseAndSpacing() {
        let one = routine(["Licht dimmen", "Auf Papier lesen"]).checklist
        let other = routine(["Auf Papier lesen", "  licht   DIMMEN "]).checklist
        #expect(Set(one.map(\.id)) == Set(other.map(\.id)))
        #expect(one[0].id == other[1].id)
        #expect(other.map(\.number) == [1, 2])
        // The title stays as written (trimmed); only the key is normalised.
        #expect(other[1].title == "licht   DIMMEN")
        // Composed and decomposed umlauts are the same step.
        let composed = routine(["Tee f\u{00FC}r morgen"]).checklist
        let decomposed = routine(["Tee fu\u{0308}r morgen"]).checklist
        #expect(composed.map(\.id) == decomposed.map(\.id))
        // A new wording is a new step.
        #expect(routine(["Licht ausmachen"]).checklist[0].id != one[0].id)
    }

    @Test func eachRoutineHasItsOwnStepIds() {
        let a = routine(["Licht dimmen"]).checklist
        let b = routine(["Licht dimmen"], id: otherID).checklist
        #expect(a[0].id != b[0].id)
        #expect(a[0].routine == ref)
        #expect(b[0].routine == "routine-11111111-2222-4333-8444-555555555555")
    }

    @Test func duplicateStepsGetDistinctIds() {
        let steps = routine(["Licht dimmen", "Lesen", "licht dimmen"]).checklist
        #expect(Set(steps.map(\.id)).count == 3)
        #expect(steps[2].id == HabitCatalog.stepRef(routine: id, key: "licht dimmen#2"))
        // A step that is literally written with "#2" does not collide with a generated one.
        let tricky = routine(["Licht dimmen#2", "Licht dimmen", "Licht dimmen"]).checklist
        #expect(Set(tricky.map(\.id)).count == 3)
        #expect(tricky.allSatisfy { HabitCatalog.isStepRef($0.id) })
    }

    @Test func blankStepsAreNoItems() {
        let steps = routine(["", "   ", "Lesen", "\n"]).checklist
        #expect(steps.map(\.title) == ["Lesen"])
        #expect(steps.map(\.number) == [1])
        #expect(!routine(["", " "]).hasChecklist)
        #expect(!routine([]).hasChecklist)
        #expect(routine(["Lesen"]).hasChecklist)
    }

    @Test func stepRefsAreRecognised() throws {
        let step = try #require(routine(["Licht dimmen"]).checklist.first)
        #expect(HabitCatalog.isStepRef(step.id))
        #expect(HabitCatalog.routine(ofStep: step.id) == ref)
        // An upper-case UUID still names the same routine.
        let upper = "routine-0A1B2C3D-0000-4000-8000-00000000000A-step-3a40e7a47fef055b"
        #expect(HabitCatalog.routine(ofStep: upper) == ref)

        for id in ["wind_down", "screens_off", ref, ref + "-stepx", ref + "-step-", ref + "-step-3a40e7a47fef055",
                   ref + "-step-3a40e7a47fef055bb", ref + "-step-3A40E7A47FEF055B", ref + "-step-3a40e7a47fef055g",
                   "routine-not-a-uuid-at-all-0000000000000-step-3a40e7a47fef055b", "wind-down-better-d3-t1", ""] {
            #expect(!HabitCatalog.isStepRef(id), "\(id)")
            #expect(HabitCatalog.routine(ofStep: id) == nil, "\(id)")
        }
    }

    // MARK: Evening list

    @Test func defaultSettingsGiveAnEmptyList() {
        let groups = EveningChecklist.groups(settings: SerenaSettings(), routines: [])
        #expect(groups.map(\.id) == [EveningChecklist.habitsGroupID])
        #expect(groups[0].kind == .habits)
        #expect(groups[0].title == "Deine Schritte")
        #expect(groups[0].items.isEmpty)
        #expect(EveningChecklist.progress(groups, ticked: []).isEmpty)
    }

    @Test func habitsOnAreItemsButNeverWindDownOrAutomatic() {
        let groups = EveningChecklist.groups(
            settings: settings(["wind_down", "in_bed_on_time", "sleep_goal", "screens_off", "morning_light"]),
            routines: [])
        #expect(groups.count == 1)
        #expect(groups[0].items.map(\.id) == ["screens_off"])
        #expect(groups[0].items[0].kind == .habit)
        #expect(groups[0].items[0].title == "Bildschirmfreie Stunde vor dem Schlafen")
        #expect(groups[0].items[0].routine == nil)
    }

    @Test func routinesWithStepsGetTheirOwnGroup() {
        let phone = routine(["Handy außerhalb des Schlafzimmers laden", "Die Apple Watch als Wecker nutzen"],
                            title: "Handy raus aus dem Schlafzimmer")
        let reading = CustomRoutine(id: otherID, title: "Zehn Seiten auf Papier lesen", symbol: "book")
        let stretch = CustomRoutine(title: "Dehnen", timing: .morning, steps: ["Arme", "Beine"])
        let paused = CustomRoutine(title: "Atmen", steps: ["Einatmen"], isActive: false)
        let groups = EveningChecklist.groups(settings: settings(["wind_down", "no_alcohol"]),
                                             routines: [phone, reading, stretch, paused])
        #expect(groups.map(\.id) == [EveningChecklist.habitsGroupID, phone.ref])
        // „Deine Schritte“: built-ins first, then step-less evening routines.
        #expect(groups[0].items.map(\.id) == ["no_alcohol", reading.ref])
        #expect(groups[0].items[1].symbol == "book")
        let steps = groups[1]
        #expect(steps.kind == .routine)
        #expect(steps.title == "Handy raus aus dem Schlafzimmer")
        #expect(steps.symbol == "iphone.slash")
        #expect(steps.items.map(\.id) == phone.checklist.map(\.id))
        #expect(steps.items.map(\.title) == ["Handy außerhalb des Schlafzimmers laden", "Die Apple Watch als Wecker nutzen"])
        #expect(steps.items.allSatisfy { $0.kind == .step && $0.routine == phone.ref })
    }

    @Test func routineGroupsFollowTheCatalogOrder() {
        let b = CustomRoutine(title: "Bad", steps: ["Wanne"])
        let a = CustomRoutine(title: "abend", steps: ["Tee"])
        let groups = EveningChecklist.groups(settings: settings([]), routines: [b, a])
        #expect(groups.dropFirst().map(\.title) == ["abend", "Bad"])
    }

    @Test func eveningProgressCountsEveryItem() {
        let phone = routine(["Laden", "Wecker"])
        let groups = EveningChecklist.groups(settings: settings(["screens_off", "no_alcohol"]), routines: [phone])
        let steps = phone.checklist
        var ticked: Set<String> = ["screens_off", steps[0].id, "wind_down", "unrelated"]
        var progress = EveningChecklist.progress(groups, ticked: ticked)
        #expect(progress.done == 2)
        #expect(progress.total == 4)
        #expect(progress.overallText == "2 von 4")
        #expect(groups[1].progress(ticked: ticked).shortText == "1 von 2")
        ticked.formUnion(["no_alcohol", steps[1].id])
        progress = EveningChecklist.progress(groups, ticked: ticked)
        #expect(progress.isComplete)
        #expect(progress.overallText == "Alles erledigt")
        #expect(groups[1].progress(ticked: ticked).shortText == "Erledigt")
    }

    // MARK: Progress texts

    @Test func progressTexts() {
        func p(_ done: Int, _ total: Int) -> ChecklistProgress { ChecklistProgress(done: done, total: total) }
        #expect(p(0, 5).text == "5 Schritte")
        #expect(p(0, 5).shortText == "0 von 5")
        #expect(p(0, 1).text == "1 Schritt")
        #expect(p(3, 5).text == "3 von 5 Schritten erledigt")
        #expect(p(3, 5).shortText == "3 von 5")
        #expect(p(3, 5).overallText == "3 von 5")
        #expect(p(3, 5).open == 2)
        #expect(p(5, 5).text == "Alle 5 Schritte erledigt")
        #expect(p(5, 5).shortText == "Erledigt")
        #expect(p(5, 5).overallText == "Alles erledigt")
        #expect(p(2, 2).text == "Beide Schritte erledigt")
        #expect(p(1, 1).text == "Erledigt")
        #expect(p(1, 2).spokenText == "1 von 2 Schritten erledigt")
        #expect(p(0, 2).spokenText == "0 von 2 Schritten erledigt")
        #expect(p(0, 1).spokenText == "Noch nicht erledigt")
        #expect(p(4, 4).spokenText == "Alle 4 Schritte erledigt")
        #expect(p(0, 0).isEmpty)
        #expect(!p(0, 0).isComplete)
        #expect(p(0, 0).text == "Keine Schritte")
        // Out-of-range counts are clamped.
        #expect(p(7, 5) == p(5, 5))
        #expect(p(-1, 3) == p(0, 3))
    }

    // MARK: The routine rule

    @Test func lastStepTicksTheRoutineAndAnUntickUnticksIt() {
        let phone = routine(["Laden", "Wecker"])
        let steps = phone.checklist
        let first = RoutineChecklist.toggle(steps[0].id, ticked: [], routines: [phone])
        #expect(first == ChecklistChange(add: [steps[0].id]))
        let ticked = first.applied(to: [])
        #expect(!RoutineChecklist.isDone(phone, ticked: ticked))
        #expect(RoutineChecklist.progress(phone, ticked: ticked).shortText == "1 von 2")

        let last = RoutineChecklist.toggle(steps[1].id, ticked: ticked, routines: [phone])
        #expect(last == ChecklistChange(add: [steps[1].id, phone.ref]))
        let done = last.applied(to: ticked)
        #expect(RoutineChecklist.isDone(phone, ticked: done))
        #expect(RoutineChecklist.isDone(habit: phone.ref, ticked: done, routines: [phone]))

        let untick = RoutineChecklist.toggle(steps[0].id, ticked: done, routines: [phone])
        #expect(untick == ChecklistChange(remove: [steps[0].id, phone.ref]))
        #expect(untick.applied(to: done) == [steps[1].id])
    }

    @Test func nothingTicksWindDownOnItsOwn() {
        let phone = routine(["Laden"])
        let step = phone.checklist[0]
        let ticked: Set<String> = ["screens_off"]
        let change = RoutineChecklist.toggle(step.id, ticked: ticked, routines: [phone])
        #expect(change == ChecklistChange(add: [step.id, phone.ref]))
        #expect(!change.add.contains(HabitCatalog.windDown))
        // And unticking never touches it either.
        let all = change.applied(to: ticked).union([HabitCatalog.windDown])
        let back = RoutineChecklist.toggle(step.id, ticked: all, routines: [phone])
        #expect(back == ChecklistChange(remove: [step.id, phone.ref]))
    }

    @Test func habitsAndStepLessRoutinesSimplyFlip() {
        let reading = CustomRoutine(id: otherID, title: "Lesen")
        #expect(RoutineChecklist.toggle("screens_off", ticked: [], routines: [reading])
            == ChecklistChange(add: ["screens_off"]))
        #expect(RoutineChecklist.toggle("screens_off", ticked: ["screens_off"], routines: [reading])
            == ChecklistChange(remove: ["screens_off"]))
        #expect(RoutineChecklist.toggle(reading.ref, ticked: [], routines: [reading])
            == ChecklistChange(add: [reading.ref]))
        #expect(RoutineChecklist.isDone(reading, ticked: [reading.ref]))
        #expect(RoutineChecklist.isDone(habit: reading.ref, ticked: [reading.ref], routines: [reading]))
        #expect(RoutineChecklist.routineWithSteps(reading.ref, in: [reading]) == nil)
        #expect(RoutineChecklist.routineWithSteps("screens_off", in: [reading]) == nil)
    }

    @Test func aWholeRoutineWithStepsStaysConsistent() {
        let phone = routine(["Laden", "Wecker"])
        let steps = phone.checklist
        #expect(RoutineChecklist.routineWithSteps(phone.ref, in: [phone]) == phone)
        // Open (one step ticked): everything else gets ticked.
        let open: Set<String> = [steps[0].id]
        let complete = RoutineChecklist.toggle(phone.ref, ticked: open, routines: [phone])
        #expect(complete == ChecklistChange(add: [steps[1].id, phone.ref]))
        // Done: everything gets unticked.
        let done = complete.applied(to: open)
        #expect(RoutineChecklist.toggle(phone.ref, ticked: done, routines: [phone])
            == ChecklistChange(remove: [steps[0].id, steps[1].id, phone.ref]))
    }

    @Test func aRoutineTickWithOpenStepsDoesNotCountAsDone() {
        // An older build or an import can leave the routine's own tick while its steps are open.
        let phone = routine(["Laden", "Wecker"])
        let steps = phone.checklist
        #expect(!RoutineChecklist.isDone(habit: phone.ref, ticked: [phone.ref], routines: [phone]))
        // The next step tick brings it back in line.
        let change = RoutineChecklist.toggle(steps[0].id, ticked: [phone.ref], routines: [phone])
        #expect(change == ChecklistChange(add: [steps[0].id], remove: [phone.ref]))
    }

    @Test func staleAndUnknownStepTicksOnlyFlip() {
        let old = routine(["Laden", "Wecker"])
        let edited = routine(["Laden", "Wecker stellen"])
        let stale = old.checklist[1].id
        let current = edited.checklist
        // All of today's steps ticked under the old wording, then a step's text changed: its tick no longer counts.
        let ticked: Set<String> = [current[0].id, stale, edited.ref]
        #expect(!RoutineChecklist.isDone(edited, ticked: ticked))
        #expect(RoutineChecklist.toggle(stale, ticked: ticked, routines: [edited])
            == ChecklistChange(remove: [stale, edited.ref]))
        // A step of a routine that is gone: just the step.
        let gone = routine(["Tee"], id: otherID).checklist[0].id
        #expect(RoutineChecklist.toggle(gone, ticked: [], routines: [edited]) == ChecklistChange(add: [gone]))
    }

    @Test func morningRoutinesFollowTheSameRule() {
        let stretch = routine(["Arme", "Beine"], title: "Dehnen", timing: .morning)
        let steps = stretch.checklist
        let change = RoutineChecklist.toggle(steps[1].id, ticked: [steps[0].id], routines: [stretch])
        #expect(change == ChecklistChange(add: [steps[1].id, stretch.ref]))
    }

    @Test func reconcileFixesOnlyRoutinesWithSteps() {
        let phone = routine(["Laden", "Wecker"])
        let reading = CustomRoutine(id: otherID, title: "Lesen")
        let steps = phone.checklist
        #expect(RoutineChecklist.reconcile([phone, reading], ticked: [steps[0].id, steps[1].id])
            == ChecklistChange(add: [phone.ref]))
        #expect(RoutineChecklist.reconcile([phone, reading], ticked: [steps[0].id, phone.ref])
            == ChecklistChange(remove: [phone.ref]))
        #expect(RoutineChecklist.reconcile([phone, reading], ticked: [reading.ref]).isEmpty)
        #expect(RoutineChecklist.reconcile([phone, reading], ticked: []).isEmpty)
    }

    // MARK: CSV and Thalia

    @Test func csvExportLeavesStepTicksOut() throws {
        let kit = ImportTestKit()
        let phone = CustomRoutine(id: SerenaCSV.routineID(forKey: "phone-out"), title: "Handy raus",
                                  steps: ["Laden", "Wecker"])
        let steps = phone.checklist
        let evening = kit.t("2026-11-21T21:40:00+01:00")
        let checks = [HabitCheck(habit: steps[0].id, wakeDay: "2026-11-22", doneAt: evening),
                      HabitCheck(habit: steps[1].id, wakeDay: "2026-11-22", doneAt: evening),
                      HabitCheck(habit: phone.ref, wakeDay: "2026-11-22", doneAt: evening),
                      HabitCheck(habit: "wind_down", wakeDay: "2026-11-22", doneAt: evening)]
        let records = SerenaRecords(routines: [phone], habitChecks: checks)
        let csv = SerenaCSV.export(records, clock: kit.clock)
        #expect(!csv.contains(HabitCatalog.stepSeparator))
        #expect(csv.contains("\(phone.ref),21:40,"))
        #expect(csv.contains("wind_down,21:40,"))
        let rows = SerenaCSV.rows(records, clock: kit.clock, types: [.habitCheck])
        #expect(rows.compactMap { $0["habit"] }.sorted() == [phone.ref, "wind_down"].sorted())

        // The file imports again without errors, into the same app and into an empty one.
        let back = kit.importing(csv, into: records)
        #expect(back.errors.isEmpty, "\(kit.messages(back))")
        #expect(back.creates == 0)
        let fresh = kit.importing(csv)
        #expect(fresh.errors.isEmpty, "\(kit.messages(fresh))")
        #expect(fresh.records.habitChecks.map(\.habit).sorted() == [phone.ref, "wind_down"].sorted())
    }

    @Test func thaliaGetsTheRoutineButNoSteps() {
        let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
        let phone = routine(["Laden", "Wecker"])
        let steps = phone.checklist
        let evening = ExchangeDate.parse("2026-11-21T21:40:00+01:00")!
        let checks = (steps.map(\.id) + [phone.ref]).map { HabitCheck(habit: $0, wakeDay: "2026-11-22", doneAt: evening) }
        let input = ThaliaFeed.Input(nights: [], checks: checks, routines: [phone], settings: SerenaSettings())
        let facts = ThaliaFeed.facts(input, days: ["2026-11-22"], clock: clock)["2026-11-22"] ?? []
        #expect(facts.map(\.ref) == [phone.ref])
        #expect(!facts.contains { $0.ref.contains(HabitCatalog.stepSeparator) })
    }
}
