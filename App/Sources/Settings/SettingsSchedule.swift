import SwiftUI
import SerenaCore

/// Settings → Zeitplan: one compact row per wake-up weekday; tapping a day edits it.
struct SettingsScheduleSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            ForEach(days) { day in
                NavigationLink {
                    SettingsScheduleDayView(weekday: day.weekday)
                } label: {
                    SettingsScheduleRow(day: day)
                }
            }
        } header: {
            Text("Zeitplan")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Jeder Tag gilt für den Morgen, an dem du aufwachst; „Licht aus“ ist am Abend davor. Einmalige Änderungen machst du im Tab „Wecker“.")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var days: [ScheduleDay] {
        (1...7).map { app.settings.value.scheduleDay(weekday: $0) }
    }
}

/// "Montag · Licht aus 22:30 · Aufwachen 06:45" with the alarm symbol.
private struct SettingsScheduleRow: View {
    let day: ScheduleDay

    var body: some View {
        HStack(spacing: Spacing.item) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.name)
                Text("Licht aus \(SerenaFormat.clock(day.bedtime)) · Aufwachen \(SerenaFormat.clock(day.wake))")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            Spacer(minLength: Spacing.tight)
            Image(systemName: day.alarmOn ? "alarm.fill" : "alarm")
                .foregroundStyle(day.alarmOn ? Palette.accent : Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(day.alarmOn ? "Wecker an" : "Wecker aus")
    }
}

/// One weekday: wake-up time and alarm, lights out the evening before, copy to other days.
struct SettingsScheduleDayView: View {
    let weekday: Int

    @Environment(AppModel.self) private var app
    @State private var copied: String?

    private var day: ScheduleDay { app.settings.value.scheduleDay(weekday: weekday) }

    var body: some View {
        Form {
            Section {
                DatePicker("Aufwachzeit", selection: timeBinding(\.wake), displayedComponents: .hourAndMinute)
                Toggle("Wecker", isOn: alarmBinding)
            } footer: {
                Text(day.alarmOn ? "Der Wecker klingelt an diesem Morgen." : "An diesem Morgen klingelt kein Wecker; die Zeit gilt trotzdem als Plan.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
            Section {
                DatePicker("Licht aus", selection: timeBinding(\.bedtime), displayedComponents: .hourAndMinute)
            } footer: {
                Text("Am Abend davor. Geplant sind \(SerenaFormat.duration(Double(plannedMinutes))) im Bett.")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
            Section {
                if app.settings.value.workdays.contains(weekday) {
                    Button(copied == "workdays" ? "Für alle Arbeitstage übernommen" : "Für alle Arbeitstage übernehmen") {
                        copy(to: app.settings.value.workdays, marker: "workdays")
                    }
                } else {
                    Button(copied == "free" ? "Für alle freien Tage übernommen" : "Für alle freien Tage übernehmen") {
                        copy(to: (1...7).filter { !app.settings.value.workdays.contains($0) }, marker: "free")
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

    private var plannedMinutes: Int {
        NightPlan(wakeDay: "", wake: day.wake, bedtime: day.bedtime, alarmOn: day.alarmOn, smartWindow: 0)
            .plannedMinutesInBed
    }

    private func timeBinding(_ keyPath: WritableKeyPath<ScheduleDay, Int>) -> Binding<Date> {
        Binding(
            get: { SettingsTime.date(minutes: day[keyPath: keyPath]) },
            set: { date in
                let minutes = SettingsTime.minutes(of: date)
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

    /// Changes this weekday in the schedule (adds it when missing).
    private func change(_ edit: (inout ScheduleDay) -> Void) {
        var edited = app.settings.value.scheduleDay(weekday: weekday)
        edit(&edited)
        let updated = edited
        app.settings.update { settings in
            Self.put(updated, into: &settings)
        }
        copied = nil
    }

    /// Copies this day's times and alarm to `weekdays`.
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

    private static func put(_ day: ScheduleDay, into settings: inout SerenaSettings) {
        if let index = settings.schedule.firstIndex(where: { $0.weekday == day.weekday }) {
            settings.schedule[index] = day
        } else {
            settings.schedule.append(day)
            settings.schedule.sort { $0.weekday < $1.weekday }
        }
    }
}
