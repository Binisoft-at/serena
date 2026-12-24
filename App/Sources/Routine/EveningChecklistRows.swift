import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

// The rows of a checklist: a habit or one step of a routine to tick, a section header with „1 von 2“, and a
// routine's steps as a block for a card. Static on purpose: no symbol transition, no animation, no success
// haptic, so nothing moves at night. Every tick goes through `SerenaStore.toggleChecklist` (the routine rule).

/// One item to tick: the check circle on the leading side, the title (struck through when done) and, for a
/// habit, its symbol on the trailing side. The whole row is the tap target.
struct ChecklistRow: View {
    let title: String
    /// A habit's symbol; nil for a routine's step (its section shows the routine's).
    var symbol: String? = nil
    let isDone: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.item) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isDone ? Palette.successText : Palette.controlBorder)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                    .foregroundStyle(isDone ? Palette.textSecondary : Palette.textPrimary)
                    .strikethrough(isDone, color: Palette.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.tight)
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isDone ? "Erledigt" : "Offen")
        .accessibilityHint(isDone ? "Doppeltippen, um das Häkchen zu entfernen" : "Doppeltippen zum Abhaken")
        .accessibilityAddTraits(isDone ? .isSelected : [])
    }
}

/// A checklist section's header: the title (with the routine's symbol) and how far it is on the trailing side –
/// „1 von 2“, „Erledigt“ in green when complete. Plain text that only changes its words.
struct ChecklistHeader: View {
    let title: String
    var symbol: String? = nil
    let progress: ChecklistProgress
    /// The whole evening („3 von 5“, „Alles erledigt“) instead of one routine („1 von 2“, „Erledigt“).
    var isOverall = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
            if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
            Spacer(minLength: Spacing.tight)
            if !progress.isEmpty {
                Text(isOverall ? progress.overallText : progress.shortText)
                    .textCase(nil)
                    .monospacedDigit()
                    .foregroundStyle(progress.isComplete ? Palette.successText : Palette.textSecondary)
            }
        }
        .foregroundStyle(Palette.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.isEmpty ? title : "\(title), \(progress.spokenText)")
        .accessibilityAddTraits(.isHeader)
    }
}

/// A routine's steps to tick, for a card (Heute's morning routines, which no sheet lists): the routine's title with
/// „1 von 2“, then one row per step. Its ticks come from a query of `wakeDay` only and go to that night; give it
/// `.id(wakeDay)` so a new day starts a new query. A selection haptic on a tick only, never at night.
struct RoutineStepsBlock: View {
    let routine: CustomRoutine
    /// The routine's night (`HabitCatalog.wakeDay(for: routine.definition, doneAt: now, clock: clock)`).
    let wakeDay: String

    @Environment(AppModel.self) private var app
    @Query private var checks: [HabitLog]
    @State private var ticks = 0

    init(routine: CustomRoutine, wakeDay: String) {
        self.routine = routine
        self.wakeDay = wakeDay
        let day = wakeDay
        _checks = Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil && $0.wakeDay == day })
    }

    var body: some View {
        let ticked = Set(checks.map(\.habit))
        let steps = routine.checklist
        VStack(alignment: .leading, spacing: 0) {
            ChecklistHeader(title: routine.title, symbol: routine.symbol,
                            progress: RoutineChecklist.progress(routine, ticked: ticked))
                .font(.caption.weight(.semibold))
                .padding(.bottom, 4)
            ForEach(steps) { step in
                ChecklistRow(title: step.title, isDone: ticked.contains(step.id)) {
                    toggle(step)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: ticks)
    }

    private func toggle(_ step: RoutineStep) {
        let now = app.now
        let change = app.store.toggleChecklist(step.id, wakeDay: wakeDay, at: now)
        if change.add.contains(step.id), app.sleepPhase(at: now) != .night { ticks += 1 }
    }
}
