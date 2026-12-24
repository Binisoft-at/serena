import SwiftUI
import SwiftData
import WatchKit
import SerenaCore

/// One routine's steps, each ticked on its own (from Gewohnheiten). The page stays on the night it opened on
/// (`WatchModel.routineDay` then): its list shows that night's ticks and every tick goes to it, also when the page is
/// still open across 12:00 (evening) or 18:00 (morning) and Gewohnheiten moves on to the next night. The routine
/// follows its steps (`WatchModel.toggle(step:of:wakeDay:)`).
struct WatchRoutineStepsView: View {
    let routine: CustomRoutine
    /// The night the page opened on; a later night handed in by a redrawn Gewohnheiten doesn't move it.
    @State private var night: String

    /// `wakeDay`: the routine's night (`WatchModel.routineDay`).
    init(routine: CustomRoutine, wakeDay: String) {
        self.routine = routine
        _night = State(initialValue: wakeDay)
    }

    var body: some View {
        WatchRoutineStepsList(routine: routine, wakeDay: night)
    }
}

/// The steps of one night. Its ticks come from a query of that night only. A quiet click on a tick; a morning
/// routine gets the success haptic once, when its last step is ticked. Dark, static, no animation.
private struct WatchRoutineStepsList: View {
    let routine: CustomRoutine
    let wakeDay: String

    @Environment(WatchModel.self) private var model
    @Query private var logs: [HabitLog]
    /// Read so the steps follow edits that arrive through iCloud while this is open.
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil })
    private var routines: [Routine]

    init(routine: CustomRoutine, wakeDay: String) {
        self.routine = routine
        self.wakeDay = wakeDay
        let day = wakeDay
        _logs = Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil && $0.wakeDay == day })
    }

    var body: some View {
        let current = routines.first { $0.uuid == routine.id }?.value ?? routine
        let ticked = Set(logs.map(\.habit))
        let steps = current.checklist
        let progress = RoutineChecklist.progress(current, ticked: ticked)
        List {
            Section {
                ForEach(steps) { step in
                    WatchStepRow(title: step.title, isDone: ticked.contains(step.id)) {
                        toggle(step, of: current)
                    }
                }
            } footer: {
                if progress.isComplete {
                    Text("Alles erledigt.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .navigationTitle(current.title)
        // No container background: the system black stays (calm at night, OLED).
    }

    private func toggle(_ step: RoutineStep, of routine: CustomRoutine) {
        // To the night this page shows.
        let change = model.toggle(step: step, of: routine, wakeDay: wakeDay)
        guard change.add.contains(step.id) else { return }
        let completesMorning = routine.timing == .morning && change.add.contains(routine.ref)
        WKInterfaceDevice.current().play(completesMorning ? .success : .click)
    }
}

/// One step with a big tick, like `WatchHabitRow` (circle first, the whole row is the tap target).
private struct WatchStepRow: View {
    let title: String
    let isDone: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isDone ? Palette.successText : Palette.controlBorder)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                    .foregroundStyle(isDone ? Palette.textSecondary : Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isDone ? "Erledigt" : "Offen")
        .accessibilityHint(isDone ? "Doppeltippen, um das Häkchen zu entfernen" : "Doppeltippen zum Abhaken")
        .accessibilityAddTraits(isDone ? .isSelected : [])
    }
}
