import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

// MARK: - Routine tab section

/// "Routinen": your own habits with steps. Active ones come up to tick off – evening ones in your evening
/// routine. With none yet, a calm empty state invites you to add one; it is the only place the Buddy
/// appears in this tab (and not at all with "Buddy-Hinweise: Leise").
struct LibraryRoutinesSection: View {
    @Environment(AppModel.self) private var app
    let routines: [Routine]
    @State private var pendingDelete: Routine? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Routinen", subtitle: "Eigene Gewohnheiten für den Abend und den Morgen")
            VStack(spacing: 0) {
                if routines.isEmpty {
                    LibraryRoutinesEmptyState(showsBuddy: app.settings.value.buddyPresence != .quiet)
                        .padding(.bottom, Spacing.tight)
                }
                ForEach(routines) { routine in
                    Button {
                        app.sheet = .routineEditor(routine.uuid)
                    } label: {
                        LibraryRow(symbol: routine.symbol, tint: routine.isActive ? Palette.accent : Palette.textSecondary,
                                   title: routine.title, subtitle: LibraryRoutines.subtitle(routine)) {
                            HStack(spacing: Spacing.tight) {
                                if !routine.isActive {
                                    LibraryBadge(text: "Pausiert", tint: Palette.textSecondary)
                                }
                                LibraryChevron()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Doppeltippen zum Bearbeiten")
                    .contextMenu {
                        Button("Bearbeiten", systemImage: "pencil") { app.sheet = .routineEditor(routine.uuid) }
                        Button(routine.isActive ? "Pausieren" : "Aktivieren",
                               systemImage: routine.isActive ? "pause.circle" : "play.circle") {
                            routine.isActive.toggle()
                            app.store.touch(routine)
                        }
                        Button("Löschen", systemImage: "trash", role: .destructive) { pendingDelete = routine }
                    }
                    if routine.uuid != routines.last?.uuid {
                        Divider().overlay(Palette.divider)
                    }
                }
                Divider().overlay(Palette.divider).padding(.top, routines.isEmpty ? 0 : 4)
                Button {
                    app.sheet = .routineEditor(nil)
                } label: {
                    Label(routines.isEmpty ? "Eigene Routine anlegen" : "Neue Routine", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
                        .padding(.top, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
            }
            .serenaCard(padding: Spacing.item + 4)
        }
        .librarySection()
        .confirmationDialog("Routine löschen?", isPresented: Binding(get: { pendingDelete != nil },
                                                                     set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let routine = pendingDelete {
                    app.store.trash(routine)
                    app.toasts.show("Routine gelöscht", symbol: "trash")
                }
                pendingDelete = nil
            }
            Button("Abbrechen", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Deine bisherigen Häkchen bleiben in deiner Statistik.")
        }
    }
}

/// No own routine yet: the Buddy (static, decorative, 64 pt) next to a calm line; the two stack at
/// accessibility text sizes. Without the Buddy the line stands alone – nothing else changes.
struct LibraryRoutinesEmptyState: View {
    let showsBuddy: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.item + 4))
        layout {
            if showsBuddy {
                BuddyAvatar(size: 64)
            }
            Text("Noch keine eigene Routine. Wenn du magst, leg eine an – zum Beispiel „Tagebuch schreiben“ oder „Tee statt Handy“.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.tight)
    }
}

enum LibraryRoutines {
    /// "Abends · 3 Schritte": the steps to tick (blank ones don't count).
    static func subtitle(_ routine: Routine) -> String {
        let timing = timingTitle(routine.timing)
        let steps = routine.value.checklist.count
        guard steps > 0 else { return timing }
        return "\(timing) · \(SerenaFormat.plural(steps, "Schritt", "Schritte"))"
    }

    static func timingTitle(_ timing: HabitTiming) -> String {
        switch timing {
        case .evening: "Abends"
        case .morning: "Morgens"
        }
    }

    /// A curated set of calm SF Symbols for routines, with what VoiceOver reads for each.
    static let symbolChoices: [(symbol: String, label: String)] = [
        ("sparkles", "Funkeln"), ("moon.stars.fill", "Mond und Sterne"), ("moon.zzz.fill", "Schlafender Mond"),
        ("bed.double.fill", "Bett"), ("book.closed.fill", "Buch"), ("pencil.and.scribble", "Schreiben"),
        ("cup.and.saucer.fill", "Tasse"), ("drop.fill", "Tropfen"), ("leaf.fill", "Blatt"), ("wind", "Wind"),
        ("figure.mind.and.body", "Achtsamkeit"), ("figure.yoga", "Yoga"), ("figure.walk", "Spaziergang"),
        ("figure.cooldown", "Dehnen"), ("shower.fill", "Dusche"), ("bathtub.fill", "Badewanne"),
        ("iphone.slash", "Handy weg"), ("lightbulb.slash.fill", "Licht aus"), ("thermometer.snowflake", "Kühl"),
        ("music.note", "Musik"), ("headphones", "Kopfhörer"), ("heart.fill", "Herz"), ("sun.max.fill", "Sonne"),
        ("sunrise.fill", "Sonnenaufgang"), ("alarm.fill", "Wecker"), ("pills.fill", "Tabletten"),
        ("fork.knife", "Essen"), ("dumbbell.fill", "Training"), ("brain.head.profile", "Kopf"),
        ("checklist", "Checkliste"),
    ]

    static var symbols: [String] { symbolChoices.map { $0.symbol } }

    /// The German name of a symbol for VoiceOver ("Symbol" for one outside the set).
    static func symbolLabel(_ symbol: String) -> String {
        symbolChoices.first { $0.symbol == symbol }?.label ?? "Symbol"
    }
}

// MARK: - Editor

/// A step being edited (a stable id for the list).
struct LibraryRoutineStep: Identifiable, Equatable {
    var id = UUID()
    var text: String
}

/// New routine or edit one: name, symbol, evening or morning, steps (add, reorder, delete) and active.
struct RoutineEditorView: View {
    let routineID: UUID?

    @Environment(AppModel.self) private var app
    @State private var title = ""
    @State private var symbol = "sparkles"
    @State private var timing: HabitTiming = .evening
    @State private var steps: [LibraryRoutineStep] = []
    @State private var isActive = true
    @State private var loaded = false
    @State private var editMode: EditMode = .inactive
    @State private var confirmDelete = false
    @FocusState private var focusedStep: UUID?
    @FocusState private var titleFocused: Bool

    private let symbolColumns = [GridItem(.adaptive(minimum: Spacing.touch), spacing: 10)]

    init(routineID: UUID?) {
        self.routineID = routineID
    }

    private var routine: Routine? {
        guard let routineID else { return nil }
        return app.store.routines().first { $0.uuid == routineID }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var activeFooter: String {
        guard isActive else { return "Pausiert – erscheint nicht zum Abhaken." }
        return timing == .evening
            ? "Erscheint abends in deiner Abendroutine zum Abhaken."
            : "Erscheint morgens zum Abhaken."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        LibrarySymbolTile(symbol: symbol, tint: Palette.accent, size: 40)
                        TextField("Name der Routine", text: $title)
                            .font(.body.weight(.medium))
                            .focused($titleFocused)
                            .submitLabel(.done)
                    }
                } footer: {
                    Text("Zum Beispiel „Tagebuch schreiben“, „Tee statt Handy“ oder „10 Minuten dehnen“.")
                }

                Section("Wann") {
                    Picker("Wann", selection: $timing) {
                        Text("Abends").tag(HabitTiming.evening)
                        Text("Morgens").tag(HabitTiming.morning)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section("Symbol") {
                    LazyVGrid(columns: symbolColumns, spacing: 10) {
                        ForEach(LibraryRoutines.symbols, id: \.self) { name in
                            Button {
                                symbol = name
                            } label: {
                                Image(systemName: name)
                                    .font(.title3)
                                    .frame(width: Spacing.touch, height: Spacing.touch)
                                    .background(symbol == name ? Palette.accent.opacity(0.16) : Color.clear,
                                                in: .rect(cornerRadius: Spacing.item, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Spacing.item, style: .continuous)
                                            .stroke(symbol == name ? Palette.accent : Color.clear, lineWidth: 1.5)
                                    }
                                    .foregroundStyle(symbol == name ? Palette.accent : Palette.textPrimary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(LibraryRoutines.symbolLabel(name))
                            .accessibilityAddTraits(symbol == name ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                    .sensoryFeedback(.selection, trigger: symbol)
                }

                Section {
                    ForEach($steps) { $step in
                        TextField("Schritt", text: $step.text, axis: .vertical)
                            .focused($focusedStep, equals: step.id)
                    }
                    .onMove { from, to in
                        steps.move(fromOffsets: from, toOffset: to)
                    }
                    .onDelete { offsets in
                        steps.remove(atOffsets: offsets)
                    }
                    Button {
                        let step = LibraryRoutineStep(text: "")
                        steps.append(step)
                        focusedStep = step.id
                    } label: {
                        Label("Schritt hinzufügen", systemImage: "plus.circle.fill")
                    }
                } header: {
                    HStack {
                        Text("Schritte")
                        Spacer()
                        if steps.count > 1 {
                            Button(editMode == .active ? "Fertig" : "Ordnen") {
                                withAnimation { editMode = editMode == .active ? .inactive : .active }
                            }
                            .font(.footnote.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                } footer: {
                    Text("Optional. Du hakst jeden Schritt einzeln ab.")
                }

                Section {
                    Toggle("Aktiv", isOn: $isActive)
                } footer: {
                    Text(activeFooter)
                }

                if routineID != nil, routine != nil {
                    Section {
                        Button("Routine löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .scrollContentBackground(.hidden)
            .background(Palette.background, ignoresSafeAreaEdges: .all)
            .navigationTitle(routineID == nil ? "Neue Routine" : "Routine bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { app.sheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: save)
                        .fontWeight(.semibold)
                        .disabled(trimmedTitle.isEmpty)
                }
            }
            .confirmationDialog("Routine löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive, action: delete)
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Deine bisherigen Häkchen bleiben in deiner Statistik.")
            }
            .onAppear(perform: load)
        }
        .tint(Palette.accent)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let routine else {
            titleFocused = true
            return
        }
        title = routine.title
        symbol = routine.symbol.isEmpty ? "sparkles" : routine.symbol
        timing = routine.timing
        steps = routine.steps.map { LibraryRoutineStep(text: $0) }
        isActive = routine.isActive
    }

    private func save() {
        let name = trimmedTitle
        guard !name.isEmpty else { return }
        let cleanSteps = steps.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if let routine {
            let timingBefore = routine.timing
            routine.title = name
            routine.symbol = symbol
            routine.timing = timing
            routine.steps = cleanSteps
            routine.isActive = isActive
            app.store.touch(routine)
            // Tonight's routine tick follows the new steps (done exactly when all are ticked), also on the night of
            // its old timing. Nothing in the demo or the tour (in-memory stores).
            app.store.reconcileEdited(routine, timingBefore: timingBefore)
        } else {
            let created = app.store.addRoutine(title: name, symbol: symbol, timing: timing, steps: cleanSteps)
            if !isActive {
                created.isActive = false
                app.store.touch(created)
            }
            app.toasts.show("Routine angelegt", symbol: "checklist")
        }
        app.sheet = nil
    }

    private func delete() {
        guard let routine else { return }
        app.store.trash(routine)
        app.toasts.show("Routine gelöscht", symbol: "trash")
        app.sheet = nil
    }
}
