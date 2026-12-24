import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

// Ticking habits, routines and routine steps, the same on every surface (the „Abendroutine“ sheet, Heute, the
// watch). Core decides (`RoutineChecklist.toggle`), this writes, in one save: a routine with steps counts as done
// exactly when all its steps are ticked, so its own tick (`routine-<uuid>`, the one Thalia, the CSV and the counts
// know) follows its steps. One HabitLog per ticked step, with the step's id from Core. Nothing here ticks
// „Abendroutine“ (wind_down) by itself: that stays the sheet's „Abendroutine erledigt“.
//
// What no tap sees – steps two devices ticked at the same time that only meet after the iCloud sync, an edit of a
// routine's steps or timing, an import – `reconcileRoutines` brings back in line (Core: `RoutineChecklist.repair`).
// Never on the watch (it isn't built there) and never on an in-memory store (the demo, the tour, a launch before
// the first unlock, previews).

extension SerenaStore {
    /// The ticks of one wake day that are not in the trash, fetched by the day (not every tick there is).
    func habitLogs(on wakeDay: String) -> [HabitLog] {
        let day = wakeDay
        let descriptor = FetchDescriptor<HabitLog>(predicate: #Predicate { $0.deletedAt == nil && $0.wakeDay == day })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The ids ticked for one wake day: built-in habits, routines and routine steps.
    func ticked(wakeDay: String) -> Set<String> {
        Set(habitLogs(on: wakeDay).map(\.habit))
    }

    /// Ticks or unticks `id` for `wakeDay` – a built-in habit, a routine without steps or one step of a routine –
    /// and keeps the routine's own tick in line with its steps. Every write of the tap goes into one save (one
    /// "data changed" signal). A routine with steps is never meant to be ticked as a whole: no surface offers that,
    /// and Core keeps it consistent all the same (all steps with it).
    ///
    /// - Parameters:
    ///   - wakeDay: the night the tick counts for; a step shares its routine's (`HabitCatalog.wakeDay(for:
    ///     routine.definition, …)`).
    ///   - routines: the routines as Core values; nil reads every routine that is not in the trash.
    ///   - now: the tick's `doneAt`.
    /// - Returns: what was written. `change.add.contains(id)` means `id` was ticked (for a haptic); empty when
    ///   nothing changed.
    @discardableResult
    func toggleChecklist(_ id: String, wakeDay: String, routines: [CustomRoutine]? = nil,
                         at now: Date = Date()) -> ChecklistChange {
        let logs = habitLogs(on: wakeDay)
        let change = RoutineChecklist.toggle(id, ticked: Set(logs.map(\.habit)),
                                             routines: routines ?? self.routines().map(\.value))
        guard !change.isEmpty else { return change }
        for habit in change.add.sorted() {
            context.insert(HabitLog(habit: habit, wakeDay: wakeDay, doneAt: now))
        }
        // Every copy of an unticked id goes, so a double tick from two devices doesn't come back.
        for log in logs where change.remove.contains(log.habit) {
            log.moveToTrash()
        }
        save("Checklist \(id) \(wakeDay)")
        return change
    }
}

#if !os(watchOS)
extension SerenaStore {
    /// Brings the routines' own ticks back in line with their steps, in one save: each routine's current night
    /// (`RoutineChecklist.currentDay`) and the nights of `fully` as they are, the earlier nights of `wakeDays` only
    /// where they were ticked step by step against the steps as they are now and the routine wasn't edited since
    /// (its `modifiedAt`). Only routine ticks are written; steps, habits and step-less routines stay as they are.
    ///
    /// The iPhone runs it after what no tap of its own saw (`RoutineReconciler`: the iCloud import, coming to the
    /// front, before each Thalia pass), the device that edits a routine after the edit (`reconcileEdited`). Nothing
    /// on an in-memory store.
    ///
    /// - Parameters:
    ///   - wakeDays: the earlier nights to look at; nil: today and Thalia's window (`RoutineChecklist.recentDays`).
    ///   - refs: only these routines (`routine-<uuid>`); nil: every routine that is not in the trash.
    ///   - fully: further nights to repair as they are (an edited routine's night under its old timing).
    /// - Returns: whether something was written.
    @discardableResult
    func reconcileRoutines(wakeDays: Set<String>? = nil, only refs: Set<String>? = nil, fully: Set<RoutineTick> = [],
                           at now: Date = Date()) -> Bool {
        guard isPersistentStore else { return false }
        let records = routines().filter { refs?.contains($0.ref) ?? true }
        let values = records.map(\.value)
        guard values.contains(where: \.hasChecklist) else { return false }
        let days = wakeDays ?? RoutineChecklist.recentDays(at: now, clock: clock)
        let current = values.map { RoutineChecklist.currentDay(of: $0, at: now, clock: clock) }
        let first = days.union(current).union(fully.map(\.wakeDay)).min()
        let logs = habitLogs(since: first)
        let edited = Dictionary(records.map { ($0.ref, $0.modifiedAt) }, uniquingKeysWith: { max($0, $1) })
        let repair = RoutineChecklist.repair(values, checks: logs.map(\.value), days: days, at: now, clock: clock,
                                             editedAt: edited, fully: fully)
        guard !repair.isEmpty else { return false }
        writeRepair(repair, over: logs)
        return save("Routine ticks reconciled (\(repair.add.count) added, \(repair.remove.count) removed)")
    }

    /// After an edit of `routine` on this device (its steps, its timing): its tick of the current night follows the
    /// new steps – also on the night it had under its old timing, so no stale tick stays there.
    @discardableResult
    func reconcileEdited(_ routine: Routine, timingBefore: HabitTiming, at now: Date = Date()) -> Bool {
        var before = routine.value
        before.timing = timingBefore
        let old = RoutineTick(routine: routine.ref, wakeDay: RoutineChecklist.currentDay(of: before, at: now, clock: clock))
        return reconcileRoutines(wakeDays: [], only: [routine.ref], fully: [old], at: now)
    }

    /// Writes a repair into the context without saving: a HabitLog per added routine tick, every copy of a removed one
    /// among `logs` (those not in the trash) to the trash. Returns what changed, so an import can take it back.
    @discardableResult
    func writeRepair(_ repair: ChecklistRepair, over logs: [HabitLog]) -> (inserted: [HabitLog], trashed: [HabitLog]) {
        var inserted: [HabitLog] = []
        for (tick, doneAt) in repair.add.sorted(by: { $0.key < $1.key }) {
            let log = HabitLog(habit: tick.routine, wakeDay: tick.wakeDay, doneAt: doneAt)
            context.insert(log)
            inserted.append(log)
        }
        let trashed = logs.filter {
            $0.deletedAt == nil && repair.remove.contains(RoutineTick(routine: $0.habit, wakeDay: $0.wakeDay))
        }
        for log in trashed { log.moveToTrash() }
        return (inserted, trashed)
    }

    /// False for the demo, the tour's practice store, a launch before the first unlock and previews (all in memory):
    /// nothing reconciles there.
    var isPersistentStore: Bool {
        !context.container.configurations.contains { $0.isStoredInMemoryOnly }
    }
}
#endif

extension HabitLog {
    /// The ids ticked for `wakeDay` among `logs` (a view's `@Query` result), for `RoutineChecklist`.
    static func ticked(_ logs: [HabitLog], wakeDay: String) -> Set<String> {
        Set(logs.lazy.filter { $0.deletedAt == nil && $0.wakeDay == wakeDay }.map(\.habit))
    }
}
