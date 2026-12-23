import SwiftUI
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

/// Settings (a sheet, opened from the gear on every tab): sleep goal and schedule, waking, evening and
/// morning, habits, night sounds, Apple Health, voice guides, Thalia and Hera, appearance and the Buddy,
/// iCloud and data, help, about.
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
                .settingsRows()
                Group {
                    SettingsHealthSection()
                    SettingsVoiceSection()
                    #if os(iOS)
                    SettingsThaliaSection()
                    SettingsHeraSection()
                    #endif
                }
                .settingsRows()
                Group {
                    Section {
                        SettingsAppearancePicker()
                    } header: {
                        Text("Darstellung")
                            .foregroundStyle(Palette.textSecondary)
                    }
                    SettingsBuddySection()
                    SettingsSyncSection(monitor: app.sync)
                    SettingsHelpSection()
                    SettingsAboutSection()
                }
                .settingsRows()
            }
            .settingsForm()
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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Das Schlafziel ist die Zeit, die du wirklich schlafen möchtest. An den Arbeitstagen erkennt Serena, wie sich deine freien Tage unterscheiden. Mit deinem Geburtsjahr vergleicht Serena deine Werte mit den Richtwerten für dein Alter.")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    /// From ten to a hundred years ago, newest first.
    static var birthYears: [Int] {
        let year = Calendar.current.component(.year, from: Date())
        return Array(stride(from: year - 10, through: year - 100, by: -1))
    }
}

/// Seven small buttons, Monday first: which mornings are workdays. At the accessibility text sizes they
/// wrap into rows of four.
private struct SettingsWorkdaysRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("Arbeitstage")
            if typeSize.isAccessibilitySize {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                          alignment: .leading, spacing: 6) {
                    ForEach(Array(1...7), id: \.self) { weekday in
                        dayButton(weekday)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(1...7), id: \.self) { weekday in
                        dayButton(weekday)
                    }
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
                .foregroundStyle(isOn ? Palette.actionForeground : Palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: Spacing.touch)
                .background(isOn ? Palette.actionFill : Palette.surfaceRaised,
                            in: .rect(cornerRadius: Radius.button, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                        .strokeBorder(isOn ? Palette.actionFill : Palette.controlBorder, lineWidth: 1)
                }
                .contentShape(.rect)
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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Beim smarten Wecken weckt dich Serena im Weckfenster vor deiner Weckzeit, sobald deine Uhr Bewegung oder einen steigenden Puls bemerkt – spätestens zur Weckzeit. Hast du weniger als die Mindestzeit geschlafen, weckt Serena erst zur Weckzeit.")
                .foregroundStyle(Palette.textSecondary)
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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(footer)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var footer: String {
        let base = "Die Erinnerung an die Abendroutine kommt vor deiner Zeit für „Licht aus“. Tippst du darauf, öffnet sich deine Abendroutine."
        guard let habit = HabitCatalog.builtIn(HabitCatalog.inBedOnTime) else { return base }
        return base + " Der Spielraum gilt für „\(habit.title)“: Bis zu so viele Minuten nach deiner Ziel-Schlafenszeit zählt es noch."
    }
}

/// The morning check-in and, on the iPhone, "Mitteilung zur Nacht" (`SerenaSettings.nightMessage`, synced, on by
/// default): Serena's own message about the night, only when Hera doesn't send one (`NightMessenger`). Hidden on
/// the iPad, which never posts it – a second device would mean a second message.
private struct SettingsMorningSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let showsMessage = UIDevice.current.userInterfaceIdiom == .phone
        Section {
            Toggle("Morgen-Check-in", isOn: app.settings.settingsFormBinding(\.morningCheckIn))
            if showsMessage {
                Toggle("Mitteilung zur Nacht", isOn: nightMessage)
                if app.settings.value.nightMessage, let status = app.nightMessenger.statusText {
                    Text(status)
                        .foregroundStyle(Palette.textSecondary)
                }
                if app.nightMessenger.mayAskForFullPermission {
                    // Undecided or quiet only: the switch is on by default, so this is the way to the prompt.
                    Button("Mitteilungen erlauben") {
                        let messenger = app.nightMessenger
                        Task { await messenger.requestFullPermission() }
                    }
                }
            }
        } header: {
            Text("Morgen")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(showsMessage ? Self.phoneCheckInFooter + " " + Self.messageFooter : Self.checkInFooter)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private static let checkInFooter =
        "Nach „Ich bin wach“ fragt dich Serena kurz, wie du geschlafen hast und wie fit du dich fühlst."
    /// The iPhone also offers it after an alarm stop and at the first morning opening (`AppModel`).
    private static let phoneCheckInFooter = "Nach dem Aufwachen – mit „Ich bin wach“, dem Wecker oder wenn du Serena "
        + "am Morgen öffnest – fragt dich Serena einmal kurz, wie du geschlafen hast und wie fit du dich fühlst."
    private static let messageFooter = "Kurz nach dem Aufwachen schickt dir Serena eine Mitteilung zu deiner Nacht: "
        + "Schlafwert, wie lange du geschlafen hast und wie viel Schlaf du brauchst, wann du geschlafen hast und dein "
        + "Schlafkonto. Hast du dir die Nacht davor schon in Serena angesehen, kommt keine. Ist in Hera die "
        + "Morgen-Mitteilung eingeschaltet, kommt sie von Hera – Serena schickt dann keine eigene."

    /// Turning it on asks for full notification permission when it is undecided or only quiet: the message
    /// should reach the lock screen. Turning it off withdraws what is still pending (`NightMessenger`).
    private var nightMessage: Binding<Bool> {
        Binding(
            get: { app.settings.value.nightMessage },
            set: { isOn in
                app.settings.update { $0.nightMessage = isOn }
                guard isOn else { return }
                let messenger = app.nightMessenger
                Task { await messenger.requestFullPermission() }
            }
        )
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
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        }
                    } icon: {
                        Image(systemName: habit.symbol)
                            .foregroundStyle(Palette.accent)
                            .accessibilityHidden(true)
                    }
                }
            }
        } header: {
            Text("Gewohnheiten")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Eigene Routinen legst du im Tab „Routine“ an und bearbeitest sie dort.")
                .foregroundStyle(Palette.textSecondary)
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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Wenn du „Ins Bett“ tippst, achtet Serena auf diesem iPhone auf Schnarchen, Husten und Sprechen. Ausgewertet wird nur hier, nichts verlässt das Gerät.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

// MARK: - Thalia

#if os(iOS)
/// "An Thalia liefern" (`SerenaSettings.thaliaDeliver`: synced, on by default), when this device last
/// wrote ("Zuletzt geschrieben: …") and when Thalia picks the values up. Off: no status line – the
/// switch says it. Hera's switch (`SettingsHeraSection`, Settings/SettingsHera.swift) follows it.
private struct SettingsThaliaSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let thalia = app.thalia
        Section {
            Toggle("An Thalia liefern", isOn: app.settings.settingsFormBinding(\.thaliaDeliver))
            if thalia.isOn || !thalia.canWrite {
                Text(thalia.statusText)
                    .foregroundStyle(Palette.textSecondary)
            }
        } header: {
            Text("Thalia")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Serena legt deine Nächte, Gewohnheiten und Programmtage im gemeinsamen App-Ordner auf diesem Gerät ab – nur, was du in Serena erfasst hast, nichts aus Apple Health. Thalia übernimmt die Werte, sobald Thalia auf diesem Gerät geöffnet wird.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}
#endif

// MARK: - Buddy

/// "Buddy-Hinweise": Ausführlich, Kompakt (default) or Leise (`SerenaSettings.buddyPresence`, synced). Leise
/// hides the figure and its proactive hints; every function and the screens' own texts stay.
private struct SettingsBuddySection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            Picker("Buddy-Hinweise", selection: app.settings.settingsFormBinding(\.buddyPresence)) {
                ForEach(BuddyPresence.allCases, id: \.self) { presence in
                    Text(presence.title).tag(presence)
                }
            }
        } header: {
            Text("Buddy")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(BuddyCopy.presenceFooter)
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Die Tour läuft auf einer Übungsseite, deine echten Nächte bleiben unberührt. Das Protokoll bleibt auf diesem Gerät – wenn etwas nicht klappt, kopiere es und schick es mit deiner Frage.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

private struct SettingsAboutSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            SettingsValueRow(title: "Version", value: AppVersion.main.display)
            SettingsValueRow(title: "Speicher", value: SettingsSyncText.storage(app.mode))
        } header: {
            Text("Über Serena")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

#Preview {
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return SettingsView()
        .environment(model)
        .modelContainer(model.container)
}
