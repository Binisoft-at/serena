import SwiftUI
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

/// The Heute tab (home): what matters now in a plain card (`TonightNowCard`: the evening routine, the night,
/// last night or the evening ahead, with the Buddy's row), then tonight's plan with its 24-hour dial, last night
/// at a glance (morning and daytime only: the evening has fewer charts and no rating before sleep), tonight's
/// habits and the program of the day. The phase comes from Core (`BuddyPhase`) at `AppModel.now`, so demo
/// launches can show any part of the day.
struct TonightView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// One condition keeps the predicate cheap for the type checker (as in `NightAccessory`); the rest is
    /// filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var openNights: [Night]
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: app.demoNow ?? context.date)
        }
        .serenaScreen()
        .refreshable {
            await app.analysis.refresh()
        }
        .navigationTitle("Heute")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.sheet = .settings
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.sheet = .create
                } label: {
                    Label("Neu", systemImage: "plus")
                }
            }
        }
        .onAppear(perform: registerOpen)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { registerOpen() }
        }
    }

    private func content(now: Date) -> some View {
        let state = TonightNow.make(app: app, now: now, openSince: openSince(now: now),
                                    windDownChecked: { day in
                                        checks.contains { $0.habit == HabitCatalog.windDown && $0.wakeDay == day }
                                    },
                                    memory: BuddyMemory.of(app))
        // Last night with its score ring and rating word in the daytime only. In the morning the Heute card
        // itself stands for last night (score, time span, source); in the evening and at night it waits on Nächte.
        let showsLastNight = app.analysis.latest != nil && !state.isOpenNight && state.phase == .day
        return ScrollView {
            VStack(spacing: Spacing.section) {
                TonightNowCard(state: state)
                if !app.analysis.healthAsked {
                    TonightHealthCard()
                }
                if state.showsLastNightFirst, showsLastNight {
                    TonightLastNightCard(now: now, isStill: state.isNight)
                }
                TonightPlanCard(now: now, phase: state.phase, showsRoutineRow: !state.offersRoutine)
                if !state.showsLastNightFirst, showsLastNight {
                    TonightLastNightCard(now: now, isStill: state.isNight)
                }
                TonightHabitsCard(now: now)
                TonightProgramCard(now: now)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.tight)
            .padding(.bottom, Spacing.section)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    /// The night in progress (started in the last 18 hours, not after `now`).
    private func openSince(now: Date) -> Date? {
        openNights
            .compactMap { night -> Date? in
                guard night.deletedAt == nil, night.wokeAt == nil, let start = night.inBedAt,
                      start <= now, now.timeIntervalSince(start) < 18 * 3600 else { return nil }
                return start
            }
            .max()
    }

    /// The Buddy's re-entry sentence needs the days since the previous opening.
    private func registerOpen() {
        let clock = app.analysis.clock
        BuddyMemory.of(app).registerOpen(today: clock.day(app.now), clock: clock)
    }
}

/// The iPhone should ring but may not yet.
struct TonightPermissionHint: View {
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
            Label {
                Text(app.alarms.isDenied ? "iPhone-Wecker in den Einstellungen erlauben" : "iPhone-Wecker erlauben")
                    .foregroundStyle(Palette.warningText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(Palette.warningText)
            }
            .font(.footnote.weight(.semibold))
            .frame(minHeight: Spacing.touch, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Damit dein iPhone auch im Stumm- und Fokusmodus klingelt.")
    }
}
