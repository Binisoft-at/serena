import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// Settings (a sheet): sleep goal and schedule, waking, evening and morning, habits, night sounds,
/// Apple Health, voice guides, Thalia, appearance, iCloud and data, help, about.
///
/// Serena's own settings are `SerenaSettings` (synced through iCloud key-value storage) and change only
/// through `SettingsStore.update`. The ElevenLabs key lives in the Keychain (`SecureStore`), never here.
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    SettingsSleepSection()
                    SettingsScheduleSection()
                    SettingsWakingSection()
                    SettingsEveningSection()
                    SettingsMorningSection()
                    SettingsHabitsSection()
                    SettingsNightSoundsSection()
                }
                Group {
                    SettingsHealthSection()
                    SettingsVoiceSection()
                    #if !os(watchOS)
                    SettingsThaliaSection()
                    #endif
                    Section("Darstellung") {
                        SettingsAppearancePicker()
                    }
                    SettingsSyncSection(monitor: app.sync)
                    SettingsHelpSection()
                    SettingsAboutSection()
                }
            }
            .formStyle(.grouped)
            .tint(Palette.moon)
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
        }
        .sheetFrame()
    }
}

// MARK: - Sleep

private struct SettingsSleepSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        Section {
            Stepper(value: settings.settingsFormBinding(\.sleepGoalMinutes), in: 300...600, step: 15) {
                SettingsValueRow(title: "Schlafziel",
                                 value: SerenaFormat.duration(Double(settings.value.sleepGoalMinutes)))
            }
            SettingsWorkdaysRow()
            Picker("Geburtsjahr", selection: settings.settingsFormBinding(\.birthYear)) {
                Text("Keine Angabe").tag(Int?.none)
                ForEach(Self.birthYears, id: \.self) { year in
                    Text(String(year)).tag(Int?.some(year))
                }
            }
            .pickerStyle(.navigationLink)
        } header: {
            Text("Schlaf")
        } footer: {
            Text("Das Schlafziel ist die Zeit, die du wirklich schlafen möchtest. An den Arbeitstagen erkennt Serena, wie sich deine freien Tage unterscheiden. Mit deinem Geburtsjahr vergleicht Serena deine Werte mit den Richtwerten für dein Alter.")
        }
    }

    /// From ten to a hundred years ago, newest first.
    static var birthYears: [Int] {
        let year = Calendar.current.component(.year, from: Date())
        return Array(stride(from: year - 10, through: year - 100, by: -1))
    }
}

/// Seven small buttons, Monday first: which mornings are workdays.
private struct SettingsWorkdaysRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Arbeitstage")
            HStack(spacing: 6) {
                ForEach(Array(1...7), id: \.self) { weekday in
                    dayButton(weekday)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func dayButton(_ weekday: Int) -> some View {
        let isOn = app.settings.value.workdays.contains(weekday)
        let day = app.settings.value.scheduleDay(weekday: weekday)
        return Button {
            toggle(weekday)
        } label: {
            Text(day.shortName)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isOn ? Palette.ink : Palette.inkSoft)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(isOn ? Palette.moon.opacity(0.28) : Palette.cardRaised, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(isOn ? Palette.moon : Palette.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(day.name)
        .accessibilityValue(isOn ? "Arbeitstag" : "Frei")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private func toggle(_ weekday: Int) {
        app.settings.update { settings in
            var days = Set(settings.workdays)
            if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
            settings.workdays = days.sorted()
        }
    }
}

// MARK: - Waking

private struct SettingsWakingSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            Picker("Wo der Wecker klingelt", selection: settings.settingsFormBinding(\.alarmDevices)) {
                ForEach(AlarmDevices.allCases, id: \.self) { devices in
                    Text(devices.title).tag(devices)
                }
            }
            Toggle("Smartes Wecken", isOn: settings.settingsFormBinding(\.smartWake))
            if value.smartWake {
                Stepper(value: settings.settingsFormBinding(\.smartWindowMinutes), in: 10...45, step: 5) {
                    SettingsValueRow(title: "Weckfenster", value: SettingsText.minutes(value.smartWindowMinutes))
                }
                Stepper(value: settings.settingsFormBinding(\.smartMinimumSleepMinutes), in: 180...420, step: 30) {
                    SettingsValueRow(title: "Mindestens geschlafen",
                                     value: SerenaFormat.duration(Double(value.smartMinimumSleepMinutes)))
                }
            }
            if value.alarmDevices == .watchWithPhoneBackup {
                Stepper(value: settings.settingsFormBinding(\.phoneBackupDelayMinutes), in: 1...15) {
                    SettingsValueRow(title: "iPhone als Reserve nach",
                                     value: SettingsText.minutes(value.phoneBackupDelayMinutes))
                }
            }
            Stepper(value: settings.settingsFormBinding(\.snoozeMinutes), in: 1...20) {
                SettingsValueRow(title: "Schlummern", value: SettingsText.minutes(value.snoozeMinutes))
            }
            Stepper(value: settings.settingsFormBinding(\.gentleRampSeconds), in: 0...300, step: 15) {
                SettingsValueRow(title: "Sanft stärker werden", value: SettingsText.seconds(value.gentleRampSeconds))
            }
            Picker("Weckton", selection: settings.settingsFormBinding(\.alarmSound)) {
                ForEach(SettingsAlarmSound.choices(current: value.alarmSound)) { sound in
                    Text(sound.title).tag(sound.id)
                }
            }
        } header: {
            Text("Wecken")
        } footer: {
            Text("Beim smarten Wecken weckt dich Serena im Weckfenster vor deiner Weckzeit, sobald du leicht schläfst – spätestens zur Weckzeit. Hast du weniger als die Mindestzeit geschlafen, weckt Serena erst zur Weckzeit.")
        }
    }
}

// MARK: - Evening and morning

private struct SettingsEveningSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            Toggle("An die Abendroutine erinnern", isOn: settings.settingsFormBinding(\.windDownReminder))
            if value.windDownReminder {
                Stepper(value: settings.settingsFormBinding(\.windDownMinutes), in: 15...120, step: 15) {
                    SettingsValueRow(title: "Erinnerung",
                                     value: "\(SerenaFormat.duration(Double(value.windDownMinutes))) vorher")
                }
            }
            Stepper(value: settings.settingsFormBinding(\.bedtimeGraceMinutes), in: 0...60, step: 5) {
                SettingsValueRow(title: "Spielraum beim Zubettgehen",
                                 value: value.bedtimeGraceMinutes == 0 ? "Keiner" : SettingsText.minutes(value.bedtimeGraceMinutes))
            }
        } header: {
            Text("Abend")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        let base = "Die Erinnerung an die Abendroutine kommt vor deiner Zeit für „Licht aus“."
        guard let habit = HabitCatalog.builtIn(HabitCatalog.inBedOnTime) else { return base }
        return base + " Der Spielraum gilt für „\(habit.title)“: Bis zu so viele Minuten nach deiner Ziel-Schlafenszeit zählt es noch."
    }
}

private struct SettingsMorningSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            Toggle("Morgen-Check-in", isOn: app.settings.settingsFormBinding(\.morningCheckIn))
        } header: {
            Text("Morgen")
        } footer: {
            Text("Nach „Ich bin wach“ fragt dich Serena kurz, wie du geschlafen hast und wie fit du dich fühlst.")
        }
    }
}

// MARK: - Habits

private struct SettingsHabitsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            ForEach(HabitCatalog.builtIn) { habit in
                Toggle(isOn: binding(habit.id)) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(habit.title)
                            if habit.isAutomatic {
                                Text("Hakt Serena selbst ab")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: habit.symbol)
                            .foregroundStyle(Palette.moon)
                            .accessibilityHidden(true)
                    }
                }
            }
        } header: {
            Text("Gewohnheiten")
        } footer: {
            Text("Eigene Routinen legst du in der Bibliothek an und bearbeitest sie dort.")
        }
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { app.settings.value.enabledHabits.contains(id) },
            set: { isOn in
                app.settings.update { settings in
                    settings.enabledHabits.removeAll { $0 == id }
                    if isOn { settings.enabledHabits.append(id) }
                }
            }
        )
    }
}

// MARK: - Night sounds

private struct SettingsNightSoundsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            Toggle("Schnarchen und Geräusche aufnehmen", isOn: settings.settingsFormBinding(\.recordSnoring))
            Toggle("Kurze Ausschnitte behalten", isOn: settings.settingsFormBinding(\.keepClips))
                .disabled(!value.recordSnoring)
            if value.recordSnoring && value.keepClips {
                Stepper(value: settings.settingsFormBinding(\.clipKeepDays), in: 1...60) {
                    SettingsValueRow(title: "Ausschnitte aufheben", value: SettingsText.days(value.clipKeepDays))
                }
            }
        } header: {
            Text("Nachtgeräusche")
        } footer: {
            Text("Wenn du „Ins Bett“ tippst, achtet Serena auf diesem iPhone auf Schnarchen, Husten und Sprechen. Ausgewertet wird nur hier, nichts verlässt das Gerät.")
        }
    }
}

// MARK: - Thalia

#if !os(watchOS)
/// "An Thalia liefern" (`SerenaSettings.thaliaDeliver`: synced, on by default), when this device last
/// wrote ("Zuletzt geschrieben: …") and when Thalia picks the values up. Off: no status line – the
/// switch says it.
private struct SettingsThaliaSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let thalia = app.thalia
        Section {
            Toggle("An Thalia liefern", isOn: app.settings.settingsFormBinding(\.thaliaDeliver))
            if thalia.isOn || !thalia.canWrite {
                Text(thalia.statusText)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Thalia")
        } footer: {
            Text("Serena legt deine Nächte und Gewohnheiten im gemeinsamen App-Ordner auf diesem Gerät ab – nur Nächte, die du in Serena erfasst hast, nichts aus Apple Health. Thalia übernimmt die Werte, sobald Thalia auf diesem Gerät geöffnet wird.")
        }
    }
}
#endif

// MARK: - Help and about

private struct SettingsHelpSection: View {
    @Environment(AppModel.self) private var app
    @State private var hintsReset = false

    var body: some View {
        Section {
            if !app.isSandbox {
                Button {
                    app.startTour()
                } label: {
                    Label("Serena-Tour", systemImage: "graduationcap")
                }
            }
            Button {
                BinisoftTips.requestReset()
                hintsReset = true
            } label: {
                Label(hintsReset ? "Hinweise kommen beim nächsten Start wieder" : "Hinweise wieder zeigen",
                      systemImage: "lightbulb")
            }
            .disabled(hintsReset)
            NavigationLink {
                LogView(appName: AppInfo.name, mode: app.mode)
            } label: {
                Label("Protokoll", systemImage: "doc.text.magnifyingglass")
            }
        } header: {
            Text("Hilfe")
        } footer: {
            Text("Die Tour läuft auf einer Übungsseite, deine echten Nächte bleiben unberührt. Das Protokoll bleibt auf diesem Gerät – wenn etwas nicht klappt, kopiere es und schick es mit deiner Frage.")
        }
    }
}

private struct SettingsAboutSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section("Über Serena") {
            LabeledContent("Version", value: AppVersion.main.display)
            LabeledContent("Speicher", value: SettingsSyncText.storage(app.mode))
        }
    }
}

#Preview {
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return SettingsView()
        .environment(model)
        .modelContainer(model.container)
}
