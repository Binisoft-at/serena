import SwiftUI
import BinisoftKit
import SerenaCore

// MARK: - One morning

/// One coming morning, changed on purpose (a sheet, `AppSheet.alarmMorning`): the switch and the wheel change
/// only a draft (`MorningAlarmDraft`). „Fertig“ saves it and shows what the morning is now, with „Widerrufen“;
/// „Abbrechen“ drops it (with changes it asks first) and a swipe down is blocked while there are changes. Saving
/// touches only this morning's one-off change, on the settings as they are at „Fertig“.
struct AlarmsMorningEditor: View {
    let wakeDay: String
    @Environment(AppModel.self) private var app

    var body: some View {
        // The draft starts from the morning as the settings plan it when the sheet opens; later settings
        // changes don't reset it (`State` keeps its first value).
        AlarmsMorningForm(draft: MorningAlarmDraft(wakeDay: wakeDay, settings: app.settings.value, clock: .current))
    }
}

private struct AlarmsMorningForm: View {
    @Environment(AppModel.self) private var app
    @State private var draft: MorningAlarmDraft
    @State private var confirmsDiscard = false

    init(draft: MorningAlarmDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let settings = app.settings.value
        let relative = AlarmPlanner.relativeDay(draft.wakeDay, now: now, clock: clock)
        let date = SerenaFormat.dayTitle(draft.wakeDay, clock: clock)
        NavigationStack {
            Form {
                Section {
                    Toggle("Wecker", isOn: $draft.alarmOn)
                    if draft.alarmOn {
                        DatePicker("Weckzeit", selection: wakeBinding, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                    }
                } header: {
                    if date != relative {
                        Text(date)
                            .foregroundStyle(Palette.textSecondary)
                    }
                } footer: {
                    Text(draft.summary(settings: settings, clock: clock))
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                }
                .settingsRows()
                Section {
                    Button("Wie im Wochenplan") {
                        draft.useRegular(settings: app.settings.value, clock: clock)
                    }
                    .disabled(draft.isRegular(settings: settings, clock: clock))
                } footer: {
                    Text(draft.regularText(settings: settings, clock: clock))
                        .foregroundStyle(Palette.textSecondary)
                }
                .settingsRows()
            }
            .settingsForm()
            .environment(\.locale, Locale(identifier: "de_AT"))
            .navigationTitle(relative)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        if draft.hasChanges {
                            confirmsDiscard = true
                        } else {
                            app.sheet = nil
                        }
                    }
                    .confirmationDialog("Änderungen verwerfen?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                        Button("Verwerfen", role: .destructive) {
                            app.sheet = nil
                        }
                        Button("Weiter bearbeiten", role: .cancel) {}
                    } message: {
                        Text("Der Wecker für diesen Morgen bleibt, wie er war.")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: save)
                        .fontWeight(.semibold)
                }
            }
            .sensoryFeedback(.selection, trigger: draft.wake)
        }
        // Changes never go with a swipe down: „Abbrechen“ asks first.
        .interactiveDismissDisabled(draft.hasChanges)
        .sheetFrame()
    }

    /// The wheel works on the draft only.
    private var wakeBinding: Binding<Date> {
        Binding(
            get: { AlarmsTime.date(minutes: draft.wake) },
            set: { date in draft.wake = AlarmsTime.minutes(of: date) }
        )
    }

    /// „Fertig“: an unchanged draft closes without writing; otherwise this morning is saved (with the toast),
    /// then the sheet closes.
    private func save() {
        let draft = self.draft
        let clock = DayClock.current
        if draft.hasChanges {
            app.changeAlarmMorning(draft.wakeDay) { draft.apply(to: $0, now: Date(), clock: clock) }
        }
        app.sheet = nil
    }
}

// MARK: - One weekday of the schedule

/// The regular schedule of one wake-up weekday: wake time, alarm and lights out the evening before, and copying
/// them to other days (moved here from Settings). It sits in the Wecker tab only, pushed from „Wochenplan“.
struct AlarmsWeekdayView: View {
    let weekday: Int
    @Environment(AppModel.self) private var app
    /// Which „Für alle … übernehmen“ button was used last ("workdays", "free", "all"), until the next change.
    @State private var copied: String?

    private var day: ScheduleDay { app.settings.value.scheduleDay(weekday: weekday) }

    var body: some View {
        let day = self.day
        let planned = NightPlan(wakeDay: "", wake: day.wake, bedtime: day.bedtime, alarmOn: day.alarmOn, smartWindow: 0)
            .plannedMinutesInBed
        Form {
            Section {
                DatePicker("Aufwachzeit", selection: timeBinding(\.wake), displayedComponents: .hourAndMinute)
                Toggle("Wecker", isOn: alarmBinding)
            } footer: {
                Text(day.alarmOn ? "Der Wecker klingelt jeden \(day.name)." : "Am \(day.name) klingelt kein Wecker. Die Aufwachzeit gilt trotzdem als Plan.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
            Section {
                DatePicker("Licht aus", selection: timeBinding(\.bedtime), displayedComponents: .hourAndMinute)
            } footer: {
                Text("Am Abend davor. Geplant sind \(SerenaFormat.duration(Double(planned))) im Bett.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
            Section {
                let workdays = app.settings.value.workdays
                if workdays.contains(weekday) {
                    Button(copied == "workdays" ? "Für alle Arbeitstage übernommen" : "Für alle Arbeitstage übernehmen") {
                        copy(to: workdays, marker: "workdays")
                    }
                } else {
                    Button(copied == "free" ? "Für alle freien Tage übernommen" : "Für alle freien Tage übernehmen") {
                        copy(to: (1...7).filter { !workdays.contains($0) }, marker: "free")
                    }
                }
                Button(copied == "all" ? "Für alle Tage übernommen" : "Für alle Tage übernehmen") {
                    copy(to: Array(1...7), marker: "all")
                }
            } footer: {
                Text("Übernimmt Aufwachzeit, Licht aus und Wecker dieses Tages.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
        }
        .settingsForm()
        .environment(\.locale, Locale(identifier: "de_AT"))
        .navigationTitle(day.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func timeBinding(_ keyPath: WritableKeyPath<ScheduleDay, Int>) -> Binding<Date> {
        Binding(
            get: { AlarmsTime.date(minutes: day[keyPath: keyPath]) },
            set: { date in
                let minutes = AlarmsTime.minutes(of: date)
                change { $0[keyPath: keyPath] = minutes }
            }
        )
    }

    private var alarmBinding: Binding<Bool> {
        Binding(
            get: { day.alarmOn },
            set: { isOn in change { $0.alarmOn = isOn } }
        )
    }

    private func change(_ edit: (inout ScheduleDay) -> Void) {
        var edited = day
        edit(&edited)
        guard edited != day else { return }
        let updated = edited
        app.settings.update { settings in
            Self.put(updated, into: &settings)
        }
        copied = nil
    }

    /// Copies this day's wake time, lights out and alarm to `weekdays` (this day itself stays as it is).
    private func copy(to weekdays: [Int], marker: String) {
        let source = day
        app.settings.update { settings in
            for target in weekdays where target != source.weekday {
                var other = settings.scheduleDay(weekday: target)
                other.wake = source.wake
                other.bedtime = source.bedtime
                other.alarmOn = source.alarmOn
                Self.put(other, into: &settings)
            }
        }
        copied = marker
    }

    /// Puts `day` into the schedule (adds it when missing, sorted by weekday).
    private static func put(_ day: ScheduleDay, into settings: inout SerenaSettings) {
        if let index = settings.schedule.firstIndex(where: { $0.weekday == day.weekday }) {
            settings.schedule[index] = day
        } else {
            settings.schedule.append(day)
            settings.schedule.sort { $0.weekday < $1.weekday }
        }
    }
}

// MARK: - Helpers

extension SettingsStore {
    /// A binding to one field of the settings that saves and syncs (alarm screen).
    func alarmsBinding<Value>(_ keyPath: WritableKeyPath<SerenaSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.value[keyPath: keyPath] },
            set: { newValue in self.update { $0[keyPath: keyPath] = newValue } }
        )
    }

    /// Applies one of `AlarmPlanner`'s one-off changes (they return new settings).
    func alarmsApply(_ change: (SerenaSettings) -> SerenaSettings) {
        update { settings in
            settings = change(settings)
        }
    }
}

extension AppModel {
    /// One morning changed in the Wecker tab („Fertig“ in the morning editor, a swipe in the week list, the skip
    /// button): saved at once, then a toast with what the morning is now („Samstag: kein Wecker“) and
    /// „Widerrufen“, which puts back only this morning's one-off change (`MorningAlarmDraft.restore`), on the
    /// settings as they are then. No toast when the morning stayed as it was.
    /// - Returns: the toast's id (`ToastCenter.current`), so the skip button can stay on this morning while its
    ///   toast shows; nil without a toast.
    @discardableResult
    func changeAlarmMorning(_ wakeDay: String, _ change: (SerenaSettings) -> SerenaSettings) -> UUID? {
        let clock = DayClock.current
        let store = settings
        let previous = store.value
        store.alarmsApply(change)
        let current = store.value
        guard previous.overrides.filter({ $0.wakeDay == wakeDay }) != current.overrides.filter({ $0.wakeDay == wakeDay })
        else { return nil }
        let text = MorningAlarmDraft.confirmation(wakeDay: wakeDay, settings: current, now: Date(), clock: clock)
        toasts.show(text, symbol: "alarm") {
            store.alarmsApply { MorningAlarmDraft.restore(wakeDay, from: previous, in: $0, now: Date(), clock: clock) }
        }
        return toasts.current?.id
    }
}

/// Clock times as minutes after midnight for the time pickers.
enum AlarmsTime {
    static func date(minutes: Int) -> Date {
        let value = ((minutes % 1440) + 1440) % 1440
        return Calendar.current.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// The alarm sounds (`SerenaSettings.alarmSound` holds the id).
struct AlarmsSound: Identifiable, Hashable {
    let id: String
    let title: String

    static let all: [AlarmsSound] = [
        AlarmsSound(id: "dawn", title: "Morgendämmerung"),
        AlarmsSound(id: "birds", title: "Vogelstimmen"),
        AlarmsSound(id: "chimes", title: "Glockenspiel"),
        AlarmsSound(id: "waves", title: "Meereswellen"),
        AlarmsSound(id: "bowl", title: "Klangschale"),
    ]

    /// The list, plus the stored sound when it isn't one of them (set by a newer version).
    static func choices(current: String) -> [AlarmsSound] {
        guard !current.isEmpty, !all.contains(where: { $0.id == current }) else { return all }
        return all + [AlarmsSound(id: current, title: "Eigener Ton")]
    }
}

/// German texts of the alarm screen.
enum AlarmsText {
    /// "Morgen auslassen", "Samstag auslassen", "Diesen Morgen auslassen".
    static func skipTitle(_ wakeDay: String, now: Date, clock: DayClock) -> String {
        "\(dayName(wakeDay, now: now, clock: clock)) auslassen"
    }

    /// The skip button right after a skip, while its toast shows: "Morgen wieder wecken", "Samstag wieder wecken",
    /// "Diesen Morgen wieder wecken".
    static func bringBackTitle(_ wakeDay: String, now: Date, clock: DayClock) -> String {
        "\(dayName(wakeDay, now: now, clock: clock)) wieder wecken"
    }

    /// "Morgen", "Samstag" (`AlarmPlanner.relativeDay`) within the coming week, else "Diesen Morgen".
    private static func dayName(_ wakeDay: String, now: Date, clock: DayClock) -> String {
        let offset = clock.daysBetween(clock.day(now), wakeDay)
        guard (0...6).contains(offset) else { return "Diesen Morgen" }
        return AlarmPlanner.relativeDay(wakeDay, now: now, clock: clock)
    }

    /// "Auf diesem iPhone ist der nächste Wecker für Morgen, 06:50 gestellt (3 insgesamt)."
    static func phoneStatus(_ ring: AlarmRing, count: Int, clock: DayClock) -> String {
        let now = Date()
        let day = AlarmService.wakeDay(ofRing: ring.id).map { AlarmPlanner.relativeDay($0, now: now, clock: clock) }
        let time = SerenaFormat.clock(ring.at, clock: clock)
        let kind = ring.role == .main ? "Wecker" : "Reserve-Wecker"
        var text = "Auf diesem iPhone ist der nächste \(kind) gestellt: " + (day.map { "\($0), " } ?? "") + time
        if count > 1 { text += " (\(count) insgesamt)" }
        return text + "."
    }

    /// How the devices work together, for the "Wo er klingelt" footer.
    static func devicesExplanation(_ settings: SerenaSettings) -> String {
        switch settings.alarmDevices {
        case .watchWithPhoneBackup:
            return "Die Apple Watch weckt dich zuerst sanft am Handgelenk. Stoppst du sie, bleibt das iPhone still. "
                + "Sonst klingelt das iPhone \(max(1, settings.phoneBackupDelayMinutes)) min nach der Weckzeit als Reserve – "
                + "auch im Stumm- und Fokusmodus."
        case .watch:
            return "Nur die Apple Watch weckt dich, mit einem Tippen am Handgelenk, das langsam stärker wird. Das iPhone bleibt still."
        case .phone:
            return "Nur das iPhone klingelt – zur Weckzeit, auch im Stumm- und Fokusmodus."
        case .both:
            return "Watch und iPhone klingeln beide. Die Watch darf dich im Weckfenster früher wecken, das iPhone klingelt "
                + "zur Weckzeit. Stoppst du die Watch, bleibt das iPhone still."
        }
    }

    static func smartExplanation(_ settings: SerenaSettings) -> String {
        guard settings.smartWake else {
            return "Der Wecker klingelt genau zur Weckzeit."
        }
        // What the watch notices (movement, a rising pulse) – never a sleep stage it can't measure.
        var text = "Im Weckfenster vor deiner Weckzeit weckt dich Serena, sobald deine Uhr Bewegung oder einen "
            + "steigenden Puls bemerkt – spätestens zur Weckzeit. Hast du weniger als "
            + "\(SerenaFormat.duration(Double(settings.smartMinimumSleepMinutes))) geschlafen, weckt sie erst zur Weckzeit."
        if settings.alarmDevices.usesWatch, settings.smartWindowMinutes > AlarmPlanner.maxWatchWindowMinutes {
            text += " Auf der Apple Watch ist das Fenster höchstens \(AlarmPlanner.maxWatchWindowMinutes) min lang."
        }
        if settings.alarmDevices == .phone {
            text += " Smartes Wecken braucht die Apple Watch – das iPhone klingelt zur Weckzeit."
        }
        return text
    }

    /// 0 → "Aus", 45 → "45 s", 90 → "1 min 30 s".
    static func seconds(_ seconds: Int) -> String {
        guard seconds > 0 else { return "Aus" }
        if seconds < 60 { return "\(seconds) s" }
        let rest = seconds % 60
        return rest == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(rest) s"
    }
}
