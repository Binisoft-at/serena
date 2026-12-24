import Foundation

/// One of a report's biggest levers: a part of the score that cost points in the window, or an influence that
/// goes with worse (or better) nights in the person's own data and happened in the window.
public struct ReportLever: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// A part of the Sleep Score (`ScoreCoach.losses` over the window's nights).
        case scorePart(SleepScore.Factor)
        /// A confirmed row of the impact board ("Deutlich").
        case confirmed(InsightFactor)
        /// An early, unconfirmed row ("Erster Hinweis"); at most one per report.
        case hint(InsightFactor)
    }

    public var kind: Kind
    /// "Schlafzeitpunkt", "Alkohol".
    public var title: String
    /// "Deutlich", "Erster Hinweis"; nil for a score part.
    public var badge: String?
    /// The evidence for the morning and the day: "Im Schnitt 6 Punkte pro Nacht verloren, in 6 von 7 Nächten."
    public var dayText: String
    /// The evening's text: no points, no debt (`BuddyCopy.isCalmForEvening`).
    public var eveningText: String
    /// Points the lever costs per night on average – what the levers are ranked by.
    public var expectedPoints: Double
    /// Days in the window with the influence, and days where it is known; nil for a score part.
    public var daysWith: Int?
    public var daysKnown: Int?
    /// The influence goes with better nights (keep doing it); false for a harmful one and for score parts.
    public var isHelpful: Bool

    public var id: String {
        switch kind {
        case .scorePart(let factor): "score." + factor.rawValue
        case .confirmed(let factor), .hint(let factor): factor.id
        }
    }

    public init(kind: Kind, title: String, badge: String?, dayText: String, eveningText: String, expectedPoints: Double,
                daysWith: Int? = nil, daysKnown: Int? = nil, isHelpful: Bool = false) {
        self.kind = kind
        self.title = title
        self.badge = badge
        self.dayText = dayText
        self.eveningText = eveningText
        self.expectedPoints = expectedPoints
        self.daysWith = daysWith
        self.daysKnown = daysKnown
        self.isHelpful = isHelpful
    }

    public func text(evening: Bool) -> String { evening ? eveningText : dayText }
}

/// One of a report's next steps (at most `TrendReports.maximumSteps`).
public struct ReportStep: Equatable, Sendable, Identifiable {
    /// The coach's action for a score part, or the `FactorAdvice` text for an influence.
    public var text: String
    /// The built-in habit that fits (`HabitCatalog.builtIn`), when there is one.
    public var habitID: String?
    /// The habit is already on (`SerenaSettings.enabledHabits`): "In deiner Abendroutine".
    public var isHabitEnabled: Bool
    /// The lever it belongs to (`ReportLever.id`).
    public var leverID: String

    public var id: String { text }

    public init(text: String, habitID: String? = nil, isHabitEnabled: Bool = false, leverID: String) {
        self.text = text
        self.habitID = habitID
        self.isHabitEnabled = isHabitEnabled
        self.leverID = leverID
    }

    /// "Zur Abendroutine hinzufügen" is offered: a habit fits and isn't on yet.
    public var offersHabit: Bool { habitID != nil && !isHabitEnabled }
}

/// How a window went, for the Bericht sheet, the Buddy line and the watch's week glance: the score with its
/// chart and comparison (`ScoreOverview`, the same as Heute's „Verlauf“), regularity, the sleep bank, sleep
/// against the need, what got better or worse, the biggest levers with next steps, and what Serena still wants
/// to learn. Every sentence is a fixed German template (`TrendReport+Text.swift`) – links, never causes.
/// Computed in memory from the analysis; never stored.
public struct TrendReport: Equatable, Sendable {
    /// Regularity in the window against the same length before it.
    public struct Regularity: Equatable, Sendable {
        /// Sleep Regularity Index (−100…100) of the last `days` days of the window.
        public var sri: Double
        public var label: RegularityLabel
        /// The SRI of the `days` days before the window; nil when unknown.
        public var previousSRI: Double?
        /// 7…28: the SRI looks at most at the last 28 days.
        public var days: Int
        /// Spread (standard deviation, minutes) of sleep onset and wake-up.
        public var onsetSpread: Double?
        public var wakeSpread: Double?

        public init(sri: Double, label: RegularityLabel, previousSRI: Double?, days: Int, onsetSpread: Double?,
                    wakeSpread: Double?) {
            self.sri = sri
            self.label = label
            self.previousSRI = previousSRI
            self.days = days
            self.onsetSpread = onsetSpread
            self.wakeSpread = wakeSpread
        }

        /// now − before; nil without both.
        public var change: Double? { previousSRI.map { sri - $0 } }
    }

    /// The sleep bank (`SleepTrends.bank`, negative = debt) at the end of the window and before it.
    public struct Bank: Equatable, Sendable {
        public var end: Double
        public var start: Double?

        public init(end: Double, start: Double?) {
            self.end = end
            self.start = start
        }

        public var change: Double? { start.map { end - $0 } }
    }

    /// Mean sleep against the mean need of the window's nights (the night's own need: base, strain and naps,
    /// without the debt payback – the debt is the bank's part).
    public struct Duration: Equatable, Sendable {
        public var asleepMinutes: Double
        public var needMinutes: Double?

        public init(asleepMinutes: Double, needMinutes: Double?) {
            self.asleepMinutes = asleepMinutes
            self.needMinutes = needMinutes
        }

        /// asleep − need.
        public var difference: Double? { needMinutes.map { asleepMinutes - $0 } }
    }

    /// The window (`ScorePeriodKind.windowDays`: 7, 30 or 90 days).
    public var range: ScorePeriodKind
    /// First and last wake day, inclusive.
    public var from: String
    public var to: String
    /// Made for the evening (or the night): no bank, no points, the calm texts.
    public var evening: Bool
    /// The chart and the comparison – Heute's „Verlauf“ for the same window and last day.
    public var overview: ScoreOverview
    /// Scored nights still missing before there is a report (0 = there is one).
    public var nightsNeeded: Int
    public var best: TrendSample?
    public var worst: TrendSample?
    public var regularity: Regularity?
    /// nil in the evening.
    public var bank: Bank?
    public var duration: Duration?
    /// `TrendChange` rows of other metrics (the score is the header), sentences used word for word.
    public var improved: [TrendChange]
    public var worsened: [TrendChange]
    public var levers: [ReportLever]
    public var steps: [ReportStep]
    /// Influences that need more nights before anything can be said ("Was Serena noch lernen möchte").
    public var learning: [InsightFactorProgress]
    /// "So lief es": the headline and its sentences.
    public var headline: String
    public var summary: [String]

    public init(range: ScorePeriodKind, from: String, to: String, evening: Bool, overview: ScoreOverview,
                nightsNeeded: Int, best: TrendSample? = nil, worst: TrendSample? = nil, regularity: Regularity? = nil,
                bank: Bank? = nil, duration: Duration? = nil, improved: [TrendChange] = [], worsened: [TrendChange] = [],
                levers: [ReportLever] = [], steps: [ReportStep] = [], learning: [InsightFactorProgress] = [],
                headline: String, summary: [String]) {
        self.range = range
        self.from = from
        self.to = to
        self.evening = evening
        self.overview = overview
        self.nightsNeeded = nightsNeeded
        self.best = best
        self.worst = worst
        self.regularity = regularity
        self.bank = bank
        self.duration = duration
        self.improved = improved
        self.worsened = worsened
        self.levers = levers
        self.steps = steps
        self.learning = learning
        self.headline = headline
        self.summary = summary
    }

    /// Too few scored nights: only the empty state shows.
    public var isEmpty: Bool { nightsNeeded > 0 }
    /// Days in the window.
    public var days: Int { range.windowDays }
    /// Mean score of the window's scored nights.
    public var meanScore: Double? { overview.averageScore }
    /// Scored nights in the window.
    public var scoredNights: Int { overview.nights }
}

/// A current trend for the Buddy line, at most one a day (pin it per day by `kind` and `day`; the text is
/// rebuilt from the analysis, so no Health number needs storing).
public struct TrendNotice: Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case newBestScore, newLongestSleep, scoreUp, scoreDown, moreRegular, lessRegular, bankDown
    }

    public var kind: Kind
    /// The day it is for.
    public var day: String
    public var text: String

    public init(kind: Kind, day: String, text: String) {
        self.kind = kind
        self.day = day
        self.text = text
    }
}

/// Builds reports and notices. Pure functions over plain values; the app passes `AnalysisStore`'s cached
/// board and insights.
public enum TrendReports {
    /// A report needs this many scored nights in its window.
    public static let minimumNights = 3
    public static let maximumLevers = 3
    public static let maximumSteps = 3
    /// "Was Serena noch lernen möchte" lists at most this many influences.
    public static let maximumLearning = 5
    /// The headline calls a mean this many points above or below the window before a change.
    public static let headlineThreshold = 3
    /// A regularity change of at least this much is named.
    public static let regularityThreshold = 5.0
    /// The notice's bank line needs the bank to have dropped at least this many minutes in 7 days.
    public static let bankNoticeMinutes = 60.0
    /// The SRI looks at most this many days back.
    public static let maximumRegularityDays = 28

    /// The report for the window of `range` ending on the newest analysed wake day up to `today` (or `today`
    /// without one). `phase` decides the evening wording: in the evening and at night no bank, no points.
    public static func make(analysis: SleepAnalysis, records: [HealthDayRecord], logs: [NightLog], board: ImpactBoard?,
                            insights: InsightReport?, settings: SerenaSettings, range: ScorePeriodKind, today: String,
                            phase: BuddyPhase, clock: DayClock) -> TrendReport {
        let evening = !phase.showsSleepDebt
        let to = endDay(analysis, today: today)
        let outcomes = SleepInsights.outcomes(analysis, logs: logs, clock: clock)
        let overview = ScoreOverview.make(outcomes, kind: range, today: to, clock: clock)
        let from = overview.from
        let n = range.windowDays
        let needed = max(0, minimumNights - overview.nights)
        guard needed == 0 else {
            return TrendReport(range: range, from: from, to: to, evening: evening, overview: overview, nightsNeeded: needed,
                               headline: ReportCopy.emptyTitle, summary: [ReportCopy.emptyText(missing: needed)])
        }

        let inWindow = analysis.nights.values.filter { $0.wakeDay >= from && $0.wakeDay <= to }.sorted { $0.wakeDay < $1.wakeDay }
        let scored = inWindow.filter { $0.score != nil }
        let samples = scored.compactMap { night in night.score.map { TrendSample(day: night.wakeDay, value: Double($0.score)) } }
        // Ties: the newer night.
        let best = samples.max { $0.value != $1.value ? $0.value < $1.value : $0.day < $1.day }
        let worst = samples.min { $0.value != $1.value ? $0.value < $1.value : $0.day > $1.day }

        let regularity = regularityPart(analysis, from: from, to: to, days: n, clock: clock)
        let bank = evening ? nil : bankPart(analysis, from: from, to: to)
        let duration = durationPart(inWindow)

        let calm: (String) -> Bool = { !evening || BuddyCopy.isCalmForEvening($0) }
        let changes = Trends.changes(outcomes, period: .lastDays(n), today: to, clock: clock)
            .filter { $0.metric != .sleepScore && calm($0.sentence) }
        let improved = changes.filter { $0.isImprovement == true }
        let worsened = changes.filter { $0.isImprovement == false }

        let context = SleepInsights.context(settings: settings, clock: clock)
        let pairs = Insights.pairs(factors: SleepInsights.factors(records, logs: logs, clock: clock), outcomes: outcomes,
                                   clock: clock)
        let windowPairs = pairs.filter { $0.outcome.wakeDay >= from && $0.outcome.wakeDay <= to }
        let levers = levers(scored: scored, windowPairs: windowPairs, board: board, insights: insights,
                            meanScore: overview.averageScore ?? 0, context: context)
        let steps = steps(levers: levers, analysis: analysis, scored: scored, settings: settings, evening: evening,
                          clock: clock)
        let learning = learning(pairs, context: context)

        var report = TrendReport(range: range, from: from, to: to, evening: evening, overview: overview, nightsNeeded: 0,
                                 best: best, worst: worst, regularity: regularity, bank: bank, duration: duration,
                                 improved: improved, worsened: worsened, levers: levers, steps: steps,
                                 learning: learning, headline: "", summary: [])
        report.headline = ReportCopy.headline(report)
        report.summary = ReportCopy.summary(report, clock: clock)
        return report
    }

    /// Whether `make` builds a report with content for this window (`!isEmpty`): at least `minimumNights` scored
    /// nights in the window of `range` ending on the newest analysed wake day up to `today` – the count `make`
    /// starts with, without the rest of the report (insights, levers, steps). Phase and settings don't change it.
    /// - Parameter outcomes: `SleepInsights.outcomes(analysis, logs:clock:)` of the same analysis.
    public static func hasReport(outcomes: [DayOutcome], analysis: SleepAnalysis, range: ScorePeriodKind,
                                 today: String, clock: DayClock) -> Bool {
        let overview = ScoreOverview.make(outcomes, kind: range, today: endDay(analysis, today: today), clock: clock)
        return overview.nights >= minimumNights
    }

    /// `hasReport(outcomes:…)` with the outcomes built from `logs`.
    public static func hasReport(analysis: SleepAnalysis, logs: [NightLog], range: ScorePeriodKind, today: String,
                                 clock: DayClock) -> Bool {
        hasReport(outcomes: SleepInsights.outcomes(analysis, logs: logs, clock: clock), analysis: analysis,
                  range: range, today: today, clock: clock)
    }

    /// The window's last day: the newest analysed wake day up to `today`, else `today`.
    static func endDay(_ analysis: SleepAnalysis, today: String) -> String {
        analysis.days.first { $0 <= today } ?? today
    }

    // MARK: Parts

    static func regularityPart(_ analysis: SleepAnalysis, from: String, to: String, days: Int,
                               clock: DayClock) -> TrendReport.Regularity? {
        let length = min(maximumRegularityDays, max(SleepRegularity.dayRange.lowerBound, days))
        let now = SleepRegularity.analyze(nights: analysis.rhythmNights, endingOn: to, days: length, clock: clock)
        guard let sri = now.sri else { return nil }
        let before = SleepRegularity.analyze(nights: analysis.rhythmNights, endingOn: clock.day(from, adding: -1),
                                             days: length, clock: clock)
        return TrendReport.Regularity(sri: sri, label: now.label, previousSRI: before.sri, days: length,
                                      onsetSpread: now.onsetSpread, wakeSpread: now.wakeSpread)
    }

    static func bankPart(_ analysis: SleepAnalysis, from: String, to: String) -> TrendReport.Bank? {
        let ordered = analysis.nights.values.sorted { $0.wakeDay < $1.wakeDay }
        guard let endNight = ordered.last(where: { $0.wakeDay <= to && $0.wakeDay >= from }),
              let end = SleepTrends.bank(endNight) else { return nil }
        let start = ordered.last { $0.wakeDay < from }.flatMap(SleepTrends.bank)
        return TrendReport.Bank(end: end, start: start)
    }

    static func durationPart(_ nights: [NightAnalysis]) -> TrendReport.Duration? {
        let asleep = nights.compactMap(\.asleepMinutes).filter { $0 > 0 }
        guard !asleep.isEmpty else { return nil }
        let needs = nights.compactMap { $0.need.map { Double($0.totalMinutes - $0.debtPaybackMinutes) } }.filter { $0 > 0 }
        return TrendReport.Duration(asleepMinutes: InsightMath.mean(asleep),
                                    needMinutes: needs.isEmpty ? nil : InsightMath.mean(needs))
    }

    // MARK: Levers and steps

    /// Score parts that cost points in the window's nights, confirmed influences that happened in the window,
    /// and at most one early hint – ranked by the points they cost per night, at most `maximumLevers`.
    static func levers(scored: [NightAnalysis], windowPairs: [InsightPair], board: ImpactBoard?, insights: InsightReport?,
                       meanScore: Double, context: InsightContext) -> [ReportLever] {
        var found: [ReportLever] = ScoreCoach.losses(scored).map { loss in
            ReportLever(kind: .scorePart(loss.factor), title: loss.factor.title, badge: nil,
                        dayText: ReportCopy.scorePartEvidence(points: loss.average, nights: loss.nights, of: scored.count),
                        eveningText: ReportCopy.scorePartEvening, expectedPoints: loss.average)
        }
        func occurrence(_ factor: InsightFactor) -> (with: Int, known: Int) {
            let known = windowPairs.compactMap { factor.applies(to: $0, context: context) }
            return (known.filter { $0 }.count, known.count)
        }
        func points(_ row: ImpactRow, with: Int, known: Int) -> Double {
            guard known > 0 else { return 0 }
            let share = Double(row.isPositive ? known - with : with) / Double(known)
            return max(0, meanScore) * abs(row.impactPercent) / 100 * share
        }
        for row in board?.confirmed ?? [] {
            let seen = occurrence(row.factor)
            guard seen.with > 0 else { continue }
            let sentence = insights?.factors.first { $0.factor.id == row.factor.id }.flatMap(ReportCopy.scoreSentence)
            found.append(ReportLever(kind: .confirmed(row.factor), title: row.factor.title, badge: ReportCopy.confirmedBadge,
                                     dayText: ReportCopy.confirmedEvidence(row, sentence: sentence, with: seen.with,
                                                                           known: seen.known),
                                     eveningText: ReportCopy.occurrence(with: seen.with, known: seen.known),
                                     expectedPoints: points(row, with: seen.with, known: seen.known),
                                     daysWith: seen.with, daysKnown: seen.known, isHelpful: row.isPositive))
        }
        if let row = (board?.hints ?? []).first(where: { occurrence($0.factor).with > 0 }) {
            let seen = occurrence(row.factor)
            found.append(ReportLever(kind: .hint(row.factor), title: row.factor.title, badge: ReportCopy.hintBadge,
                                     dayText: ReportCopy.hintEvidence(row, with: seen.with, known: seen.known),
                                     eveningText: ReportCopy.hintEvening,
                                     expectedPoints: points(row, with: seen.with, known: seen.known) / 2,
                                     daysWith: seen.with, daysKnown: seen.known, isHelpful: row.isPositive))
        }
        let order = found.map(\.id)
        return found.sorted { a, b in
            a.expectedPoints != b.expectedPoints ? a.expectedPoints > b.expectedPoints
                : (order.firstIndex(of: a.id) ?? 0) < (order.firstIndex(of: b.id) ?? 0)
        }
        .prefix(maximumLevers)
        .map { $0 }
    }

    /// One step per lever, in lever order: the coach's action for a score part (tonight's times), the advice
    /// for an influence when the data point its way. Repeated texts and habits once, at most `maximumSteps`.
    static func steps(levers: [ReportLever], analysis: SleepAnalysis, scored: [NightAnalysis], settings: SerenaSettings,
                      evening: Bool, clock: DayClock) -> [ReportStep] {
        let times = ScoreCoach.Times(tonight: analysis.tonight, usual: analysis.regularity.usual, clock: clock)
        let parts = levers.compactMap { lever -> SleepScore.Factor? in
            if case .scorePart(let factor) = lever.kind { return factor }
            return nil
        }
        let sharedLightsOut = parts.contains(.duration) && parts.contains(.timing)
            ? [times.lightsOut, times.timingLightsOut].compactMap { $0 }.min()
            : nil
        let enabled = Set(settings.enabledHabits)
        var result: [ReportStep] = []
        var habits = Set<String>()
        for lever in levers {
            let step: ReportStep?
            switch lever.kind {
            case .scorePart(let factor):
                let action = ScoreCoach.action(for: factor, recent: scored, times: times, sharedLightsOut: sharedLightsOut,
                                               clock: clock)
                step = ReportStep(text: evening ? action.evening : action.day, leverID: lever.id)
            case .confirmed(let factor), .hint(let factor):
                step = FactorAdvice.of(factor).flatMap { advice -> ReportStep? in
                    guard advice.matches(isPositive: lever.isHelpful) else { return nil }
                    let habit = advice.habitID.flatMap { HabitCatalog.builtIn($0) != nil ? $0 : nil }
                    return ReportStep(text: advice.text, habitID: habit, isHabitEnabled: habit.map(enabled.contains) ?? false,
                                      leverID: lever.id)
                }
            }
            guard let step, !evening || BuddyCopy.isCalmForEvening(step.text),
                  !result.contains(where: { $0.text == step.text }) else { continue }
            if let habit = step.habitID {
                guard habits.insert(habit).inserted else { continue }
            }
            result.append(step)
            if result.count == maximumSteps { break }
        }
        return result
    }

    /// The question factors and the standard factors that still need nights with them, the closest to being
    /// compared first, at most `maximumLearning`. Standard factors nobody measured are left out.
    static func learning(_ pairs: [InsightPair], context: InsightContext) -> [InsightFactorProgress] {
        let bankIDs = Set(BuddyQuestions.factors.map(\.id))
        var seen = Set<String>()
        let factors = (BuddyQuestions.factors + InsightFactor.standard).filter { seen.insert($0.id).inserted }
        let progress = Insights.progress(pairs, factors: factors, context: context)
            .filter { $0.missingWith > 0 && (bankIDs.contains($0.factor.id) || $0.withCount + $0.withoutCount > 0) }
        let order = progress.map(\.factor.id)
        return progress.sorted { a, b in
            a.fraction != b.fraction ? a.fraction > b.fraction
                : (order.firstIndex(of: a.factor.id) ?? 0) < (order.firstIndex(of: b.factor.id) ?? 0)
        }
        .prefix(maximumLearning)
        .map { $0 }
    }

    // MARK: Notice and Buddy line

    /// The current trend for the Buddy line, the first that applies: a new best on today's night (best score,
    /// longest sleep); the score up or down by at least 3 in the last 7 days; regularity up or down by at least
    /// 5; the bank down by at least an hour in 7 days (morning and day only). nil at night, and in the evening
    /// for texts that aren't calm. With `kind` only that one is rebuilt (a notice pinned for the day).
    public static func notice(analysis: SleepAnalysis, logs: [NightLog], phase: BuddyPhase, today: String,
                              clock: DayClock, kind: TrendNotice.Kind? = nil) -> TrendNotice? {
        guard phase != .night else { return nil }
        let to = endDay(analysis, today: today)
        let outcomes = SleepInsights.outcomes(analysis, logs: logs, clock: clock)
        var candidates: [(TrendNotice.Kind, () -> String?)] = []
        candidates.append((.newBestScore, {
            guard analysis.days.first == today else { return nil }
            return Trends.newRecords(outcomes, on: today).first { $0.kind == .bestScore }.map(ReportCopy.newBest)
        }))
        candidates.append((.newLongestSleep, {
            guard analysis.days.first == today else { return nil }
            return Trends.newRecords(outcomes, on: today).first { $0.kind == .longestSleep }.map(ReportCopy.newBest)
        }))
        let change = Trends.change(outcomes, metric: .sleepScore, period: .last7Days, today: to, clock: clock)
        let points = change.difference.map(InsightText.whole) ?? 0
        candidates.append((.scoreUp, { points >= headlineThreshold ? ReportCopy.scoreUp(points) : nil }))
        candidates.append((.scoreDown, { points <= -headlineThreshold ? ReportCopy.scoreDown(-points) : nil }))
        let sri = { () -> Double? in
            let now = SleepRegularity.analyze(nights: analysis.rhythmNights, endingOn: to, days: 7, clock: clock).sri
            let before = SleepRegularity.analyze(nights: analysis.rhythmNights, endingOn: clock.day(to, adding: -7), days: 7,
                                                 clock: clock).sri
            guard let now, let before else { return nil }
            return now - before
        }
        candidates.append((.moreRegular, { (sri() ?? 0) >= regularityThreshold ? ReportCopy.moreRegular : nil }))
        candidates.append((.lessRegular, { (sri() ?? 0) <= -regularityThreshold ? ReportCopy.lessRegular : nil }))
        candidates.append((.bankDown, {
            guard phase.showsSleepDebt, let bank = bankPart(analysis, from: clock.day(to, adding: -6), to: to),
                  let drop = bank.change, drop <= -bankNoticeMinutes else { return nil }
            return ReportCopy.bankDown(-drop)
        }))
        for (candidate, text) in candidates where kind == nil || kind == candidate {
            guard let text = text(), phase.showsSleepDebt || BuddyCopy.isCalmForEvening(text) else { continue }
            return TrendNotice(kind: candidate, day: today, text: text)
        }
        return nil
    }

    /// `today` is the report day (`SerenaSettings.reportWeekday`).
    public static func isReportDay(_ today: String, settings: SerenaSettings, clock: DayClock) -> Bool {
        clock.weekday(today) == settings.reportWeekday
    }

    /// The Buddy's day line (`BuddyContext.reportLine`): "Dein Wochenbericht ist da." on the report day until
    /// the report was opened, otherwise the day's notice.
    public static func buddyLine(today: String, settings: SerenaSettings, notice: TrendNotice?, reportSeen: Bool,
                                 clock: DayClock) -> String? {
        if isReportDay(today, settings: settings, clock: clock), !reportSeen { return BuddyCopy.reportReady }
        return notice?.text
    }
}
