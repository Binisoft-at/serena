import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// „Abendroutine“ (sheet): tonight's times, the evening steps to tick off (the evening habits that are on and
/// your own evening routines with their steps), a calm guide and a sound to wind down with, and „Abendroutine
/// erledigt“, which ticks the habit „Abendroutine“ (when it is on) and closes quietly. Opened from Heute, the
/// Routine tab, the + sheet, ⇧⌘R and the wind-down reminder (`AppModel.openEveningRoutine()`). No Buddy here:
/// sheets stay plain.
struct EveningRoutineView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]
    @Query(filter: #Predicate<Guide> { $0.deletedAt == nil }) private var guides: [Guide]
    /// The sleep timer the Routine tab's sounds use.
    @AppStorage("serena.library.soundTimer") private var soundTimer = 30
    @State private var showPlayer = false
    @State private var ticks = 0

    init() {}

    var body: some View {
        let now = app.now
        let clock = app.analysis.clock
        let routineDay = clock.nightDay(for: now)
        NavigationStack {
            List {
                timesSection(now: now, clock: clock)
                stepsSection(now: now, clock: clock)
                calmSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .foregroundStyle(Palette.textPrimary)
            .navigationTitle("Abendroutine")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer(routineDay: routineDay)
            }
        }
        .sensoryFeedback(.selection, trigger: ticks)
        .fullScreenCover(isPresented: $showPlayer) {
            LibraryPlayerView()
                .environment(app)
                .appearanceFromSettings()
        }
    }

    // MARK: Heute Abend

    private func timesSection(now: Date, clock: DayClock) -> some View {
        let times = EveningRoutineTimes(app: app, now: now)
        return Section {
            EveningRoutineTimeRow(title: "Abendroutine ab", symbol: "moon.haze", value: times.windDown)
            EveningRoutineTimeRow(title: "Licht aus", symbol: "bed.double", value: times.lightsOut)
            EveningRoutineTimeRow(title: times.alarmOn ? "Wecker" : "Aufwachen",
                                  symbol: times.alarmOn ? "alarm" : "sun.horizon", value: times.wake)
        } header: {
            Text("Heute Abend")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(ScoreCoach.selfDetermination)
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    // MARK: Deine Schritte

    private func stepsSection(now: Date, clock: DayClock) -> some View {
        let steps = EveningRoutineSteps.habits(settings: app.settings.value, routines: routines)
        return Section {
            if steps.isEmpty {
                Text("Noch keine Schritte für den Abend. Wenn du magst, leg eine eigene Routine an – zum Beispiel „Licht dimmen“ oder „Tee statt Handy“.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(steps) { habit in
                stepRow(habit, now: now, clock: clock)
            }
            Button {
                app.sheet = .routineEditor(nil)
            } label: {
                Label("Eigene Routine anlegen", systemImage: "plus")
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: Spacing.touch, alignment: .leading)
            }
        } header: {
            Text("Deine Schritte")
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    private func stepRow(_ habit: HabitDefinition, now: Date, clock: DayClock) -> some View {
        let wakeDay = HabitCatalog.wakeDay(for: habit, doneAt: now, clock: clock)
        let done = checks.contains { $0.habit == habit.id && $0.wakeDay == wakeDay }
        let details = routines.first { $0.ref == habit.id }?.steps ?? []
        return Button {
            app.store.toggle(habit: habit.id, wakeDay: wakeDay, at: now)
            if !done { ticks += 1 }
        } label: {
            HStack(alignment: .top, spacing: Spacing.item) {
                Image(systemName: habit.symbol)
                    .foregroundStyle(done ? Palette.successText : Palette.accent)
                    .frame(width: 28)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(habit.title)
                        .font(.body)
                        .foregroundStyle(Palette.textPrimary)
                        .strikethrough(done, color: Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(details.enumerated()), id: \.offset) { _, step in
                        Text("· \(step)")
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Spacing.tight)
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Palette.successText : Palette.controlBorder)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(done ? "Erledigt" : "Offen")
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    // MARK: Zur Ruhe kommen

    private var calmSection: some View {
        let guide = LibraryGuides.guide(BuiltInGuides.windDownKey, records: guides)
        return Section {
            if let guide {
                Button {
                    app.player.play(guide: guide, allowNetwork: app.libraryAllowsNetwork)
                    showPlayer = true
                } label: {
                    EveningRoutineLinkLabel(title: "\(guide.title) anhören", subtitle: guideSubtitle(guide),
                                            symbol: "play.circle")
                }
                .buttonStyle(.plain)
                .accessibilityHint("Startet die Anleitung und öffnet den Player.")
            }
            Menu {
                ForEach(GuideAmbience.playable, id: \.self) { sound in
                    Button {
                        app.player.play(ambience: sound, minutes: soundTimer > 0 ? soundTimer : nil)
                    } label: {
                        Label(sound.title, systemImage: sound.soundSymbol)
                    }
                }
            } label: {
                EveningRoutineLinkLabel(title: "Klang zum Einschlafen",
                                        subtitle: soundTimer > 0 ? "Hört nach \(soundTimer) min leise auf" : nil,
                                        symbol: "waveform")
            }
            .accessibilityHint("Wählt einen Klang und spielt ihn ab.")
            if app.player.isPlaying {
                LibraryNowPlayingBar {
                    showPlayer = true
                }
            }
        } header: {
            Text("Zur Ruhe kommen")
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    private func guideSubtitle(_ guide: SleepGuide) -> String {
        var parts: [String] = []
        if let minutes = guide.durationMinutes, minutes > 0 { parts.append("\(minutes) min") }
        if guide.ambience != GuideAmbience.none { parts.append("mit \(guide.ambience.title)") }
        return parts.joined(separator: " · ")
    }

    // MARK: Erledigt

    private func footer(routineDay: String) -> some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(Palette.divider)
            Button {
                finish(routineDay: routineDay)
            } label: {
                Text("Abendroutine erledigt")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .serenaPrimaryAction()
            .accessibilityHint("Hakt die Abendroutine für heute ab und schließt.")
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, Spacing.item)
        }
        .background(Palette.background)
    }

    /// Ticks „Abendroutine“ when that habit is on and not yet ticked (never unticks it), remembers the evening
    /// for Heute and closes with a quiet toast.
    private func finish(routineDay: String) {
        let settings = app.settings.value
        if settings.enabledHabits.contains(HabitCatalog.windDown),
           !app.store.isDone(habit: HabitCatalog.windDown, wakeDay: routineDay) {
            app.store.toggle(habit: HabitCatalog.windDown, wakeDay: routineDay, at: app.now)
        }
        BuddyMemory.of(app).markEveningRoutineDone(wakeDay: routineDay)
        dismiss()
        app.toasts.show("Abendroutine erledigt", symbol: "moon.stars")
    }
}

/// Tonight's times as text, from the analysis' bedtime when there is one, else from the settings.
struct EveningRoutineTimes {
    let windDown: String
    let lightsOut: String
    let wake: String
    let alarmOn: Bool

    @MainActor
    init(app: AppModel, now: Date) {
        let clock = app.analysis.clock
        let settings = app.settings.value
        let tonight = app.analysis.tonight
        let wakeDay = tonight?.wakeDay ?? AlarmPlanner.comingWakeDay(settings: settings, now: now, clock: clock)
        let plan = settings.plan(wakeDay: wakeDay, clock: clock)
        if let bedtime = tonight?.bedtime {
            windDown = SerenaFormat.clock(bedtime.windDownAt, clock: clock)
            lightsOut = SerenaFormat.clock(bedtime.lightsOut, clock: clock)
        } else {
            windDown = SerenaFormat.clock(plan.bedtime - settings.windDownMinutes)
            lightsOut = SerenaFormat.clock(plan.bedtime)
        }
        wake = SerenaFormat.clock(plan.wake)
        alarmOn = plan.alarmOn
    }
}

/// The evening steps: the evening habits you tick yourself (built-in ones that are on and your own evening
/// routines), without „Abendroutine“ itself – that is the sheet's „Abendroutine erledigt“.
enum EveningRoutineSteps {
    @MainActor
    static func habits(settings: SerenaSettings, routines: [Routine]) -> [HabitDefinition] {
        HabitCatalog.active(settings: settings, routines: routines.map(\.value))
            .filter { $0.timing == .evening && !$0.isAutomatic && $0.id != HabitCatalog.windDown }
    }
}

/// "Licht aus ··· 22:30".
private struct EveningRoutineTimeRow: View {
    let title: String
    let symbol: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(value)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
        } label: {
            Label {
                Text(title)
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(Palette.accent)
            }
        }
        .frame(minHeight: Spacing.touch)
        .accessibilityElement(children: .combine)
    }
}

/// A row that starts something: symbol, title, a quieter subtitle.
private struct EveningRoutineLinkLabel: View {
    let title: String
    var subtitle: String?
    let symbol: String

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Spacing.tight)
        }
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
    }
}

/// The evening routine on top of the Routine tab: tonight's times, how many steps are ticked and „Abendroutine
/// öffnen“. Plain card, no Buddy.
struct EveningRoutineSummaryCard: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]

    init() {}

    var body: some View {
        let now = app.now
        let clock = app.analysis.clock
        let settings = app.settings.value
        let routineDay = clock.nightDay(for: now)
        let times = EveningRoutineTimes(app: app, now: now)
        let steps = EveningRoutineSteps.habits(settings: settings, routines: routines)
        let doneSteps = steps.filter { habit in
            let day = HabitCatalog.wakeDay(for: habit, doneAt: now, clock: clock)
            return checks.contains { $0.habit == habit.id && $0.wakeDay == day }
        }.count
        let done = settings.enabledHabits.contains(HabitCatalog.windDown)
            ? checks.contains { $0.habit == HabitCatalog.windDown && $0.wakeDay == routineDay }
            : BuddyMemory.of(app).isEveningRoutineDone(wakeDay: routineDay)
        VStack(alignment: .leading, spacing: Spacing.item) {
            CaptionLabel(title: "Abendroutine", symbol: "moon.haze", color: Palette.accent)
            Text(done ? "Abendroutine erledigt" : "Heute Abend ab \(times.windDown)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail(times: times, steps: steps.count, done: doneSteps))
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if done {
                openButton
                    .serenaSecondaryAction()
            } else {
                openButton
                    .serenaPrimaryAction()
            }
        }
        .serenaCard()
    }

    private var openButton: some View {
        Button {
            app.openEveningRoutine()
        } label: {
            Text("Abendroutine öffnen")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .accessibilityHint("Zeiten, Schritte, eine ruhige Anleitung und Klänge für deinen Abend.")
    }

    /// "Licht aus 22:30 · 1 von 3 Schritten erledigt".
    private func detail(times: EveningRoutineTimes, steps: Int, done: Int) -> String {
        var parts = ["Licht aus \(times.lightsOut)"]
        if steps > 0 {
            parts.append(done > 0 ? "\(done) von \(steps) \(steps == 1 ? "Schritt" : "Schritten") erledigt"
                                  : "\(steps) \(steps == 1 ? "Schritt" : "Schritte")")
        }
        return parts.joined(separator: " · ")
    }
}
