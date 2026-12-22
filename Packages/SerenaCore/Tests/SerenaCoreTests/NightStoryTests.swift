import Foundation
import Testing
@testable import SerenaCore

private let nsClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let nsWatch = SleepSource(id: "watch", name: "Apple Watch", kind: .appleWatch)

/// A staged night: `asleepHours` asleep ending at 06:45 on `day`, `awakenings` 6-minute awakenings,
/// `deepShare` of the asleep time deep and 22 % REM.
private func nsNight(_ day: String, asleepHours: Double = 7.5, awakenings: Int = 1, deepShare: Double = 0.18,
                     onset: String? = nil) -> HealthNight {
    let end = nsClock.date(day: day, minutes: 6 * 60 + 45)!
    let asleep = asleepHours * 3600
    let awake = Double(awakenings) * 360
    var start = end.addingTimeInterval(-(asleep + awake))
    if let onset, let minutes = ClockMinutes.parse(onset) {
        start = nsClock.date(day: nsClock.day(day, adding: minutes >= 12 * 60 ? -1 : 0), minutes: minutes)!
    }
    let total = end.timeIntervalSince(start) - awake
    let pieces = awakenings + 1
    let piece = total / Double(pieces)
    var segments: [StageSegment] = []
    var cursor = start
    for index in 0..<pieces {
        let deep = piece * deepShare, rem = piece * 0.22
        segments.append(StageSegment(start: cursor, end: cursor + deep, stage: .deep))
        segments.append(StageSegment(start: cursor + deep, end: cursor + piece - rem, stage: .core))
        segments.append(StageSegment(start: cursor + piece - rem, end: cursor + piece, stage: .rem))
        cursor += piece
        if index < awakenings {
            segments.append(StageSegment(start: cursor, end: cursor + 360, stage: .awake))
            cursor += 360
        }
    }
    return HealthNight(wakeDay: day, source: nsWatch, segments: segments)
}

private func nsAnalysis(_ nights: [HealthNight], vitals: [String: NightVitals] = [:], logs: [NightLog] = [],
                        today: String) -> SleepAnalysis {
    DayAnalysis.run(AnalysisInput(nights: nights, vitals: vitals, logs: logs, clock: nsClock,
                                  now: nsClock.date(day: today, minutes: 9 * 60)!))
}

@Suite("Night story and ratings")
struct NightStoryTests {
    @Test func heartRateDipNeedsTheDaytimeRate() {
        var vitals = NightVitals(heartRate: 50)
        #expect(vitals.heartRateDip == nil)
        vitals.daytimeHeartRate = 62.5
        #expect(abs((vitals.heartRateDip ?? 0) - 0.2) < 0.0001)
        let hourly = (8..<22).map { hour in
            TimedValue(start: nsClock.date(day: "2026-11-21", minutes: hour * 60)!, value: hour == 18 ? 140 : 70)
        }
        #expect(NightVitalsBuilder.daytimeHeartRate(hourly: hourly, day: "2026-11-21", clock: nsClock) == 70)
        #expect(NightVitalsBuilder.daytimeHeartRate(hourly: Array(hourly.prefix(4)), day: "2026-11-21", clock: nsClock) == nil)
    }

    @Test func ratingsCoverEveryMeasuredAspect() throws {
        let days = (0..<10).map { nsClock.day("2026-11-13", adding: $0) }
        let vitals = ["2026-11-22": NightVitals(heartRate: 52, daytimeHeartRate: 66)]
        let analysis = nsAnalysis(days.map { nsNight($0) }, vitals: vitals, today: "2026-11-22")
        let night = try #require(analysis.nights["2026-11-22"])
        let ratings = NightRatings.rate(night, history: Array(analysis.nights.values))
        let factors = Set(ratings.map(\.factor))
        #expect(factors.isSuperset(of: [.timeAsleep, .heartRateDip, .rem, .deep, .efficiency, .continuity]))
        #expect(ratings.first { $0.factor == .heartRateDip }?.rating == .excellent)
        #expect(ratings.first { $0.factor == .timeAsleep }?.typicalText?.hasPrefix("Sonst 7 h 30 min") == true)
        let continuity = try #require(ratings.first { $0.factor == .continuity })
        #expect(continuity.valueText == "1 Wachphase · 6 min wach")
        #expect(continuity.explanation == "Gut durchgeschlafen: 1 Wachphase, 6 min wach.")
        #expect(continuity.typicalText == "Sonst 6 min – 6 min wach")
        #expect(NightFactor.latency.title == "Einschlafzeit")
        #expect(Rating.fair.title == "Mittel")
        #expect(Rating(score: 86) == .excellent)
        #expect(Rating(score: 50) == .fair)
        #expect(Rating(score: 49.9) == .poor)
        #expect(NightRatings.dipScore(0.03) < NightRatings.dipScore(0.15))
    }

    @Test func standoutNightAfterAWeekOfOrdinaryOnes() throws {
        let days = (0..<8).map { nsClock.day("2026-11-14", adding: $0) }
        var nights = days.dropLast().map { nsNight($0, asleepHours: 6.6, awakenings: 3, deepShare: 0.12) }
        nights.append(nsNight("2026-11-21", asleepHours: 8.2, awakenings: 0, deepShare: 0.24))
        let analysis = nsAnalysis(nights, today: "2026-11-21")
        let night = try #require(analysis.nights["2026-11-21"])
        let story = NightStory.write(for: night, history: Array(analysis.nights.values), clock: nsClock)
        #expect(story.mood == .great)
        #expect(story.headline == "Eine herausragende Nacht" || story.headline.contains("starke"))
        #expect(story.body.contains("mehr als in der Nacht davor"))
        #expect(story.body.contains("Dein Tiefschlaf stach mit"))
    }

    @Test func shortBrokenNightIsCalledThat() throws {
        let days = (0..<8).map { nsClock.day("2026-11-14", adding: $0) }
        var nights = days.dropLast().map { nsNight($0, asleepHours: 7.8, awakenings: 1) }
        nights.append(nsNight("2026-11-21", asleepHours: 5.5, awakenings: 7))
        let log = NightLog(wakeDay: "2026-11-21", tags: ["alcohol"], origin: .tapped)
        let analysis = nsAnalysis(nights, logs: [log], today: "2026-11-21")
        let night = try #require(analysis.nights["2026-11-21"])
        let story = NightStory.write(for: night, history: Array(analysis.nights.values),
                                     context: NightStory.Context(log: log, exerciseMinutes: 60), clock: nsClock)
        #expect(story.headline == "Kurze Nacht, unruhiger Schlaf")
        #expect(story.mood == .tough)
        #expect(story.body.contains("weniger als die"))
        #expect(story.body.contains("7-mal aufgewacht"))
        #expect(story.body.contains("Alkohol"))
        #expect(story.body.contains("Training gestern (1 h)"))
    }

    @Test func unmeasuredWakeUpsAreNeverCalledRestless() throws {
        let days = (0..<8).map { nsClock.day("2026-11-14", adding: $0) }
        let analysis = nsAnalysis(days.map { nsNight($0, asleepHours: 7.8, awakenings: 1) }, today: "2026-11-21")
        var night = try #require(analysis.nights["2026-11-21"])
        // A source that wrote one unbroken block: whatever the counts say, wake-ups weren't measured.
        night.metrics?.interruptionsMeasured = false
        night.metrics?.awakenings = 6
        night.metrics?.wasoMinutes = 70
        let story = NightStory.write(for: night, history: Array(analysis.nights.values), clock: nsClock)
        #expect(!story.headline.contains("unruhig"))
        #expect(!story.body.contains("aufgewacht"))
        #expect(!story.body.contains("unterbrochen"))
        night.metrics?.interruptionsMeasured = true
        let measured = NightStory.write(for: night, history: Array(analysis.nights.values), clock: nsClock)
        #expect(measured.body.contains("6-mal aufgewacht"))
    }

    @Test func debtClosesTheStoryWithTonightsLightsOut() throws {
        let days = (0..<6).map { nsClock.day("2026-11-16", adding: $0) }
        let nights = days.map { nsNight($0, asleepHours: 6) }
        let analysis = nsAnalysis(nights, today: "2026-11-21")
        let night = try #require(analysis.nights["2026-11-21"])
        let lightsOut = nsClock.date(day: "2026-11-21", minutes: 22 * 60 + 30)!
        let story = NightStory.write(for: night, history: Array(analysis.nights.values),
                                     context: NightStory.Context(tonightLightsOut: lightsOut), clock: nsClock)
        // The debt and tonight's lights-out stay out of the body: the app shows them only by day.
        let hint = try #require(story.tonightHint)
        #expect(hint.hasPrefix("Etwas Schlafschuld ist noch offen ("))
        #expect(hint.hasSuffix("Licht aus um 22:30 wäre heute ein guter Zeitpunkt."))
        #expect(!story.body.contains("Schlafschuld"))
        #expect(!story.body.contains("Schlafkonto"))
        #expect(!story.body.contains("Licht aus"))
        #expect(!hint.contains("Schlafkonto"))
        #expect(!hint.contains("spätestens"))
        #expect(!hint.contains("abzubauen"))
        let plain = NightStory.write(for: night, history: Array(analysis.nights.values), clock: nsClock)
        #expect(plain.tonightHint == "Etwas Schlafschuld ist noch offen (\(SerenaFormat.duration(night.debt?.minutes ?? 0))).")
        // Under an hour of debt: no hint at all.
        let rested = (0..<6).map { nsClock.day("2026-11-16", adding: $0) }.map { nsNight($0, asleepHours: 8.5) }
        let restedAnalysis = nsAnalysis(rested, today: "2026-11-21")
        let restedNight = try #require(restedAnalysis.nights["2026-11-21"])
        #expect((restedNight.debt?.minutes ?? 0) < 60)
        let calm = NightStory.write(for: restedNight, history: Array(restedAnalysis.nights.values),
                                    context: NightStory.Context(tonightLightsOut: lightsOut), clock: nsClock)
        #expect(calm.tonightHint == nil)
    }

    @Test func headlinesStayCalmAndWithinTheNumbers() throws {
        // Hand-made nights: 8 h asleep in one piece, judged against 8 h.
        func night(_ day: String, score: Int, debt: Double = 0) -> NightAnalysis {
            let end = nsClock.date(day: day, minutes: 7 * 60)!
            let metrics = NightMetrics(segments: [StageSegment(start: end.addingTimeInterval(-8 * 3600), end: end, stage: .asleep)])
            let sleepScore = SleepScore(score: score, label: ScoreLabel(score: score), contributors: [], asleepMinutes: 480,
                                        needMinutes: 480, hasStages: false)
            let sleepDebt = SleepDebt(minutes: debt, level: SleepDebt.Level(minutes: debt), needMinutes: 480, nights: [])
            return NightAnalysis(wakeDay: day, metrics: metrics, score: sleepScore, debt: sleepDebt)
        }
        func headline(_ tonight: NightAnalysis, after history: [NightAnalysis] = []) -> String {
            NightStory.write(for: tonight, history: history, clock: nsClock).headline
        }
        // A strong night is just that – the debt doesn't spoil the headline.
        #expect(headline(night("2026-11-21", score: 86, debt: 150)) == "Eine starke Nacht")
        #expect(headline(night("2026-11-21", score: 55), after: [night("2026-11-20", score: 75)]) == "Schwächer als die Nacht davor")
        #expect(headline(night("2026-11-21", score: 55)) == "Eine schwächere Nacht")
        let headlines = [86, 72, 64, 55, 40].map { headline(night("2026-11-21", score: $0, debt: 200)) }
        for text in headlines {
            #expect(!text.contains("Schlafschuld"), "\(text)")
            #expect(!text.contains("schwierig"), "\(text)")
            #expect(!text.contains("Deutlich"), "\(text)")
        }
    }

    @Test func typicalRangeIsTheMiddleHalf() throws {
        let range = try #require(TypicalRange.of([1, 2, 3, 4, 5, 6, 7, 8, 9]))
        #expect(range == 3...7)
        #expect(TypicalRange.of([1, 2, 3]) == nil)
    }

    @Test func formatsLikePeopleSayIt() {
        #expect(SerenaFormat.duration(477) == "7 h 57 min")
        #expect(SerenaFormat.duration(480) == "8 h")
        #expect(SerenaFormat.duration(45) == "45 min")
        #expect(SerenaFormat.short(477) == "7 h 57 min")
        #expect(SerenaFormat.short(45) == "45 min")
        #expect(SerenaFormat.clockDuration(seconds: 16_463) == "4:34:23")
        #expect(SerenaFormat.signedDuration(-66) == "−1 h 6 min")
        #expect(SerenaFormat.signedDuration(25) == "+25 min")
        #expect(SerenaFormat.clock(-66) == "22:54")
        #expect(SerenaFormat.percent(0.917) == "92 %")
        #expect(SerenaFormat.percent(-0.05) == "−5 %")
        #expect(SerenaFormat.oneDecimal(58.13) == "58,1")
        #expect(SerenaFormat.oneDecimal(-0.34) == "−0,3")
        #expect(SerenaFormat.oneDecimal(-0.01) == "0,0")
        #expect(SerenaFormat.plural(1, "Nacht", "Nächte") == "1 Nacht")
        #expect(SerenaFormat.plural(2, "Nacht", "Nächte") == "2 Nächte")
        #expect(SerenaFormat.times(1) == "einmal")
        #expect(SerenaFormat.times(7) == "7-mal")
        #expect(SerenaFormat.dayTitle("2026-11-22", clock: nsClock) == "So., 22. Nov.")
        #expect(SerenaFormat.dayTitle("2027-01-04", clock: nsClock) == "Mo., 4. Jän.")
        #expect(SerenaFormat.dayTitle("2026-05-01", clock: nsClock) == "Fr., 1. Mai")
        #expect(SerenaFormat.dayTitle("kein Tag", clock: nsClock) == "kein Tag")
        #expect(SerenaFormat.relativeDay("2026-11-22", today: "2026-11-22", clock: nsClock) == "Heute")
        #expect(SerenaFormat.relativeDay("2026-11-21", today: "2026-11-22", clock: nsClock) == "Gestern")
        #expect(SerenaFormat.relativeDay("2026-11-22", today: "2026-11-25", clock: nsClock) == "Sonntag, 22. November")
        #expect(SerenaFormat.relativeDay("2026-03-10", today: "2026-03-14", clock: nsClock) == "Dienstag, 10. März")
        #expect(SerenaFormat.relativeDay("2025-01-15", today: "2026-11-22", clock: nsClock) == "15. Jänner 2025")
    }

    @Test func trendCardsCompareWithTheTypicalRange() throws {
        let days = (0..<12).map { nsClock.day("2026-11-10", adding: $0) }
        var nights = days.dropLast().map { nsNight($0, asleepHours: 7.3, deepShare: 0.15) }
        nights.append(nsNight("2026-11-21", asleepHours: 8.6, deepShare: 0.24))
        let analysis = nsAnalysis(nights, today: "2026-11-21")
        let cards = SleepTrends.cards(analysis, clock: nsClock)
        let asleep = try #require(cards.first { $0.metric == .timeAsleep })
        #expect(asleep.status == .aboveNormal)
        #expect(asleep.tone == .good)
        #expect(asleep.band != nil)
        #expect(asleep.samples.count == 12)
        #expect(asleep.samples.last?.day == "2026-11-21")
        #expect(asleep.valueText == "8 h 36 min")
        #expect(asleep.status.title == "Über normal")
        #expect(asleep.bandText?.hasPrefix("Typisch: 7 h") == true)
        #expect(TrendMetric.sleepingHeartRate.text(58.13) == "58,1 S/min")
        #expect(TrendMetric.efficiency.rangeText(91...94.4) == "91–94 %")
        #expect(TrendMetric.sleepScore.text(82.4) == "82")
        #expect(TrendMetric.sleepScore.rangeText(74...87) == "74–87")
        #expect(TrendMetric.timeAsleep.rangeText(386...450) == "6 h 26 min – 7 h 30 min")
        #expect(TrendMetric.bedtime.rangeText(652...703) == "22:52 – 23:43")
        let deep = try #require(cards.first { $0.metric == .deep })
        #expect(deep.status == .aboveNormal)
        let wake = try #require(cards.first { $0.metric == .wakeTime })
        #expect(wake.status == .normal)
        #expect(wake.valueText == "06:45")
        let hr = try #require(cards.first { $0.metric == .sleepingHeartRate })
        #expect(hr.status == .noData)
        #expect(hr.valueText == "Keine Daten")
    }

    @Test func fewNightsMeanTheRangeIsStillBeingLearned() throws {
        let nights = (0..<3).map { nsNight(nsClock.day("2026-11-19", adding: $0)) }
        let analysis = nsAnalysis(nights, today: "2026-11-21")
        let card = SleepTrends.card(.timeAsleep, analysis: analysis, day: "2026-11-21", clock: nsClock)
        #expect(card.status == .calibrating)
        #expect(card.status.title == "Lernt noch")
        #expect(card.nightsToBand == 3)
    }

    @Test func sleepBankShowsDebtAndBalance() throws {
        let short = (0..<6).map { nsNight(nsClock.day("2026-11-16", adding: $0), asleepHours: 6) }
        let debtCard = SleepTrends.card(.sleepBank, analysis: nsAnalysis(short, today: "2026-11-21"), day: "2026-11-21", clock: nsClock)
        #expect(debtCard.status == .debt)
        #expect((debtCard.value ?? 0) < -60)
        #expect(debtCard.valueText.hasPrefix("−"))
        let long = (0..<6).map { nsNight(nsClock.day("2026-11-16", adding: $0), asleepHours: 9) }
        let creditCard = SleepTrends.card(.sleepBank, analysis: nsAnalysis(long, today: "2026-11-21"), day: "2026-11-21", clock: nsClock)
        #expect(creditCard.status == .surplus)
        #expect(creditCard.tone == .good)
    }

    @Test func bedtimeBandWorksAcrossMidnight() throws {
        let days = (0..<10).map { nsClock.day("2026-11-12", adding: $0) }
        var nights = days.dropLast().enumerated().map { index, day in
            nsNight(day, onset: index.isMultiple(of: 2) ? "23:40" : "00:20")
        }
        nights.append(nsNight("2026-11-21", onset: "01:50"))
        let analysis = nsAnalysis(nights, today: "2026-11-21")
        let card = SleepTrends.card(.bedtime, analysis: analysis, day: "2026-11-21", clock: nsClock)
        #expect(card.status == .later)
        #expect(card.valueText == "01:50")
        let band = try #require(card.band)
        #expect(band.lowerBound < band.upperBound)
        let summary = SleepTrends.summary(.timeAsleep, analysis: analysis, from: "2026-11-12", to: "2026-11-21", clock: nsClock)
        #expect(summary.samples.count == 10)
        #expect(summary.best != nil && summary.worst != nil)
    }
}


@Suite("Health cache and brief")
struct HealthRecordTests {
    @Test func recordsRoundTripAndFeedTheAnalysis() throws {
        let days = (0..<8).map { nsClock.day("2026-11-14", adding: $0) }
        let records = days.map { day in
            HealthDayRecord(wakeDay: day, night: nsNight(day), vitals: NightVitals(heartRate: 54, hrv: 48, daytimeHeartRate: 66),
                            exerciseMinutes: 30)
        }
        let data = try #require(records[0].encoded())
        #expect(HealthDayRecord.decoded(data) == records[0])
        #expect(HealthDayRecord.decoded(Data("{\"wakeDay\":\"2026-11-14\"}".utf8))?.night == nil)
        let now = nsClock.date(day: "2026-11-21", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: [], settings: SerenaSettings(), clock: nsClock, now: now))
        #expect(analysis.latest?.wakeDay == "2026-11-21")
        #expect(analysis.latest?.vitals?.heartRateDip != nil)
        let brief = SerenaBrief.make(analysis: analysis, story: nil, settings: SerenaSettings(), openNight: nil, clock: nsClock, now: now)
        #expect(brief.lastNight?.score != nil)
        #expect(brief.tonight?.wakeDay == "2026-11-22")
        #expect(brief.tonight?.lightsOutAt != nil)
        var later = brief
        later.generatedAt = now.addingTimeInterval(60)
        #expect(later.hasSameContent(as: brief))
        later.debtMinutes = 999
        #expect(!later.hasSameContent(as: brief))
    }

    @Test func seriesAreThinnedAndClipped() {
        let start = nsClock.date(day: "2026-11-20", minutes: 23 * 60)!
        let readings = (0..<600).map { TimedValue(start: start.addingTimeInterval(Double($0) * 60), value: 60 - Double($0 % 10)) }
        let thinned = NightSeries.thinned(readings, limit: 100)
        #expect(thinned.count <= 100)
        #expect(thinned.count > 80)
        let series = NightSeries.make(heartRate: readings, hrv: [], respiratoryRate: [],
                                      oxygen: [TimedValue(start: start.addingTimeInterval(3600), value: 96)],
                                      from: start.addingTimeInterval(3600), to: start.addingTimeInterval(7200))
        #expect(series.heartRate.allSatisfy { $0.start >= start.addingTimeInterval(2700) })
        #expect(series.oxygen.first?.value == 0.96)
    }
}

@Suite("Demo sleep")
struct DemoSleepTests {
    @Test func demoNightsLookLikeRealOnes() throws {
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: nsClock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: nsClock)
        #expect(records.count == 45)
        #expect(logs.count == 28)
        #expect(records == DemoSleep.records(endingOn: "2026-11-22", clock: nsClock))
        let now = nsClock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: SerenaSettings(), clock: nsClock, now: now))
        let latest = try #require(analysis.latest)
        #expect(latest.wakeDay == "2026-11-22")
        let score = try #require(latest.score?.score)
        #expect(score >= 80)
        let asleep = latest.metrics?.asleepMinutes ?? 0
        #expect(asleep > 420 && asleep < 510)
        #expect(latest.metrics?.latencyMinutes != nil)
        let scores = analysis.nights.values.compactMap { $0.score?.score }
        #expect(scores.count == 45)
        #expect(scores.min() ?? 100 < 80)
        for record in records {
            let metrics = try #require(record.night.flatMap { NightMetrics(segments: $0.segments) })
            #expect(metrics.asleepMinutes > 300 && metrics.asleepMinutes < 600, "\(record.wakeDay)")
            let deep = metrics.share(of: .deep) ?? 0
            #expect(deep > 0.08 && deep < 0.35, "\(record.wakeDay) deep \(deep)")
        }
        let story = NightStory.write(for: latest, history: Array(analysis.nights.values), clock: nsClock)
        #expect(story.mood == .great || story.mood == .good)
    }
}

@Suite("Tour")
struct TourCatalogTests {
    @Test func catalogIsConsistent() {
        #expect(SerenaTour.catalog.problems().isEmpty)
        #expect(SerenaTour.catalog.allSteps.count == 11)
        #expect(SerenaTour.version == 2)
        #expect(SerenaTour.catalog.allSteps.map(\.id) == ["welcome", "need", "evening-routine", "bed", "alarm", "night",
                                                           "check-in", "insights", "library", "everywhere", "finish"])
    }

    // Version 2: people who took the tour before see only „Deine Abendroutine“ as „Neu in Serena“.
    @Test func newStepsForPeopleWhoTookTheTour() {
        #expect(SerenaTour.catalog.steps(newerThan: 1).map(\.id) == ["whats-new", "evening-routine", "finish"])
        #expect(SerenaTour.catalog.steps(newerThan: 2).isEmpty)
        #expect(SerenaTour.catalog.steps(newerThan: 0).count == 11)
    }

    // The tour names the tabs Heute · Nächte · Routine · Wecker – none of the old ones, and no light-sleep claim.
    @Test func stepsNameTheCurrentTabs() {
        for step in SerenaTour.catalog.allSteps {
            for text in [step.body, step.macBody] {
                for old in ["Tab \u{201E}Schlaf\u{201C}", "\u{201E}Schlaf\u{201C}", "Erholung", "Bibliothek", "oben auf den Wecker",
                            "leicht"] {
                    #expect(!text.contains(old), "\(step.id): \(old)")
                }
            }
        }
        let text = SerenaTour.catalog.allSteps.map { $0.body + " " + $0.macBody }.joined(separator: " ")
        for tab in ["\u{201E}Heute\u{201C}", "\u{201E}Nächte\u{201C}", "\u{201E}Routine\u{201C}", "\u{201E}Wecker\u{201C}"] {
            #expect(text.contains(tab), "\(tab)")
        }
        var snapshot = SerenaTourSnapshot()
        snapshot.isEveningRoutineOpen = true
        #expect(snapshot != SerenaTourSnapshot())
    }
}

@Suite("Impact board")
struct ImpactBoardTests {
    @Test func demoNightsShowImpactsAndLockedTags() throws {
        let records = DemoSleep.records(endingOn: "2026-11-22", clock: nsClock)
        let logs = DemoSleep.logs(endingOn: "2026-11-22", clock: nsClock)
        let now = nsClock.date(day: "2026-11-22", minutes: 9 * 60)!
        let analysis = DayAnalysis.run(HealthDayRecord.input(records, logs: logs, settings: SerenaSettings(), clock: nsClock, now: now))
        let board = SleepInsights.board(analysis, records: records, logs: logs, settings: SerenaSettings(), clock: nsClock)
        #expect(board.nights >= 40)
        #expect(!(board.confirmed + board.hints).isEmpty)
        let all = board.confirmed + board.hints
        #expect(all.allSatisfy { $0.withCount >= 5 && $0.withoutCount >= 5 })
        if let alcohol = all.first(where: { $0.factor.id.contains("alcohol") }) {
            #expect(alcohol.impactPercent < 0)
            #expect(alcohol.impactText.hasPrefix("−"))
        }
        let report = SleepInsights.report(analysis, records: records, logs: logs, settings: SerenaSettings(), clock: nsClock,
                                          today: "2026-11-22")
        #expect(report.nights >= 40)
        let row = ImpactRow(factor: InsightFactor.tag("reading"), impactPercent: 4.4, withCount: 6, withoutCount: 9, confidence: nil)
        #expect(row.impactText == "+4 %")
    }
}
