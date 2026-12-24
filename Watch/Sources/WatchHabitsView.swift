import SwiftUI
import SwiftData
import WatchKit
import SerenaCore

/// Tonight's habits to tick off (the ones you tick yourself; Serena ticks the automatic ones from the night). A
/// routine with steps opens its steps (`WatchRoutineStepsView`) instead of being ticked as a whole; the page opens on
/// the routine's night of this moment and stays on it.
struct WatchHabitsView: View {
    @Environment(WatchModel.self) private var model
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }, sort: \HabitLog.doneAt, order: .reverse)
    private var logs: [HabitLog]
    /// Read so the list follows routines that arrive through iCloud.
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil })
    private var routines: [Routine]

    var body: some View {
        let habits = model.manualHabits
        let values = routines.map(\.value)
        let evening = habits.filter { $0.timing == .evening }
        let morning = habits.filter { $0.timing == .morning }
        List {
            if habits.isEmpty {
                Text("Keine Gewohnheiten aktiv. Du wählst sie in Serena auf dem iPhone.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !evening.isEmpty {
                Section("Heute Abend") {
                    ForEach(evening) { habit in
                        row(habit, routines: values)
                    }
                }
            }
            if !morning.isEmpty {
                Section("Am Morgen") {
                    ForEach(morning) { habit in
                        row(habit, routines: values)
                    }
                }
            }
        }
        .navigationTitle("Gewohnheiten")
        // No container background: the system black stays (calm at night, OLED).
    }

    @ViewBuilder
    private func row(_ habit: HabitDefinition, routines: [CustomRoutine]) -> some View {
        let day = model.habitDay(habit)
        let ticked = HabitLog.ticked(logs, wakeDay: day)
        if let routine = RoutineChecklist.routineWithSteps(habit.id, in: routines) {
            let night = model.routineDay(routine)
            WatchRoutineRow(routine: routine, wakeDay: night,
                            progress: RoutineChecklist.progress(routine, ticked: HabitLog.ticked(logs, wakeDay: night)))
        } else {
            WatchHabitRow(habit: habit, isDone: ticked.contains(habit.id)) { model.toggleChecked(habit) }
        }
    }
}

/// A routine with steps: a drill-in to its steps, with the circle filled once all are ticked and „1 von 2“.
private struct WatchRoutineRow: View {
    let routine: CustomRoutine
    let wakeDay: String
    let progress: ChecklistProgress

    var body: some View {
        NavigationLink {
            WatchRoutineStepsView(routine: routine, wakeDay: wakeDay)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: progress.isComplete ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(progress.isComplete ? Palette.successText : Palette.controlBorder)
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.title)
                        .font(.body)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(progress.shortText)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(routine.title), \(progress.spokenText)")
        .accessibilityHint("Öffnet die Schritte.")
        .accessibilityAddTraits(.isButton)
    }
}

/// One habit with a big tick. Ticking an evening habit gives a single quiet click (no success flourish before
/// sleep); a morning habit gets the success haptic.
struct WatchHabitRow: View {
    let habit: HabitDefinition
    let isDone: Bool
    let toggle: () -> Void

    private var isEvening: Bool { habit.timing == .evening }

    var body: some View {
        Button {
            if isEvening, !isDone { WKInterfaceDevice.current().play(.click) }
            toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isDone ? Palette.successText : Palette.controlBorder)
                Text(habit.title)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: habit.symbol)
                    .font(.footnote)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: isDone) { _, done in done && !isEvening }
        .accessibilityLabel(habit.title)
        .accessibilityValue(isDone ? "Erledigt" : "Offen")
        .accessibilityAddTraits(.isButton)
    }
}
