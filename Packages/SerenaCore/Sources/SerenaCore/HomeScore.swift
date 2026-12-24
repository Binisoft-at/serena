import Foundation

// Heute is built around last night's Sleep Score (R1): a hero with the score, „Warum 82?“ with the score's
// parts, „Deine Nacht“ with the night's topics (`NightTopics`) and „Verlauf“ (`ScoreOverview`). This file
// holds the rules and German texts of the hero and the „Warum“ card, so they are tested on Linux; the app
// only lays them out.
//
// The evening rule stays as decided on 22 Dec 2026 (docs/DESIGN.md, „No pressure before sleep“): from the
// evening start on, Heute names no score, no rating word and no points – `HomeScoreStyle` is `.hidden` then.

/// How much of the score Heute shows. One switch for every score card on Heute.
public enum HomeScoreStyle: String, CaseIterable, Sendable {
    /// Morning and day: the score, its parts with points, the sleep debt and a tip.
    case full
    /// Evening and night, or while a night is open: no score, no rating word, no points, no debt.
    case hidden

    /// `.full` in the morning and the daytime, `.hidden` from the evening start, at night and while a night is
    /// open („Ins Bett“ without a wake-up yet).
    public static func style(phase: BuddyPhase, isOpenNight: Bool) -> HomeScoreStyle {
        guard !isOpenNight else { return .hidden }
        switch phase {
        case .morning, .day: return .full
        case .evening, .night: return .hidden
        }
    }

    /// The score cards show at all.
    public var showsScore: Bool { self == .full }
}

/// One part of a night's score as a row of „Warum 82?“: the contributor with whole points that add up to the
/// score exactly (`SleepScore.parts`).
public struct ScorePart: Equatable, Sendable, Identifiable {
    /// The contributor's id ("duration", "timing", …).
    public var id: String
    /// nil for a contributor id this build doesn't know.
    public var factor: SleepScore.Factor?
    public var title: String
    /// The measured value ("7 h 20 min von 8 h").
    public var valueText: String
    /// One sentence on why (shown when the row is expanded).
    public var explanation: String
    /// The part's own score, 0…100.
    public var score: Int
    /// The word and bar for the part's own score (85 / 70 / 50, like the night detail's grid).
    public var rating: Rating
    /// Whole points this part adds to the total; the parts of one score add up to `SleepScore.score`.
    public var points: Int
    /// Whole points this part can add at most; the parts of one score add up to 100.
    public var maxPoints: Int
    /// The part that cost the most points (`SleepScore.weakest`); none when every part is at 100.
    public var isWeakest: Bool

    public init(id: String, factor: SleepScore.Factor?, title: String, valueText: String, explanation: String,
                score: Int, rating: Rating, points: Int, maxPoints: Int, isWeakest: Bool) {
        self.id = id
        self.factor = factor
        self.title = title
        self.valueText = valueText
        self.explanation = explanation
        self.score = score
        self.rating = rating
        self.points = points
        self.maxPoints = maxPoints
        self.isWeakest = isWeakest
    }

    /// "34 von 40 Punkten".
    public var pointsText: String { "\(points) von \(maxPoints) Punkten" }

    /// The marker on the weakest part.
    public static let weakestText = "Kostete am meisten"
}

extension SleepScore {
    /// The contributors as rows with whole points, in `Factor` order.
    ///
    /// Largest-remainder rounding (Hamilton's method), so the rows never add up to 81 or 83 for a score of 82:
    /// - `maxPoints`: the weights × 100, rounded so they add up to 100 (all five parts: 40 · 25 · 25 · 5 · 5;
    ///   without depth and latency 44 · 28 · 28);
    /// - `points`: each part's score × its `maxPoints`, rounded so they add up to `score` (never below 0 or
    ///   above the part's `maxPoints`).
    /// Ties go to the earlier part.
    public var parts: [ScorePart] {
        guard !contributors.isEmpty else { return [] }
        let weights = contributors.map { $0.weight.isFinite ? max(0, $0.weight) : 0 }
        let weightTotal = weights.reduce(0, +)
        let shares = weightTotal > 0 ? weights.map { $0 / weightTotal * 100 }
            : Array(repeating: 100 / Double(contributors.count), count: contributors.count)
        let maxPoints = HomeScore.apportion(shares, total: 100, caps: Array(repeating: 100, count: shares.count))
        let partScores = contributors.map { max(0, min(100, $0.score)) }
        let exact = zip(partScores, maxPoints).map { Double($0) * Double($1) / 100 }
        let points = HomeScore.apportion(exact, total: max(0, min(100, score)), caps: maxPoints)
        let weakestID = weakest?.id
        return contributors.indices.map { i in
            let c = contributors[i]
            return ScorePart(id: c.id, factor: Factor(rawValue: c.id), title: c.title, valueText: c.valueText,
                             explanation: c.explanation, score: c.score, rating: Rating(score: Double(c.score)),
                             points: points[i], maxPoints: maxPoints[i], isWeakest: c.id == weakestID)
        }
    }
}

/// The texts of Heute's score hero and „Warum“ card.
public enum HomeScore {
    /// The hero shows a night at most this many days old (the watch's `BriefFace` uses the same week), and
    /// only a night of today as „Letzte Nacht“.
    public static let maximumAgeDays = 7

    /// The hero's eyebrow: „Letzte Nacht“ for the night that ended today, „Gestern“, else the day
    /// („So., 20. Dez.“). nil for a night more than `maximumAgeDays` old or in the future – then the hero
    /// doesn't show it, so an old night never looks like last night.
    public static func eyebrow(wakeDay: String, today: String, clock: DayClock) -> String? {
        guard BinisoftExchange.isDay(wakeDay), BinisoftExchange.isDay(today) else { return nil }
        let age = clock.daysBetween(wakeDay, today)
        guard age >= 0, age <= maximumAgeDays else { return nil }
        if age == 0 { return "Letzte Nacht" }
        if age == 1 { return "Gestern" }
        return SerenaFormat.dayTitle(wakeDay, clock: clock)
    }

    /// One line under the hero: "7 h 20 min geschlafen · 23:12–06:49 · Apple Watch"; nil without metrics.
    public static func heroLine(_ night: NightAnalysis, clock: DayClock) -> String? {
        guard let m = night.metrics else { return nil }
        return "\(SerenaFormat.duration(m.asleepMinutes)) geschlafen · "
            + "\(SerenaFormat.clock(m.sleepOnset, clock: clock))–\(SerenaFormat.clock(m.finalWake, clock: clock))"
            + " · \(night.sourceName)"
    }

    /// The hero's VoiceOver label: "Schlafwert 82 von 100, Gut".
    public static func accessibilityLabel(_ score: SleepScore) -> String {
        "Schlafwert \(score.score) von 100, \(score.label.title)"
    }

    /// „Warum 82?“
    public static func whyTitle(_ score: SleepScore) -> String { "Warum \(score.score)?" }

    /// Under „Warum 82?“: "Gut: 7 h 20 min geschlafen; die meisten Punkte hat der Schlafzeitpunkt gekostet."
    public static func whySubtitle(_ score: SleepScore) -> String { score.summary }

    /// A tip for tonight on Heute.
    public struct Tip: Equatable, Sendable {
        /// „Für heute Nacht“.
        public var caption: String
        public var text: String
        /// The part of the score the tip is about.
        public var factor: SleepScore.Factor?
        /// `ScoreCoach.selfDetermination`, which always goes with a step from the coach: a sleep value never
        /// overrides how you feel.
        public var note: String

        public init(caption: String = HomeScore.tipCaption, text: String, factor: SleepScore.Factor?,
                    note: String = ScoreCoach.selfDetermination) {
            self.caption = caption
            self.text = text
            self.factor = factor
            self.note = note
        }
    }

    public static let tipCaption = "Für heute Nacht"

    /// One calm tip for tonight, only in `.full` style (never in the evening or at night):
    /// - the coach's top lever (`ScoreLever.actionText`, the daytime wording). `coaching` is the same value the
    ///   Heute card's evening line uses (`ScoreCoach.coach(analysis, clock:)`), so whatever shapes the coach
    ///   shapes this tip too;
    /// - else, when the night's weakest part scored below 70, that part's advice (`NightFactor.advice`);
    /// - else nil.
    public static func tip(coaching: ScoreCoaching?, score: SleepScore?, style: HomeScoreStyle) -> Tip? {
        guard style == .full else { return nil }
        if let lever = coaching?.levers.first, !lever.actionText.isEmpty {
            return Tip(text: lever.actionText, factor: lever.factor)
        }
        guard let weak = score?.weakest, weak.score < 70, let factor = SleepScore.Factor(rawValue: weak.id) else {
            return nil
        }
        return Tip(text: nightFactor(for: factor).advice, factor: factor)
    }

    /// The night detail's aspect that matches a part of the score (for its advice and symbol).
    public static func nightFactor(for factor: SleepScore.Factor) -> NightFactor {
        switch factor {
        case .duration: .timeAsleep
        case .continuity: .continuity
        case .timing: .timing
        case .depth: .deep
        case .latency: .latency
        }
    }

    // MARK: Rounding

    /// Whole numbers close to `values` that add up to `total` (largest remainder): every value rounded down,
    /// then one more for the largest remainders until the total is reached (or one less for the smallest,
    /// when rounding down already overshoots). Each result stays within 0…`caps[i]`; ties go to the earlier
    /// value.
    static func apportion(_ values: [Double], total: Int, caps: [Int]) -> [Int] {
        let clean = values.map { $0.isFinite ? max(0, $0) : 0 }
        var result = clean.indices.map { min(caps[$0], Int(clean[$0].rounded(.down))) }
        var missing = total - result.reduce(0, +)
        let remainders = clean.indices.map { clean[$0] - Double(result[$0]) }
        if missing > 0 {
            let order = clean.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
            var progress = true
            while missing > 0 && progress {
                progress = false
                for i in order where missing > 0 && result[i] < caps[i] {
                    result[i] += 1
                    missing -= 1
                    progress = true
                }
            }
        } else if missing < 0 {
            let order = clean.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] < remainders[$1] : $0 > $1 }
            var progress = true
            while missing < 0 && progress {
                progress = false
                for i in order where missing < 0 && result[i] > 0 {
                    result[i] -= 1
                    missing += 1
                    progress = true
                }
            }
        }
        return result
    }
}
