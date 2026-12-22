import SwiftUI
import BinisoftKit
import SerenaCore

/// A diary night by hand ("Nacht eintragen" / "Nacht bearbeiten"): in bed, asleep, woke, out of bed, time awake,
/// the morning rating, tags and a note. Times before noon (in bed, asleep) or before 18:00 (woke, out of bed)
/// belong to the wake day, later ones to the evening before. Existing nights load their values; a night that
/// only Apple Health has starts from Health's times, a new one from the plan.
struct NightEditorView: View {
    let wakeDay: String?

    @Environment(AppModel.self) private var app
    @State private var day = Date()
    @State private var inBed = 22 * 60 + 30
    @State private var hasAsleep = false
    @State private var asleep = 22 * 60 + 45
    @State private var woke = 6 * 60 + 45
    @State private var hasOutOfBed = false
    @State private var outOfBed = 7 * 60
    @State private var awake = 0
    @State private var quality: Int? = nil
    @State private var energy: Int? = nil
    @State private var tags: Set<String> = []
    @State private var customTags: [String] = []
    @State private var note = ""
    /// The diary night being edited (nil: a new one).
    @State private var base: NightLog? = nil
    @State private var loaded = false
    @State private var confirmsDelete = false

    private var clock: DayClock { app.analysis.clock }
    private var currentDay: String { wakeDay ?? clock.day(day) }

    var body: some View {
        let log = draft
        let problems = Self.problems(log, now: Date(), clock: clock)
        NavigationStack {
            Form {
                Section {
                    if wakeDay == nil {
                        DatePicker("Aufwachtag", selection: $day, in: ...Date(), displayedComponents: .date)
                    } else {
                        LabeledContent("Aufwachtag",
                                       value: SerenaFormat.relativeDay(currentDay, today: clock.day(Date()), clock: clock))
                    }
                } footer: {
                    Text("Die Nacht zählt für den Morgen, an dem du aufwachst.")
                }

                Section {
                    DatePicker("Ins Bett", selection: timeBinding($inBed), displayedComponents: .hourAndMinute)
                    Toggle("Einschlafzeit bekannt", isOn: $hasAsleep.animation())
                    if hasAsleep {
                        DatePicker("Eingeschlafen", selection: timeBinding($asleep), displayedComponents: .hourAndMinute)
                    }
                    DatePicker("Aufgewacht", selection: timeBinding($woke), displayedComponents: .hourAndMinute)
                    Toggle("Aufstehzeit eintragen", isOn: $hasOutOfBed.animation())
                    if hasOutOfBed {
                        DatePicker("Aufgestanden", selection: timeBinding($outOfBed), displayedComponents: .hourAndMinute)
                    }
                    Stepper(value: $awake, in: 0...300, step: 5) {
                        LabeledContent("Wach in der Nacht", value: awake == 0 ? "–" : SerenaFormat.duration(Double(awake)))
                    }
                } header: {
                    Text("Zeiten")
                } footer: {
                    if problems.isEmpty {
                        Text(summary(log))
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(problems, id: \.self) { problem in
                                Label(problem, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Palette.awake)
                            }
                        }
                    }
                }

                Section {
                    CheckInScalePicker(title: "Schlafqualität", options: CheckInScaleOption.quality, value: $quality)
                        .padding(.vertical, 6)
                    CheckInScalePicker(title: "Energie am Morgen", options: CheckInScaleOption.energy, value: $energy)
                        .padding(.vertical, 6)
                } header: {
                    Text("Bewertung")
                }

                Section {
                    CheckInTagPicker(selection: $tags, customTags: $customTags)
                        .padding(.vertical, 6)
                } header: {
                    Text("Tags")
                }

                Section {
                    TextField("Was dir zu dieser Nacht einfällt", text: $note, axis: .vertical)
                        .lineLimit(2...8)
                } header: {
                    Text("Notiz")
                }

                if base != nil {
                    Section {
                        Button("Nacht löschen", role: .destructive) {
                            confirmsDelete = true
                        }
                    } footer: {
                        Text("Löscht nur den Eintrag im Schlaftagebuch. Was Apple Health aufgezeichnet hat, bleibt.")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(SerenaBackground())
            .tint(Palette.moon)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(base == nil ? "Nacht eintragen" : "Nacht bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        app.sheet = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(!problems.isEmpty)
                }
            }
            .confirmationDialog("Diese Nacht löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Nacht löschen", role: .destructive, action: delete)
                Button("Abbrechen", role: .cancel) {}
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let wakeDay, let start = clock.startOfDay(wakeDay) { day = start }
                load(currentDay)
            }
            .onChange(of: day) { _, _ in
                guard loaded, wakeDay == nil else { return }
                load(currentDay)
            }
        }
        .environment(\.locale, Locale(identifier: "de_AT"))
    }

    // MARK: Values

    /// The night as it would be saved.
    private var draft: NightLog {
        let dayString = currentDay
        var log = base ?? NightLog(wakeDay: dayString, origin: .manual)
        log.wakeDay = dayString
        log.inBedAt = Self.date(inBed, on: dayString, evening: true, clock: clock)
        log.asleepAt = hasAsleep ? Self.date(asleep, on: dayString, evening: true, clock: clock) : nil
        log.wokeAt = Self.date(woke, on: dayString, evening: false, clock: clock)
        log.outOfBedAt = hasOutOfBed ? Self.date(outOfBed, on: dayString, evening: false, clock: clock) : nil
        log.awakeMinutes = awake > 0 ? Double(awake) : nil
        if !log.parts.isEmpty {
            // A night in several parts: the times here are its start and its end.
            if let start = log.sleepStart { log.parts[0].start = start }
            if let end = log.wokeAt { log.parts[log.parts.count - 1].end = end }
        }
        log.quality = quality
        log.energy = energy
        let known = NightTag.all.map(\.id).filter { tags.contains($0) }
        log.tags = known + customTags.filter { tags.contains($0) }
        log.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        log.modifiedAt = Date()
        return log
    }

    /// "Geschlafen 7 h 40 min · Zeit im Bett 8 h 15 min".
    private func summary(_ log: NightLog) -> String {
        var parts: [String] = []
        if let minutes = log.sleepMinutes {
            parts.append("Geschlafen \(SerenaFormat.duration(minutes))")
        }
        if let start = log.inBedAt, let end = log.outOfBedAt ?? log.wokeAt, end > start {
            parts.append("Zeit im Bett \(SerenaFormat.duration(end.timeIntervalSince(start) / 60))")
        }
        return parts.joined(separator: " · ")
    }

    /// Fills the form for a wake day: the diary night, else Apple Health's, else the plan.
    private func load(_ dayString: String) {
        let plan = app.settings.value.plan(wakeDay: dayString, clock: clock)
        if let record = app.store.night(wakeDay: dayString) {
            let log = record.log
            base = log
            inBed = minutes(log.inBedAt ?? log.parts.first?.start) ?? plan.bedtime
            hasAsleep = log.asleepAt != nil
            asleep = minutes(log.asleepAt) ?? Self.wrap(inBed + 15)
            woke = minutes(log.wokeAt ?? log.parts.last?.end) ?? plan.wake
            hasOutOfBed = log.outOfBedAt != nil
            outOfBed = minutes(log.outOfBedAt) ?? Self.wrap(woke + 15)
            awake = Int((log.awakeMinutes ?? 0).rounded())
            quality = log.qualityValue
            energy = (log.energy ?? 0) > 0 ? min(5, log.energy ?? 0) : nil
            tags = Set(log.tags)
            customTags = log.tags.filter { NightTag.named($0) == nil }
            note = log.note
            return
        }
        base = nil
        quality = nil
        energy = nil
        tags = []
        customTags = []
        note = ""
        awake = 0
        if let metrics = app.analysis.night(dayString)?.metrics {
            inBed = clock.minutesAfterMidnight(metrics.inBedStart)
            hasAsleep = true
            asleep = clock.minutesAfterMidnight(metrics.sleepOnset)
            woke = clock.minutesAfterMidnight(metrics.finalWake)
            hasOutOfBed = metrics.inBedEnd > metrics.finalWake
            outOfBed = clock.minutesAfterMidnight(metrics.inBedEnd)
        } else {
            inBed = plan.bedtime
            hasAsleep = false
            asleep = Self.wrap(plan.bedtime + 15)
            woke = plan.wake
            hasOutOfBed = false
            outOfBed = Self.wrap(plan.wake + 15)
        }
    }

    private func minutes(_ date: Date?) -> Int? {
        date.map { clock.minutesAfterMidnight($0) }
    }

    // MARK: Actions

    private func save() {
        let log = draft
        guard Self.problems(log, now: Date(), clock: clock).isEmpty else { return }
        app.store.save(log)
        app.sheet = nil
        app.toasts.show("Nacht gespeichert", symbol: "moon.fill")
    }

    private func delete() {
        let store = app.store
        let records = store.nights().filter { $0.wakeDay == currentDay }
        guard !records.isEmpty else { return }
        store.trash(records)
        app.sheet = nil
        app.toasts.show("Nacht gelöscht", symbol: "trash") {
            store.restore(records)
        }
    }

    // MARK: Rules

    /// What's wrong with the night's times, in German (empty when they fit). The same rules as a diary import.
    static func problems(_ log: NightLog, now: Date, clock: DayClock) -> [String] {
        var list: [String] = []
        if let inBed = log.inBedAt, let asleep = log.asleepAt, asleep < inBed {
            list.append("„Eingeschlafen“ liegt vor „Ins Bett“.")
        }
        if let start = log.sleepStart, let woke = log.wokeAt {
            if woke <= start {
                list.append("„Aufgewacht“ muss nach dem Einschlafen liegen.")
            } else if woke.timeIntervalSince(start) > 20 * 3600 {
                list.append("Die Nacht wäre länger als 20 Stunden – prüf die Zeiten.")
            } else if let awake = log.awakeMinutes, awake >= woke.timeIntervalSince(start) / 60 {
                list.append("Du warst länger wach, als die Nacht gedauert hat.")
            }
        }
        if let woke = log.wokeAt, let out = log.outOfBedAt, out < woke {
            list.append("„Aufgestanden“ liegt vor „Aufgewacht“.")
        }
        if let woke = log.wokeAt, woke > now {
            list.append("„Aufgewacht“ liegt in der Zukunft.")
        }
        if log.wokeAt != nil, log.derivedWakeDay(clock: clock) != log.wakeDay {
            list.append("Eine Nacht endet zwischen 18:00 am Vorabend und 12:00 am Aufwachtag.")
        }
        return list
    }

    /// A clock time of the night of `wakeDay`: from `threshold` on it's the evening before (in bed and asleep
    /// from 12:00, woke and out of bed from 18:00).
    static func date(_ minutes: Int, on wakeDay: String, evening: Bool, clock: DayClock) -> Date? {
        let threshold = evening ? 12 * 60 : 18 * 60
        return clock.date(day: wakeDay, minutes: minutes >= threshold ? minutes - 1440 : minutes)
    }

    static func wrap(_ minutes: Int) -> Int { ((minutes % 1440) + 1440) % 1440 }

    /// A time picker on minutes after midnight.
    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                let value = minutes.wrappedValue
                return Calendar.current.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}
