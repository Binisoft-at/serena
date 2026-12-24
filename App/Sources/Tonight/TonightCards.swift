import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

// MARK: - Bedtime planner

/// "Dein Plan für heute Nacht", read-only: wind-down and lights-out tiles, the wake-up as a summary row that
/// opens the Wecker tab (the only place where the alarm is changed, on purpose), tonight's sleep need and – when
/// the Heute card doesn't offer it – „Abendroutine öffnen“. Nothing here changes a setting.
struct TonightPlanCard: View {
    var now: Date = Date()
    /// „Abendroutine öffnen“ as a row, when the Heute card doesn't offer it itself (morning and daytime).
    var showsRoutineRow = false
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        let settings = app.settings.value
        let tonight = app.analysis.tonight
        let wakeDay = tonight?.wakeDay ?? AlarmPlanner.comingWakeDay(settings: settings, now: now, clock: clock)
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        let bedtime = tonight?.bedtime
        // Side by side; stacked at the accessibility sizes, where half the width breaks words apart.
        let tiles = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.item))
            : AnyLayout(HStackLayout(spacing: Spacing.item))
        VStack(alignment: .leading, spacing: Spacing.item + 2) {
            SectionTitle("Dein Plan für heute Nacht",
                         subtitle: "Nacht auf \(ScheduleDay.weekdayNames[max(0, min(6, clock.weekday(wakeDay) - 1))])")
            tiles {
                TonightTimeTile(title: "Abendroutine", symbol: "moon.haze",
                                value: bedtime.map { SerenaFormat.clock($0.windDownAt, clock: clock) } ?? "–")
                TonightTimeTile(title: "Licht aus", symbol: "bed.double",
                                value: bedtime.map { SerenaFormat.clock($0.lightsOut, clock: clock) }
                                    ?? SerenaFormat.clock(plan.bedtime))
            }
            rows(plan: plan, tonight: tonight)
            if plan.alarmOn, app.alarms.needsPermission {
                TonightPermissionHint()
            }
            if let bedtime {
                Text(bedtime.summary)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
    }

    private func rows(plan: NightPlan, tonight: TonightOutlook?) -> some View {
        VStack(spacing: 0) {
            // A summary only: the alarm is changed in the Wecker tab, never here.
            TonightLinkRow(symbol: plan.alarmOn ? "alarm" : "sun.horizon",
                           title: plan.alarmOn ? "Wecker um \(SerenaFormat.clock(plan.wake))"
                                               : "Aufwachen um \(SerenaFormat.clock(plan.wake))",
                           value: plan.alarmOn ? smartWindow(plan) : "Wecker aus",
                           hint: "Öffnet den Wecker. Dort änderst du die Weckzeit.") {
                app.showAlarms()
            }
            Divider().overlay(Palette.divider)
            // The tour points here („Tippe unter „Heute“ auf „Schlafbedarf heute Nacht““).
            TonightLinkRow(symbol: "hourglass", title: "Schlafbedarf heute Nacht",
                           value: tonight.map { SerenaFormat.duration(Double($0.need.totalMinutes)) },
                           hint: "Zeigt, wie sich dein Schlafbedarf zusammensetzt.") {
                app.sheet = .sleepNeed(nil)
            }
            if showsRoutineRow {
                Divider().overlay(Palette.divider)
                TonightLinkRow(symbol: "moon.haze", title: "Abendroutine öffnen",
                               hint: "Zeiten, Schritte, eine ruhige Anleitung und Klänge für deinen Abend.") {
                    app.openEveningRoutine()
                }
            }
        }
    }

    /// "Weckfenster 06:15–06:45" when the smart window is on.
    private func smartWindow(_ plan: NightPlan) -> String? {
        guard plan.smartWindow > 0 else { return nil }
        return "Weckfenster \(SerenaFormat.clock(plan.wake - plan.smartWindow))–\(SerenaFormat.clock(plan.wake))"
    }
}

/// A small tile: caption with a symbol above a clock time.
struct TonightTimeTile: View {
    let title: String
    let symbol: String
    let value: String
    var tint: Color = Palette.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // One line: „Abendroutine“ shrinks a little rather than break inside the word.
            CaptionLabel(title: title, symbol: symbol, color: tint)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            ValueText(value: value, size: 26)
        }
        .padding(Spacing.item)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Schlafbedarf heute Nacht ··· 8 h 1 min ›".
struct TonightLinkRow: View {
    let symbol: String
    var tint: Color = Palette.accent
    let title: String
    var value: String?
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TonightLinkLabel(symbol: symbol, tint: tint, title: title, value: value)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint ?? "")
    }
}

/// The look of a `TonightLinkRow` (also the label of a NavigationLink): symbol, title, value and a chevron.
struct TonightLinkLabel: View {
    let symbol: String
    var tint: Color = Palette.accent
    let title: String
    var value: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            let titleText = Text(title)
                .foregroundStyle(Palette.textPrimary)
            let valueText = value.map { text in
                Text(text)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            if dynamicTypeSize.isAccessibilitySize {
                // The value under the title, which stays on one line: beside the value, words would
                // break apart.
                VStack(alignment: .leading, spacing: 2) {
                    titleText
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    valueText
                }
                Spacer(minLength: Spacing.tight)
            } else {
                titleText
                Spacer(minLength: Spacing.tight)
                valueText
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .padding(.vertical, 10)
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
    }
}

// MARK: - Last night

/// "Letzte Nacht": score ring, time asleep and the story's headline; opens the night detail. Heute shows it
/// while this morning's night is incomplete, for the newest scored night of the last week (`HomeScore.eyebrow`:
/// „Gestern“, „So., 20. Dez.“ – never an old night as „Letzte Nacht“).
struct TonightLastNightCard: View {
    var now: Date = Date()
    /// The night to show; nil: the latest one.
    var wakeDay: String?
    /// At night the ring shows its value at once (night views stay still).
    var isStill = false
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let latest = wakeDay.flatMap({ app.analysis.night($0) }) ?? app.analysis.latest {
            Button {
                app.sheet = .nightDetail(latest.wakeDay)
            } label: {
                content(latest)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Details der Nacht.")
        } else {
            VStack(alignment: .leading, spacing: Spacing.item) {
                CaptionLabel(title: "Letzte Nacht", symbol: "moon.zzz")
                Text(BuddyCopy.empty)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Nacht eintragen") {
                    app.sheet = .editNight(nil)
                }
                .serenaSecondaryAction()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .serenaCard()
        }
    }

    private func content(_ night: NightAnalysis) -> some View {
        let clock = app.analysis.clock
        let today = clock.day(now)
        let score = night.score?.score
        let story = app.analysis.story(night.wakeDay)
        let scoreLabel: String = score.map { "Schlafwert \($0)" } ?? "Noch kein Schlafwert"
        let scoreText: String = score.map { "\($0)" } ?? "–"
        // The ring above the words at the accessibility sizes, so „Ausgezeichnet“ keeps its line.
        let summary = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.item + 4))
        let caption = HomeScore.eyebrow(wakeDay: night.wakeDay, today: today, clock: clock)
            ?? SerenaFormat.relativeDay(night.wakeDay, today: today, clock: clock)
        return VStack(alignment: .leading, spacing: Spacing.item) {
            HStack {
                CaptionLabel(title: caption, symbol: "moon.zzz")
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            summary {
                ZStack {
                    ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0), lineWidth: 8,
                              animated: !isStill)
                    Text(scoreText)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(Spacing.tight)
                }
                .frame(width: 68, height: 68)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(scoreLabel)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Geschlafen")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    TonightDurationText(minutes: night.asleepMinutes ?? 0)
                    if let label = night.score?.label.title {
                        Text(label)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.score(score ?? 0))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let story {
                Label {
                    Text(story.headline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: story.mood.symbol)
                        .foregroundStyle(story.mood.color)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .serenaCard()
    }
}

/// "7 h 57 min" with big numbers and small units.
struct TonightDurationText: View {
    let minutes: Double

    var body: some View {
        let total = Int(max(0, minutes).rounded())
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if total >= 60 {
                ValueText(value: "\(total / 60)", unit: "h", size: 28)
            }
            if total % 60 > 0 || total < 60 {
                ValueText(value: "\(total % 60)", unit: "min", size: 28)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SerenaFormat.duration(Double(total)))
    }
}

// MARK: - Habits

/// Tonight's habits (and this morning's before noon): tap to tick off; automatic ones Serena ticks itself. Every
/// tick goes through `SerenaStore.toggleChecklist`, like the „Abendroutine“ sheet and the watch. An own routine
/// with steps is never ticked as a whole here: it shows as a progress row („1 von 2“, Core's `RoutineChecklist`,
/// the same rule as everywhere: done exactly when all its steps are), and the evening's opens the „Abendroutine“
/// sheet, where each step is ticked on its own.
struct TonightHabitsCard: View {
    var now: Date = Date()
    /// After lights-out or during an open night: no haptic.
    var isNight = false
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]
    @State private var ticks = 0

    var body: some View {
        let clock = app.analysis.clock
        let now = self.now
        let custom = routines.map(\.value)
        let habits = HabitCatalog.active(settings: app.settings.value, routines: custom)
        let evening = habits.filter { $0.timing == .evening }
        let morning = clock.hour(now) < DayClock.nightEndHour
            ? habits.filter { $0.timing == .morning && !$0.isAutomatic } : []
        // The ticked HabitLog ids by wake day, once per body.
        let ticked = Dictionary(grouping: checks, by: \.wakeDay).mapValues { Set($0.map(\.habit)) }
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Gewohnheiten", subtitle: "Hake ab, was du heute Abend erledigt hast")
            if evening.isEmpty && morning.isEmpty {
                Text("Keine Gewohnheit aktiv. Wähle welche in den Einstellungen oder leg eine eigene Routine an.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Neue Routine") {
                    app.sheet = .routineEditor(nil)
                }
                .serenaSecondaryAction()
            }
            if !morning.isEmpty {
                Text("Heute Morgen")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                ForEach(morning) { habit in
                    row(habit, now: now, clock: clock, ticked: ticked, routines: custom)
                }
            }
            if !evening.isEmpty {
                if !morning.isEmpty {
                    Text("Heute Abend")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(evening) { habit in
                    row(habit, now: now, clock: clock, ticked: ticked, routines: custom)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .serenaCard()
        .sensoryFeedback(.selection, trigger: ticks)
    }

    @ViewBuilder
    private func row(_ habit: HabitDefinition, now: Date, clock: DayClock, ticked: [String: Set<String>],
                     routines: [CustomRoutine]) -> some View {
        let wakeDay = HabitCatalog.wakeDay(for: habit, doneAt: now, clock: clock)
        let dayTicks = ticked[wakeDay] ?? []
        if habit.isAutomatic {
            HStack(spacing: Spacing.item) {
                Image(systemName: habit.symbol)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textPrimary)
                    Text("Serena hakt das von selbst ab")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: Spacing.tight)
                Image(systemName: "sparkles")
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: Spacing.touch)
            .accessibilityElement(children: .combine)
        } else if let routine = RoutineChecklist.routineWithSteps(habit.id, in: routines) {
            stepsRow(habit, progress: RoutineChecklist.progress(routine, ticked: dayTicks),
                     opensSheet: habit.timing == .evening)
        } else {
            let done = dayTicks.contains(habit.id)
            Button {
                // The one tick rule of every surface (`SerenaStore.toggleChecklist`); the haptic only for a tick,
                // never at night.
                let change = app.store.toggleChecklist(habit.id, wakeDay: wakeDay, routines: routines, at: now)
                if change.add.contains(habit.id), !isNight { ticks += 1 }
            } label: {
                HStack(spacing: Spacing.item) {
                    Image(systemName: habit.symbol)
                        .foregroundStyle(done ? Palette.successText : Palette.accent)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    Text(habit.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textPrimary)
                        .strikethrough(done, color: Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Spacing.tight)
                    // No symbol transition: nothing animates on Heute at night.
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(done ? Palette.successText : Palette.controlBorder)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .frame(minHeight: Spacing.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(done ? "Erledigt" : "Offen")
            .accessibilityAddTraits(done ? .isSelected : [])
        }
    }

    /// A routine with steps: "Handy raus aus dem Schlafzimmer · 1 von 2 ›". An evening routine opens the
    /// „Abendroutine“ sheet with its steps; a morning one only shows how far it is (no sheet lists morning
    /// steps yet), and neither is ever ticked as a whole.
    @ViewBuilder
    private func stepsRow(_ habit: HabitDefinition, progress: ChecklistProgress, opensSheet: Bool) -> some View {
        let content = HStack(spacing: Spacing.item) {
            Image(systemName: progress.isComplete ? "checkmark.circle.fill" : habit.symbol)
                .foregroundStyle(progress.isComplete ? Palette.successText : Palette.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(habit.title)
                .font(.subheadline)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Spacing.tight)
            Text(progress.shortText)
                .font(.subheadline)
                .foregroundStyle(progress.isComplete ? Palette.successText : Palette.textSecondary)
                .monospacedDigit()
                .lineLimit(1)
                .layoutPriority(1)
            if opensSheet {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
        if opensSheet {
            Button {
                app.openEveningRoutine()
            } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityLabel(habit.title)
            .accessibilityValue(progress.spokenText)
            .accessibilityHint("Öffnet die Abendroutine. Dort hakst du die Schritte einzeln ab.")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(habit.title)
                .accessibilityValue(progress.spokenText)
        }
    }
}

// MARK: - Program

/// Today's day of the running program: "Tag 4 von 14 · Licht aus 23:00" and its tasks.
struct TonightProgramCard: View {
    var now: Date = Date()
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Program> { $0.deletedAt == nil }) private var programs: [Program]

    var body: some View {
        let clock = app.analysis.clock
        let today = clock.day(now)
        if let pair = running(today: today, clock: clock), let number = pair.1.dayNumber(on: today, clock: clock) {
            let record = pair.0
            let program = pair.1
            let content = program.programDay(number)
            let tasks = program.tasks(day: number)
            let done = record.doneTasks
            VStack(alignment: .leading, spacing: Spacing.item) {
                HStack(alignment: .center) {
                    CaptionLabel(title: "Programm", symbol: program.displaySymbol)
                    Spacer()
                    Button {
                        app.show(.library)
                    } label: {
                        Text("Ansehen")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Öffnet das Programm unter „Routine“.")
                }
                // Both words stay whole at the accessibility sizes; they shrink a little instead.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(program.title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Text(subtitle(program, number: number, content: content))
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                ProgressView(value: program.dayProgress(on: today, clock: clock))
                    .tint(Palette.accent)
                    .accessibilityLabel("Fortschritt")
                if let content, !content.title.isEmpty {
                    Text(content.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                }
                if let content, !content.instructions.isEmpty {
                    Text(content.instructions)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(tasks) { task in
                    let isDone = done.contains(task.id)
                    Button {
                        toggle(task, in: record)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isDone ? Palette.successText : Palette.controlBorder)
                                .accessibilityHidden(true)
                            Text(task.title)
                                .font(.subheadline)
                                .foregroundStyle(Palette.textPrimary)
                                .strikethrough(isDone, color: Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isDone ? "Erledigt" : "Offen")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .serenaCard()
            .sensoryFeedback(.selection, trigger: done.count)
        }
    }

    /// The active program running today (the one started last).
    private func running(today: String, clock: DayClock) -> (Program, SleepProgram)? {
        programs
            .compactMap { record -> (Program, SleepProgram)? in
                guard let program = Self.value(of: record), program.isRunning(on: today, clock: clock) else { return nil }
                return (record, program)
            }
            .max { ($0.1.startDay ?? "", $0.1.key) < ($1.1.startDay ?? "", $1.1.key) }
    }

    private func subtitle(_ program: SleepProgram, number: Int, content: ProgramDay?) -> String {
        var text = "Tag \(number) von \(program.length)"
        if let bedtime = content?.bedtime {
            text += " · Licht aus \(SerenaFormat.clock(bedtime))"
        } else if let wake = content?.wake {
            text += " · Aufwachen \(SerenaFormat.clock(wake))"
        }
        return text
    }

    private func toggle(_ task: ProgramTask, in record: Program) {
        var done = record.doneTasks
        if done.contains(task.id) { done.remove(task.id) } else { done.insert(task.id) }
        record.doneTasks = done
        app.store.touch(record)
    }

    /// The program of a record: its stored content, else the built-in program with its key; the start day
    /// always from the record (empty: not started).
    static func value(of record: Program) -> SleepProgram? {
        var program: SleepProgram
        if let data = record.contentData, let decoded = try? JSONDecoder().decode(SleepProgram.self, from: data) {
            program = decoded
        } else if let builtIn = BuiltInPrograms.program(record.key) {
            program = builtIn
        } else {
            return nil
        }
        if !record.key.isEmpty { program.key = record.key }
        if !record.title.isEmpty { program.title = record.title }
        program.startDay = record.startDay.isEmpty ? nil : record.startDay
        return program
    }
}

// MARK: - Apple Health

/// Before Health is connected: what Serena reads and a button to connect.
struct TonightHealthCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            CaptionLabel(title: "Apple Health", symbol: "heart", color: Palette.heart)
            Text("Verbinde Apple Health")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
            Text("Serena liest deine Nächte, Herzfrequenz und HRV aus Apple Health und wertet sie auf diesem iPhone aus. Nichts davon geht in iCloud.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                app.sheet = .connectHealth
            } label: {
                Text("Verbinden")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .serenaSecondaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .serenaCard()
    }
}
