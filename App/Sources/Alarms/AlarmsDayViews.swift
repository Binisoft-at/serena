import SwiftUI
import SerenaCore

// MARK: - One morning

/// One coming morning: alarm on/off, the time on a wheel, skip it or go back to the regular schedule.
struct AlarmsDayView: View {
    let wakeDay: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let settings = app.settings.value
        let day = AlarmPlanner.day(wakeDay, settings: settings, clock: clock)
        let regular = settings.scheduleDay(weekday: clock.weekday(wakeDay))
        let relative = AlarmPlanner.relativeDay(wakeDay, now: now, clock: clock)
        Form {
            Section {
                Toggle("Wecker", isOn: alarmBinding(day))
                if day.plan.alarmOn {
                    DatePicker("Weckzeit", selection: wakeBinding(day), displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
            } header: {
                Text(relative)
                    .foregroundStyle(Palette.textSecondary)
            } footer: {
                Text(AlarmPlanner.text(day, now: now, clock: clock))
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
            Section {
                if day.plan.alarmOn {
                    Button(AlarmsText.skipTitle(wakeDay, now: now, clock: clock), role: .destructive) {
                        app.settings.alarmsApply { AlarmPlanner.skip(wakeDay, in: $0, now: Date(), clock: clock) }
                    }
                }
                if day.isOverride {
                    Button("Wieder normal") {
                        app.settings.alarmsApply { AlarmPlanner.clearOverride(wakeDay, in: $0, now: Date(), clock: clock) }
                    }
                }
            } footer: {
                Text(regular.alarmOn
                     ? "Normal: \(regular.name) um \(SerenaFormat.clock(regular.wake)). Änderungen hier gelten nur für diesen Morgen."
                     : "Normal: am \(regular.name) kein Wecker. Änderungen hier gelten nur für diesen Morgen.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
        }
        .settingsForm()
        .navigationTitle(relative)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: day.plan.wake)
    }

    private func alarmBinding(_ day: AlarmDay) -> Binding<Bool> {
        let clock = DayClock.current
        return Binding(
            get: { day.plan.alarmOn },
            set: { isOn in
                app.settings.alarmsApply { settings in
                    isOn ? AlarmPlanner.setWake(day.plan.wake, for: wakeDay, in: settings, now: Date(), clock: clock)
                         : AlarmPlanner.skip(wakeDay, in: settings, now: Date(), clock: clock)
                }
            }
        )
    }

    private func wakeBinding(_ day: AlarmDay) -> Binding<Date> {
        let clock = DayClock.current
        return Binding(
            get: { AlarmsTime.date(minutes: day.plan.wake) },
            set: { date in
                let minutes = AlarmsTime.minutes(of: date)
                guard minutes != day.plan.wake else { return }
                app.settings.alarmsApply { AlarmPlanner.setWake(minutes, for: wakeDay, in: $0, now: Date(), clock: clock) }
            }
        )
    }
}

// MARK: - One weekday of the schedule

/// The regular schedule of one wake-up weekday: wake time, alarm and lights out the evening before.
struct AlarmsWeekdayView: View {
    let weekday: Int
    @Environment(AppModel.self) private var app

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
        }
        .settingsForm()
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
            if let index = settings.schedule.firstIndex(where: { $0.weekday == updated.weekday }) {
                settings.schedule[index] = updated
            } else {
                settings.schedule.append(updated)
                settings.schedule.sort { $0.weekday < $1.weekday }
            }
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
        let offset = clock.daysBetween(clock.day(now), wakeDay)
        guard (0...6).contains(offset) else { return "Diesen Morgen auslassen" }
        return "\(AlarmPlanner.relativeDay(wakeDay, now: now, clock: clock)) auslassen"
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
