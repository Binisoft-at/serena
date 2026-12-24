import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// „Abendroutine“ (sheet): tonight's times, the evening's checklist (the evening habits that are on and your own
/// evening routines; each step of a routine is ticked on its own), a calm guide and a sound to wind down with, and
/// „Abendroutine erledigt“, which ticks the habit „Abendroutine“ (when it is on) and closes quietly. Opened from
/// Heute, the Routine tab, the + sheet, ⇧⌘R and the wind-down reminder (`AppModel.openEveningRoutine()`). No Buddy
/// figure here: sheets stay plain. The Buddy's evening question, when there is one, is a plain card after the
/// steps (`BuddyQuestionSection`).
struct EveningRoutineView: View {
    @Environment(AppModel.self) private var app
    @State private var showPlayer = false

    init() {}

    var body: some View {
        // From 12:00 the list belongs to the coming night and stays through it, so it starts fresh each evening.
        let routineDay = app.analysis.clock.nightDay(for: app.now)
        NavigationStack {
            EveningRoutineList(routineDay: routineDay, showPlayer: $showPlayer)
                .id(routineDay)
        }
        .fullScreenCover(isPresented: $showPlayer) {
            LibraryPlayerView()
                .environment(app)
                .appearanceFromSettings()
        }
    }
}

/// The sheet's content for one evening. Its ticks come from a query of that wake day only.
private struct EveningRoutineList: View {
    let routineDay: String
    @Binding var showPlayer: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]
    @Query(filter: #Predicate<Guide> { $0.deletedAt == nil }) private var guides: [Guide]
    /// The sleep timer the Routine tab's sounds use.
    @AppStorage("serena.library.soundTimer") private var soundTimer = 30
    /// Counts ticks made before the night, for the one quiet haptic (never on an untick, never after lights-out).
    @State private var ticks = 0

    init(routineDay: String, showPlayer: Binding<Bool>) {
        self.routineDay = routineDay
        _showPlayer = showPlayer
        let day = routineDay
        _checks = Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil && $0.wakeDay == day })
    }

    var body: some View {
        let now = app.now
        let values = routines.map(\.value)
        let groups = EveningChecklist.groups(settings: app.settings.value, routines: values)
        let ticked = Set(checks.map(\.habit))
        let overall = EveningChecklist.progress(groups, ticked: ticked)
        List {
            timesSection(now: now)
            habitsSection(groups.first { $0.kind == .habits }, overall: overall, ticked: ticked, routines: values)
            ForEach(groups.filter { $0.kind == .routine }) { group in
                routineSection(group, ticked: ticked, routines: values)
            }
            // The Buddy's short question for the coming night, after the steps (a section only while there is
            // one or its "Danke"; never at night).
            BuddyQuestionSection(moment: .evening, now: now)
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
            footer(overall: overall)
        }
        .sensoryFeedback(.selection, trigger: ticks)
    }

    // MARK: Heute Abend

    private func timesSection(now: Date) -> some View {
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

    /// „Deine Schritte“ with the whole evening's progress („3 von 5“, „Alles erledigt“): the habits and the
    /// routines without steps, „Eigene Routine anlegen“, and with nothing for the evening yet a suggestion.
    private func habitsSection(_ group: ChecklistGroup?, overall: ChecklistProgress, ticked: Set<String>,
                               routines: [CustomRoutine]) -> some View {
        let items = group?.items ?? []
        return Section {
            if overall.isEmpty {
                Text("Noch keine Schritte für den Abend. Wenn du magst, leg eine eigene Routine an – zum Beispiel „Licht dimmen“ oder „Tee statt Handy“.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !routines.contains(where: { $0.timing == .evening }) {
                    suggestionRow
                }
            }
            ForEach(items) { item in
                ChecklistRow(title: item.title, symbol: item.symbol, isDone: ticked.contains(item.id)) {
                    toggle(item, routines: routines)
                }
            }
            Button {
                app.sheet = .routineEditor(nil)
            } label: {
                Label("Eigene Routine anlegen", systemImage: "plus")
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: Spacing.touch, alignment: .leading)
            }
        } header: {
            ChecklistHeader(title: "Deine Schritte", progress: overall, isOverall: true)
        } footer: {
            if !overall.isEmpty {
                Text("Jeden Abend beginnt die Liste neu.")
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .listRowBackground(Palette.surface)
    }

    /// One routine with its steps, each ticked on its own; the header shows „1 von 2“, „Erledigt“ when complete.
    private func routineSection(_ group: ChecklistGroup, ticked: Set<String>, routines: [CustomRoutine]) -> some View {
        Section {
            ForEach(group.items) { item in
                ChecklistRow(title: item.title, isDone: ticked.contains(item.id)) {
                    toggle(item, routines: routines)
                }
            }
        } header: {
            ChecklistHeader(title: group.title, symbol: group.symbol, progress: group.progress(ticked: ticked))
        }
        .listRowBackground(Palette.surface)
    }

    /// Nothing for the evening at all: one tap makes a normal own routine with four calm steps (only on a tap,
    /// so nothing is seeded and no device makes a copy by itself).
    private var suggestionRow: some View {
        Button {
            app.store.addRoutine(title: EveningRoutineSuggestion.title, symbol: EveningRoutineSuggestion.symbol,
                                 timing: .evening, steps: EveningRoutineSuggestion.steps)
            app.toasts.show("Routine angelegt", symbol: "checklist")
        } label: {
            EveningRoutineLinkLabel(title: "Vorschlag: „\(EveningRoutineSuggestion.title)“",
                                    subtitle: "Licht dimmen, Liste für morgen, Handy raus, lesen – du kannst alles ändern.",
                                    symbol: EveningRoutineSuggestion.symbol)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Legt die Routine „\(EveningRoutineSuggestion.title)“ mit vier Schritten an.")
    }

    /// A tap on a habit or a step: saved at once, the routine's own tick follows its steps. Ticking the last step
    /// changes only the words of the header – no toast, no animation, no success haptic.
    private func toggle(_ item: ChecklistItem, routines: [CustomRoutine]) {
        let now = app.now
        let change = app.store.toggleChecklist(item.id, wakeDay: routineDay, routines: routines, at: now)
        if change.add.contains(item.id), app.sleepPhase(at: now) != .night { ticks += 1 }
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

    private func footer(overall: ChecklistProgress) -> some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(Palette.divider)
            if overall.open > 0 {
                Text("Was noch offen ist, darf heute offen bleiben.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Spacing.page)
                    .padding(.top, Spacing.item)
            }
            Button {
                finish()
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
    /// for Heute and closes with a quiet toast. Open steps stay open, so the data stays honest.
    private func finish() {
        let settings = app.settings.value
        if settings.enabledHabits.contains(HabitCatalog.windDown),
           !app.store.ticked(wakeDay: routineDay).contains(HabitCatalog.windDown) {
            app.store.toggleChecklist(HabitCatalog.windDown, wakeDay: routineDay, at: app.now)
        }
        BuddyMemory.of(app).markEveningRoutineDone(wakeDay: routineDay)
        dismiss()
        app.toasts.show("Abendroutine erledigt", symbol: "moon.stars")
    }
}

/// The routine „Vorschlag“ offers when nothing is there for the evening: a normal own routine, changed freely.
private enum EveningRoutineSuggestion {
    static let title = "Ruhiger Abend"
    static let symbol = "moon.stars.fill"
    static let steps = [
        "Licht dimmen",
        "Die To-do-Liste für morgen schreiben",
        "Handy außerhalb des Schlafzimmers laden",
        "Auf Papier lesen",
    ]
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

/// The evening routine on top of the Routine tab: tonight's times, how many of the evening's steps are ticked
/// (each step of a routine counts) and „Abendroutine öffnen“. Plain card, no Buddy.
struct EveningRoutineSummaryCard: View {
    @Environment(AppModel.self) private var app

    init() {}

    var body: some View {
        let routineDay = app.analysis.clock.nightDay(for: app.now)
        EveningRoutineSummaryContent(routineDay: routineDay)
            .id(routineDay)
    }
}

/// The card for one evening. Its ticks come from a query of that wake day only.
private struct EveningRoutineSummaryContent: View {
    let routineDay: String

    @Environment(AppModel.self) private var app
    @Query private var checks: [HabitLog]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routines: [Routine]

    init(routineDay: String) {
        self.routineDay = routineDay
        let day = routineDay
        _checks = Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil && $0.wakeDay == day })
    }

    var body: some View {
        let settings = app.settings.value
        let times = EveningRoutineTimes(app: app, now: app.now)
        let ticked = Set(checks.map(\.habit))
        let groups = EveningChecklist.groups(settings: settings, routines: routines.map(\.value))
        let progress = EveningChecklist.progress(groups, ticked: ticked)
        let done = settings.enabledHabits.contains(HabitCatalog.windDown)
            ? ticked.contains(HabitCatalog.windDown)
            : BuddyMemory.of(app).isEveningRoutineDone(wakeDay: routineDay)
        VStack(alignment: .leading, spacing: Spacing.item) {
            CaptionLabel(title: "Abendroutine", symbol: "moon.haze", color: Palette.accent)
            Text(done ? "Abendroutine erledigt" : "Heute Abend ab \(times.windDown)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail(times: times, progress: progress))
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

    /// "Licht aus 22:30 · 5 Schritte", "… · 3 von 5 Schritten erledigt", "… · Alle 5 Schritte erledigt".
    private func detail(times: EveningRoutineTimes, progress: ChecklistProgress) -> String {
        var parts = ["Licht aus \(times.lightsOut)"]
        if !progress.isEmpty { parts.append(progress.text) }
        return parts.joined(separator: " · ")
    }
}
