import Foundation
import Testing
@testable import SerenaCore

/// Shared builders for the Heute score tests (HomeScore, NightTopics): one staged night of wake day
/// Thursday 24 Dec 2026 in Vienna, 23:12–06:49 asleep, in bed 22:58–06:55, three wake-ups (17 min).
enum HomeFixture {
    static let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    static let today = "2026-12-24"

    /// A moment of `day` at `minutes` after its midnight (negative: the evening before).
    static func at(_ minutes: Int, _ day: String = HomeFixture.today) -> Date { clock.date(day: day, minutes: minutes)! }

    static func segment(_ from: Int, _ to: Int, _ stage: SleepStage, day: String = HomeFixture.today) -> StageSegment {
        StageSegment(start: at(from, day), end: at(to, day), stage: stage)
    }

    /// 23:12 → 06:49, deep 72 min, REM 100 min, awake 8 + 6 + 3 = 17 min: 440 min asleep.
    static func stagedSegments(day: String = HomeFixture.today) -> [StageSegment] {
        [segment(-48, 12, .core, day: day), segment(12, 84, .deep, day: day), segment(84, 150, .core, day: day),
         segment(150, 158, .awake, day: day), segment(158, 218, .rem, day: day), segment(218, 290, .core, day: day),
         segment(290, 296, .awake, day: day), segment(296, 336, .rem, day: day), segment(336, 380, .core, day: day),
         segment(380, 383, .awake, day: day), segment(383, 409, .core, day: day)]
    }

    static func stagedMetrics(day: String = HomeFixture.today) -> NightMetrics {
        NightMetrics(segments: stagedSegments(day: day), inBedStart: at(-62, day), inBedEnd: at(415, day))!
    }

    static let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)

    static func night(_ metrics: NightMetrics? = HomeFixture.stagedMetrics(), day: String = HomeFixture.today,
                      debt: SleepDebt? = nil, need: SleepNeed? = nil) -> NightAnalysis {
        let score = metrics.map {
            SleepScore.compute(metrics: $0, needMinutes: 480, regularMidpoint: 160, regularWake: 400, clock: clock)
        }
        let health = metrics.map { _ in HealthNight(wakeDay: day, source: watch, segments: stagedSegments(day: day)) }
        return NightAnalysis(wakeDay: day, night: health, metrics: metrics, score: score, need: need, debt: debt)
    }

    static func debt(_ minutes: Double) -> SleepDebt {
        SleepDebt(minutes: minutes, level: SleepDebt.Level(minutes: minutes), needMinutes: 480,
                  nights: [SleepDebt.Night(wakeDay: today, sleptMinutes: 440, balanceMinutes: -40, weight: 1,
                                           debtAfterMinutes: minutes)])
    }

    /// A score from part scores (all five unless left out), weighted like the Sleep Score.
    static func score(_ parts: [SleepScore.Factor: Int]) -> SleepScore {
        let total = parts.keys.map(\.weight).reduce(0, +)
        let contributors = SleepScore.Factor.allCases.compactMap { factor -> ScoreContributor? in
            guard let score = parts[factor] else { return nil }
            return ScoreContributor(id: factor.rawValue, title: factor.title, score: score, weight: factor.weight / total,
                                    valueText: "", explanation: "Grund \(factor.rawValue).")
        }
        let points = Int(contributors.map(\.points).reduce(0, +).rounded())
        return SleepScore(score: points, label: ScoreLabel(score: points), contributors: contributors, asleepMinutes: 440,
                          needMinutes: 480, hasStages: parts[.depth] != nil)
    }
}

@Suite("Heute score")
struct HomeScoreTests {
    let clock = HomeFixture.clock
    let today = HomeFixture.today

    // MARK: Style

    @Test func styleFollowsThePhaseAndTheOpenNight() {
        #expect(HomeScoreStyle.style(phase: .morning, isOpenNight: false) == .full)
        #expect(HomeScoreStyle.style(phase: .day, isOpenNight: false) == .full)
        // The evening rule of 22 Dec 2026: no score, word or points from the evening start.
        #expect(HomeScoreStyle.style(phase: .evening, isOpenNight: false) == .hidden)
        #expect(HomeScoreStyle.style(phase: .night, isOpenNight: false) == .hidden)
        for phase in BuddyPhase.allCases {
            #expect(HomeScoreStyle.style(phase: phase, isOpenNight: true) == .hidden, "\(phase)")
            // The debt rule and the score rule agree: both only in the morning and the daytime.
            #expect(HomeScoreStyle.style(phase: phase, isOpenNight: false).showsScore == phase.showsSleepDebt, "\(phase)")
        }
        #expect(HomeScoreStyle.full.showsScore)
        #expect(!HomeScoreStyle.hidden.showsScore)
    }

    // MARK: Parts

    @Test func partsAddUpToTheScoreWithAllFiveParts() throws {
        let night = HomeFixture.night()
        let score = try #require(night.score)
        #expect(score.contributors.count == 5)
        let parts = score.parts
        #expect(parts.map(\.id) == ["duration", "continuity", "timing", "depth", "latency"])
        #expect(parts.map(\.maxPoints) == [40, 25, 25, 5, 5])
        #expect(parts.map(\.points).reduce(0, +) == score.score)
        #expect(parts.map(\.factor) == SleepScore.Factor.allCases.map { Optional($0) })
        for (part, contributor) in zip(parts, score.contributors) {
            #expect(part.title == contributor.title)
            #expect(part.valueText == contributor.valueText)
            #expect(part.explanation == contributor.explanation)
            #expect(part.score == contributor.score)
            #expect(part.points >= 0 && part.points <= part.maxPoints)
            #expect(abs(Double(part.points) - contributor.points) < 1.01, "\(part.id)")
        }
    }

    @Test func missingPartsAreReweightedToHundred() {
        let score = HomeFixture.score([.duration: 80, .continuity: 70, .timing: 90])
        let parts = score.parts
        // 40/90, 25/90, 25/90 of 100 = 44.4, 27.8, 27.8 → 44, 28, 28.
        #expect(parts.map(\.maxPoints) == [44, 28, 28])
        #expect(parts.map(\.points).reduce(0, +) == score.score)
        #expect(parts.map(\.id) == ["duration", "continuity", "timing"])
    }

    @Test func pointsAlwaysAddUpExactly() {
        // A sweep over part scores and missing parts: the rows never add up to one point more or less.
        let values = [0, 13, 37, 50, 69, 70, 84, 85, 91, 99, 100]
        var checked = 0
        for duration in values {
            for continuity in values {
                for (index, timing) in values.enumerated() {
                    var parts: [SleepScore.Factor: Int] = [.duration: duration, .continuity: continuity, .timing: timing]
                    if index % 2 == 0 { parts[.depth] = values[(index + 3) % values.count] }
                    if index % 3 == 0 { parts[.latency] = values[(index + 5) % values.count] }
                    let score = HomeFixture.score(parts)
                    let rows = score.parts
                    #expect(rows.map(\.points).reduce(0, +) == score.score, "\(parts)")
                    #expect(rows.map(\.maxPoints).reduce(0, +) == 100, "\(parts)")
                    #expect(rows.allSatisfy { $0.points >= 0 && $0.points <= $0.maxPoints }, "\(parts)")
                    checked += 1
                }
            }
        }
        #expect(checked == values.count * values.count * values.count)
    }

    @Test func partsOfPerfectAndEmptyScores() {
        let perfect = HomeFixture.score([.duration: 100, .continuity: 100, .timing: 100, .depth: 100, .latency: 100])
        #expect(perfect.score == 100)
        #expect(perfect.parts.map(\.points) == [40, 25, 25, 5, 5])
        #expect(perfect.parts.allSatisfy { !$0.isWeakest })
        #expect(SleepScore(score: 0, label: .poor, contributors: [], asleepMinutes: 0, needMinutes: 480, hasStages: false)
            .parts.isEmpty)
        // A score that doesn't match its parts (an old cache) still adds up to its own number.
        var odd = perfect
        odd.score = 97
        #expect(odd.parts.map(\.points).reduce(0, +) == 97)
        #expect(odd.parts.allSatisfy { $0.points <= $0.maxPoints })
    }

    @Test func ratingWordsFollowTheGridsCutOffs() {
        let score = HomeFixture.score([.duration: 85, .continuity: 84, .timing: 70, .depth: 69, .latency: 50])
        #expect(score.parts.map(\.rating) == [.excellent, .good, .good, .fair, .fair])
        let low = HomeFixture.score([.duration: 49, .continuity: 100, .timing: 100])
        #expect(low.parts.first?.rating == .poor)
        #expect(low.parts.first?.rating.title == "Schwach")
    }

    @Test func onlyTheCostliestPartIsMarked() {
        // Timing at 60 costs 10 points (25 %), duration at 80 costs 8 (40 %): timing is the weakest.
        let score = HomeFixture.score([.duration: 80, .continuity: 100, .timing: 60, .depth: 100, .latency: 100])
        let parts = score.parts
        #expect(parts.filter(\.isWeakest).map(\.id) == ["timing"])
        #expect(score.weakest?.id == "timing")
        #expect(ScorePart.weakestText == "Kostete am meisten")
    }

    @Test func pointsText() {
        let score = HomeFixture.score([.duration: 85, .continuity: 100, .timing: 100, .depth: 100, .latency: 100])
        #expect(score.parts.first?.pointsText == "34 von 40 Punkten")
        let part = ScorePart(id: "latency", factor: .latency, title: "Einschlafzeit", valueText: "", explanation: "",
                             score: 20, rating: .poor, points: 1, maxPoints: 5, isWeakest: false)
        #expect(part.pointsText == "1 von 5 Punkten")
    }

    @Test func unknownContributorsStillShow() {
        let contributors = [
            ScoreContributor(id: "duration", title: "Schlafdauer", score: 90, weight: 0.5, valueText: "", explanation: ""),
            ScoreContributor(id: "future", title: "Neu", score: 70, weight: 0.5, valueText: "", explanation: ""),
        ]
        let score = SleepScore(score: 80, label: .good, contributors: contributors, asleepMinutes: 440, needMinutes: 480,
                               hasStages: false)
        let parts = score.parts
        #expect(parts.map(\.factor) == [.duration, nil])
        #expect(parts.map(\.maxPoints) == [50, 50])
        #expect(parts.map(\.points) == [45, 35])
    }

    // MARK: Texts

    @Test func whyTexts() throws {
        let score = try #require(HomeFixture.night().score)
        #expect(HomeScore.whyTitle(score) == "Warum \(score.score)?")
        #expect(HomeScore.whySubtitle(score) == score.summary)
        #expect(HomeScore.accessibilityLabel(score) == "Schlafwert \(score.score) von 100, \(score.label.title)")
    }

    @Test func heroLine() {
        #expect(HomeScore.heroLine(HomeFixture.night(), clock: clock) == "7 h 20 min geschlafen · 23:12–06:49 · Apple Watch")
        #expect(HomeScore.heroLine(HomeFixture.night(nil), clock: clock) == nil)
        // A diary night names the diary.
        let diary = NightAnalysis(wakeDay: today, metrics: HomeFixture.stagedMetrics())
        #expect(HomeScore.heroLine(diary, clock: clock) == "7 h 20 min geschlafen · 23:12–06:49 · Schlaftagebuch")
    }

    @Test func eyebrowNeverShowsAnOldNightAsLastNight() {
        #expect(HomeScore.eyebrow(wakeDay: today, today: today, clock: clock) == "Letzte Nacht")
        #expect(HomeScore.eyebrow(wakeDay: "2026-12-23", today: today, clock: clock) == "Gestern")
        #expect(HomeScore.eyebrow(wakeDay: "2026-12-20", today: today, clock: clock) == "So., 20. Dez.")
        #expect(HomeScore.eyebrow(wakeDay: "2026-12-17", today: today, clock: clock) == "Do., 17. Dez.")
        // Older than a week, in the future or broken: no hero.
        #expect(HomeScore.eyebrow(wakeDay: "2026-12-16", today: today, clock: clock) == nil)
        #expect(HomeScore.eyebrow(wakeDay: "2026-12-25", today: today, clock: clock) == nil)
        #expect(HomeScore.eyebrow(wakeDay: "kaputt", today: today, clock: clock) == nil)
        #expect(HomeScore.maximumAgeDays == 7)
    }

    // MARK: Tip

    func coaching(_ actionText: String = "Licht aus ungefähr um 22:45 und aufwachen wie sonst um 06:55.") -> ScoreCoaching {
        let lever = ScoreLever(factor: .timing, averageLostPoints: 6, nights: 7, actionText: actionText,
                               dayText: "Schlafzeitpunkt: im Schnitt 6 Punkte pro Nacht. \(actionText)",
                               eveningText: "Licht aus um 22:45.", time: nil)
        return ScoreCoaching(levers: [lever], nights: 7, dayHeadline: "", eveningText: lever.eveningText)
    }

    @Test func tipUsesTheCoachsTopLever() throws {
        let score = HomeFixture.score([.duration: 50, .continuity: 100, .timing: 100])
        let tip = try #require(HomeScore.tip(coaching: coaching(), score: score, style: .full))
        #expect(tip.text == "Licht aus ungefähr um 22:45 und aufwachen wie sonst um 06:55.")
        #expect(tip.factor == .timing)
        #expect(tip.caption == "Für heute Nacht")
        #expect(tip.note == ScoreCoach.selfDetermination)
    }

    @Test func tipFallsBackToTheWeakestPartsAdvice() throws {
        // No coach yet (fewer than three scored nights): the weakest part's advice when it scored below 70.
        let short = HomeFixture.score([.duration: 50, .continuity: 100, .timing: 100])
        let tip = try #require(HomeScore.tip(coaching: nil, score: short, style: .full))
        #expect(tip.text == NightFactor.timeAsleep.advice)
        #expect(tip.factor == .duration)
        // A coach without levers ("Mach weiter wie bisher") falls back the same way.
        let quiet = ScoreCoaching(levers: [], nights: 7, dayHeadline: "", eveningText: "Mach weiter wie bisher.")
        #expect(HomeScore.tip(coaching: quiet, score: short, style: .full)?.text == NightFactor.timeAsleep.advice)
        // Every part maps to the night detail's advice.
        let mapping: [SleepScore.Factor: NightFactor] = [.duration: .timeAsleep, .continuity: .continuity,
                                                         .timing: .timing, .depth: .deep, .latency: .latency]
        for factor in SleepScore.Factor.allCases {
            #expect(HomeScore.nightFactor(for: factor) == mapping[factor], "\(factor)")
        }
        let restless = HomeFixture.score([.duration: 100, .continuity: 40, .timing: 100])
        #expect(HomeScore.tip(coaching: nil, score: restless, style: .full)?.text == NightFactor.continuity.advice)
    }

    @Test func noTipWithoutAWeakPart() {
        let fine = HomeFixture.score([.duration: 90, .continuity: 80, .timing: 75])
        #expect(HomeScore.tip(coaching: nil, score: fine, style: .full) == nil)
        #expect(HomeScore.tip(coaching: nil, score: nil, style: .full) == nil)
    }

    @Test func noTipInTheEveningOrAtNight() {
        let short = HomeFixture.score([.duration: 50, .continuity: 100, .timing: 100])
        #expect(HomeScore.tip(coaching: coaching(), score: short, style: .hidden) == nil)
        #expect(HomeScore.tip(coaching: nil, score: short, style: .hidden) == nil)
    }

    @Test func tipFromTheRealCoach() throws {
        // The demo nights through the whole pipeline: the tip is the coach's step, word for word.
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: clock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: clock)
        let now = clock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: SerenaSettings(), clock: clock,
                                                             now: now))
        let latest = try #require(analysis.latest)
        let score = try #require(latest.score)
        #expect(score.parts.map(\.points).reduce(0, +) == score.score)
        let coaching = ScoreCoach.coach(analysis, clock: clock)
        let tip = HomeScore.tip(coaching: coaching, score: score, style: .full)
        if let lever = coaching?.levers.first {
            #expect(tip?.text == lever.actionText)
        } else if let weak = score.weakest, weak.score < 70 {
            #expect(tip?.factor?.rawValue == weak.id)
        } else {
            #expect(tip == nil)
        }
        #expect(HomeScore.heroLine(latest, clock: clock)?.hasSuffix(" · \(latest.sourceName)") == true)
    }
}
