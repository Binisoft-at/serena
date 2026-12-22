import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// A program as the Library shows it: built in (SerenaCore) or imported (a `Program` record), one per key – a
/// record with a built-in key carries that program's state (start day, ticks) and may replace its content.
struct LibraryProgramItem: Identifiable {
    var program: SleepProgram
    var record: Program?
    var isBuiltIn: Bool

    var id: String { program.key }
    var done: Set<String> { record?.doneTasks ?? [] }

    func status(on day: String) -> ProgramStatus { program.status(on: day, clock: .current) }

    func isRunning(on day: String) -> Bool {
        if case .running = status(on: day) { return true }
        return false
    }
}

enum LibraryPrograms {
    static var today: String { DayClock.current.day(Date()) }

    /// Built-in programs first (in Core's order), then the imported ones.
    static func items(_ records: [Program]) -> [LibraryProgramItem] {
        var byKey: [String: Program] = [:]
        for record in records where !record.key.isEmpty {
            if let existing = byKey[record.key], existing.modifiedAt >= record.modifiedAt { continue }
            byKey[record.key] = record
        }
        var result: [LibraryProgramItem] = []
        for builtIn in BuiltInPrograms.all {
            result.append(item(builtIn: builtIn, record: byKey.removeValue(forKey: builtIn.key)))
        }
        let imported = byKey.values.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        for record in imported {
            result.append(item(builtIn: nil, record: record))
        }
        return result
    }

    /// The record's content wins over the built-in one; its start day always wins, and its title and summary
    /// when they are set (as the import reads it).
    static func item(builtIn: SleepProgram?, record: Program?) -> LibraryProgramItem {
        guard let record else {
            var program = builtIn ?? SleepProgram(key: "", title: "")
            program.startDay = nil
            return LibraryProgramItem(program: program, record: nil, isBuiltIn: builtIn != nil)
        }
        let fallback = SleepProgram(key: record.key, title: record.title, summary: record.summary,
                                    category: ProgramCategory.parse(record.category) ?? .custom)
        var program = decode(record) ?? builtIn ?? fallback
        program.key = record.key
        if !record.title.isEmpty { program.title = record.title }
        if !record.summary.isEmpty { program.summary = record.summary }
        program.startDay = record.startDay.isEmpty ? nil : record.startDay
        return LibraryProgramItem(program: program, record: record, isBuiltIn: builtIn != nil)
    }

    static func decode(_ record: Program) -> SleepProgram? {
        guard let data = record.contentData else { return nil }
        return try? JSONDecoder().decode(SleepProgram.self, from: data)
    }

    /// The program running today (the one started last).
    static func active(_ items: [LibraryProgramItem], on day: String = LibraryPrograms.today) -> LibraryProgramItem? {
        items.filter { $0.isRunning(on: day) }.max { ($0.program.startDay ?? "") < ($1.program.startDay ?? "") }
    }

    /// "14 Tage", "Startet morgen", "Tag 4 von 14", "Abgeschlossen".
    static func statusText(_ item: LibraryProgramItem, on day: String = LibraryPrograms.today) -> String {
        let length = item.program.length
        switch item.status(on: day) {
        case .notStarted:
            return SerenaFormat.plural(length, "Tag", "Tage")
        case .upcoming(let days):
            return days == 1 ? "Startet morgen" : "Startet in \(days) Tagen"
        case .running(let number):
            return "Tag \(number) von \(length)"
        case .finished:
            return "Abgeschlossen"
        }
    }

    /// A text colour for the status badge (readable on the subtle surface in light and dark).
    static func statusTint(_ item: LibraryProgramItem, on day: String = LibraryPrograms.today) -> Color {
        switch item.status(on: day) {
        case .notStarted, .upcoming: Palette.textSecondary
        case .running: Palette.accent
        case .finished: Palette.successText
        }
    }

    /// The calendar day of a program day ("2026-12-24"), when started.
    static func date(of number: Int, in program: SleepProgram) -> String? {
        guard let start = program.startDay else { return nil }
        return DayClock.current.day(start, adding: number - 1)
    }
}

extension AppModel {
    /// Demo launches and the tour never reach the network (ElevenLabs voices).
    var libraryAllowsNetwork: Bool { !(isSandbox || launch.isDemo) }
}

// MARK: - Store

extension SerenaStore {
    /// Starts a program on `day` (also a restart): its earlier ticks are cleared and any other running program
    /// stops – one program shapes the nights at a time.
    @discardableResult
    func libraryStartProgram(_ program: SleepProgram, on day: String, now: Date = Date()) -> Program {
        let all = programs()
        let record: Program
        if let existing = all.filter({ $0.key == program.key }).max(by: { $0.modifiedAt < $1.modifiedAt }) {
            record = existing
        } else {
            record = Program(key: program.key, title: program.title)
            record.sortOrder = ListOrder.after(all.map(\.sortOrder))
            context.insert(record)
        }
        for other in all where other.key != program.key && other.isActive {
            let running = LibraryPrograms.item(builtIn: BuiltInPrograms.program(other.key), record: other)
            if case .finished = running.status(on: day) {
                other.isActive = false
            } else {
                other.isActive = false
                other.startDay = ""
            }
            other.modifiedAt = now
        }
        record.title = program.title
        record.summary = program.summary
        record.category = program.category.rawValue
        record.startDay = day
        record.isActive = true
        record.contentData = try? JSONEncoder().encode(program.started(on: day))
        record.doneTasks = record.doneTasks.filter { !program.ownsTask($0) }
        record.modifiedAt = now
        save("Started program \(program.key)")
        return record
    }

    /// Stops a program (its ticks stay until it is started again).
    func libraryStopProgram(_ record: Program) {
        record.isActive = false
        record.startDay = ""
        record.modifiedAt = Date()
        save("Stopped program \(record.key)")
    }

    func libraryToggleTask(_ id: String, in record: Program) {
        var done = record.doneTasks
        if done.contains(id) {
            done.remove(id)
        } else {
            done.insert(id)
        }
        record.doneTasks = done
        touch(record)
    }
}

// MARK: - Views

/// A checklist item of a program day.
struct LibraryTaskRow: View {
    let title: String
    let isDone: Bool
    var isEnabled = true
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isDone ? Palette.successText : Palette.textSecondary)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(isDone ? Palette.textSecondary : Palette.textPrimary)
                    .strikethrough(isDone, color: Palette.textSecondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityValue(isDone ? "Erledigt" : "Offen")
        .accessibilityHint(isEnabled ? "Doppeltippen zum Abhaken" : "Starte das Programm, um abzuhaken")
        .sensoryFeedback(.impact(weight: .light), trigger: isDone)
    }
}

/// The running program at the top of the Routine tab's programs: today's day, its tasks and the progress.
struct LibraryActiveProgramCard: View {
    let item: LibraryProgramItem
    let onPlayGuide: (SleepGuide) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(filter: #Predicate<Guide> { $0.deletedAt == nil }, sort: \Guide.sortOrder) private var guideRecords: [Guide]

    var body: some View {
        let today = LibraryPrograms.today
        let number = item.program.dayNumber(on: today, clock: .current) ?? 1
        let content = item.program.programDay(number)
        VStack(alignment: .leading, spacing: Spacing.item) {
            NavigationLink(value: LibraryRoute.program(item.id)) {
                HStack(spacing: Spacing.item) {
                    LibrarySymbolTile(symbol: item.program.displaySymbol, tint: Palette.accent, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.program.title)
                            .font(.headline)
                            .foregroundStyle(Palette.textPrimary)
                            .multilineTextAlignment(.leading)
                        Text(LibraryPrograms.statusText(item, on: today))
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: Spacing.tight)
                    ZStack {
                        ScoreRing(progress: item.program.dayProgress(on: today, clock: .current), color: Palette.accent,
                                  lineWidth: 6)
                        Text("\(number)")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    }
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .accessibilityHidden(true)
                    LibraryChevron()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let content {
                VStack(alignment: .leading, spacing: 4) {
                    if !content.title.isEmpty {
                        Text(content.title)
                            .font(.subheadline.weight(.semibold))
                    }
                    if !content.instructions.isEmpty {
                        Text(content.instructions)
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                    }
                }
                ForEach(item.program.tasks(day: number)) { task in
                    LibraryTaskRow(title: task.title, isDone: item.done.contains(task.id)) {
                        if let record = item.record { app.store.libraryToggleTask(task.id, in: record) }
                    }
                }
                LibraryDaySchedule(day: content)
                if let key = content.guide, let guide = LibraryGuides.guide(key, records: guideRecords) {
                    Button {
                        onPlayGuide(guide)
                    } label: {
                        Label("„\(guide.title)“ anhören", systemImage: "play.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .tint(Palette.accent)
                }
            }
        }
        .serenaCard()
    }
}

/// Tonight's targets of a program day ("Licht aus 23:00", "Aufwachen 06:30").
struct LibraryDaySchedule: View {
    let day: ProgramDay

    var body: some View {
        if day.changesSchedule {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { labels }
                VStack(alignment: .leading, spacing: 4) { labels }
            }
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Palette.textSecondary)
        }
    }

    @ViewBuilder
    private var labels: some View {
        if let bedtime = day.bedtime {
            Label("Licht aus \(SerenaFormat.clock(bedtime))", systemImage: "moon.fill")
        }
        if let wake = day.wake {
            Label("Aufwachen \(SerenaFormat.clock(wake))", systemImage: "alarm.fill")
        }
        if day.bedtime == nil, day.wake == nil, let shift = day.shiftMinutes, shift != 0 {
            Label("Zeiten \(SerenaFormat.signedDuration(Double(shift)))", systemImage: "clock.arrow.circlepath")
        }
    }
}

/// A program in the list.
struct LibraryProgramRow: View {
    let item: LibraryProgramItem

    var body: some View {
        NavigationLink(value: LibraryRoute.program(item.id)) {
            LibraryRow(symbol: item.program.displaySymbol, tint: Palette.accent, title: item.program.title,
                       subtitle: item.program.summary) {
                VStack(alignment: .trailing, spacing: 6) {
                    LibraryBadge(text: LibraryPrograms.statusText(item), tint: LibraryPrograms.statusTint(item))
                    LibraryChevron()
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// A program with all its days: start, stop or restart it and tick off the tasks.
struct LibraryProgramDetailView: View {
    let key: String

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Program> { $0.deletedAt == nil }, sort: \Program.sortOrder) private var records: [Program]
    @Query(filter: #Predicate<Guide> { $0.deletedAt == nil }, sort: \Guide.sortOrder) private var guideRecords: [Guide]
    @State private var confirmStart = false
    @State private var confirmStop = false
    @State private var confirmRestart = false
    @State private var confirmDelete = false
    @State private var showPlayer = false
    @State private var feedback = 0

    private var items: [LibraryProgramItem] { LibraryPrograms.items(records) }
    private var item: LibraryProgramItem? { items.first { $0.id == key } }
    private var today: String { LibraryPrograms.today }

    var body: some View {
        Group {
            if let item {
                content(item)
            } else {
                ContentUnavailableView("Programm nicht gefunden", systemImage: "calendar.badge.exclamationmark",
                                       description: Text("Es wurde vielleicht gelöscht."))
            }
        }
        .serenaScreen()
        .navigationTitle(item?.program.title ?? "Programm")
        .inlineNavigationTitle()
        .toolbar {
            if item?.record != nil, item?.isBuiltIn == false {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Programm löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Mehr")
                }
            }
        }
        .confirmationDialog("Programm löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let record = item?.record {
                    app.store.trash(record)
                    dismiss()
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das Programm und dein Fortschritt darin werden gelöscht.")
        }
        .sensoryFeedback(.success, trigger: feedback)
        .fullScreenCover(isPresented: $showPlayer) {
            LibraryPlayerView()
                .environment(app)
                .appearanceFromSettings()
        }
    }

    private func content(_ item: LibraryProgramItem) -> some View {
        let program = item.program
        let current = program.dayNumber(on: today, clock: .current)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.item + 4) {
                    header(item)
                    actions(item)
                    SectionTitle("Tage", subtitle: "Ein kleiner Schritt pro Tag")
                    ForEach(program.days.filter { $0.day <= program.length }) { day in
                        dayCard(day, item: item, isToday: day.day == current)
                            .id(day.day)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.tight)
                .padding(.bottom, Spacing.section + Spacing.tight)
            }
            .onAppear {
                guard let current else { return }
                let animated = !reduceMotion
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    if animated {
                        withAnimation(.easeInOut(duration: Motion.standard)) { proxy.scrollTo(current, anchor: .top) }
                    } else {
                        proxy.scrollTo(current, anchor: .top)
                    }
                }
            }
        }
    }

    private func header(_ item: LibraryProgramItem) -> some View {
        let program = item.program
        return VStack(alignment: .leading, spacing: Spacing.item) {
            HStack(spacing: 14) {
                LibrarySymbolTile(symbol: program.displaySymbol, tint: Palette.accent, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(program.title)
                        .font(.title3.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(program.category.title) · \(SerenaFormat.plural(program.length, "Tag", "Tage"))")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            if !program.summary.isEmpty {
                Text(program.summary)
                    .font(.body)
            }
            if !program.goal.isEmpty {
                Label(program.goal, systemImage: "target")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            if program.startDay != nil {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
                    : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        CaptionLabel(title: "Stand", symbol: "calendar")
                        Text(LibraryPrograms.statusText(item, on: today))
                            .font(.headline)
                            .monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        CaptionLabel(title: "Aufgaben erledigt", symbol: "checkmark.circle")
                        ValueText(value: "\(program.progressPercent(completed: item.done))", unit: "%", size: 20)
                    }
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer()
                        ScoreRing(progress: program.progress(completed: item.done), color: Palette.accent, lineWidth: 7)
                            .frame(width: 48, height: 48)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .serenaCard()
    }

    @ViewBuilder
    private func actions(_ item: LibraryProgramItem) -> some View {
        let others = items.filter { $0.id != item.id && $0.isRunning(on: today) }
        switch item.status(on: today) {
        case .notStarted, .finished:
            Button {
                if others.isEmpty { start(item) } else { confirmStart = true }
            } label: {
                Label("Programm heute starten", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .serenaPrimaryAction()
            .confirmationDialog("Programm wechseln?", isPresented: $confirmStart, titleVisibility: .visible) {
                Button("Starten") { start(item) }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("„\(others.first?.program.title ?? "")“ läuft gerade und wird dabei beendet.")
            }
        case .running, .upcoming:
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button {
                    confirmRestart = true
                } label: {
                    Label("Neu starten", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .serenaSecondaryAction()
                .confirmationDialog("Programm neu starten?", isPresented: $confirmRestart, titleVisibility: .visible) {
                    Button("Heute neu starten") { start(item) }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Es beginnt heute wieder mit Tag 1. Deine Häkchen werden zurückgesetzt.")
                }
                Button(role: .destructive) {
                    confirmStop = true
                } label: {
                    Label("Beenden", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .serenaSecondaryAction()
                .confirmationDialog("Programm beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                    Button("Beenden", role: .destructive) {
                        if let record = item.record {
                            app.store.libraryStopProgram(record)
                            app.toasts.show("Programm beendet", symbol: "stop.circle")
                        }
                    }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Deine Zeiten richten sich dann wieder nur nach deinem Wecker.")
                }
            }
        }
    }

    private func dayCard(_ day: ProgramDay, item: LibraryProgramItem, isToday: Bool) -> some View {
        let started = item.program.startDay != nil
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.tight) {
                Text("Tag \(day.day)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Palette.accent : Palette.textSecondary)
                if isToday {
                    LibraryBadge(text: "Heute")
                } else if let date = LibraryPrograms.date(of: day.day, in: item.program) {
                    Text(SerenaFormat.dayTitle(date, clock: .current))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                if started, item.program.isDayComplete(day.day, completed: item.done), !day.tasks.isEmpty {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(Palette.successText)
                        .accessibilityLabel("Tag erledigt")
                }
            }
            if !day.title.isEmpty {
                Text(day.title)
                    .font(.headline)
            }
            if !day.instructions.isEmpty {
                Text(day.instructions)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(item.program.tasks(day: day.day)) { task in
                LibraryTaskRow(title: task.title, isDone: item.done.contains(task.id), isEnabled: started) {
                    if let record = item.record { app.store.libraryToggleTask(task.id, in: record) }
                }
            }
            LibraryDaySchedule(day: day)
            if !day.habits.isEmpty {
                Label(habitText(day.habits), systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
            if let key = day.guide, let guide = LibraryGuides.guide(key, records: guideRecords) {
                Button {
                    app.player.play(guide: guide, allowNetwork: app.libraryAllowsNetwork)
                    showPlayer = true
                } label: {
                    Label("„\(guide.title)“ anhören", systemImage: "play.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                }
                .tint(Palette.accent)
            }
        }
        .serenaCard()
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.accent, lineWidth: 1.5)
            }
        }
    }

    private func habitText(_ ids: [String]) -> String {
        let routines = app.store.routines()
        let names = ids.compactMap { id -> String? in
            if let habit = HabitCatalog.builtIn(id) { return habit.title }
            return routines.first { $0.ref == id }?.title
        }
        return names.isEmpty ? "" : "Im Blick: " + names.joined(separator: ", ")
    }

    private func start(_ item: LibraryProgramItem) {
        app.store.libraryStartProgram(item.program, on: today)
        feedback += 1
        app.toasts.show("„\(item.program.title)“ gestartet", symbol: "calendar.badge.checkmark")
    }
}
