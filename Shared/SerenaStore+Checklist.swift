import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

// Ticking habits, routines and routine steps, the same on every surface (the „Abendroutine“ sheet, Heute, the
// watch). Core decides (`RoutineChecklist.toggle`), this writes, in one save: a routine with steps counts as done
// exactly when all its steps are ticked, so its own tick (`routine-<uuid>`, the one Thalia, the CSV and the counts
// know) follows its steps. One HabitLog per ticked step, with the step's id from Core. Nothing here ticks
// „Abendroutine“ (wind_down) by itself: that stays the sheet's „Abendroutine erledigt“.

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

extension HabitLog {
    /// The ids ticked for `wakeDay` among `logs` (a view's `@Query` result), for `RoutineChecklist`.
    static func ticked(_ logs: [HabitLog], wakeDay: String) -> Set<String> {
        Set(logs.lazy.filter { $0.deletedAt == nil && $0.wakeDay == wakeDay }.map(\.habit))
    }
}
