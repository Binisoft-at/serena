import SwiftUI
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

/// The Heute tab (home). The phase comes from Core (`BuddyPhase`) at `AppModel.now`, so demo launches can show any
/// part of the day; `TonightNow` turns it into the card's mode and the score style (`HomeScoreStyle`).
/// - Morning and daytime: the Heute card is the score hero (Schlafwert, headline, one line, with the Buddy's
///   row), then „Warum 82?“ (the parts of the score), „Deine Nacht“ (times, wake-ups, stages, sleep debt, how
///   you felt – with the Buddy's short question once the check-in is saved, or in the check-in button's place
///   while „Morgen-Check-in“ is off –, one calm tip) and „Verlauf“ (7 days, 30 days by week, 90 days by month;
///   its „Alle Nächte nach …“ is pushed by value, with the destination here, so the list stays open when the
///   score cards leave at the evening start or when a night begins).
/// - While this morning's night is incomplete: the card says so; the newest scored night of the last week as a
///   compact card, and „Verlauf“.
/// - Evening and night (and while a night is open): no score, no rating word, no points (decided 22 Dec 2026).
///   The card leads with the evening routine („Ins Bett“ is the bottom accessory, on iPad also on the card).
/// Always below: tonight's plan, read-only – its alarm row only opens the Wecker tab, the one place where the
/// alarm changes – then tonight's habits and the program of the day. Nothing on Heute changes a setting.
struct TonightView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// One condition keeps the predicate cheap for the type checker (as in `NightAccessory`); the rest is
    /// filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var openNights: [Night]
    @Query(filter: #Predicate<HabitLog> { $0.deletedAt == nil }) private var checks: [HabitLog]
    /// `-DemoScreen tonight-trend` scrolled to „Verlauf“ once.
    @State private var scrolledToTrend = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: app.demoNow ?? context.date)
        }
        .serenaScreen()
        .refreshable {
            await app.analysis.refresh()
        }
        .navigationTitle("Heute")
        // „Alle Nächte nach Wochen/Monaten“ (`TonightTrendCard`): on the view that is always on Heute's stack, not
        // inside the score cards, so a pushed list never pops by itself when they leave.
        .navigationDestination(for: TrendGrouping.self) { grouping in
            HistoryView(grouping: grouping)
        }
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
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.section) {
                    TonightNowCard(state: state)
                    if !app.analysis.healthAsked {
                        TonightHealthCard()
                    }
                    if state.showsScoreCards {
                        scoreCards(state, now: now)
                    }
                    TonightPlanCard(now: now, showsRoutineRow: !state.offersRoutine)
                    TonightHabitsCard(now: now, isNight: state.isNight)
                    TonightProgramCard(now: now)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.tight)
                .padding(.bottom, Spacing.section)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .task {
                await scrollToTrendIfAsked(proxy, showsTrend: state.showsScoreCards)
            }
        }
    }

    /// Morning and daytime: „Warum“ and „Deine Nacht“ for the hero's night, or the compact card for the newest
    /// scored night while this morning's is incomplete; then „Verlauf“.
    @ViewBuilder
    private func scoreCards(_ state: TonightNow, now: Date) -> some View {
        if let day = state.heroDay {
            TonightScoreWhyCard(day: day)
            let slot = question(state, day: day, now: now)
            TonightNightTopicsCard(day: day, today: state.context.today, style: state.style,
                                   tip: tip(state, day: day), question: slot?.view,
                                   questionReplacesCheckIn: slot?.replacesCheckIn ?? false)
        } else if case .incomplete = state.mode, let day = state.scoreDay, day != state.context.today {
            TonightLastNightCard(now: now, wakeDay: day)
        }
        TonightTrendCard(now: now)
            .id(TonightTrendCard.anchor)
    }

    /// The Buddy's morning question inside „Dein Gefühl“ (Heute never asks twice at once): only when the card is
    /// about today's night – the question asks about that one – and while there is a question or its "Danke, ist
    /// notiert.". nil otherwise, so „Dein Gefühl“ never stands empty. The card shows it once the check-in is saved;
    /// with „Morgen-Check-in“ off, a question of its own (not one of the check-in's quick tags, which the check-in
    /// asks) takes the check-in button's place instead (`replacesCheckIn`), as on the watch's home – otherwise an
    /// unrated night would hide it for good.
    private func question(_ state: TonightNow, day: String, now: Date) -> (view: AnyView, replacesCheckIn: Bool)? {
        guard day == state.context.today else { return nil }
        // The card's own rule for the part of the day, so it never gets a slot it leaves empty.
        let phase = app.sleepPhase(at: now)
        let service = app.buddyQuestions
        guard let offer = service.answered(.morning, phase: phase, now: now)?.offer
                ?? service.offer(.morning, phase: phase, now: now) else { return nil }
        let replacesCheckIn = !app.settings.value.morningCheckIn && !offer.inCheckIn
        return (AnyView(BuddyQuestionCard(moment: .morning, now: now)), replacesCheckIn)
    }

    /// „Für heute Nacht“: the same coaching as the Heute card's evening line (`TonightNow.coaching`).
    private func tip(_ state: TonightNow, day: String) -> HomeScore.Tip? {
        HomeScore.tip(coaching: state.coaching, score: app.analysis.night(day)?.score, style: state.style)
    }

    /// `-DemoScreen tonight-trend`: once, shortly after the screen is up, „Verlauf“ moves to the top.
    private func scrollToTrendIfAsked(_ proxy: ScrollViewProxy, showsTrend: Bool) async {
        guard app.launch.isDemo, app.launch.screen == "tonight-trend", showsTrend, !scrolledToTrend else { return }
        scrolledToTrend = true
        try? await Task.sleep(for: .milliseconds(600))
        proxy.scrollTo(TonightTrendCard.anchor, anchor: .top)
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
