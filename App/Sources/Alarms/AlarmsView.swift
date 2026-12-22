import SwiftUI
import UIKit
import BinisoftKit
import SerenaCore

/// The alarm sheet ("Wecker"): the next alarm, the coming seven mornings with one-off changes, where it
/// rings, smart wake, how it rings, the weekly schedule and the iPhone's AlarmKit permission.
struct AlarmsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            Form {
                AlarmsNextSection()
                AlarmsStatusSection()
                AlarmsWeekSection()
                AlarmsDevicesSection()
                AlarmsSmartSection()
                AlarmsRingSection()
                AlarmsScheduleSection()
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(SerenaBackground())
            .tint(Palette.moon)
            .navigationTitle("Wecker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        app.sheet = nil
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .environment(\.locale, Locale(identifier: "de_AT"))
    }
}

// MARK: - Next alarm

/// The next alarm, big, with "Nächsten Wecker auslassen".
private struct AlarmsNextSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let settings = app.settings.value
        Section {
            VStack(alignment: .leading, spacing: 6) {
                CaptionLabel(title: "Nächster Wecker", symbol: "alarm.fill", color: Palette.moon)
                if let next = app.alarms.nextAlarm {
                    ValueText(value: SerenaFormat.clock(next.wakeAt, clock: clock), size: 44)
                    Text(next.text(now: now, clock: clock))
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSoft)
                        .monospacedDigit()
                    Text("Klingelt: \(next.devices.title)")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                } else {
                    Text(AlarmPlanner.nextAlarmText(settings: settings, now: now, clock: clock))
                        .font(.headline)
                    Text("Schalte unten einen Morgen oder im Wochenplan einen Tag ein.")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            if let next = app.alarms.nextAlarm {
                Button {
                    app.settings.alarmsApply { AlarmPlanner.skip(next.wakeDay, in: $0, now: Date(), clock: clock) }
                } label: {
                    Label("\(AlarmsText.skipTitle(next.wakeDay, now: now, clock: clock))", systemImage: "forward.end")
                }
            }
        }
    }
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
                            .foregroundStyle(Palette.awake)
                        Text("Damit dein iPhone auch im Stumm- und Fokusmodus klingelt, braucht Serena deine Erlaubnis.")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSoft)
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
                        .foregroundStyle(Palette.awake)
                }
                if alarms.watchAppMissing {
                    Label("Serena ist auf deiner Apple Watch nicht installiert – dort klingelt kein Wecker.",
                          systemImage: "applewatch.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.awake)
                }
                if let first = alarms.phoneRings.first {
                    Label {
                        Text(AlarmsText.phoneStatus(first, count: alarms.phoneRings.count, clock: clock))
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSoft)
                    } icon: {
                        Image(systemName: "iphone.radiowaves.left.and.right")
                            .foregroundStyle(Palette.moon)
                    }
                }
            }
        }
    }
}

// MARK: - The coming mornings

/// The coming seven mornings: wake time, on/off and one-off changes; tap to change, swipe to skip.
private struct AlarmsWeekSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = DayClock.current
        let now = Date()
        let week = AlarmPlanner.week(settings: app.settings.value, now: now, clock: clock)
        Section {
            ForEach(week) { day in
                NavigationLink {
                    AlarmsDayView(wakeDay: day.wakeDay)
                } label: {
                    AlarmsDayRow(day: day, now: now, clock: clock)
                }
                .swipeActions(edge: .trailing) {
                    if day.plan.alarmOn {
                        Button("Auslassen") {
                            app.settings.alarmsApply { AlarmPlanner.skip(day.wakeDay, in: $0, now: Date(), clock: clock) }
                        }
                        .tint(Palette.awake)
                    }
                }
                .swipeActions(edge: .leading) {
                    if day.isOverride {
                        Button("Wieder normal") {
                            app.settings.alarmsApply { AlarmPlanner.clearOverride(day.wakeDay, in: $0, now: Date(), clock: clock) }
                        }
                        .tint(Palette.moon)
                    }
                }
            }
        } header: {
            Text("Die nächsten 7 Morgen")
        } footer: {
            Text("Tippe auf einen Morgen, um ihn einmal zu ändern. Wische, um ihn auszulassen.")
        }
        .sensoryFeedback(.selection, trigger: app.settings.value.overrides.count)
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
                .foregroundStyle(day.occurrence == nil ? Palette.inkSoft : Palette.moon)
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
                            .background(Palette.moon.opacity(0.2), in: .capsule)
                            .foregroundStyle(Palette.moon)
                    }
                }
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            Text(SerenaFormat.clock(day.plan.wake))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(day.occurrence == nil ? Palette.inkSoft : Palette.ink)
                .strikethrough(day.isSkipped, color: Palette.inkSoft)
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
        } footer: {
            Text(AlarmsText.devicesExplanation(value))
        }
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
                    LabeledContent("Weckfenster", value: "\(value.smartWindowMinutes) min")
                }
                Stepper(value: settings.alarmsBinding(\.smartMinimumSleepMinutes), in: 180...420, step: 30) {
                    LabeledContent("Mindestens geschlafen",
                                   value: SerenaFormat.duration(Double(value.smartMinimumSleepMinutes)))
                }
            }
        } header: {
            Text("Smartes Wecken")
        } footer: {
            Text(AlarmsText.smartExplanation(value))
        }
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
                    LabeledContent("iPhone als Reserve nach", value: "\(value.phoneBackupDelayMinutes) min")
                }
            }
            if value.alarmDevices.usesWatch {
                Stepper(value: settings.alarmsBinding(\.snoozeMinutes), in: 1...20) {
                    LabeledContent("Schlummern", value: "\(value.snoozeMinutes) min")
                }
                Stepper(value: settings.alarmsBinding(\.gentleRampSeconds), in: 0...300, step: 15) {
                    LabeledContent("Sanft stärker werden", value: AlarmsText.seconds(value.gentleRampSeconds))
                }
            }
            Picker("Weckton", selection: settings.alarmsBinding(\.alarmSound)) {
                ForEach(AlarmsSound.choices(current: value.alarmSound)) { sound in
                    Text(sound.title).tag(sound.id)
                }
            }
        } header: {
            Text("Klingeln")
        } footer: {
            Text(value.alarmDevices.usesWatch
                 ? "Schlummern und das sanfte Stärkerwerden gibt es auf der Apple Watch. Das iPhone klingelt mit dem Weckton des Systems."
                 : "Das iPhone klingelt mit dem Weckton des Systems. Schlummern gibt es auf der Apple Watch.")
        }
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
                                .foregroundStyle(Palette.inkSoft)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Text(day.alarmOn ? SerenaFormat.clock(day.wake) : "Aus")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(day.alarmOn ? Palette.ink : Palette.inkSoft)
                        Image(systemName: day.alarmOn ? "alarm.fill" : "alarm")
                            .foregroundStyle(day.alarmOn ? Palette.moon : Palette.inkSoft)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Wochenplan")
        } footer: {
            Text("Jeder Tag gilt für den Morgen, an dem du aufwachst. „Licht aus“ ist am Abend davor.")
        }
    }
}
