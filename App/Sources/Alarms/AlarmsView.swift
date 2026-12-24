import SwiftUI
import UIKit
import BinisoftKit
import SerenaCore

/// The Wecker tab: the next alarm, the coming seven mornings with one-off changes, where it rings, smart
/// wake, how it rings, the weekly schedule and the iPhone's AlarmKit permission. It is the only place where
/// alarms and wake times change (Heute, Settings and the watch home only show them). A morning's wake time is
/// edited in a sheet on a draft (`AlarmsMorningEditor`: „Abbrechen“ / „Fertig“); the skip button and the swipes
/// save at once and show a toast with „Widerrufen“ (`AppModel.changeAlarmMorning`). Its NavigationStack comes
/// from the tab (`MainTabs`); the settings gear sits on the leading side as on every tab.
struct AlarmsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            AlarmsNextSection()
            AlarmsStatusSection()
            AlarmsWeekSection()
            AlarmsDevicesSection()
            AlarmsSmartSection()
            AlarmsRingSection()
            AlarmsScheduleSection()
        }
        .settingsForm()
        .navigationTitle("Wecker")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.sheet = .settings
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
        }
        .environment(\.locale, Locale(identifier: "de_AT"))
    }
}

// MARK: - Next alarm

/// The next alarm, big, with the one-tap "Morgen auslassen" (undo in the toast). Right after a skip, while its toast
/// shows, the button stays on the skipped morning and brings it back („Morgen wieder wecken“, the toast's
/// „Widerrufen“) instead of moving on to the next alarm, so a double tap never skips two mornings.
private struct AlarmsNextSection: View {
    @Environment(AppModel.self) private var app
    /// The morning this button skipped last and the toast that offers its undo.
    @State private var skipped: AlarmsSkip?

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let settings = app.settings.value
        Section {
            VStack(alignment: .leading, spacing: 6) {
                CaptionLabel(title: "Nächster Wecker", symbol: "alarm.fill", color: Palette.accent)
                if let next = app.alarms.nextAlarm {
                    Text(SerenaFormat.clock(next.wakeAt, clock: clock))
                        .font(.largeTitle.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                    Text(next.text(now: now, clock: clock))
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                    Text("Klingelt: \(next.devices.title)")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                } else {
                    Text(AlarmPlanner.nextAlarmText(settings: settings, now: now, clock: clock))
                        .font(.headline)
                        .foregroundStyle(Palette.textPrimary)
                    Text("Schalte unten einen Morgen oder im Wochenplan einen Tag ein.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            if let skipped, app.toasts.current?.id == skipped.toast {
                Button {
                    bringBack(skipped)
                } label: {
                    Label(AlarmsText.bringBackTitle(skipped.wakeDay, now: now, clock: clock),
                          systemImage: "arrow.uturn.backward")
                }
            } else if let next = app.alarms.nextAlarm {
                Button {
                    skip(next.wakeDay, clock: clock)
                } label: {
                    Label(AlarmsText.skipTitle(next.wakeDay, now: now, clock: clock), systemImage: "forward.end")
                }
            }
        }
        .listRowBackground(Palette.surface)
    }

    /// Skips the morning and remembers its toast.
    private func skip(_ wakeDay: String, clock: DayClock) {
        let toast = app.changeAlarmMorning(wakeDay) { AlarmPlanner.skip(wakeDay, in: $0, now: Date(), clock: clock) }
        skipped = toast.map { AlarmsSkip(wakeDay: wakeDay, toast: $0) }
    }

    /// The toast's „Widerrufen“ for the skip (it restores only that morning); nothing once the toast is gone.
    private func bringBack(_ skip: AlarmsSkip) {
        skipped = nil
        guard app.toasts.current?.id == skip.toast else { return }
        app.toasts.performUndo()
    }
}

/// A skip made with the next-alarm button: the morning and the id of the toast with its undo.
private struct AlarmsSkip: Equatable {
    let wakeDay: String
    let toast: UUID
}

// MARK: - Status

/// Permission, watch problems and what the iPhone holds.
private struct AlarmsStatusSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        let alarms = app.alarms
        let clock = DayClock.current
        if alarms.needsPermission || alarms.watchProblem != nil || alarms.watchAppMissing || !alarms.phoneRings.isEmpty {
            Section {
                if alarms.needsPermission {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("iPhone-Wecker erlauben", systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.warningText)
                        Text("Damit dein iPhone auch im Stumm- und Fokusmodus klingelt, braucht Serena deine Erlaubnis.")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                        if alarms.isDenied {
                            Button("Einstellungen öffnen") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                            .font(.subheadline.weight(.semibold))
                        } else {
                            Button("Erlauben") {
                                Task { _ = await app.alarms.requestAuthorization() }
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let problem = alarms.watchProblem {
                    Label(problem, systemImage: "applewatch.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.warningText)
                }
                if alarms.watchAppMissing {
                    Label("Serena ist auf deiner Apple Watch nicht installiert – dort klingelt kein Wecker.",
                          systemImage: "applewatch.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.warningText)
                }
                if let first = alarms.phoneRings.first {
                    Label {
                        Text(AlarmsText.phoneStatus(first, count: alarms.phoneRings.count, clock: clock))
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    } icon: {
                        Image(systemName: "iphone.radiowaves.left.and.right")
                            .foregroundStyle(Palette.accent)
                    }
                }
            }
            .listRowBackground(Palette.surface)
        }
    }
}

// MARK: - The coming mornings

/// The coming seven mornings: wake time, on/off and one-off changes. A tap opens the morning editor (a sheet that
/// saves only with „Fertig“); a swipe skips a morning or brings it back to the schedule, each with an undo toast.
private struct AlarmsWeekSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let week = AlarmPlanner.week(settings: app.settings.value, now: now, clock: clock)
        Section {
            ForEach(week) { day in
                Button {
                    app.present(.alarmMorning(day.wakeDay))
                } label: {
                    AlarmsDayRow(day: day, now: now, clock: clock)
                        .foregroundStyle(Palette.textPrimary)
                        .contentShape(.rect)
                }
                .accessibilityHint("Öffnet die Weckzeit für diesen Morgen.")
                .swipeActions(edge: .trailing) {
                    if day.plan.alarmOn {
                        Button("Auslassen") {
                            app.changeAlarmMorning(day.wakeDay) { AlarmPlanner.skip(day.wakeDay, in: $0, now: Date(), clock: clock) }
                        }
                        .tint(Palette.brand)
                    }
                }
                .swipeActions(edge: .leading) {
                    if day.isOverride {
                        Button("Wieder normal") {
                            app.changeAlarmMorning(day.wakeDay) {
                                AlarmPlanner.clearOverride(day.wakeDay, in: $0, now: Date(), clock: clock)
                            }
                        }
                        .tint(Palette.brand)
                    }
                }
            }
        } header: {
            Text("Die nächsten 7 Morgen")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Tippe auf einen Morgen, um ihn einmal zu ändern. Wische, um ihn auszulassen.")
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }
}

/// "Morgen · 06:45 · Weckfenster ab 06:20" with an alarm symbol and an "Einmalig" marker.
private struct AlarmsDayRow: View {
    let day: AlarmDay
    let now: Date
    let clock: DayClock

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: day.occurrence == nil ? "alarm" : "alarm.fill")
                .foregroundStyle(day.occurrence == nil ? Palette.textSecondary : Palette.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(AlarmPlanner.relativeDay(day.wakeDay, now: now, clock: clock))
                        .font(.body.weight(.medium))
                    if day.isOverride {
                        Text("Einmalig")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Palette.subtleSurface, in: .capsule)
                            .foregroundStyle(Palette.onSubtle)
                    }
                }
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            Text(SerenaFormat.clock(day.plan.wake))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(day.occurrence == nil ? Palette.textSecondary : Palette.textPrimary)
                .strikethrough(day.isSkipped, color: Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if let occurrence = day.occurrence {
            if let smart = occurrence.smartWindowStart {
                return "Weckfenster ab \(SerenaFormat.clock(smart, clock: clock))"
            }
            return "Wecker an"
        }
        return day.isSkipped ? "Ausgelassen" : "Kein Wecker"
    }
}

// MARK: - Where it rings

private struct AlarmsDevicesSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            Picker("Klingelt auf", selection: settings.alarmsBinding(\.alarmDevices)) {
                ForEach(AlarmDevices.allCases, id: \.self) { devices in
                    Text(devices.title).tag(devices)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Wo er klingelt")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(AlarmsText.devicesExplanation(value))
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }
}

// MARK: - Smart wake

private struct AlarmsSmartSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            Toggle("Smartes Wecken", isOn: settings.alarmsBinding(\.smartWake))
            if value.smartWake {
                Stepper(value: settings.alarmsBinding(\.smartWindowMinutes), in: 10...45, step: 5) {
                    SettingsValueRow(title: "Weckfenster", value: "\(value.smartWindowMinutes) min")
                }
                Stepper(value: settings.alarmsBinding(\.smartMinimumSleepMinutes), in: 180...420, step: 30) {
                    SettingsValueRow(title: "Mindestens geschlafen", value: SerenaFormat.duration(Double(value.smartMinimumSleepMinutes)))
                }
            }
        } header: {
            Text("Smartes Wecken")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(AlarmsText.smartExplanation(value))
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }
}

// MARK: - How it rings

private struct AlarmsRingSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        let value = settings.value
        Section {
            if value.alarmDevices == .watchWithPhoneBackup {
                Stepper(value: settings.alarmsBinding(\.phoneBackupDelayMinutes), in: 1...15) {
                    SettingsValueRow(title: "iPhone als Reserve nach", value: "\(value.phoneBackupDelayMinutes) min")
                }
            }
            if value.alarmDevices.usesWatch {
                Stepper(value: settings.alarmsBinding(\.snoozeMinutes), in: 1...20) {
                    SettingsValueRow(title: "Schlummern", value: "\(value.snoozeMinutes) min")
                }
                Stepper(value: settings.alarmsBinding(\.gentleRampSeconds), in: 0...300, step: 15) {
                    SettingsValueRow(title: "Sanft stärker werden", value: AlarmsText.seconds(value.gentleRampSeconds))
                }
            }
            Picker("Weckton", selection: settings.alarmsBinding(\.alarmSound)) {
                ForEach(AlarmsSound.choices(current: value.alarmSound)) { sound in
                    Text(sound.title).tag(sound.id)
                }
            }
        } header: {
            Text("Klingeln")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(value.alarmDevices.usesWatch
                 ? "Schlummern und das sanfte Stärkerwerden gibt es auf der Apple Watch. Das iPhone klingelt mit dem Weckton des Systems."
                 : "Das iPhone klingelt mit dem Weckton des Systems. Schlummern gibt es auf der Apple Watch.")
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }
}

// MARK: - Weekly schedule

private struct AlarmsScheduleSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings.value
        Section {
            ForEach(Array(1...7), id: \.self) { weekday in
                let day = settings.scheduleDay(weekday: weekday)
                NavigationLink {
                    AlarmsWeekdayView(weekday: weekday)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.name)
                            Text("Licht aus \(SerenaFormat.clock(day.bedtime))")
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Text(day.alarmOn ? SerenaFormat.clock(day.wake) : "Aus")
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(day.alarmOn ? Palette.textPrimary : Palette.textSecondary)
                        Image(systemName: day.alarmOn ? "alarm.fill" : "alarm")
                            .foregroundStyle(day.alarmOn ? Palette.accent : Palette.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Wochenplan")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Jeder Tag gilt für den Morgen, an dem du aufwachst. „Licht aus“ ist am Abend davor.")
                .foregroundStyle(Palette.textSecondary)
        }
        .listRowBackground(Palette.surface)
    }
}
