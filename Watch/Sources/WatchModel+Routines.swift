import Foundation
import SerenaCore

// The watch's habit and routine ticks, through the same rule as the iPhone (`SerenaStore.toggleChecklist`): a
// routine with steps counts as done exactly when all its steps are ticked. The watch writes only the synced store.

@MainActor
extension WatchModel {
    /// The night a routine's steps count for now: its timing's night, like every habit (`habitDay`). The steps page
    /// opens on it and keeps it (`WatchRoutineStepsView`).
    func routineDay(_ routine: CustomRoutine) -> String {
        habitDay(routine.definition)
    }

    /// Ticks or unticks one step of a routine for `wakeDay`, the night the steps page shows – not a night worked out
    /// again from `now`, which moves on with every save and brief (across 12:00 for an evening routine, 18:00 for a
    /// morning one the page would otherwise show one night and write to the next). The routine's own tick follows
    /// its steps. Returns what was written: `change.add.contains(step.id)` is a tick,
    /// `change.add.contains(routine.ref)` means the routine is now done.
    @discardableResult
    func toggle(step: RoutineStep, of routine: CustomRoutine, wakeDay: String) -> ChecklistChange {
        store.toggleChecklist(step.id, wakeDay: wakeDay)
    }

    /// Ticks or unticks a habit row (a built-in habit or a routine without steps) through the same rule.
    @discardableResult
    func toggleChecked(_ habit: HabitDefinition) -> ChecklistChange {
        store.toggleChecklist(habit.id, wakeDay: habitDay(habit))
    }
}
