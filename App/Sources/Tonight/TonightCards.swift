import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

// MARK: - Bedtime planner

/// "Dein Plan für heute Nacht": wind-down and lights-out tiles, the 24-hour dial, the wake-up and tonight's
/// sleep need.
struct TonightPlanCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let clock = app.analysis.clock
        let settings = app.settings.value
        let tonight = app.analysis.tonight
        let wakeDay = tonight?.wakeDay ?? AlarmPlanner.comingWakeDay(settings: settings, now: Date(), clock: clock)
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        let bedtime = tonight?.bedtime
        // Side by side; stacked at the accessibility sizes, where half the width breaks words apart.
        let tiles = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Dein Plan für heute Nacht",
                         subtitle: "Nacht auf \(ScheduleDay.weekdayNames[max(0, min(6, clock.weekday(wakeDay) - 1))])")
            tiles {
                TonightTimeTile(title: "Abendroutine", symbol: "moon.haze.fill",
                                value: bedtime.map { SerenaFormat.clock($0.windDownAt, clock: clock) } ?? "–",
                                tint: Palette.rem)
                TonightTimeTile(title: "Licht aus", symbol: "bed.double.fill",
                                value: bedtime.map { SerenaFormat.clock($0.lightsOut, clock: clock) }
                                    ?? SerenaFormat.clock(plan.bedtime),
                                tint: Palette.moon)
            }
            TonightDial(wakeMinutes: plan.wake,
                        plannedWakeMinutes: tonight?.plan.wake ?? plan.wake,
                        lightsOutMinutes: bedtime.map { clock.minutesAfterMidnight($0.lightsOut) } ?? plan.bedtime,
                        windDownMinutes: bedtime.map { clock.minutesAfterMidnight($0.windDownAt) },
                        smartWindowMinutes: plan.smartWindow,
                        alarmOn: plan.alarmOn,
                        clock: clock) { minutes in
                setWake(minutes, wakeDay: wakeDay)
            }
            .padding(.vertical, 4)
            VStack(spacing: 0) {
                TonightLinkRow(symbol: plan.alarmOn ? "alarm.fill" : "alarm", tint: Palette.moon,
                               title: plan.alarmOn ? "Wecker um \(SerenaFormat.clock(plan.wake))"
                                                   : "Aufwachen um \(SerenaFormat.clock(plan.wake))",
                               value: plan.alarmOn ? nil : "Wecker aus") {
                    app.sheet = .alarms
                }
                Divider().overlay(Palette.hairline)
                TonightLinkRow(symbol: "hourglass", tint: Palette.core, title: "Schlafbedarf heute Nacht",
                               value: tonight.map { SerenaFormat.duration(Double($0.need.totalMinutes)) }) {
                    app.sheet = .sleepNeed(nil)
                }
                if let debt = tonight?.debt, debt.hasData, debt.minutes >= 15 {
                    Divider().overlay(Palette.hairline)
                    TonightLinkRow(symbol: "exclamationmark.circle", tint: Palette.awake, title: "Schlafschuld",
                                   value: SerenaFormat.duration(debt.minutes)) {
                        app.sheet = .sleepNeed(nil)
                    }
                }
            }
            if let bedtime {
                Text(bedtime.summary)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .serenaCard()
    }

    /// The dial moved the wake time: a one-off change for that morning (also turns its alarm on).
    private func setWake(_ minutes: Int, wakeDay: String) {
        let clock = app.analysis.clock
        app.settings.update { settings in
            settings = AlarmPlanner.setWake(minutes, for: wakeDay, in: settings, now: Date(), clock: clock)
        }
    }
}

/// A small tile: caption with a symbol above a clock time.
struct TonightTimeTile: View {
    let title: String
    let symbol: String
    let value: String
    var tint: Color = Palette.moon

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // One line: „Abendroutine“ shrinks a little rather than break inside the word.
            CaptionLabel(title: title, symbol: symbol, color: tint)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            ValueText(value: value, size: 26)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardRaised, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Schlafbedarf heute Nacht ··· 8 h 1 min ›".
struct TonightLinkRow: View {
    let symbol: String
    var tint: Color = Palette.moon
    let title: String
    var value: String?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                let titleText = Text(title)
                    .foregroundStyle(Palette.ink)
                let valueText = value.map { text in
                    Text(text)
                        .foregroundStyle(Palette.inkSoft)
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
                    Spacer(minLength: 8)
                } else {
                    titleText
                    Spacer(minLength: 8)
                    valueText
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Last night

/// "Letzte Nacht": score ring, time asleep, the story's headline and recovery; opens the night detail.
struct TonightLastNightCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let latest = app.analysis.latest {
            Button {
                app.sheet = .nightDetail(latest.wakeDay)
            } label: {
                content(latest)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Details der Nacht")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                CaptionLabel(title: "Letzte Nacht", symbol: "moon.zzz")
                Text("Noch keine Nacht")
                    .font(.headline)
                Text("Tippe heute Abend auf „Ins Bett“ oder trag eine Nacht von Hand ein.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                Button("Nacht eintragen …") {
                    app.sheet = .editNight(nil)
                }
                .font(.subheadline.weight(.semibold))
                .tint(Palette.moon)
            }
            .serenaCard()
        }
    }

    private func content(_ night: NightAnalysis) -> some View {
        let clock = app.analysis.clock
        let today = clock.day(Date())
        let score = night.score?.score
        let story = app.analysis.story(night.wakeDay)
        let scoreLabel: String = score.map { "Schlafwert \($0)" } ?? "Noch kein Schlafwert"
        let scoreText: String = score.map { "\($0)" } ?? "–"
        // The ring above the words at the accessibility sizes, so „Ausgezeichnet“ keeps its line.
        let summary = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CaptionLabel(title: night.wakeDay == today ? "Letzte Nacht"
                                 : SerenaFormat.relativeDay(night.wakeDay, today: today, clock: clock),
                             symbol: "moon.zzz")
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
            }
            summary {
                ZStack {
                    ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0), lineWidth: 8)
                    Text(scoreText)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 68, height: 68)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(scoreLabel)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Geschlafen")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.inkSoft)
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
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: story.mood.symbol)
                        .foregroundStyle(story.mood.color)
                }
            }
            if let recovery = night.recovery, !recovery.isCalibrating {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.heart.fill")
                        .foregroundStyle(Palette.hrv)
                        .accessibilityHidden(true)
                    Text("Erholung \(recovery.score) · \(recovery.level.title)")
                        .monospacedDigit()
                }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Palette.cardRaised, in: .capsule)
            }
        }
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

/// Tonight's habits (and this morning's before noon): tap to tick off; automatic ones Serena ticks itself.
struct TonightHabitsCard: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]
    @State private var ticks = 0

    var body: some View {
        let clock = app.analysis.clock
        let now = Date()
        let habits = HabitCatalog.active(settings: app.settings.value, routines: routines.map(\.value))
        let evening = habits.filter { $0.timing == .evening }
        let morning = clock.hour(now) < DayClock.nightEndHour
            ? habits.filter { $0.timing == .morning && !$0.isAutomatic } : []
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Gewohnheiten", subtitle: "Hake ab, was du heute Abend erledigt hast")
            if evening.isEmpty && morning.isEmpty {
                Text("Keine Gewohnheit aktiv. Wähle welche in den Einstellungen oder leg eine eigene Routine an.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                Button("Neue Routine …") {
                    app.sheet = .routineEditor(nil)
                }
                .font(.subheadline.weight(.semibold))
                .tint(Palette.moon)
            }
            if !morning.isEmpty {
                Text("Heute Morgen")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                ForEach(morning) { habit in
                    row(habit, now: now, clock: clock)
                }
            }
            if !evening.isEmpty {
                if !morning.isEmpty {
                    Text("Heute Abend")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkSoft)
                }
                ForEach(evening) { habit in
                    row(habit, now: now, clock: clock)
                }
            }
        }
        .serenaCard()
        .sensoryFeedback(.success, trigger: ticks)
    }

    @ViewBuilder
    private func row(_ habit: HabitDefinition, now: Date, clock: DayClock) -> some View {
        let wakeDay = HabitCatalog.wakeDay(for: habit, doneAt: now, clock: clock)
        let done = checks.contains { $0.habit == habit.id && $0.wakeDay == wakeDay }
        if habit.isAutomatic {
            HStack(spacing: 12) {
                Image(systemName: habit.symbol)
                    .foregroundStyle(Palette.moon)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.title)
                        .font(.subheadline)
                    Text("Serena hakt das von selbst ab")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 8)
                Image(systemName: "sparkles")
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        } else {
            Button {
                app.store.toggle(habit: habit.id, wakeDay: wakeDay, at: now)
                if !done { ticks += 1 }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: habit.symbol)
                        .foregroundStyle(done ? Palette.good : Palette.moon)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    Text(habit.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink)
                        .strikethrough(done, color: Palette.inkSoft)
                    Spacer(minLength: 8)
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(done ? Palette.good : Palette.inkSoft)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(done ? "Erledigt" : "Offen")
            .accessibilityAddTraits(done ? .isSelected : [])
        }
    }
}

// MARK: - Program

/// Today's day of the running program: "Tag 4 von 14 · Licht aus 23:00" and its tasks.
struct TonightProgramCard: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Program> { $0.deletedAt == nil }) private var programs: [Program]

    var body: some View {
        let clock = app.analysis.clock
        let today = clock.day(Date())
        if let pair = running(today: today, clock: clock), let number = pair.1.dayNumber(on: today, clock: clock) {
            let record = pair.0
            let program = pair.1
            let content = program.programDay(number)
            let tasks = program.tasks(day: number)
            let done = record.doneTasks
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    CaptionLabel(title: "Programm", symbol: program.displaySymbol)
                    Spacer()
                    Button("Ansehen") {
                        app.tab = .library
                    }
                    .font(.footnote.weight(.semibold))
                    .tint(Palette.moon)
                }
                // Both words stay whole at the accessibility sizes; they shrink a little instead.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(program.title)
                    .font(.headline)
                Text(subtitle(program, number: number, content: content))
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .monospacedDigit()
                ProgressView(value: program.dayProgress(on: today, clock: clock))
                    .tint(Palette.moon)
                    .accessibilityLabel("Fortschritt")
                if let content, !content.title.isEmpty {
                    Text(content.title)
                        .font(.subheadline.weight(.semibold))
                }
                if let content, !content.instructions.isEmpty {
                    Text(content.instructions)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(tasks) { task in
                    let isDone = done.contains(task.id)
                    Button {
                        toggle(task, in: record)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isDone ? Palette.good : Palette.inkSoft)
                                .accessibilityHidden(true)
                            Text(task.title)
                                .font(.subheadline)
                                .foregroundStyle(Palette.ink)
                                .strikethrough(isDone, color: Palette.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isDone ? "Erledigt" : "Offen")
                }
            }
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
        VStack(alignment: .leading, spacing: 10) {
            CaptionLabel(title: "Apple Health", symbol: "heart.fill", color: Palette.heart)
            Text("Verbinde Apple Health")
                .font(.headline)
            Text("Serena liest deine Nächte, Schlafphasen, Herzfrequenz und HRV aus Health und wertet sie auf deinem iPhone aus.")
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                app.sheet = .connectHealth
            } label: {
                Text("Verbinden …")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
        }
        .serenaCard()
    }
}
