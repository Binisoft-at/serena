import Foundation

extension NightTag {
    /// The quick tags of the morning check-in on the watch (`WatchCheckInView.quickTagIDs`, same ids in the same
    /// order). A Buddy question about one of them is folded into the check-in as one highlighted tag instead of
    /// a card of its own, and a saved check-in settles it.
    public static let quickCheckInIDs = ["caffeine_late", "alcohol", "late_meal", "late_workout", "stress", "worry",
                                         "screens_late", "noise"]
}

/// One short question the Buddy may ask about a night, answered with "Ja", "Nein", "Weiß nicht" or "Nicht
/// mehr fragen". "Ja" becomes the diary tag `id` on the question's night – a self-report, never derived from
/// Health – and feeds the insights like any check-in tag. The score never sees it.
public struct BuddyQuestion: Equatable, Sendable, Identifiable {
    /// How the why-line counts what is missing.
    public enum Unit: String, Sendable {
        /// "Es fehlen noch 3 Tage mit Alkohol …" (something of the day before).
        case days
        /// "Es fehlen noch 3 Nächte mit Lärm …" (something of the night).
        case nights
    }

    /// What Apple Health measures that makes the question unnecessary.
    public enum HealthCheck: Equatable, Sendable {
        case none
        /// The day's amount (caffeine, drinks, nap minutes).
        case quantity(FactorQuantity)
        /// A recorded workout (its end time says whether it was late).
        case workouts
    }

    /// The `NightTag` id the answer "Ja" sets – also the question's id.
    public let id: String
    /// "Hast du gestern Alkohol getrunken?" – asked on the morning of the wake day.
    public let morning: String
    /// "Hast du heute Alkohol getrunken?" – asked the evening before; only for things of that same day.
    public let evening: String?
    /// For the why-line, in the dative after "mit": "Koffein am Nachmittag", "kreisenden Gedanken".
    public let subject: String
    public let unit: Unit
    /// The insight factor the answers feed (the flag where a flag covers the tag, else the tag).
    public let factor: InsightFactor
    public let health: HealthCheck
    /// Score parts the factor is linked to; a question about the top lever is preferred.
    public let levers: [SleepScore.Factor]

    public init(id: String, morning: String, evening: String?, subject: String, unit: Unit, factor: InsightFactor,
                health: HealthCheck = .none, levers: [SleepScore.Factor]) {
        self.id = id
        self.morning = morning
        self.evening = evening
        self.subject = subject
        self.unit = unit
        self.factor = factor
        self.health = health
        self.levers = levers
    }

    /// The question at a moment; nil in the evening for a question without an evening text.
    public func text(_ moment: QuestionMoment) -> String? {
        switch moment {
        case .morning: morning
        case .evening: evening
        }
    }

    /// One of the check-in's quick tags (`NightTag.quickCheckInIDs`).
    public var inCheckIn: Bool { NightTag.quickCheckInIDs.contains(id) }

    /// Apple Health sets nap minutes to 0 once it has any sleep, so a nap question is pointless then.
    public var skipsWithHealthSleep: Bool { health == .quantity(.napMinutes) }
}

/// Why a question is asked – chooses the why-line.
public enum QuestionReason: String, Sendable {
    /// The factor still needs nights with it before Serena can compare.
    case locked
    /// An early, unconfirmed hint on the impact board.
    case hint
    /// Linked to the score part that cost the most points lately.
    case lever
    /// A confirmed or settled factor, asked now and then to stay current.
    case checkUp
}

/// The open question for a moment, ready to show.
public struct QuestionOffer: Equatable, Sendable, Identifiable {
    public var questionID: String
    public var wakeDay: String
    public var moment: QuestionMoment
    public var text: String
    /// "Warum diese Frage?" – the evening line never speaks of points.
    public var why: String
    /// Shown inside the morning check-in as one highlighted quick tag ("Heute fragt Serena: …"), not as a card.
    public var inCheckIn: Bool

    public var id: String { questionID + "|" + wakeDay }

    public init(questionID: String, wakeDay: String, moment: QuestionMoment, text: String, why: String, inCheckIn: Bool) {
        self.questionID = questionID
        self.wakeDay = wakeDay
        self.moment = moment
        self.text = text
        self.why = why
        self.inCheckIn = inCheckIn
    }
}

/// Where the question of a wake day stands.
public enum QuestionStatus: Equatable, Sendable {
    /// Nothing pinned for the day.
    case none
    case open(BuddyQuestion)
    case answered(QuestionAnswer)
    /// Settled without an answer (stored, or a re-check that fails now).
    case dropped(QuestionDrop)
}

/// What the question rules look at besides the log: plain values the app has anyway.
public struct QuestionContext: Sendable {
    public var settings: SerenaSettings
    /// Serena's diary by wake day (`NightFlow.byWakeDay`): the night's tags and its check-in.
    public var diary: [String: NightLog]
    /// Apple Health's day factors by calendar day (`HealthDayRecord.factors`).
    public var healthFactors: [String: DayFactors]
    /// Wake days with a night from Apple Health.
    public var healthSleepDays: Set<String>
    /// Nights with and without each question factor (`BuddyQuestions.progress`).
    public var progress: [InsightFactorProgress]
    public var board: ImpactBoard?
    /// The score part that cost the most lately (`ScoreCoaching.levers.first?.factor`).
    public var topLever: SleepScore.Factor?

    public init(settings: SerenaSettings, diary: [String: NightLog] = [:], healthFactors: [String: DayFactors] = [:],
                healthSleepDays: Set<String> = [], progress: [InsightFactorProgress] = [], board: ImpactBoard? = nil,
                topLever: SleepScore.Factor? = nil) {
        self.settings = settings
        self.diary = diary
        self.healthFactors = healthFactors
        self.healthSleepDays = healthSleepDays
        self.progress = progress
        self.board = board
        self.topLever = topLever
    }

    /// The context from what `AnalysisStore` holds: the analysis, the cached Health records, the diary, the
    /// impact board and the coach's top lever.
    public static func make(settings: SerenaSettings, analysis: SleepAnalysis, records: [HealthDayRecord],
                            logs: [NightLog], board: ImpactBoard?, topLever: SleepScore.Factor?,
                            clock: DayClock) -> QuestionContext {
        let factors = records.compactMap(\.factors)
        return QuestionContext(
            settings: settings, diary: NightFlow.byWakeDay(logs),
            healthFactors: Dictionary(factors.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first }),
            healthSleepDays: Set(records.filter { $0.night != nil }.map(\.wakeDay)),
            progress: BuddyQuestions.progress(analysis: analysis, records: records, logs: logs, settings: settings,
                                              clock: clock),
            board: board, topLever: topLever)
    }

    /// The night of `wakeDay` has a check-in (a rating or the morning energy).
    func checkedIn(_ wakeDay: String) -> Bool {
        guard let night = diary[wakeDay] else { return false }
        return night.qualityValue != nil || (night.energy ?? 0) > 0
    }

    func tagged(_ tag: String, on wakeDay: String) -> Bool { diary[wakeDay]?.tags.contains(tag) ?? false }
}

/// The Buddy's short questions: at most one per wake day, picked and pinned the day before (from 12:00), so the
/// choice never depends on how night W went – otherwise "Ja" answers would gather on bad nights and invent
/// links. The morning re-check may only drop it (the tag is set, Health measured it, the check-in settled it,
/// the setting is off). At most one a calendar day too: the evening question waits for the morning when the day
/// already had its own (`dayHadQuestion`). Never at night, never as a notification, never a wake-up sign.
///
/// Answers are written by the device where they are given: "Ja" sets the diary tag (the watch's own store is
/// the single writer for its answers); "Nein", "Weiß nicht" and the offers live only in the iPhone's
/// `QuestionLog`; "Nicht mehr fragen" adds the id to `SerenaSettings.mutedQuestions`.
public enum BuddyQuestions {
    /// The question bank, in the order that breaks ties.
    public static let bank: [BuddyQuestion] = [
        BuddyQuestion(id: "caffeine_late", morning: "Hattest du gestern nach 14 Uhr noch Koffein?",
                      evening: "Hattest du heute nach 14 Uhr noch Koffein?", subject: "Koffein am Nachmittag", unit: .days,
                      factor: .flag(.lateCaffeine), health: .quantity(.caffeineMg), levers: [.latency, .timing]),
        BuddyQuestion(id: "alcohol", morning: "Hast du gestern Alkohol getrunken?", evening: "Hast du heute Alkohol getrunken?",
                      subject: "Alkohol", unit: .days, factor: .flag(.alcohol), health: .quantity(.alcoholDrinks),
                      levers: [.continuity, .depth]),
        BuddyQuestion(id: "late_meal", morning: "Hast du gestern spät und schwer gegessen?",
                      evening: "Hast du heute spät und schwer gegessen?", subject: "spätem Essen", unit: .days,
                      factor: .tag("late_meal"), levers: [.continuity]),
        BuddyQuestion(id: "screens_late", morning: "Warst du gestern im Bett noch am Handy oder Tablet?", evening: nil,
                      subject: "Bildschirm im Bett", unit: .nights, factor: .tag("screens_late"), levers: [.latency, .timing]),
        BuddyQuestion(id: "stress", morning: "Warst du gestern gestresst?", evening: "Warst du heute gestresst?",
                      subject: "Stress", unit: .days, factor: .tag("stress"), levers: [.latency]),
        BuddyQuestion(id: "worry", morning: "Sind dir beim Einschlafen die Gedanken im Kopf herumgekreist?", evening: nil,
                      subject: "kreisenden Gedanken", unit: .nights, factor: .tag("worry"), levers: [.latency]),
        BuddyQuestion(id: "warm_room", morning: "War es heute Nacht im Schlafzimmer zu warm?", evening: nil,
                      subject: "warmem Zimmer", unit: .nights, factor: .tag("warm_room"), levers: [.continuity]),
        BuddyQuestion(id: "noise", morning: "Hat dich heute Nacht Lärm gestört?", evening: nil, subject: "Lärm",
                      unit: .nights, factor: .tag("noise"), levers: [.continuity]),
        BuddyQuestion(id: "light", morning: "War es heute Nacht im Zimmer zu hell?", evening: nil, subject: "hellem Zimmer",
                      unit: .nights, factor: .tag("light"), levers: [.continuity]),
        BuddyQuestion(id: "nap", morning: "Hast du gestern tagsüber ein Nickerchen gemacht?",
                      evening: "Hast du heute tagsüber ein Nickerchen gemacht?", subject: "Nickerchen", unit: .days,
                      factor: .flag(.nap), health: .quantity(.napMinutes), levers: [.latency, .timing]),
        BuddyQuestion(id: "late_workout", morning: "Hast du gestern Abend intensiv trainiert?",
                      evening: "Hast du heute Abend intensiv trainiert?", subject: "spätem Training", unit: .days,
                      factor: .flag(.lateWorkout), health: .workouts, levers: [.depth]),
    ]

    public static func question(_ id: String) -> BuddyQuestion? { bank.first { $0.id == id } }

    /// The factors the bank feeds, in bank order.
    public static var factors: [InsightFactor] { bank.map(\.factor) }

    /// A question isn't asked again within this many days after it was asked.
    public static let cooldownDays = 3
    /// A confirmed factor is asked again after this many days at the earliest.
    public static let confirmedCheckUpDays = 7
    /// A compared factor without a finding is asked again after this many days at the earliest.
    public static let settledCheckUpDays = 14
    /// Health measuring a factor on this many of the 14 days before counts as tracking it.
    public static let trackedDays = 5
    /// Look-back for "tracked" and for Health sleep (nap rule).
    public static let lookbackDays = 14

    // MARK: Picking

    /// The question to pin for `wakeDay`, chosen now – only on the day before it from 12:00 (never at night),
    /// with "Kurze Fragen" on, nothing pinned yet and no pause. nil when nothing is eligible. The caller stores
    /// it with `QuestionLog.pin` (`update` does both).
    public static func pick(for wakeDay: String, log: QuestionLog, context: QuestionContext, phase: BuddyPhase,
                            now: Date, clock: DayClock) -> BuddyQuestion? {
        let today = clock.day(now)
        guard context.settings.buddyQuestions, phase != .night, clock.day(wakeDay, adding: -1) == today,
              clock.hour(now) >= DayClock.nightEndHour, log.pinned(for: wakeDay) == nil,
              log.allowsQuestions(on: wakeDay, today: today) else { return nil }
        return ranked(for: wakeDay, log: log, context: context, clock: clock).first?.question
    }

    /// A question with its priority and reason.
    public struct Candidate: Equatable, Sendable {
        public var question: BuddyQuestion
        public var priority: Int
        public var reason: QuestionReason
    }

    /// The eligible questions for `wakeDay`, highest priority first; ties keep bank order.
    ///
    /// Priority: a factor that still needs nights with it 30 (+5 when 2 or fewer are missing); an early hint
    /// 25; a confirmed factor 5, at most every 7 days; a compared factor without a finding 3, at most every 14
    /// days. +10 when it is linked to the top lever, +5 with a "Ja" in the last 30 days, −10 after 4 or more
    /// "Nein" in a row. Only priorities above 0 count.
    public static func ranked(for wakeDay: String, log: QuestionLog, context: QuestionContext,
                              clock: DayClock) -> [Candidate] {
        bank.enumerated().compactMap { index, question -> (Int, Candidate)? in
            guard eligible(question, for: wakeDay, log: log, context: context, clock: clock) else { return nil }
            let stats = log.stats(question.id)
            let since = stats.lastOffered.map { QuestionLog.days(from: $0, to: wakeDay) }
            let state = state(of: question, context: context)
            var priority: Int
            switch state.reason {
            case .locked: priority = 30 + (state.missingWith.map { $0 <= 2 } == true ? 5 : 0)
            case .hint: priority = 25
            case .checkUp, .lever:
                let confirmed = state.confirmed
                guard (since ?? .max) >= (confirmed ? confirmedCheckUpDays : settledCheckUpDays) else { return nil }
                priority = confirmed ? 5 : 3
            }
            var reason = state.reason
            if let top = context.topLever, question.levers.contains(top) {
                priority += 10
                if reason == .checkUp { reason = .lever }
            }
            if let yes = stats.lastYes, QuestionLog.days(from: yes, to: wakeDay) <= 30 { priority += 5 }
            if stats.noStreak >= 4 { priority -= 10 }
            guard priority > 0 else { return nil }
            return (index, Candidate(question: question, priority: priority, reason: reason))
        }
        .sorted { $0.1.priority != $1.1.priority ? $0.1.priority > $1.1.priority : $0.0 < $1.0 }
        .map(\.1)
    }

    /// May be pinned for `wakeDay`: not muted, the tag isn't on the night yet, no check-in settles it, Health
    /// neither measured it the day before nor tracks it, not a nap question while Health has sleep, not asked
    /// in the last `cooldownDays` days and not paused by its own answers.
    static func eligible(_ question: BuddyQuestion, for wakeDay: String, log: QuestionLog, context: QuestionContext,
                         clock: DayClock) -> Bool {
        let factorDay = clock.day(wakeDay, adding: -1)
        guard !context.settings.isQuestionMuted(question.id), !context.tagged(question.id, on: wakeDay),
              !(question.inCheckIn && context.checkedIn(wakeDay)),
              !measured(question, on: factorDay, context: context), !tracked(question, before: factorDay, context: context, clock: clock),
              !(question.skipsWithHealthSleep && hasHealthSleep(around: wakeDay, context: context, clock: clock))
        else { return false }
        if let last = log.stats(question.id).lastOffered, QuestionLog.days(from: last, to: wakeDay) <= cooldownDays {
            return false
        }
        if let resume = log.resumesOn(question.id), wakeDay < resume { return false }
        return true
    }

    /// Apple Health has the factor for `day` (the factor day, the day before the wake day).
    static func measured(_ question: BuddyQuestion, on day: String, context: QuestionContext) -> Bool {
        guard let factors = context.healthFactors[day] else { return false }
        switch question.health {
        case .none: return false
        case .quantity(let quantity): return factors.value(quantity) != nil
        case .workouts: return factors.lastWorkoutEnd != nil
        }
    }

    /// Apple Health measured the factor on at least `trackedDays` of the `lookbackDays` days before `day`.
    static func tracked(_ question: BuddyQuestion, before day: String, context: QuestionContext, clock: DayClock) -> Bool {
        guard question.health != .none else { return false }
        let count = (1...lookbackDays).filter { measured(question, on: clock.day(day, adding: -$0), context: context) }.count
        return count >= trackedDays
    }

    /// Apple Health has a night in the `lookbackDays` days up to `wakeDay`.
    static func hasHealthSleep(around wakeDay: String, context: QuestionContext, clock: DayClock) -> Bool {
        (0...lookbackDays).contains { context.healthSleepDays.contains(clock.day(wakeDay, adding: -$0)) }
    }

    /// What the data say about the question's factor: confirmed, a hint, still locked (and how many nights with
    /// it are missing), or compared without a finding.
    static func state(of question: BuddyQuestion, context: QuestionContext)
        -> (reason: QuestionReason, missingWith: Int?, confirmed: Bool) {
        let id = question.factor.id
        if context.board?.confirmed.contains(where: { $0.factor.id == id }) == true { return (.checkUp, nil, true) }
        if context.board?.hints.contains(where: { $0.factor.id == id }) == true { return (.hint, nil, false) }
        guard let progress = context.progress.first(where: { $0.factor.id == id }) else { return (.locked, nil, false) }
        if progress.missingWith > 0 { return (.locked, progress.missingWith, false) }
        return (.checkUp, nil, false)
    }

    // MARK: Showing

    /// Where the question of `wakeDay` stands: answered, dropped, open, or nothing pinned. A pin whose re-check
    /// fails now reads as dropped (`update` stores that).
    public static func status(for wakeDay: String, log: QuestionLog, context: QuestionContext,
                              clock: DayClock) -> QuestionStatus {
        guard let entry = log.pinned(for: wakeDay), let question = question(entry.questionID) else { return .none }
        if let answer = entry.answer { return .answered(answer) }
        if let dropped = entry.dropped { return .dropped(dropped) }
        if let reason = dropReason(question, wakeDay: wakeDay, context: context, clock: clock) { return .dropped(reason) }
        return .open(question)
    }

    /// The morning re-check: the only reasons a pinned question goes away unanswered.
    static func dropReason(_ question: BuddyQuestion, wakeDay: String, context: QuestionContext,
                           clock: DayClock) -> QuestionDrop? {
        if !context.settings.buddyQuestions || context.settings.isQuestionMuted(question.id) { return .off }
        return settledReason(question, wakeDay: wakeDay, context: context, clock: clock)
    }

    /// What the data settle on their own: the tag is on the night, a check-in covers a quick tag, Health measured
    /// it. The settings play no part, so a later change there never rewrites a past day.
    static func settledReason(_ question: BuddyQuestion, wakeDay: String, context: QuestionContext,
                              clock: DayClock) -> QuestionDrop? {
        if context.tagged(question.id, on: wakeDay) { return .tagged }
        if question.inCheckIn && context.checkedIn(wakeDay) { return .checkIn }
        if measured(question, on: clock.day(wakeDay, adding: -1), context: context) { return .measured }
        return nil
    }

    /// The calendar day `day` already had its own question – the one of wake day `day`: still open, answered that
    /// day (or later), or settled that day by the person's own check-in or tag. Room is left by a day without a
    /// pin, one Health or the settings settled, and one answered the evening before (`moment == .evening`). Keeps
    /// it at one question a calendar day: the evening question of the coming night waits for its morning then.
    public static func dayHadQuestion(_ day: String, log: QuestionLog, context: QuestionContext,
                                      clock: DayClock) -> Bool {
        guard let entry = log.pinned(for: day) else { return false }
        func onTheDay(_ date: Date?) -> Bool { date.map { clock.day($0) >= day } ?? true }
        switch status(for: day, log: log, context: context, clock: clock) {
        case .none:
            return false
        case .open:
            return true
        case .answered:
            return entry.moment != .evening && onTheDay(entry.answeredAt)
        case .dropped(let reason):
            switch reason {
            case .measured, .off: return false
            // A drop the re-check finds only now (still open in the log) happens today.
            case .checkIn, .tagged: return entry.isOpen || onTheDay(entry.droppedAt)
            }
        }
    }

    /// The open question for a moment: in the morning and during the day the question of today's wake day; in
    /// the evening the one of the coming night, when it has an evening text and the day this evening belongs to
    /// had no question of its own yet (`dayHadQuestion`; after midnight that is still the day before). Never at
    /// night.
    public static func offer(_ moment: QuestionMoment, log: QuestionLog, context: QuestionContext, phase: BuddyPhase,
                             now: Date, clock: DayClock) -> QuestionOffer? {
        let wakeDay: String
        switch moment {
        case .morning:
            guard phase == .morning || phase == .day else { return nil }
            wakeDay = clock.day(now)
        case .evening:
            guard phase == .evening else { return nil }
            wakeDay = clock.nightDay(for: now)
            guard !dayHadQuestion(clock.day(wakeDay, adding: -1), log: log, context: context, clock: clock) else {
                return nil
            }
        }
        guard case .open(let question) = status(for: wakeDay, log: log, context: context, clock: clock),
              let text = question.text(moment) else { return nil }
        // With "Morgen-Check-in" off there is no check-in to fold a quick tag into: it is asked as a question of
        // its own (Heute's card, the watch home), so the morning still learns from it.
        return QuestionOffer(questionID: question.id, wakeDay: wakeDay, moment: moment, text: text,
                             why: why(question, moment: moment, context: context),
                             inCheckIn: moment == .morning && question.inCheckIn && context.settings.morningCheckIn)
    }

    /// One step at each recompute: prunes the log, settles today's and tomorrow's open pins whose re-check fails,
    /// settles open pins of earlier days that the data settle by now (a check-in or tag that synced late, Health –
    /// never the settings), and pins tomorrow's question when it is time. A past pin left open counts as ignored
    /// (`QuestionLog.globalResumesOn`), so one the person did settle must not stay open. Returns true when the log
    /// changed (then save it).
    @discardableResult
    public static func update(_ log: inout QuestionLog, context: QuestionContext, phase: BuddyPhase, now: Date,
                              clock: DayClock) -> Bool {
        let today = clock.day(now)
        let tomorrow = clock.day(today, adding: 1)
        var changed = log.prune(today: today)
        for entry in log.entries where entry.isOpen && entry.wakeDay <= tomorrow {
            guard let question = question(entry.questionID) else { continue }
            let reason = entry.wakeDay < today
                ? settledReason(question, wakeDay: entry.wakeDay, context: context, clock: clock)
                : dropReason(question, wakeDay: entry.wakeDay, context: context, clock: clock)
            if let reason {
                changed = log.drop(wakeDay: entry.wakeDay, because: reason, at: now) || changed
            }
        }
        if let question = pick(for: tomorrow, log: log, context: context, phase: phase, now: now, clock: clock) {
            changed = log.pin(question.id, for: tomorrow, on: today) || changed
        }
        return changed
    }

    // MARK: Why

    /// "Warum diese Frage?" from the factor's state now. The evening line never speaks of points.
    public static func why(_ question: BuddyQuestion, moment: QuestionMoment, context: QuestionContext) -> String {
        guard moment == .morning else { return QuestionCopy.whyGeneral }
        let state = state(of: question, context: context)
        switch state.reason {
        case .locked:
            guard let missing = state.missingWith else { return QuestionCopy.whyGeneral }
            return QuestionCopy.whyMissing(missing, subject: question.subject, unit: question.unit)
        case .hint:
            return QuestionCopy.whyHint
        case .checkUp, .lever:
            if let top = context.topLever, question.levers.contains(top), let line = QuestionCopy.whyLever(top) {
                return line
            }
            return QuestionCopy.whyCheckUp
        }
    }

    // MARK: Data

    /// Nights with and without each question factor, over the whole history – the same pairs and context as
    /// the impact board (`SleepInsights.board`), so a "locked" question matches a locked row there.
    public static func progress(analysis: SleepAnalysis, records: [HealthDayRecord], logs: [NightLog],
                                settings: SerenaSettings, clock: DayClock) -> [InsightFactorProgress] {
        let pairs = Insights.pairs(factors: SleepInsights.factors(records, logs: logs, clock: clock),
                                   outcomes: SleepInsights.outcomes(analysis, logs: logs, clock: clock), clock: clock)
        return Insights.progress(pairs, factors: factors, context: SleepInsights.context(settings: settings, clock: clock))
    }
}

/// The question texts around the questions (cards, the check-in, the watch, Settings › Buddy), word for word.
public enum QuestionCopy {
    /// The card's caption in the morning.
    public static let caption = "Kurze Frage"
    /// The card's caption in the Abendroutine.
    public static let eveningCaption = "Noch eine kurze Frage"
    /// Above the highlighted quick tag inside the morning check-in.
    public static let checkInCaption = "Heute fragt Serena"
    /// The menu with "Weiß nicht" and "Nicht mehr fragen" (iPhone).
    public static let moreAnswers = "Weitere Antworten"
    /// The link to "Weiß nicht" and "Nicht mehr fragen" (watch).
    public static let otherAnswer = "Andere Antwort"
    public static let whyTitle = "Warum diese Frage?"
    /// After an answer.
    public static let thanks = "Danke, ist notiert."
    public static let undo = "Rückgängig"
    /// After "Nicht mehr fragen".
    public static let muted = "Diese Frage kommt nicht mehr."
    public static let mutedHint = "Unter Einstellungen › Buddy kannst du sie wieder erlauben."

    /// Settings › Buddy.
    public static let settingTitle = "Kurze Fragen"
    public static let settingFooter = "Höchstens eine kurze Frage am Tag – morgens und tagsüber auf dem iPhone und der Apple Watch, abends in der Abendroutine. Die Antworten landen als Einflüsse in deinem Tagebuch und helfen, Zusammenhänge mit deinem Schlaf zu erkennen. Der Schlafwert selbst ändert sich dadurch nie."
    public static let unmuteAll = "Stummgeschaltete Fragen wieder erlauben"
    public static let unmuted = "Alle Fragen sind wieder erlaubt."

    /// Why-lines.
    public static let whyHint = "Ein Zusammenhang mit deinem Schlaf deutet sich an. Ein paar Antworten mehr machen das Bild sicherer."
    public static let whyCheckUp = "Eine Nachfrage ab und zu hält das Bild aktuell."
    public static let whyGeneral = "Die Antwort hilft zu erkennen, was mit deinem Schlaf zusammenhängt."

    /// "Es fehlen noch 3 Tage mit Alkohol, um …" / "Es fehlt noch eine Nacht mit Lärm, um …".
    public static func whyMissing(_ count: Int, subject: String, unit: BuddyQuestion.Unit) -> String {
        let tail = "mit \(subject), um einen Zusammenhang mit deinem Schlaf prüfen zu können."
        if count == 1 {
            return "Es fehlt noch " + (unit == .days ? "ein Tag " : "eine Nacht ") + tail
        }
        return "Es fehlen noch \(max(0, count)) " + (unit == .days ? "Tage " : "Nächte ") + tail
    }

    /// The lever line (morning and day only: it speaks of points).
    public static func whyLever(_ factor: SleepScore.Factor) -> String? {
        let part: String? = switch factor {
        case .continuity: "Das Durchschlafen"
        case .latency: "Das Einschlafen"
        case .depth: "Der Tiefschlaf"
        case .timing: "Der Schlafzeitpunkt"
        case .duration: nil
        }
        return part.map { "\($0) hat zuletzt die meisten Punkte gekostet." }
    }
}
