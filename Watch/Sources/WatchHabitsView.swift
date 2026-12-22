import SwiftUI
import SwiftData
import WatchKit
import SerenaCore

/// Tonight's habits to tick off (the ones you tick yourself; Serena ticks the automatic ones from the night).
struct WatchHabitsView: View {
    @Environment(WatchModel.self) private var model
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }, sort: \HabitLog.doneAt, order: .reverse)
    private var logs: [HabitLog]
    /// Read so the list follows routines that arrive through iCloud.
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil })
    private var routines: [Routine]

    var body: some View {
        let habits = model.manualHabits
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
                        WatchHabitRow(habit: habit, isDone: isDone(habit)) { model.toggle(habit) }
                    }
                }
            }
            if !morning.isEmpty {
                Section("Am Morgen") {
                    ForEach(morning) { habit in
                        WatchHabitRow(habit: habit, isDone: isDone(habit)) { model.toggle(habit) }
                    }
                }
            }
        }
        .navigationTitle("Gewohnheiten")
        // No container background: the system black stays (calm at night, OLED).
    }

    private func isDone(_ habit: HabitDefinition) -> Bool {
        let day = model.habitDay(habit)
        return logs.contains { $0.habit == habit.id && $0.wakeDay == day }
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
