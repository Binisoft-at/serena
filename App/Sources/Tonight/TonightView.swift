import SwiftUI
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

/// The Tonight tab ("Heute Nacht", home): the night sky with tonight's plan, the next alarm and the night
/// button, the bedtime planner with its 24-hour dial, last night at a glance, tonight's habits and the
/// program of the day.
struct TonightView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                TonightHero()
                VStack(spacing: 16) {
                    if !app.analysis.healthAsked {
                        TonightHealthCard()
                    }
                    TonightPlanCard()
                    TonightLastNightCard()
                    TonightHabitsCard()
                    TonightProgramCard()
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        .background(SerenaBackground())
        .refreshable {
            await app.analysis.refresh()
        }
        .navigationTitle("Heute Nacht")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.sheet = .settings
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    app.sheet = .alarms
                } label: {
                    Label("Wecker", systemImage: "alarm")
                }
                Button {
                    app.sheet = .create
                } label: {
                    Label("Neu", systemImage: "plus")
                }
            }
        }
    }
}

// MARK: - Hero

/// The night sky with what's next tonight, the alarm pill and the big night button.
private struct TonightHero: View {
    @Environment(AppModel.self) private var app
    /// One condition keeps the predicate cheap for the type checker (as in `NightAccessory`); the rest is
    /// filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var openNights: [Night]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(spacing: 18) {
                if let start = openStart(now: context.date) {
                    TonightGoodNight(start: start, now: context.date)
                } else {
                    TonightUpNext(now: context.date)
                }
                TonightAlarmPill(now: context.date)
                if app.alarms.needsPermission {
                    TonightPermissionHint()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 44)
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .top) {
            NightSky(height: 520)
                .ignoresSafeArea(edges: .top)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: openNights.filter { $0.deletedAt == nil }.count)
    }

    /// The night in progress (started in the last 18 hours).
    private func openStart(now: Date) -> Date? {
        for night in openNights where night.deletedAt == nil {
            if let start = night.inBedAt, start <= now, now.timeIntervalSince(start) < 18 * 3600 { return start }
        }
        return nil
    }
}

/// Before bed: "Abendroutine ab 22:10", lights out and wake-up, and "Ins Bett".
private struct TonightUpNext: View {
    let now: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        let tonight = app.analysis.tonight
        let bedtime = tonight?.bedtime
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text(headline(bedtime, clock: clock))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
                if let detail = detail(tonight, clock: clock) {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSoft)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                }
            }
            .accessibilityElement(children: .combine)
            Button {
                app.goingToBed()
            } label: {
                Label("Ins Bett", systemImage: "bed.double.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: 320)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
            .accessibilityHint("Startet die Nacht. Serena misst, wie lange du zum Einschlafen brauchst.")
            Text("Tippe, wenn du das Licht ausmachst.")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
        }
    }

    private func headline(_ bedtime: BedtimeRecommendation?, clock: DayClock) -> String {
        guard let bedtime else { return "Heute Nacht" }
        if now < bedtime.windDownAt {
            return "Abendroutine ab \(SerenaFormat.clock(bedtime.windDownAt, clock: clock))"
        }
        if now < bedtime.lightsOut {
            return "Zeit für deine Abendroutine"
        }
        if now < bedtime.wake {
            return "Zeit zu schlafen"
        }
        return "Heute Nacht"
    }

    private func detail(_ tonight: TonightOutlook?, clock: DayClock) -> String? {
        guard let tonight else { return nil }
        var parts: [String] = []
        if let bedtime = tonight.bedtime {
            parts.append("Licht aus \(SerenaFormat.clock(bedtime.lightsOut, clock: clock))")
        }
        parts.append("Aufwachen \(SerenaFormat.clock(tonight.plan.wake))")
        return parts.joined(separator: " · ")
    }
}

/// While a night runs: "Gute Nacht", in bed since, and "Ich bin wach".
private struct TonightGoodNight: View {
    let start: Date
    let now: Date
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clock = app.analysis.clock
        VStack(spacing: 14) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Palette.moonGlow)
                .symbolEffect(.pulse, options: .repeating.speed(0.3), isActive: !reduceMotion)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Gute Nacht")
                    .font(.system(.title, design: .rounded).weight(.bold))
                Text("Im Bett seit \(SerenaFormat.clock(start, clock: clock)) · \(SerenaFormat.duration(now.timeIntervalSince(start) / 60))")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Button {
                app.wakeUp()
            } label: {
                Label("Ich bin wach", systemImage: "sun.max.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: 320)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Palette.temperature)
            .foregroundStyle(Color.black.opacity(0.85))
            .accessibilityHint("Beendet die Nacht und öffnet den Morgen-Check-in.")
        }
    }
}

/// "Morgen · Wecker 06:45 · Weckfenster 06:20–06:45" – opens the alarm screen.
private struct TonightAlarmPill: View {
    let now: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let clock = app.analysis.clock
        Button {
            app.sheet = .alarms
        } label: {
            HStack(spacing: 10) {
                Image(systemName: app.alarms.nextAlarm == nil ? "alarm" : "alarm.fill")
                    .foregroundStyle(Palette.moon)
                    .accessibilityHidden(true)
                if let next = app.alarms.nextAlarm {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(AlarmPlanner.relativeDay(next.wakeDay, now: now, clock: clock)) · Wecker \(SerenaFormat.clock(next.wakeAt, clock: clock))")
                            .font(.subheadline.weight(.semibold))
                        if let smart = next.smartWindowStart {
                            Text("Weckfenster \(SerenaFormat.clock(smart, clock: clock))–\(SerenaFormat.clock(next.wakeAt, clock: clock))")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSoft)
                        }
                    }
                    .monospacedDigit()
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kein Wecker gestellt")
                            .font(.subheadline.weight(.semibold))
                        Text("Tippe, um einen Wecker zu stellen")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Wecker")
    }
}

/// The iPhone should ring but may not yet.
private struct TonightPermissionHint: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if app.alarms.isDenied {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } else {
                Task { _ = await app.alarms.requestAuthorization() }
            }
        } label: {
            Label(app.alarms.isDenied ? "iPhone-Wecker in den Einstellungen erlauben" : "iPhone-Wecker erlauben",
                  systemImage: "exclamationmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.awake)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Damit dein iPhone auch im Stumm- und Fokusmodus klingelt.")
    }
}
