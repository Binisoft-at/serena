import SwiftUI
import SerenaCore

/// The coming morning's alarm in detail – the one place on the watch where it changes, opened on purpose from the
/// home's read-only alarm row (R2: nothing on the home turns it by accident). Change the wake time for that morning
/// (in 5-minute steps; only "Um … wecken" applies it), back to the weekly plan, on or off, and how Serena wakes you
/// (from the synced settings).
struct WatchAlarmView: View {
    @Environment(WatchModel.self) private var model
    @State private var minutes = 0
    @State private var loadedFor: String?
    @State private var applied = 0

    var body: some View {
        let day = model.comingDay
        let value = model.settings.value
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dayTitle(day))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                    Text(AlarmPlanner.text(day, now: model.now, clock: model.clock))
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(Color.clear)
                Stepper(value: $minutes, in: 0...(24 * 60 - 5), step: 5) {
                    Text(SerenaFormat.clock(minutes))
                        .font(.title.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .accessibilityLabel("Weckzeit")
                .accessibilityValue(SerenaFormat.clock(minutes))
                if minutes != day.plan.wake || day.occurrence == nil {
                    Button {
                        model.setWake(minutes, for: day.wakeDay)
                        applied += 1
                    } label: {
                        Label("Um \(SerenaFormat.clock(minutes)) wecken", systemImage: "checkmark")
                    }
                    .tint(Palette.accent)
                }
                if day.isOverride {
                    Button {
                        model.clearOverride(day.wakeDay)
                        minutes = model.comingDay.plan.wake
                        applied += 1
                    } label: {
                        Label("Wie im Wochenplan", systemImage: "arrow.uturn.backward")
                    }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { day.occurrence != nil }, set: { model.setAlarm($0, for: day) })) {
                    Text("Wecker an")
                }
                .tint(Palette.accent)
                .sensoryFeedback(.selection, trigger: day.occurrence != nil)
            }
            Section("So weckt dich Serena") {
                WatchInfoRow(title: "Smartes Wecken",
                             value: value.smartWake
                                ? "\(min(value.smartWindowMinutes, AlarmPlanner.maxWatchWindowMinutes)) min Weckfenster"
                                : "Aus")
                WatchInfoRow(title: "Mindestens geschlafen",
                             value: SerenaFormat.duration(Double(value.smartMinimumSleepMinutes)))
                WatchInfoRow(title: "Schlummern", value: "\(value.snoozeMinutes) min")
                WatchInfoRow(title: "Klingelt auf", value: value.alarmDevices.title)
            }
            Section {
                Text("Weckzeiten für jeden Tag und das smarte Wecken stellst du am iPhone im Tab „Wecker“ ein.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Wecker")
        // No container background: the system black stays (calm at night, OLED).
        .sensoryFeedback(.success, trigger: applied)
        .onAppear { load(day) }
        .onChange(of: day.wakeDay) { _, _ in load(model.comingDay) }
    }

    private func load(_ day: AlarmDay) {
        guard loadedFor != day.wakeDay else { return }
        loadedFor = day.wakeDay
        minutes = day.plan.wake
    }

    /// "Morgen" / "Heute" / "Samstag", from Core.
    private func dayTitle(_ day: AlarmDay) -> String {
        AlarmPlanner.relativeDay(day.wakeDay, now: model.now, clock: model.clock)
    }
}

/// A title with its value underneath (fits narrow screens).
struct WatchInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            Text(value)
                .font(.body)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
