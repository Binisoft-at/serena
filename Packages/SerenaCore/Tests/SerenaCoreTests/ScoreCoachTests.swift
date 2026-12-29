import Foundation
import Testing
@testable import SerenaCore

@Suite("Score coach")
struct ScoreCoachTests {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
    /// Tonight ends on Monday 23 Nov 2026.
    let tonightDay = "2026-11-23"

    /// A scored night of `day` with the given part scores (all five parts unless left out), weighted like the
    /// Sleep Score; `efficiency` sets the night's metrics.
    func night(_ day: String, _ parts: [SleepScore.Factor: Int], efficiency: Double = 0.95) -> NightAnalysis {
        let total = parts.keys.map(\.weight).reduce(0, +)
        let contributors = SleepScore.Factor.allCases.compactMap { factor -> ScoreContributor? in
            guard let score = parts[factor] else { return nil }
            return ScoreContributor(id: factor.rawValue, title: factor.title, score: score, weight: factor.weight / total,
                                    valueText: "", explanation: "")
        }
        let points = contributors.map(\.points).reduce(0, +)
        let score = SleepScore(score: Int(points.rounded()), label: ScoreLabel(score: Int(points.rounded())),
                               contributors: contributors, asleepMinutes: 450, needMinutes: 480, hasStages: true)
        let wake = clock.date(day: day, minutes: 6 * 60 + 55)!
        let onset = wake.addingTimeInterval(-450 * 60)
        let metrics = NightMetrics(segments: [StageSegment(start: onset, end: wake, stage: .asleep)],
                                   inBedStart: onset.addingTimeInterval(-450 * 60 * (1 / efficiency - 1)))
        return NightAnalysis(wakeDay: day, metrics: metrics, score: score)
    }

    /// `count` nights before tonight, newest first, all with the same parts.
    func nights(_ count: Int, _ parts: [SleepScore.Factor: Int], efficiency: Double = 0.95) -> [NightAnalysis] {
        (1...count).map { night(clock.day(tonightDay, adding: -$0), parts, efficiency: efficiency) }
    }

    static let good: [SleepScore.Factor: Int] = [.duration: 100, .continuity: 100, .timing: 100, .depth: 100, .latency: 100]

    func parts(_ changes: [SleepScore.Factor: Int]) -> [SleepScore.Factor: Int] {
        Self.good.merging(changes) { _, new in new }
    }

    /// Wake-up 06:55, need 8 h, 15 min to fall asleep → lights out 22:40, wind-down 22:10; target bedtime 22:45.
    var tonight: TonightOutlook {
        let plan = NightPlan(wakeDay: tonightDay, wake: 6 * 60 + 55, bedtime: 22 * 60 + 45, alarmOn: true, smartWindow: 0)
        let need = SleepNeed(wakeDay: tonightDay, base: SleepNeed.Base(minutes: 480, goalMinutes: 480))
        let debt = SleepDebt(minutes: 0, level: .low, needMinutes: 480, nights: [])
        let bedtime = BedtimeAdvisor.recommend(wake: plan.wakeDate(clock: clock)!, needMinutes: 480, latencyMinutes: 15,
                                               windDownMinutes: 30, clock: clock)
        return TonightOutlook(wakeDay: tonightDay, plan: plan, need: need, debt: debt, bedtime: bedtime)
    }

    /// Usually asleep at 23:15 and awake at 06:55.
    var regularity: SleepRegularity {
        SleepRegularity(sri: nil, dayPairs: 0, coveredDays: 7, days: 14, onsetSpread: nil, wakeSpread: nil,
                        midpointSpread: nil,
                        usual: UsualSleepTiming(onset: 23 * 60 + 15, wake: 6 * 60 + 55, midpoint: 3 * 60 + 5,
                                                asleepMinutes: 450, nights: 7),
                        label: .notEnoughData, explanation: "")
    }

    func coach(_ list: [NightAnalysis], regularity: SleepRegularity? = nil) -> ScoreCoaching? {
        ScoreCoach.coach(nights: list, tonight: tonight, regularity: regularity ?? self.regularity, clock: clock)
    }

    func time(_ date: Date?) -> String? { date.map { ClockMinutes.text(clock.minutesAfterMidnight($0)) } }

    @Test func timingLeverWithTonightsTimes() throws {
        // Timing 0 of 10 % → 10 points a night; duration 95 → 2 points (below the 3-point line).
        let advice = try #require(coach(nights(7, parts([.timing: 0, .duration: 95]))))
        #expect(advice.nights == 7)
        #expect(advice.levers.map(\.factor) == [.timing])
        let lever = try #require(advice.levers.first)
        #expect(abs(lever.averageLostPoints - 10) < 1e-9)
        #expect(lever.nights == 7)
        #expect(advice.dayHeadline == "Größter Hebel der letzten 7 Nächte: Schlafzeitpunkt – im Schnitt 10 Punkte.")
        // The earlier of the usual lights-out (23:15 − 15 min) and the target bedtime.
        #expect(time(lever.time) == "22:45")
        #expect(lever.actionText
            == "Licht aus ungefähr um 22:45 und aufwachen wie sonst um 06:55 – gleichmäßige Zeiten halten deinen Rhythmus stabil.")
        #expect(lever.dayText == "Schlafzeitpunkt: im Schnitt 10 Punkte pro Nacht. " + lever.actionText)
        #expect(lever.eveningText == "Licht aus ungefähr um 22:45 und aufwachen wie sonst um 06:55.")
        #expect(advice.eveningText == lever.eveningText)
        #expect(advice.selfDetermination == "Wenn du noch nicht müde bist, darf es auch etwas später werden.")
    }

    @Test func atMostTwoLeversBiggestFirstWithOneLightsOut() throws {
        // Duration 70 → 12, timing 0 → 10, latency 0 → 5, continuity 80 → 4 points.
        let advice = try #require(coach(nights(7, parts([.duration: 70, .timing: 0, .latency: 0, .continuity: 80]))))
        #expect(advice.levers.map(\.factor) == [.duration, .timing])
        // Both steps name the earlier lights-out (22:40 for the need), so the evening has one time.
        #expect(advice.levers.map { time($0.time) } == ["22:40", "22:40"])
        #expect(advice.levers[0].actionText == "Licht aus um 22:40 – dann bleibt bis 06:55 Zeit für deinen Schlafbedarf von 8 h.")
        #expect(advice.levers[0].eveningText == "Licht aus um 22:40 – dann bleibt bis 06:55 genug Zeit zum Schlafen.")
        #expect(advice.levers[1].eveningText == "Licht aus ungefähr um 22:40 und aufwachen wie sonst um 06:55.")
    }

    @Test func eachLeverNeedsThreeNightsAndThreePoints() throws {
        // Latency (5 %) at 0 costs 5 points, but only in two of five nights – 2 on average: not a lever.
        var list = nights(5, Self.good)
        list[0] = night(list[0].wakeDay, parts([.latency: 0]))
        list[1] = night(list[1].wakeDay, parts([.latency: 0]))
        #expect(try #require(coach(list)).levers.isEmpty)
        // Exactly 3 points on average counts: latency 40 → 60 × 5 % = 3.
        let latency = try #require(coach(nights(3, parts([.latency: 40]))))
        #expect(latency.levers.map(\.factor) == [.latency])
        #expect(latency.levers.first?.eveningText == "Abendroutine ab 22:10 – das erleichtert das Einschlafen.")
        #expect(time(latency.levers.first?.time) == "22:10")
        // Two scored nights are too few for any advice.
        #expect(coach(nights(2, parts([.timing: 0]))) == nil)
    }

    @Test func onlyTheLastSevenRecentNightsCount() throws {
        // Seven good recent nights, older bad ones (8th and beyond), a bad one beyond 14 days, and tonight's own.
        var list = nights(7, Self.good)
        list.append(night(clock.day(tonightDay, adding: -8), parts([.duration: 0])))
        list.append(night(clock.day(tonightDay, adding: -20), parts([.duration: 0])))
        list.append(night(tonightDay, parts([.duration: 0])))
        list.append(NightAnalysis(wakeDay: clock.day(tonightDay, adding: -9)))
        let advice = try #require(coach(list))
        #expect(advice.nights == 7)
        #expect(advice.levers.isEmpty)
        #expect(advice.dayHeadline == "In den letzten 7 Nächten hat kein Teil deines Schlafwerts viele Punkte gekostet.")
        #expect(advice.eveningText == "Mach weiter wie bisher – Licht aus um 22:40.")
        // Nights older than two weeks don't make advice on their own.
        let old = (15...21).map { night(clock.day(tonightDay, adding: -$0), parts([.timing: 0])) }
        #expect(coach(old) == nil)
    }

    @Test func continuityStepFollowsWhatWasWeak() throws {
        // Lying awake in bed (efficiency 75 %): go to bed when tired, get up after ~20 minutes awake.
        let lowEfficiency = try #require(coach(nights(4, parts([.continuity: 50]), efficiency: 0.75)))
        let lever = try #require(lowEfficiency.levers.first)
        #expect(lever.factor == .continuity)
        #expect(lever.eveningText == "Ab 22:40 ins Bett, sobald du müde bist.")
        #expect(lever.actionText.contains("wenn du länger als etwa 20 Minuten wach liegst"))
        // Waking in the night (efficiency fine): a dark, quiet, cool room and little to drink from the wind-down.
        let wakeUps = try #require(coach(nights(4, parts([.continuity: 50]))))
        #expect(wakeUps.levers.first?.eveningText
            == "Ab 22:10 nur noch wenig trinken und das Schlafzimmer dunkel, ruhig und kühl machen.")
    }

    @Test func eveningTextsCarryNoPointsAndNoDebt() throws {
        let cases: [[SleepScore.Factor: Int]] = [
            parts([.duration: 40]), parts([.timing: 20]), parts([.latency: 0]), parts([.continuity: 40]),
            parts([.depth: 0, .duration: 100]),
        ]
        for parts in cases {
            let advice = try #require(coach(nights(7, parts)))
            let lever = try #require(advice.levers.first)
            for text in [lever.eveningText, advice.eveningText] {
                #expect(!text.contains("Punkt"))
                #expect(!text.contains("Schuld"))
                #expect(!text.contains("Schlafwert"))
            }
            #expect(lever.time != nil)
            #expect(lever.dayText.contains("Punkte pro Nacht"))
        }
        // Without the usual timing the rhythm step uses the target bedtime and tonight's alarm.
        var noUsual = regularity
        noUsual.usual = nil
        let advice = try #require(coach(nights(7, parts([.timing: 20])), regularity: noUsual))
        #expect(advice.levers.first?.eveningText == "Licht aus ungefähr um 22:45 und aufwachen um 06:55.")
    }

    /// The coach's evening line is what the Buddy row says in the evening: calm enough for
    /// `BuddyCopy.isCalmForEvening`, so it is never swapped for the default sentence.
    @Test func everyEveningLineReachesTheBuddyRow() throws {
        let cases: [(parts: [SleepScore.Factor: Int], efficiency: Double)] = [
            (parts([.duration: 40]), 0.95), (parts([.timing: 20]), 0.95), (parts([.latency: 0]), 0.95),
            (parts([.continuity: 40]), 0.95), (parts([.continuity: 40]), 0.8), (parts([.depth: 0]), 0.95),
            (parts([.duration: 40, .timing: 20]), 0.95), (Self.good, 0.95),
        ]
        let evening = clock.date(day: "2026-11-22", minutes: 21 * 60 + 30)!
        for item in cases {
            let advice = try #require(coach(nights(7, item.parts, efficiency: item.efficiency)))
            #expect(advice.levers.count <= ScoreCoach.maximumLevers)
            for text in advice.levers.map(\.eveningText) + [advice.eveningText] {
                #expect(BuddyCopy.isCalmForEvening(text), "\(text)")
            }
            let context = BuddyContext(now: evening, clock: clock, windDownAt: tonight.bedtime?.windDownAt,
                                       lightsOutAt: tonight.bedtime?.lightsOut, eveningAction: advice.eveningText)
            #expect(context.phase == .evening)
            let message = BuddyMessage.message(for: context, presence: .compact)
            #expect(message?.kind == .evening)
            #expect(message?.text == advice.eveningText)
            #expect(message?.action == .openRoutine)
        }
    }

    @Test func coachReadsAWholeAnalysis() throws {
        let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)
        // Fourteen short nights (6 h) at a regular time.
        let list = (1...14).map { offset -> HealthNight in
            let day = clock.day("2026-11-22", adding: -14 + offset)
            let end = clock.date(day: day, minutes: 6 * 60 + 45)!
            let start = end.addingTimeInterval(-6 * 3600)
            return HealthNight(wakeDay: day, source: watch, segments: [
                StageSegment(start: start, end: start.addingTimeInterval(3 * 3600), stage: .core),
                StageSegment(start: start.addingTimeInterval(3 * 3600), end: start.addingTimeInterval(3 * 3600 + 300), stage: .awake),
                StageSegment(start: start.addingTimeInterval(3 * 3600 + 300), end: end, stage: .rem),
            ])
        }
        let analysis = DayAnalysis.run(AnalysisInput(nights: list, clock: clock, now: clock.date(day: "2026-11-22", minutes: 10 * 60)!))
        let advice = try #require(ScoreCoach.coach(analysis, clock: clock))
        #expect(advice.nights == 7)
        #expect(advice.levers.first?.factor == .duration)
        #expect(advice.levers.count <= ScoreCoach.maximumLevers)
        #expect(advice.dayHeadline.hasPrefix("Größter Hebel der letzten 7 Nächte: Schlafdauer"))
    }
}
