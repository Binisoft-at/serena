import Foundation
import Observation
import UIKit
import BinisoftKit
import SerenaCore

/// A question answered on this iPhone, for the card's "Danke, ist notiert." with „Rückgängig“. In memory only:
/// it goes at the next phase change or app launch.
struct AnsweredQuestion: Equatable {
    let offer: QuestionOffer
    let answer: QuestionAnswer
    /// "Ja" put the tag on the night (it wasn't there), so „Rückgängig“ takes it off again.
    let addedTag: Bool
    /// The part of the day it was answered in.
    let phase: BuddyPhase
}

/// The Buddy's short questions on the iPhone (`BuddyQuestions`): at most one per wake day and one a calendar day,
/// never at night, never a notification, never a wake-up sign. Core decides everything; this keeps the log up to
/// date and writes the answers. iPhone only: the log is device-only and the watch pairs with the iPhone, so an iPad
/// neither pins nor asks – its answers would never reach the iPhone's log, and the same night would be asked twice.
///
/// - Picking: at each recompute, settings change, new day and opening it prunes the log, settles open pins whose
///   re-check fails (earlier days' too, once a check-in or tag from the watch has synced) and – from 12:00 on the
///   day before – pins tomorrow's question, so the choice never depends on how that night went
///   (`BuddyQuestions.update`).
/// - Answers: "Ja" puts the tag on the night (`SerenaStore.addTag`), "Nicht mehr fragen" mutes the question in
///   the settings, and every answer goes into the device-only `QuestionLog`. Answers from the watch (`receive`)
///   only go into the log – the watch's own store already holds its "Ja" (the single writer) – and a mute from
///   there is applied here, because the watch writes no settings. The newest act on a night counts for the log: a
///   watch answer older than an answer or „Rückgängig“ on this iPhone, or one that arrives twice, changes nothing
///   there. A mute is a setting, not a night's answer: it counts unless the question was allowed again since the
///   tap (`QuestionLog.followMutes`).
/// - The AppLog notes only that something happened – never which question or which answer (a self-report).
/// - The watch gets the open morning question with the brief (`briefQuestion`), as plain German text. The brief
///   goes again when the log changed (`onLogChange`) and at the next moment the clock alone changes the
///   question (`nextBriefChange`).
///
/// Demo launches, the tour and a launch before the first unlock work on the in-memory `QuestionLogStore.practice`;
/// with demo data a question is pinned for today and tonight at once, so the cards can be seen. Nothing from
/// there reaches the watch or the real log.
@MainActor
@Observable
final class BuddyQuestionService {
    /// Answered on this iPhone in this run, per moment.
    private(set) var answered: [QuestionMoment: AnsweredQuestion] = [:]

    @ObservationIgnored let analysis: AnalysisStore
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let logStore: QuestionLogStore
    /// Demo, tour or a launch before the first unlock: the practice log, nothing to the watch.
    @ObservationIgnored let isPractice: Bool
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// What the cached context was built from.
    @ObservationIgnored private var cached: (revision: Int, settings: SerenaSettings, context: QuestionContext)?
    /// When the log was last brought up to date: the analysis, the settings and the part of the day.
    @ObservationIgnored private var lastUpdate: UpdateKey?
    @ObservationIgnored private var updateQueued = false
    /// Called on the next main-actor turn after the log changed (a pin, a drop, an answer here or from the watch,
    /// „Rückgängig“), once per turn: the watch's brief follows (`AppModel.publishBrief`). Real launches only.
    @ObservationIgnored var onLogChange: (() -> Void)?
    @ObservationIgnored private var logChangeQueued = false
    /// When „Rückgängig“ was last tapped for a wake day in this run: a watch answer given before it doesn't
    /// bring back what was taken back. In memory only – a relaunch forgets it.
    @ObservationIgnored private var undoneAt: [String: Date] = [:]

    private struct UpdateKey: Equatable {
        var revision: Int
        var settings: SerenaSettings
        /// "<day>|<am or pm>|<phase>": a new day, 12:00 and a phase change each bring the log up to date.
        var slot: String
    }

    init(analysis: AnalysisStore, settings: SettingsStore, log: QuestionLogStore, isPractice: Bool) {
        self.analysis = analysis
        self.settings = settings
        logStore = log
        self.isPractice = isPractice
    }

    var clock: DayClock { analysis.clock }

    /// The log as it is now.
    var log: QuestionLog { logStore.log }

    /// The questions run on an iPhone only (the same rule as the morning check-in offer and the watch's brief).
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// Starts following the analysis, the settings, the day and the app's openings. Call once at launch, after
    /// the analysis started. Demo launches and the tour need no call: the cards bring the log up to date. Nothing on
    /// an iPad.
    func start() {
        guard !started, isPhone else { return }
        started = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.serenaAnalysisChanged, .serenaSettingsChanged, .NSCalendarDayChanged,
                                          UIApplication.didBecomeActiveNotification]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    // MARK: Keeping the log up to date

    /// Prunes the log, settles open pins whose re-check fails and pins tomorrow's question when it is time
    /// (`BuddyQuestions.update`), after noting the settings' mutes (`followMutes`). Safe to call often: it writes
    /// only when something changed. Nothing on an iPad.
    /// - Parameter phase: the part of the day as the caller's screen has it; nil works it out (the Nächte tab's
    ///   rule).
    func refresh(now: Date = Date(), phase: BuddyPhase? = nil) {
        guard isPhone else { return }
        followMutes()
        guard let context = context() else { return }
        let phase = phase ?? self.phase(at: now)
        lastUpdate = updateKey(now: now, phase: phase)
        updateLog { log in
            var changed = BuddyQuestions.update(&log, context: context, phase: phase, now: now, clock: clock)
            // Demo data only: a launch before the first unlock keeps the real rule.
            if isPractice, analysis.isDemo {
                changed = practicePins(&log, context: context, phase: phase, now: now) || changed
            }
            return changed
        }
    }

    /// Notes the settings' muted questions in the log at the real time, so it knows when one was allowed again – in
    /// Settings, by „Rückgängig“ or on another device (`QuestionLog.followMutes`). Only bookkeeping for watch mutes:
    /// the watch's question doesn't change with it, so `onLogChange` isn't told. Not in demo launches and the tour.
    private func followMutes() {
        guard !isPractice else { return }
        let muted = settings.value.mutedQuestions
        let now = Date()
        logStore.update { $0.followMutes(muted, at: now) }
    }

    /// From a view: brings the log up to date on the next turn when the analysis, the settings or the part of
    /// the day changed since the last time (a view must not change what it reads while it is drawn).
    private func refreshSoonIfDue(now: Date, phase: BuddyPhase) {
        guard !updateQueued, lastUpdate != updateKey(now: now, phase: phase) else { return }
        updateQueued = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.updateQueued = false
            self.refresh(now: now, phase: phase)
        }
    }

    /// Changes the log (`QuestionLogStore.update`) and, when it changed, tells `onLogChange` on the next turn.
    /// Returns true when the log changed.
    @discardableResult
    private func updateLog(_ change: (inout QuestionLog) -> Bool) -> Bool {
        guard logStore.update(change) else { return false }
        if onLogChange != nil, !logChangeQueued {
            logChangeQueued = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.logChangeQueued = false
                self.onLogChange?()
            }
        }
        return true
    }

    private func updateKey(now: Date, phase: BuddyPhase) -> UpdateKey {
        let slot = clock.day(now) + (clock.hour(now) < DayClock.nightEndHour ? "|am|" : "|pm|") + phase.rawValue
        return UpdateKey(revision: analysis.revision, settings: settings.value, slot: slot)
    }

    /// Demo and tour: a question for today's morning and for tonight right away (an evening one for tonight), so
    /// the cards show without waiting a day. In the evening only tonight's: a question of today would hold the
    /// evening one back (one a calendar day). Practice data only.
    private func practicePins(_ log: inout QuestionLog, context: QuestionContext, phase: BuddyPhase, now: Date) -> Bool {
        guard context.settings.buddyQuestions else { return false }
        let today = clock.day(now)
        let tonight = clock.nightDay(for: now)
        let days = phase == .evening ? [tonight] : Set([today, tonight]).sorted()
        var changed = false
        for day in days where log.pinned(for: day) == nil {
            let candidates = BuddyQuestions.ranked(for: day, log: log, context: context, clock: clock)
            let pick = day == today ? candidates.first : candidates.first { $0.question.evening != nil }
            if let question = pick?.question {
                changed = log.pin(question.id, for: day, on: clock.day(day, adding: -1)) || changed
            }
        }
        return changed
    }

    /// The question context from the analysis, rebuilt once per recompute or settings change (the progress of
    /// each factor looks at the whole history). nil before the first analysis.
    private func context() -> QuestionContext? {
        guard let sleep = analysis.analysis else { return nil }
        let value = settings.value
        if let cached, cached.revision == analysis.revision, cached.settings == value { return cached.context }
        let topLever = ScoreCoach.coach(sleep, clock: clock)?.levers.first?.factor
        let context = QuestionContext.make(settings: value, analysis: sleep, records: Array(analysis.records.values),
                                           logs: Array(analysis.logs.values), board: analysis.impactBoard,
                                           topLever: topLever, clock: clock)
        cached = (analysis.revision, value, context)
        return context
    }

    /// The part of the day by the Nächte tab's rule (`AppModel.sleepPhase(at:)`), for updates without a view.
    private func phase(at date: Date) -> BuddyPhase {
        let bedtime = analysis.tonight?.bedtime
        let openSince = NightFlow.openNight(at: date, nights: Array(analysis.logs.values))?.inBedAt
        return BuddyPhase.phase(now: date, openNightSince: openSince, windDownAt: bedtime?.windDownAt,
                                lightsOutAt: bedtime?.lightsOut, wokeAt: analysis.latest?.metrics?.finalWake,
                                clock: clock)
    }

    // MARK: Showing

    /// The open question for a moment: in the morning and the daytime the one of today's night, in the evening the
    /// one of the coming night when it has an evening text and the day had no question yet; never at night
    /// (`BuddyQuestions.offer`). nil on an iPad.
    func offer(_ moment: QuestionMoment, phase: BuddyPhase, now: Date) -> QuestionOffer? {
        guard isPhone else { return nil }
        refreshSoonIfDue(now: now, phase: phase)
        guard let context = context() else { return nil }
        return BuddyQuestions.offer(moment, log: logStore.log, context: context, phase: phase, now: now, clock: clock)
    }

    /// The answer given on this iPhone for the moment, while its "Danke" still shows: the same part of the day and
    /// the same night as when it was given.
    func answered(_ moment: QuestionMoment, phase: BuddyPhase, now: Date) -> AnsweredQuestion? {
        guard let done = answered[moment], done.phase == phase else { return nil }
        let day = moment == .morning ? clock.day(now) : clock.nightDay(for: now)
        return done.offer.wakeDay == day ? done : nil
    }

    /// The morning question of `wakeDay` when it is one of the check-in's quick tags – for showing it inside the
    /// check-in as one highlighted tag ("Heute fragt Serena"). Choosing the tag there settles it. nil on an iPad.
    func checkInOffer(wakeDay: String, phase: BuddyPhase, now: Date) -> QuestionOffer? {
        guard isPhone, let offer = offer(.morning, phase: phase, now: now), offer.wakeDay == wakeDay,
              offer.inCheckIn else {
            return nil
        }
        return offer
    }

    /// The morning question for the watch's brief (`SerenaBrief.buddy`, WatchConnectivity only – never the widgets'
    /// brief.json): in the morning and the daytime today's open question, otherwise – and once today's is settled –
    /// the one pinned for the coming night, so the watch has it next morning even if this iPhone doesn't compute
    /// then. The watch shows it only on its morning. nil in demo launches and the tour.
    func briefQuestion(now: Date = Date()) -> BuddyBrief.Question? {
        guard !isPractice, isPhone else { return nil }
        refresh(now: now)
        guard let context = context() else { return nil }
        let phase = phase(at: now)
        if let offer = BuddyQuestions.offer(.morning, log: logStore.log, context: context, phase: phase, now: now,
                                            clock: clock),
           let question = BuddyBrief.Question(offer: offer) {
            return question
        }
        let next = clock.nightDay(for: now)
        guard case .open(let question) = BuddyQuestions.status(for: next, log: logStore.log, context: context,
                                                                clock: clock) else { return nil }
        return BuddyBrief.Question(id: question.id, wakeDay: next, text: question.morning,
                                   why: BuddyQuestions.why(question, moment: .morning, context: context))
    }

    /// When the brief's question can change by the clock alone, with no recompute or answer in between: at 12:00,
    /// when tomorrow's question is pinned, and at the start of the evening by the phase rule (`BuddyPhase.phase`:
    /// an hour before tonight's wind-down, else 18:00), when `briefQuestion` moves on from today's question to
    /// the coming night's. nil once both have passed today – the day change recomputes.
    func nextBriefChange(after now: Date) -> Date? {
        let today = clock.day(now)
        let noon = clock.date(day: today, minutes: DayClock.nightEndHour * 60)
        let evening = analysis.tonight?.bedtime?.windDownAt.addingTimeInterval(-BuddyPhase.eveningLead)
            ?? clock.date(day: today, minutes: BuddyPhase.eveningHour * 60)
        return [noon, evening].compactMap { $0 }.filter { $0 > now }.min()
    }

    // MARK: Answering

    /// An answer on this iPhone. "Ja" puts the tag on the night, "Nicht mehr fragen" mutes the question; every
    /// answer goes into the log. False when the tag couldn't be saved – then nothing else changes.
    @discardableResult
    func answer(_ answer: QuestionAnswer, to offer: QuestionOffer, phase: BuddyPhase, now: Date = Date()) -> Bool {
        var addedTag = false
        switch answer {
        case .yes:
            switch store.addTag(offer.questionID, wakeDay: offer.wakeDay) {
            case .failed: return false
            case .changed: addedTag = true
            case .unchanged: break
            }
        case .mute:
            settings.update { $0.muteQuestion(offer.questionID) }
            followMutes()
        case .no, .unsure:
            break
        }
        updateLog { $0.record(answer, questionID: offer.questionID, wakeDay: offer.wakeDay, at: now,
                              moment: offer.moment) }
        answered[offer.moment] = AnsweredQuestion(offer: offer, answer: answer, addedTag: addedTag, phase: phase)
        // Only that something was answered: the question and the answer are a self-report.
        AppLog.info("Buddy question answered", category: "buddy")
        return true
    }

    /// „Rückgängig“: the answer of that moment goes again – the tag "Ja" put on the night, a mute – and the question
    /// is open as before. False when the tag couldn't be removed.
    @discardableResult
    func undo(_ moment: QuestionMoment) -> Bool {
        guard let done = answered[moment] else { return false }
        if done.answer == .yes, done.addedTag,
           store.removeTag(done.offer.questionID, wakeDay: done.offer.wakeDay) == .failed {
            return false
        }
        if done.answer == .mute {
            let id = done.offer.questionID
            settings.update { $0.mutedQuestions.removeAll { $0 == id } }
            // Allowed again now: a mute tapped on the watch before this never comes back.
            followMutes()
        }
        updateLog { $0.undo(wakeDay: done.offer.wakeDay) }
        undoneAt[done.offer.wakeDay] = Date()
        answered[moment] = nil
        return true
    }

    /// An answer from the watch (`WatchEvent.answered`). Only the log learns of it: the watch has written its "Ja"
    /// into its own diary already, which reaches this iPhone through iCloud – writing it here again could undo
    /// another tag change of that night. A mute is applied here, because the watch writes no settings.
    ///
    /// For the log the newest act on the night counts, so a late or repeated event changes nothing there: the same
    /// answer again, a tap older than an answer given on this iPhone since, or older than „Rückgängig“ here. A mute
    /// is decided on its own (`applyWatchMute`): an answer given here since keeps the night, but never undoes the
    /// person's "Nicht mehr fragen".
    func receive(_ event: WatchEvent) {
        guard !isPractice, isPhone, let given = event.answer else { return }
        let day = event.wakeDay
        if given.answer == .mute {
            applyWatchMute(given.questionID, tappedAt: event.at)
        }
        if let undone = undoneAt[day], undone > event.at {
            AppLog.info("Buddy answer from the watch for \(day) is older than an undo here: not noted",
                        category: "buddy")
            return
        }
        let noted = updateLog { log in
            if let answeredAt = log.pinned(for: day)?.answeredAt, answeredAt > event.at { return false }
            return log.record(given.answer, questionID: given.questionID, wakeDay: day, at: event.at)
        }
        guard noted else { return }
        // Only that something was answered: the question and the answer are a self-report.
        AppLog.info("Buddy question answered on the watch", category: "buddy")
    }

    /// "Nicht mehr fragen" from the watch goes into the settings, whatever the log keeps for that night – unless the
    /// question was allowed again on or after the tap (Settings' reset or „Rückgängig“), so a late or repeated event
    /// never mutes it again (`QuestionLog.acceptsMute`). A question muted already stays as it is.
    private func applyWatchMute(_ id: String, tappedAt: Date) {
        // A reset that this run hasn't noted yet counts first.
        followMutes()
        guard !settings.value.isQuestionMuted(id), logStore.log.acceptsMute(id, tappedAt: tappedAt) else { return }
        settings.update { $0.muteQuestion(id) }
        followMutes()
        AppLog.info("Buddy question muted from the watch", category: "buddy")
    }

    private var store: SerenaStore { SerenaStore(context: analysis.context, clock: analysis.clock) }
}
