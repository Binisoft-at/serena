import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// The watch's home: the coming alarm with its switch and status, the night button, last night from the brief,
/// then the morning check-in, tonight's habits and the alarm details. One list, so the Digital Crown scrolls it.
struct WatchHomeView: View {
    @Environment(WatchModel.self) private var model
    // One condition keeps the predicate cheap for the type checker; the rest is filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var unfinishedNights: [Night]

    init() {}

    private var openNights: [Night] {
        unfinishedNights.filter { $0.deletedAt == nil && $0.inBedAt != nil }
    }

    var body: some View {
        List {
            WatchAlarmSection()
            Section {
                WatchNightButton(openNightStart: openNightStart)
            }
            if let last = model.brief?.lastNight {
                Section("Letzte Nacht") {
                    WatchLastNightRow(lastNight: last)
                }
            } else {
                Section {
                    Text(BuddyCopy.empty)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section {
                NavigationLink(value: WatchRoute.checkIn(model.checkInDay)) {
                    Label("Morgen-Check-in", systemImage: "sun.horizon.fill")
                }
                NavigationLink(value: WatchRoute.habits) {
                    Label("Gewohnheiten", systemImage: "checklist")
                }
                NavigationLink(value: WatchRoute.alarm) {
                    Label("Wecker", systemImage: "alarm")
                }
            }
        }
        .navigationTitle("Serena")
        // No container background: the system black stays (calm at night, OLED).
        .navigationDestination(for: WatchRoute.self) { route in
            switch route {
            case .checkIn(let day):
                WatchCheckInView(wakeDay: day)
            case .habits:
                WatchHabitsView()
            case .alarm:
                WatchAlarmView()
            }
        }
        // The ring screen and the check-in sheet are presented by `WatchRootView`.
    }

    /// Only a night that started in the last 18 hours counts as open.
    private var openNightStart: Date? {
        let now = Date()
        return openNights.compactMap(\.inBedAt).first { now.timeIntervalSince($0) < 18 * 3600 }
    }
}

// MARK: - Alarm

/// The coming morning's alarm: the time, Core's text, the switch for that morning, and where the watch alarm stands.
struct WatchAlarmSection: View {
    @Environment(WatchModel.self) private var model
    /// The wake time's size at the default text size; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 40

    var body: some View {
        let day = model.comingDay
        let status = model.alarm.status
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Label("Wecker", systemImage: "alarm.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                if let occurrence = day.occurrence {
                    Text(SerenaFormat.clock(occurrence.wakeAt, clock: model.clock))
                        .font(.system(size: timeSize, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    Text("Aus")
                        .font(.system(size: timeSize * 0.85, weight: .bold))
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Text(AlarmPlanner.text(day, now: model.now, clock: model.clock))
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Toggle(isOn: Binding(get: { day.occurrence != nil }, set: { model.setAlarm($0, for: day) })) {
                Text(toggleTitle(day))
            }
            .tint(Palette.accent)
            .sensoryFeedback(.selection, trigger: day.occurrence != nil)
            Label {
                Text(status.text)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: status.symbol)
            }
            .font(.footnote)
            .foregroundStyle(status.isWarning ? Palette.warningText : Palette.textSecondary)
        }
    }

    /// "Morgen wecken", "Heute wecken".
    private func toggleTitle(_ day: AlarmDay) -> String {
        let clock = model.clock
        let relative = AlarmPlanner.relativeDay(day.wakeDay, now: model.now, clock: clock)
        let offset = clock.daysBetween(clock.day(model.now), day.wakeDay)
        return offset <= 1 ? "\(relative) wecken" : "Am \(relative) wecken"
    }
}

// MARK: - Night button

/// The big "Ins Bett" / "Ich bin wach" button: the primary action (actionFill with actionForeground).
struct WatchNightButton: View {
    @Environment(WatchModel.self) private var model
    let openNightStart: Date?
    @State private var taps = 0

    var body: some View {
        let isUp = openNightStart != nil || model.alarm.isAlarmActive
        Button {
            taps += 1
            if isUp { model.wakeUp() } else { model.goingToBed() }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isUp ? "sun.max.fill" : "bed.double.fill")
                    .font(.title3)
                Text(isUp ? "Ich bin wach" : "Ins Bett")
                    .font(.headline)
                Text(subtitle(isUp: isUp))
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(.borderedProminent)
        .tint(Palette.actionFill)
        .foregroundStyle(Palette.actionForeground)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .sensoryFeedback(isUp ? .start : .stop, trigger: taps)
        .accessibilityHint(isUp ? "Beendet die Nacht" : "Startet die Nacht – Serena misst, wie lange du zum Einschlafen brauchst")
    }

    private func subtitle(isUp: Bool) -> String {
        let clock = model.clock
        if model.alarm.isAlarmActive { return "Stoppt den Wecker" }
        if let start = openNightStart { return "Im Bett seit \(SerenaFormat.clock(start, clock: clock))" }
        if let lightsOut = model.brief?.tonight?.lightsOutAt, lightsOut > model.now.addingTimeInterval(-3 * 3600) {
            return "Licht aus \(SerenaFormat.clock(lightsOut, clock: clock))"
        }
        return "Nacht starten"
    }
}

// MARK: - Last night

/// Last night from the brief: score ring, rating word, time asleep and the story's headline (all from Core).
struct WatchLastNightRow: View {
    let lastNight: SerenaBrief.LastNight

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                WatchScoreRing(score: lastNight.score, size: 50)
                VStack(alignment: .leading, spacing: 1) {
                    Text(lastNight.label ?? "Schlafwert")
                        .font(.headline)
                        .foregroundStyle(lastNight.score.map { Palette.score($0) } ?? Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SerenaFormat.duration(lastNight.asleepMinutes))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                    Text("Geschlafen")
                        .font(.caption2)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            if let headline = lastNight.headline {
                Text(headline)
                    .font(.footnote)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small score ring with the number inside (design system ring).
struct WatchScoreRing: View {
    let score: Int?
    var size: CGFloat = 50

    var body: some View {
        ZStack {
            // Still: the watch is mostly looked at in the dark.
            ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0), lineWidth: size * 0.12,
                      animated: false)
            Text(number)
                .font(.system(size: size * 0.34, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    private var number: String {
        guard let score else { return "–" }
        return "\(score)"
    }

    private var spoken: String {
        guard let score else { return "Noch kein Schlafwert" }
        return "Schlafwert \(score)"
    }
}

#Preview {
    let model = WatchModel.preview()
    NavigationStack {
        WatchHomeView()
    }
    .environment(model)
    .modelContainer(model.container)
}
