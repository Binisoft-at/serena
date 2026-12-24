import SwiftUI
import SerenaCore

/// What the Heute card shows at a moment: the part of the day (Core's `BuddyPhase`), the card's mode and the
/// Buddy's line (Core's `BuddyMessage`). Built from plain values once per minute, so every card on Heute
/// agrees on the phase.
struct TonightNow {
    enum Mode: Equatable {
        /// A night is open ("Ins Bett" tapped): „Gute Nacht“, nothing else.
        case goodNight(since: Date)
        /// After lights-out or before 05:00 without an open night.
        case night
        /// From an hour before the wind-down (18:00 without a plan) until the night.
        case evening(done: Bool)
        /// After waking, with last night complete.
        case morning(wakeDay: String)
        /// After waking, last night missing, incomplete or only "in bed".
        case incomplete(wakeDay: String, text: String)
        /// Noon until the evening.
        case day
        /// No night yet.
        case empty
    }

    let now: Date
    let clock: DayClock
    let phase: BuddyPhase
    let mode: Mode
    let context: BuddyContext
    let presence: BuddyPresence
    /// What the Buddy says now (nil: nothing, or "Leise").
    let message: BuddyMessage?
    /// The night „Schlafnotiz hinzufügen“ adds to: this morning's in the morning, else nil (the app picks the
    /// latest night).
    let noteDay: String?
    /// The night whose saved note the card confirms.
    let shownNoteDay: String?
    let tonight: TonightOutlook?
    /// How much of the score Heute shows (Core's `HomeScoreStyle`): everything in the morning and the daytime,
    /// nothing from the evening start, at night or while a night is open (the decision of 22 Dec 2026).
    let style: HomeScoreStyle
    /// The night the score cards are about, in `.full` style only: this morning's in `.morning`; the newest
    /// scored night of the last week (`HomeScore.maximumAgeDays`) in `.day` and `.incomplete`. nil otherwise,
    /// so an old night never stands on Heute as if it were last night.
    let scoreDay: String?
    /// The coach of the recent nights (`ScoreCoach.coach`), in the evening (its calm step) and in `.full`
    /// style (the tip „Für heute Nacht“): one value for both, so whatever shapes the coach shapes both.
    let coaching: ScoreCoaching?

    /// The card is the score hero: the dial with last night's score in `.morning`, and in `.day` while a
    /// scored night of the last week is there.
    var heroDay: String? {
        switch mode {
        case .morning, .day: scoreDay
        case .goodNight, .night, .evening, .incomplete, .empty: nil
        }
    }

    /// The card offers „Abendroutine öffnen“ itself (otherwise the plan card does). The score hero doesn't:
    /// in the daytime the routine moves to the plan card's row.
    var offersRoutine: Bool {
        switch mode {
        case .night, .evening, .empty: true
        case .day: heroDay == nil
        case .goodNight, .morning, .incomplete: false
        }
    }

    /// The score cards below the Heute card („Warum“, „Deine Nacht“, „Verlauf“): `.full` style, with nights,
    /// in the morning and the daytime modes only.
    var showsScoreCards: Bool {
        guard style.showsScore else { return false }
        switch mode {
        case .morning, .day, .incomplete: return true
        case .goodNight, .night, .evening, .empty: return false
        }
    }

    /// "Ins Bett" was tapped and the night is still open.
    var isOpenNight: Bool {
        if case .goodNight = mode { return true }
        return false
    }

    /// The figure may move (a tilt on appearance) only in the daytime.
    var isDaytime: Bool { phase == .morning || phase == .day }

    /// Nothing celebrates at night: not in the night phase, not after lights-out, not during an open night.
    var isNight: Bool {
        if phase == .night || isOpenNight { return true }
        if let lightsOut = context.lightsOutAt, lightsOut <= now, now.timeIntervalSince(lightsOut) < BuddyPhase.reach {
            return true
        }
        return false
    }

    /// Builds the moment from the app's state.
    /// - Parameters:
    ///   - openSince: "Ins Bett" of the night still open (the card's own query, so it updates at once).
    ///   - windDownChecked: the habit „Abendroutine“ is ticked for tonight.
    @MainActor
    static func make(app: AppModel, now: Date, openSince: Date?, windDownChecked: (String) -> Bool,
                     memory: BuddyMemory) -> TonightNow {
        let store = app.analysis
        let clock = store.clock
        let settings = app.settings.value
        let today = clock.day(now)
        let tonight = store.tonight
        let bedtime = tonight?.bedtime
        let latest = store.latest

        var lastNight: BuddyContext.LastNight?
        if let pending = store.analysis?.latestInBedOnly {
            lastNight = BuddyContext.LastNight(wakeDay: pending.wakeDay, isComplete: false,
                                               inBedOnlySource: pending.source.displayName)
        } else if let latest {
            lastNight = BuddyContext.LastNight(wakeDay: latest.wakeDay,
                                               isComplete: latest.metrics != nil && latest.score != nil,
                                               headline: store.story(latest.wakeDay)?.headline)
        }

        // The latest wake-up: an "Ich bin wach" tap or the end of the latest measured night.
        let diaryWoke = store.logs.values.compactMap(\.wokeAt).filter { $0 <= now }.max()
        let measuredWoke = latest?.metrics?.finalWake
        let wokeAt = [diaryWoke, measuredWoke].compactMap { $0 }.filter { $0 <= now }.max()

        // Tonight's evening routine: the habit when it is on, else the sheet's „Abendroutine erledigt“.
        let routineDay = clock.nightDay(for: now)
        let windDownDone = settings.enabledHabits.contains(HabitCatalog.windDown)
            ? windDownChecked(routineDay)
            : memory.isEveningRoutineDone(wakeDay: routineDay)

        var context = BuddyContext(now: now, clock: clock, openNightSince: openSince, hasNights: store.hasNights,
                                   healthConnected: store.healthConnected, lastRefresh: store.lastRefresh,
                                   lastNight: lastNight, windDownAt: bedtime?.windDownAt,
                                   lightsOutAt: bedtime?.lightsOut, wokeAt: wokeAt, windDownDone: windDownDone,
                                   daysSinceLastOpen: memory.daysSinceLastOpen(today: today))
        let phase = context.phase
        let style = HomeScoreStyle.style(phase: phase, isOpenNight: openSince != nil)
        // The coach once per minute, only where it speaks: the evening line and the daytime tip.
        let coaching: ScoreCoaching? = phase == .evening || style.showsScore
            ? store.analysis.flatMap { ScoreCoach.coach($0, clock: clock) } : nil
        if phase == .evening {
            // One evening voice: the top lever's step, without points or debt (Core checks it is calm).
            context.eveningAction = coaching?.eveningText
        }
        // The Buddy's report line (the report day's "Dein Wochenbericht ist da." or the day's trend sentence),
        // before the message is picked. Daytime only: nil in every other phase, and Core checks it again.
        context.reportLine = app.reports.buddyLine(phase: phase, now: now)
        let presence = settings.buddyPresence
        let message = BuddyMessage.message(for: context, presence: presence)

        let mode: Mode
        if let openSince {
            mode = .goodNight(since: openSince)
        } else if !store.hasNights, lastNight == nil {
            mode = .empty
        } else {
            switch phase {
            case .night:
                mode = .night
            case .evening:
                mode = .evening(done: windDownDone)
            case .day:
                mode = .day
            case .morning:
                if let lastNight, lastNight.wakeDay == today, lastNight.isComplete {
                    mode = .morning(wakeDay: today)
                } else {
                    let source = lastNight?.wakeDay == today ? lastNight?.inBedOnlySource : nil
                    mode = .incomplete(wakeDay: today,
                                       text: source.map { BuddyCopy.inBedOnly(source: $0) } ?? BuddyCopy.incomplete)
                }
            }
        }

        let noteDay: String?
        let shownNoteDay: String?
        switch mode {
        case .morning(let day), .incomplete(let day, _):
            noteDay = day
            shownNoteDay = day
        case .evening, .day, .night:
            noteDay = nil
            let diaryDay = store.logs.keys.filter { $0 <= today }.max()
            shownNoteDay = [latest?.wakeDay, diaryDay].compactMap { $0 }.max()
        case .goodNight, .empty:
            noteDay = nil
            shownNoteDay = nil
        }

        // The night of the score cards: this morning's, else the newest scored night of the last week.
        var scoreDay: String?
        if style.showsScore {
            switch mode {
            case .morning(let day):
                scoreDay = day
            case .day, .incomplete:
                scoreDay = store.days.first { day in
                    store.night(day)?.score != nil && HomeScore.eyebrow(wakeDay: day, today: today, clock: clock) != nil
                }
            case .goodNight, .night, .evening, .empty:
                scoreDay = nil
            }
        }

        return TonightNow(now: now, clock: clock, phase: phase, mode: mode, context: context, presence: presence,
                          message: message, noteDay: noteDay, shownNoteDay: shownNoteDay, tonight: tonight,
                          style: style, scoreDay: scoreDay, coaching: coaching)
    }
}

/// One button of the Heute card.
struct TonightAction: Identifiable {
    enum Kind {
        /// Filled in actionFill: at most one per card.
        case primary
        /// Bordered.
        case secondary
    }

    /// Also what the Buddy's own button is compared with, so the row never repeats a card button.
    let id: String
    let title: String
    var symbol: String?
    var kind: Kind = .secondary
    var hint: String?
    let perform: () -> Void
}

/// The top of Heute: what matters now, in a plain card. The work layer – title, times in tabular numerals and
/// the actions – is always there; the Buddy's row joins it unless the Buddy is „Leise“. Nothing here waits for
/// a Buddy interaction: „Abendroutine öffnen“ and „Schlafnotiz hinzufügen“ are plain buttons.
///
/// In the morning and the daytime (`TonightNow.heroDay`) the card is the score hero: „Letzte Nacht“ (or the
/// night's day), the Schlafwert dial, the night's headline and one line with sleep, times and source. From the
/// evening on it never names a score.
struct TonightNowCard: View {
    let state: TonightNow

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var tilt: Double = 0
    @State private var scale: CGFloat = 1
    /// The night whose note was just saved (the store confirmed it: `serenaSleepNoteSaved`).
    @State private var savedNote: String?

    private var memory: BuddyMemory { BuddyMemory.of(app) }

    var body: some View {
        let actions = self.actions
        let row = buddyRow(actions: actions)
        VStack(alignment: .leading, spacing: Spacing.item + 4) {
            header
            if let text = stateText {
                stateRow(text)
            }
            if showsStale {
                staleRow(showsFigure: stateText == nil)
            }
            if let day = savedNoteDay {
                savedNoteRow(day)
            }
            TonightActionStack(actions: actions)
            if let row {
                Divider().overlay(Palette.divider)
                BuddyRow(text: row.text, note: row.note, actionTitle: row.actionTitle, action: row.action,
                         showsFigure: row.showsFigure, tilt: tilt, scale: scale, onClose: row.onClose,
                         onFigureAppear: { tiltOnce() })
            }
        }
        .serenaCard()
        .onReceive(NotificationCenter.default.publisher(for: .serenaSleepNoteSaved)) { notification in
            guard let day = notification.object as? String else { return }
            savedNote = day
            celebrate()
        }
    }

    // MARK: Work layer

    @ViewBuilder
    private var header: some View {
        if let day = state.heroDay, let night = app.analysis.night(day), let score = night.score {
            hero(day: day, night: night, score: score)
        } else {
            plainHeader
        }
    }

    /// The score hero: eyebrow, the dial (a tap opens the night), the night's headline and its line. The ring
    /// fills once in the daytime (never under Reduce Motion, which `ScoreRing` checks itself).
    private func hero(day: String, night: NightAnalysis, score: SleepScore) -> some View {
        let clock = state.clock
        let story = app.analysis.story(day)
        return VStack(spacing: Spacing.tight) {
            if let eyebrow = HomeScore.eyebrow(wakeDay: day, today: state.context.today, clock: clock) {
                Text(eyebrow)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityAddTraits(.isHeader)
            }
            Button {
                app.present(.nightDetail(day))
            } label: {
                ScoreDial(score: score.score, caption: score.label.title, size: 168, animated: state.isDaytime)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(HomeScore.accessibilityLabel(score))
            .accessibilityHint("Öffnet die Details der Nacht.")
            .padding(.vertical, 4)
            VStack(spacing: 4) {
                if let story {
                    Label {
                        Text(story.headline)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: story.mood.symbol)
                            .foregroundStyle(story.mood.color)
                    }
                } else {
                    Text("Guten Morgen")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Palette.textPrimary)
                }
                if let line = HomeScore.heroLine(night, clock: clock) {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var plainHeader: some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            if state.isOpenNight {
                // Still at night: no pulse, no glow.
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.textSecondary)
                }
                if let title {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if let line {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var eyebrow: String? {
        switch state.mode {
        case .evening: "Heute Nacht"
        case .morning, .incomplete: "Letzte Nacht"
        case .goodNight, .night, .day, .empty: nil
        }
    }

    private var title: String? {
        let clock = state.clock
        let bedtime = state.tonight?.bedtime
        switch state.mode {
        case .goodNight:
            return "Gute Nacht"
        case .night:
            return "Heute Nacht"
        case .evening(let done):
            if done { return "Abendroutine erledigt" }
            if let bedtime, state.now < bedtime.windDownAt {
                return "Abendroutine ab \(SerenaFormat.clock(bedtime.windDownAt, clock: clock))"
            }
            return "Zeit für deine Abendroutine"
        case .morning(let day):
            return app.analysis.story(day)?.headline ?? "Guten Morgen"
        case .incomplete:
            return "Guten Morgen"
        case .day:
            return "Heute Abend"
        case .empty:
            return nil
        }
    }

    /// Times in tabular numerals: "Licht aus 22:30 · Wecker 06:45".
    private var line: String? {
        let clock = state.clock
        let bedtime = state.tonight?.bedtime
        switch state.mode {
        case .goodNight(let since):
            return "Im Bett seit \(SerenaFormat.clock(since, clock: clock)) · "
                + SerenaFormat.duration(max(0, state.now.timeIntervalSince(since)) / 60)
        case .night:
            return lightsOutAndWake(withWake: true)
        case .evening(let done):
            return lightsOutAndWake(withWake: !done)
        case .morning(let day):
            // Only when the hero can't show (no night to read): the sleep, its time span and the source.
            return app.analysis.night(day).flatMap { HomeScore.heroLine($0, clock: clock) }
        case .incomplete:
            return nil
        case .day, .empty:
            guard let bedtime else { return nil }
            return "Abendroutine ab \(SerenaFormat.clock(bedtime.windDownAt, clock: clock)) · "
                + "Licht aus \(SerenaFormat.clock(bedtime.lightsOut, clock: clock))"
        }
    }

    private func lightsOutAndWake(withWake: Bool) -> String? {
        let clock = state.clock
        var parts: [String] = []
        if let bedtime = state.tonight?.bedtime {
            parts.append("Licht aus \(SerenaFormat.clock(bedtime.lightsOut, clock: clock))")
        }
        if withWake, let tonight = state.tonight {
            let plan = app.settings.value.plan(wakeDay: tonight.wakeDay, clock: clock)
            parts.append(plan.alarmOn ? "Wecker \(SerenaFormat.clock(plan.wake))" : "Aufwachen \(SerenaFormat.clock(plan.wake))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The screen's own text for an empty or incomplete night – in every presence, „Leise“ included.
    private var stateText: String? {
        switch state.mode {
        case .empty: BuddyMessage.empty.text
        case .incomplete(_, let text): text
        default: nil
        }
    }

    /// Apple Health wasn't read for over 12 hours: the card says so itself, in every presence („Leise“
    /// included), so old data never looks current. Not at night, when the card stays quiet.
    private var showsStale: Bool {
        guard state.context.isStale else { return false }
        switch state.mode {
        case .goodNight, .night: return false
        case .evening, .morning, .incomplete, .day, .empty: return true
        }
    }

    /// The card has its own state text (with the figure beside it): the Buddy row then goes without one.
    private var hasStateRow: Bool { stateText != nil || showsStale }

    /// „Die angezeigten Daten sind noch nicht aktuell …“ and „Datenstand ansehen“ (Settings).
    private func staleRow(showsFigure: Bool) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            stateRow(BuddyCopy.stale, showsFigure: showsFigure)
            Button {
                app.sheet = .settings
            } label: {
                Text(BuddyAction.showDataStatus.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: Spacing.touch, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Einstellungen mit dem Stand deiner Daten.")
        }
    }

    /// The state text with the figure beside it (the Buddy row then goes without one: one anchor per screen).
    /// „Leise“ and the night hide the figure; the text stays.
    private func stateRow(_ text: String, showsFigure: Bool = true) -> some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            if showsFigure, state.presence != .quiet, state.phase != .night {
                BuddyAnchorFigure(tilt: tilt, scale: scale)
                    .onAppear { tiltOnce() }
            }
            Text(text)
                .font(.body)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Actions

    private var actions: [TonightAction] {
        var list: [TonightAction] = []
        let routine = TonightAction(id: "routine", title: "Abendroutine öffnen", symbol: "moon.haze",
                                    hint: "Zeiten, Schritte, eine ruhige Anleitung und Klänge für deinen Abend.") {
            app.openEveningRoutine()
        }
        let noteDay = state.noteDay
        let note = TonightAction(id: "note", title: hasNote ? "Schlafnotiz bearbeiten" : "Schlafnotiz hinzufügen",
                                 symbol: "square.and.pencil", hint: "Eine kurze Notiz zur letzten Nacht.") {
            app.addSleepNote(wakeDay: noteDay)
        }
        switch state.mode {
        case .goodNight:
            list.append(TonightAction(id: "wake", title: "Ich bin wach", symbol: "sun.max", kind: .primary,
                                      hint: "Beendet die Nacht und öffnet den Morgen-Check-in.") {
                app.wakeUp()
            })
            return list
        case .night:
            list += [routine, note]
        case .evening(let done):
            var main = routine
            main.kind = done ? .secondary : .primary
            list += [main, note]
        case .morning(let day):
            list.append(details(day, kind: .primary))
            list.append(note)
        case .incomplete(let day, _):
            list.append(TonightAction(id: "complete", title: "Angaben ergänzen", symbol: "square.and.pencil",
                                      kind: .primary, hint: "Trag die Nacht ein oder ergänze deinen Check-in.") {
                complete(day)
            })
            list.append(note)
        case .day:
            if let day = state.heroDay {
                // The daytime hero: the night first, the routine waits in the plan card.
                list += [details(day, kind: .secondary), note]
            } else {
                list += [routine, note]
            }
        case .empty:
            var main = routine
            main.kind = .primary
            list.append(main)
            list.append(TonightAction(id: "addNight", title: "Nacht eintragen", symbol: "moon",
                                      hint: "Schlafens- und Aufwachzeit von Hand.") {
                app.sheet = .editNight(nil)
            })
        }
        // On iPad and Mac the bottom accessory may be hidden: „Ins Bett“ stays reachable on the card.
        if horizontalSizeClass == .regular {
            list.append(TonightAction(id: "bed", title: "Ins Bett", symbol: "bed.double",
                                      hint: "Startet die Nacht. Serena misst, wie lange du zum Einschlafen brauchst.") {
                app.goingToBed()
            })
        }
        return list
    }

    /// „Details ansehen“: the night's detail.
    private func details(_ day: String, kind: TonightAction.Kind) -> TonightAction {
        TonightAction(id: "details", title: "Details ansehen", symbol: "chart.bar.xaxis", kind: kind,
                      hint: "Öffnet die Details der Nacht.") {
            app.present(.nightDetail(day))
        }
    }

    /// „Angaben ergänzen“: the check-in when the diary has the night's times, else the night editor for that
    /// morning – it starts from the plan, never from Apple Health's times (those stay on this device).
    private func complete(_ day: String) {
        if let log = app.analysis.log(day), log.sleepStart != nil {
            app.sheet = .checkIn(day)
        } else {
            app.sheet = .editNight(day)
        }
    }

    /// The button id a Buddy action repeats, if the card already has it.
    private static func actionID(_ action: BuddyAction) -> String {
        switch action {
        case .openRoutine: "routine"
        case .addNote: "note"
        case .showNight: "details"
        case .completeNight: "complete"
        case .showDataStatus, .openSettings: "settings"
        case .addNight: "addNight"
        case .showReport: "report"
        }
    }

    private func perform(_ action: BuddyAction) {
        switch action {
        case .openRoutine:
            app.openEveningRoutine()
        case .addNote(let day):
            app.addSleepNote(wakeDay: day)
        case .showNight(let day):
            app.sheet = .nightDetail(day)
        case .completeNight(let day):
            complete(day)
        case .showDataStatus, .openSettings:
            app.sheet = .settings
        case .addNight:
            app.sheet = .editNight(nil)
        case .showReport:
            // The 7-day Bericht; opening it marks the report as seen, so the report day's line goes.
            app.openReport(.days)
        }
    }

    // MARK: Saved note („Ansehen“)

    private var hasNote: Bool {
        let day = state.noteDay ?? state.shownNoteDay
        guard let day, let log = app.analysis.log(day) else { return false }
        return !log.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The night of a note saved in this session, while the card is about that night (not at night: then the
    /// card is quiet).
    private var savedNoteDay: String? {
        guard !state.isNight, let savedNote else { return nil }
        let shown = state.noteDay ?? state.shownNoteDay
        return savedNote == shown ? savedNote : nil
    }

    /// Side by side; stacked at the accessibility sizes, where „Ansehen“ would leave the message only a narrow
    /// column.
    private func savedNoteRow(_ day: String) -> some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.tight))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(Palette.successText)
                    .accessibilityHidden(true)
                Text(BuddyCopy.noteSaved)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !stacked {
                Spacer(minLength: Spacing.tight)
            }
            Button {
                if app.analysis.night(day) != nil {
                    app.sheet = .nightDetail(day)
                } else {
                    app.addSleepNote(wakeDay: day)
                }
            } label: {
                Text("Ansehen")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Zeigt die Nacht mit deiner Notiz.")
        }
    }

    // MARK: Buddy row

    private struct RowContent {
        var text: String
        var note: String?
        var actionTitle: String?
        var action: (() -> Void)?
        var showsFigure: Bool
        var onClose: () -> Void
    }

    /// The Buddy's row: a proactive line (stale data, the morning offer, re-entry, the evening, the day's
    /// preview) – or once, after three closes in a week, the hint that the Buddy can be quieter. Never at
    /// night, never in „Leise“; empty and incomplete nights use the card's own text instead.
    private func buddyRow(actions: [TonightAction]) -> RowContent? {
        guard state.presence != .quiet, state.phase != .night, !state.isOpenNight else { return nil }
        let memory = self.memory
        if memory.reduceHint == .pending {
            return RowContent(text: BuddyCopy.reduceHints, actionTitle: BuddyAction.openSettings.title,
                              action: {
                                  memory.finishReduceHint()
                                  app.sheet = .settings
                              },
                              showsFigure: !hasStateRow, onClose: { memory.finishReduceHint() })
        }
        // Empty, incomplete and stale are the card's own text (`stateText`, `showsStale`): never twice.
        guard let message = state.message, message.kind != .empty, message.kind != .incomplete,
              message.kind != .stale else { return nil }
        let key = BuddyMemory.key(day: state.context.today, phase: state.phase)
        guard !memory.isHidden(key) else { return nil }
        var content = RowContent(text: message.text, showsFigure: !hasStateRow,
                                 onClose: { memory.close(key, now: Date()) })
        if let action = message.action, !actions.contains(where: { $0.id == Self.actionID(action) }) {
            content.actionTitle = action.title
            content.action = { perform(action) }
        }
        if message.kind == .evening, message.text != BuddyCopy.evening {
            // A step from the coach comes with the reminder that how you feel decides.
            content.note = ScoreCoach.selfDetermination
        }
        return content
    }

    // MARK: Motion

    /// Daytime only, once per session with a 30-minute pause, never under Reduce Motion or in demo launches:
    /// a single small tilt (3°) of the figure, then still.
    private func tiltOnce() {
        guard !reduceMotion, !app.launch.isDemo, state.isDaytime else { return }
        let memory = self.memory
        let now = Date()
        guard memory.mayGesture(now: now) else { return }
        memory.didGesture(now: now)
        let half = Motion.gesture / 2
        withAnimation(.easeInOut(duration: half)) { tilt = 3 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(half * 1000)))
            withAnimation(.easeInOut(duration: half)) { tilt = 0 }
        }
    }

    /// A note was saved just now (the store confirmed it): the figure scales 1.0 → 1.04 → 1.0 once, within
    /// 900 ms. Never at night or after lights-out, never under Reduce Motion.
    private func celebrate() {
        guard !reduceMotion, !state.isNight else { return }
        let half = Motion.gesture / 2
        withAnimation(.easeOut(duration: half)) { scale = 1.04 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(half * 1000)))
            withAnimation(.easeIn(duration: half)) { scale = 1 }
        }
    }
}

/// The card's buttons: the primary one full width, the others side by side when they fit, else stacked.
struct TonightActionStack: View {
    let actions: [TonightAction]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let primary = actions.filter { $0.kind == .primary }
        let secondary = actions.filter { $0.kind == .secondary }
        VStack(spacing: Spacing.tight) {
            ForEach(primary) { action in
                button(action)
                    .serenaPrimaryAction()
            }
            if typeSize.isAccessibilitySize || secondary.count > 2 {
                stacked(secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.tight) {
                        ForEach(secondary) { action in
                            button(action)
                                .serenaSecondaryAction()
                        }
                    }
                    stacked(secondary)
                }
            }
        }
    }

    private func stacked(_ actions: [TonightAction]) -> some View {
        VStack(spacing: Spacing.tight) {
            ForEach(actions) { action in
                button(action)
                    .serenaSecondaryAction()
            }
        }
    }

    private func button(_ action: TonightAction) -> some View {
        Button(action: action.perform) {
            Group {
                if let symbol = action.symbol {
                    Label(action.title, systemImage: symbol)
                } else {
                    Text(action.title)
                }
            }
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .accessibilityHint(action.hint ?? "")
    }
}
