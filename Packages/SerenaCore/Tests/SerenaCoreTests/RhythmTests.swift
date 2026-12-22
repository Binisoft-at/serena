import Foundation
import Testing
@testable import SerenaCore

/// Made-up nights for the rhythm tests (Vienna in November: no DST change, always +01:00).
struct RhythmTestData {
    let clock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

    func t(_ text: String) -> Date { ExchangeDate.parse(text)! }

    /// `time` ("23:10") of the night that ends on `wakeDay`: times from 12:00 on are the evening before.
    func moment(_ wakeDay: String, _ time: String) -> Date {
        let minutes = ClockMinutes.parse(time)!
        let day = minutes >= 720 ? clock.day(wakeDay, adding: -1) : wakeDay
        return t("\(day)T\(time):00+01:00")
    }

    func night(_ wakeDay: String, _ onset: String, _ wake: String, asleep: Double? = nil, latency: Double? = nil,
               alarm: Bool = false) -> RhythmNight {
        RhythmNight(wakeDay: wakeDay, onset: moment(wakeDay, onset), wake: moment(wakeDay, wake), asleepMinutes: asleep,
                    latencyMinutes: latency, wokeByAlarm: alarm)
    }

    /// `count` wake days ending with `last`, oldest first.
    func days(_ count: Int, endingOn last: String = "2026-11-22") -> [String] {
        (0..<count).map { clock.day(last, adding: $0 - (count - 1)) }
    }

    func chronotype(msfsc: Int) -> Chronotype {
        Chronotype(freeMidSleep: msfsc, workMidSleep: msfsc, correctedFreeMidSleep: msfsc, freeOnset: msfsc - 240,
                   workOnset: msfsc - 240, freeSleepMinutes: 480, workSleepMinutes: 480, weekSleepMinutes: 480,
                   socialJetLagMinutes: 0, relativeSocialJetLagMinutes: 0, freeNights: 4, workNights: 10,
                   freeDaysUsedAlarm: false, category: ChronotypeCategory(correctedFreeMidSleep: msfsc), jetLag: .low,
                   explanation: "")
    }
}

@Suite("Rhythm: nights in")
struct RhythmNightInputTests {
    let data = RhythmTestData()

    @Test func diaryNightGivesOnsetLatencyAndAlarm() throws {
        let log = NightLog(wakeDay: "2026-11-22", inBedAt: data.t("2026-11-21T22:50:00+01:00"),
                           asleepAt: data.t("2026-11-21T23:05:00+01:00"), wokeAt: data.t("2026-11-22T06:50:00+01:00"),
                           awakeMinutes: 20, origin: .alarm)
        let night = try #require(RhythmNight(log: log))
        #expect(night.onset == data.t("2026-11-21T23:05:00+01:00"))
        #expect(night.latencyMinutes == 15)
        #expect(night.asleepMinutes == 465 - 20)
        #expect(night.spanMinutes == 465)
        #expect(night.wokeByAlarm)
        #expect(night.asleepSpans.count == 1)
    }

    @Test func openDiaryNightIsLeftOut() {
        let open = NightLog(wakeDay: "2026-11-22", inBedAt: data.t("2026-11-21T22:50:00+01:00"))
        #expect(RhythmNight(log: open) == nil)
    }

    @Test func healthNightKeepsItsAwakeGap() {
        let night = HealthNight(
            wakeDay: "2026-11-22", source: SleepSource(id: "watch", name: "Sample Watch", kind: .appleWatch),
            segments: [
                StageSegment(start: data.t("2026-11-21T23:10:00+01:00"), end: data.t("2026-11-22T01:00:00+01:00"), stage: .core),
                StageSegment(start: data.t("2026-11-22T01:00:00+01:00"), end: data.t("2026-11-22T01:20:00+01:00"), stage: .awake),
                StageSegment(start: data.t("2026-11-22T01:20:00+01:00"), end: data.t("2026-11-22T03:00:00+01:00"), stage: .deep),
                StageSegment(start: data.t("2026-11-22T03:00:00+01:00"), end: data.t("2026-11-22T06:40:00+01:00"), stage: .rem),
            ],
            inBedStart: data.t("2026-11-21T22:50:00+01:00"))
        let value = RhythmNight(health: night)
        #expect(value.onset == data.t("2026-11-21T23:10:00+01:00"))
        #expect(value.wake == data.t("2026-11-22T06:40:00+01:00"))
        #expect(value.asleepMinutes == 430)
        #expect(value.latencyMinutes == 20)
        #expect(value.asleepSpans.count == 2)
    }

    @Test func healthBeatsDiaryForTheSameDay() {
        let health = HealthNight(
            wakeDay: "2026-11-22", source: SleepSource(id: "watch", name: "Sample Watch", kind: .appleWatch),
            segments: [StageSegment(start: data.t("2026-11-21T23:10:00+01:00"), end: data.t("2026-11-22T06:40:00+01:00"),
                                    stage: .asleep)])
        let sameDay = NightLog(wakeDay: "2026-11-22", inBedAt: data.t("2026-11-21T22:00:00+01:00"),
                               wokeAt: data.t("2026-11-22T06:45:00+01:00"), origin: .alarm)
        let dayBefore = NightLog(wakeDay: "2026-11-21", inBedAt: data.t("2026-11-20T23:00:00+01:00"),
                                 wokeAt: data.t("2026-11-21T07:00:00+01:00"))
        let nights = RhythmNight.combined(health: [health], logs: [sameDay, dayBefore])
        #expect(nights.map(\.wakeDay) == ["2026-11-21", "2026-11-22"])
        #expect(nights.last?.onset == data.t("2026-11-21T23:10:00+01:00"))
        #expect(nights.last?.wokeByAlarm == true)
    }

    @Test func usualTimingAveragesAcrossMidnight() throws {
        let onsets = ["23:40", "00:20", "23:50", "00:10", "23:45", "00:15", "00:00"]
        let nights = zip(data.days(7), onsets).map { data.night($0.0, $0.1, "07:00") }
        let usual = try #require(UsualSleepTiming.of(nights, clock: data.clock))
        #expect(usual.onset == 0)
        #expect(usual.wake == 420)
        #expect(usual.midpoint == 210)
        #expect(usual.spanMinutes == 420)
    }
}

@Suite("Rhythm: regularity")
struct RhythmRegularityTests {
    let data = RhythmTestData()

    @Test func sameTimesEveryDayArePerfectlyRegular() throws {
        let nights = data.days(14).map { data.night($0, "23:00", "07:00") }
        let result = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 14, clock: data.clock)
        let sri = try #require(result.sri)
        #expect(abs(sri - 100) < 1e-9)
        #expect(result.dayPairs == 13)
        #expect(result.coveredDays == 14)
        #expect(result.label == .veryRegular)
        #expect(result.onsetSpread == 0)
        #expect(result.wakeSpread == 0)
        #expect(result.usual?.midpoint == 180)
        #expect(result.explanation.contains("100 von 100 – sehr regelmäßig"))
    }

    @Test func twoHourShiftEveryOtherDay() throws {
        // 23:00–07:00 and 01:00–09:00 by turns: 4 of 24 hours differ between neighbouring days.
        let nights = data.days(14).enumerated().map { i, day in
            i % 2 == 0 ? data.night(day, "23:00", "07:00") : data.night(day, "01:00", "09:00")
        }
        let result = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 14, clock: data.clock)
        let sri = try #require(result.sri)
        #expect(abs(sri - (200.0 * 20 / 24 - 100)) < 1e-9)
        #expect(result.label == .irregular)
        let spread = try #require(result.midpointSpread)
        #expect(abs(spread - (14 * 3600.0 / 13).squareRoot()) < 0.01)
        #expect(result.explanation.contains("– unregelmäßig."))
    }

    @Test func bedtimesAroundMidnightHaveASmallSpread() throws {
        let onsets = ["23:40", "00:20", "23:50", "00:10", "23:45", "00:15", "00:00"]
        let nights = zip(data.days(7), onsets).map { data.night($0.0, $0.1, "07:00") }
        let result = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 7, clock: data.clock)
        let spread = try #require(result.onsetSpread)
        #expect(spread > 10 && spread < 20)
        #expect(result.usual?.onset == 0)
        #expect(result.wakeSpread == 0)
        #expect(result.dayPairs == 6)
    }

    @Test func missingDaysAreUnknownNotAwake() throws {
        let days = data.days(14)
        let nights = days.enumerated().filter { ![4, 5, 6].contains($0.offset) }.map { data.night($0.element, "23:00", "07:00") }
        let result = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 14, clock: data.clock)
        #expect(result.coveredDays == 11)
        #expect(result.dayPairs == 3 + 6)
        let sri = try #require(result.sri)
        #expect(abs(sri - 100) < 1e-9)
    }

    @Test func tooFewDayPairsGiveNoIndex() {
        let days = data.days(14)
        let nights = [0, 2, 4, 6, 8].map { data.night(days[$0], "23:00", "07:00") }
        let result = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 14, clock: data.clock)
        #expect(result.sri == nil)
        #expect(result.dayPairs == 0)
        #expect(result.label == .notEnoughData)
        #expect(result.explanation.contains("Bisher ist es noch keines."))
    }

    @Test func napsCountAsSleep() throws {
        let days = data.days(14)
        let nights = days.map { data.night($0, "23:00", "07:00") }
        let naps = days.enumerated().filter { $0.offset % 2 == 0 }.map {
            Nap(day: $0.element, start: data.t("\($0.element)T14:00:00+01:00"), end: data.t("\($0.element)T14:30:00+01:00"),
                asleepMinutes: 30, source: "serena")
        }
        let result = SleepRegularity.analyze(nights: nights, naps: naps, endingOn: "2026-11-22", days: 14, clock: data.clock)
        let sri = try #require(result.sri)
        // Every pair of days differs in six 5-minute epochs.
        #expect(abs(sri - (200.0 * 282 / 288 - 100)) < 1e-9)
    }

    @Test func fixedOffsetZoneGivesTheSameResult() throws {
        let nights = data.days(14).enumerated().map { i, day in
            i % 3 == 0 ? data.night(day, "23:40", "07:10") : data.night(day, "00:20", "06:50")
        }
        let fixed = DayClock(timeZone: TimeZone(secondsFromGMT: 3600)!)
        let vienna = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", clock: data.clock)
        let plain = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", clock: fixed)
        #expect(vienna == plain)
        let sri = try #require(plain.sri)
        #expect(sri > 70 && sri < 100)
    }

    @Test func windowIsKeptBetweenOneAndFourWeeks() {
        let nights = data.days(40).map { data.night($0, "23:00", "07:00") }
        let short = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 3, clock: data.clock)
        let long = SleepRegularity.analyze(nights: nights, endingOn: "2026-11-22", days: 60, clock: data.clock)
        #expect(short.days == 7)
        #expect(short.coveredDays == 7)
        #expect(long.days == 28)
        #expect(long.dayPairs == 27)
    }

    @Test func labelBands() {
        #expect(RegularityLabel(sri: 92) == .veryRegular)
        #expect(RegularityLabel(sri: 87) == .veryRegular)
        #expect(RegularityLabel(sri: 86.9) == .regular)
        #expect(RegularityLabel(sri: 80) == .regular)
        #expect(RegularityLabel(sri: 79.9) == .somewhatIrregular)
        #expect(RegularityLabel(sri: 70) == .somewhatIrregular)
        #expect(RegularityLabel(sri: 69.9) == .irregular)
        #expect(RegularityLabel(sri: -40) == .irregular)
    }

    @Test func explanationInGerman() {
        let rated = SleepRegularity.explain(sri: -40, dayPairs: 13, label: .irregular, onsetSpread: 37.4, wakeSpread: 2)
        #expect(rated.hasPrefix("Deine Regelmäßigkeit liegt bei −40 von 100 – unregelmäßig. In 30 % der Zeit"))
        #expect(rated.contains("Deine Schlafenszeit schwankte um etwa 35 min, deine Aufwachzeit um weniger als 5 min."))
        #expect(rated.contains("Am meisten schwankte deine Schlafenszeit."))
        let one = SleepRegularity.explain(sri: nil, dayPairs: 1, label: .notEnoughData, onsetSpread: nil, wakeSpread: nil)
        #expect(one == "Serena vergleicht jeden Tag mit dem folgenden und braucht für eine Bewertung mindestens "
            + "5 Paare aufeinanderfolgender Nächte. Bisher ist es eines.")
        let three = SleepRegularity.explain(sri: nil, dayPairs: 3, label: .notEnoughData, onsetSpread: nil, wakeSpread: nil)
        #expect(three.hasSuffix("Bisher sind es 3."))
        #expect(RegularityLabel.notEnoughData.title == "Noch zu wenige Nächte")
    }
}

@Suite("Rhythm: chronotype")
struct RhythmChronotypeTests {
    let data = RhythmTestData()

    /// 2026-11-09 (Monday) … 2026-11-22 (Sunday): work nights 23:00–06:30, free nights 00:30–09:30.
    func fortnight() -> [RhythmNight] {
        data.days(14).map { day in
            data.clock.weekday(day) >= 6 ? data.night(day, "00:30", "09:30") : data.night(day, "23:00", "06:30")
        }
    }

    @Test func midSleepsCatchUpCorrectionAndSocialJetLag() throws {
        let type = try #require(Chronotype.estimate(nights: fortnight(), settings: SerenaSettings(),
                                                    endingOn: "2026-11-22", clock: data.clock))
        #expect(type.freeNights == 4)
        #expect(type.workNights == 10)
        #expect(type.workMidSleep == 165)
        #expect(type.freeMidSleep == 300)
        #expect(type.freeSleepMinutes == 540)
        #expect(type.workSleepMinutes == 450)
        #expect(abs(type.weekSleepMinutes - 3330.0 / 7) < 1e-9)
        // MSFsc = MSF − (SD_F − SD_week) / 2 = 300 − 32.1
        #expect(type.correctedFreeMidSleep == 268)
        #expect(type.category == .intermediate)
        #expect(type.socialJetLagMinutes == 135)
        #expect(type.relativeSocialJetLagMinutes == 135)
        #expect(type.jetLag == .high)
        #expect(type.freeOnset == 30)
        #expect(type.workOnset == 1380)
        #expect(type.explanation.hasPrefix("An freien Tagen liegt deine Schlafmitte bei 05:00 (04:28, wenn man den "
            + "nachgeholten Schlaf abzieht) – damit bist du ein Mischtyp."))
        #expect(type.explanation.contains("An Arbeitstagen liegt deine Schlafmitte bei 02:45 – an freien Tagen "
            + "schläfst du also 2 h 15 min später."))
        #expect(type.explanation.contains("höchstens eine Stunde später aufzustehen"))
    }

    @Test func shorterFreeNightsNeedNoCorrection() throws {
        let nights = data.days(14).map { day in
            data.clock.weekday(day) >= 6 ? data.night(day, "00:00", "07:00") : data.night(day, "23:00", "06:30")
        }
        let type = try #require(Chronotype.estimate(nights: nights, settings: SerenaSettings(), endingOn: "2026-11-22",
                                                    clock: data.clock))
        #expect(type.freeMidSleep == 210)
        #expect(type.correctedFreeMidSleep == 210)
        #expect(type.category == .early)
        #expect(type.jetLag == .low)
        #expect(type.explanation.contains("damit bist du ein Frühtyp. Deine innere Uhr tickt früh"))
        #expect(type.explanation.contains("– nur 45 min Unterschied."))
    }

    @Test func nightBelongsToItsWakeUpWeekday() throws {
        // Nights ending on Sunday and Monday run late; with Tuesday–Saturday workdays those are the free ones.
        let nights = data.days(14).map { day in
            [7, 1].contains(data.clock.weekday(day)) ? data.night(day, "00:30", "09:30") : data.night(day, "23:00", "06:30")
        }
        var shifted = SerenaSettings()
        shifted.workdays = [2, 3, 4, 5, 6]
        let custom = try #require(Chronotype.estimate(nights: nights, settings: shifted, endingOn: "2026-11-22",
                                                      clock: data.clock))
        let standard = try #require(Chronotype.estimate(nights: nights, settings: SerenaSettings(),
                                                        endingOn: "2026-11-22", clock: data.clock))
        #expect(custom.freeMidSleep == 300)
        #expect(custom.workMidSleep == 165)
        #expect(standard.freeMidSleep != 300)
    }

    @Test func needsTwoFreeAndThreeWorkNights() {
        let nights = [
            data.night("2026-11-22", "00:30", "09:30"),
            data.night("2026-11-20", "23:00", "06:30"),
            data.night("2026-11-19", "23:00", "06:30"),
        ]
        let type = Chronotype.estimate(nights: nights, settings: SerenaSettings(), endingOn: "2026-11-22",
                                       clock: data.clock)
        #expect(type == nil)
        let missing = Chronotype.nightsStillNeeded(nights: nights, settings: SerenaSettings(), endingOn: "2026-11-22",
                                                   clock: data.clock)
        #expect(missing.free == 1)
        #expect(missing.work == 1)
    }

    @Test func alarmFreeFreeNightsArePreferred() throws {
        var nights = fortnight()
        // A third free night, but woken early by an alarm: left out while two alarm-free free nights exist.
        nights.removeAll { $0.wakeDay == "2026-11-14" }
        nights.append(data.night("2026-11-14", "00:30", "06:00", alarm: true))
        let type = try #require(Chronotype.estimate(nights: nights, settings: SerenaSettings(), endingOn: "2026-11-22",
                                                    clock: data.clock))
        #expect(type.freeNights == 3)
        #expect(type.freeMidSleep == 300)
        #expect(!type.freeDaysUsedAlarm)

        let alarmOnly = fortnight().map { night in
            var n = night
            n.wokeByAlarm = true
            return n
        }
        let fallback = try #require(Chronotype.estimate(nights: alarmOnly, settings: SerenaSettings(),
                                                        endingOn: "2026-11-22", clock: data.clock))
        #expect(fallback.freeDaysUsedAlarm)
        #expect(fallback.explanation.contains("hat ein Wecker deinen Schlaf beendet"))
    }

    @Test func categoryBands() {
        #expect(ChronotypeCategory(correctedFreeMidSleep: 1410) == .early)
        #expect(ChronotypeCategory(correctedFreeMidSleep: 239) == .early)
        #expect(ChronotypeCategory(correctedFreeMidSleep: 240) == .intermediate)
        #expect(ChronotypeCategory(correctedFreeMidSleep: 299) == .intermediate)
        #expect(ChronotypeCategory(correctedFreeMidSleep: 300) == .late)
        #expect(ChronotypeCategory(correctedFreeMidSleep: 600) == .late)
    }

    @Test func socialJetLagBands() {
        #expect(SocialJetLagLevel(minutes: 59) == .low)
        #expect(SocialJetLagLevel(minutes: 60) == .moderate)
        #expect(SocialJetLagLevel(minutes: -119) == .moderate)
        #expect(SocialJetLagLevel(minutes: 120) == .high)
    }

    @Test func germanTitles() {
        #expect(ChronotypeCategory.allCases.map(\.title) == ["Frühtyp", "Mischtyp", "Spättyp"])
        #expect(ChronotypeCategory.late.withArticle == "ein Spättyp")
        #expect(SocialJetLagLevel.allCases.map(\.title) == ["Gering", "Mittel", "Hoch"])
    }
}

@Suite("Rhythm: energy forecast")
struct RhythmEnergyTests {
    let data = RhythmTestData()

    func inputs(onset: String = "2026-11-21T23:00:00+01:00", wake: String = "2026-11-22T07:00:00+01:00",
                asleep: Double = 450, debt: Double = 0, usualOnset: Int = 1380, usualWake: Int = 420) -> EnergyForecast.Inputs {
        EnergyForecast.Inputs(lastOnset: data.t(onset), lastWake: data.t(wake), asleepMinutes: asleep, debtHours: debt,
                              usualOnset: usualOnset, usualWake: usualWake)
    }

    func clockTime(_ date: Date?) -> Int { date.map(data.clock.minutesAfterMidnight) ?? -1 }

    @Test func restedDayHasTwoPeaksAndAnAfternoonDip() throws {
        let forecast = EnergyForecast.forecast(inputs(), clock: data.clock)
        #expect(forecast.wakeDay == "2026-11-22")
        #expect(forecast.points.first?.date == data.t("2026-11-22T07:00:00+01:00"))
        #expect(forecast.points.last?.date == data.t("2026-11-22T23:00:00+01:00"))
        #expect(forecast.points.count == 16 * 4 + 1)
        #expect(forecast.points.allSatisfy { (0...100).contains($0.level) })
        let steps = zip(forecast.points, forecast.points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        #expect(steps.allSatisfy { $0 == 900 })

        let groggy = forecast.grogginessEnds.timeIntervalSince(forecast.wake) / 60
        #expect(groggy >= 30 && groggy <= 90)
        #expect((0.08...0.16).contains(forecast.wakeSleepPressure))

        #expect(forecast.peaks.count == 2)
        let dip = try #require(forecast.dip)
        let morning = forecast.peaks[0]
        let evening = forecast.peaks[1]
        #expect((8 * 60...11 * 60).contains(clockTime(morning.date)))
        #expect((12 * 60 + 30...15 * 60 + 30).contains(clockTime(dip.date)))
        #expect((16 * 60...20 * 60).contains(clockTime(evening.date)))
        #expect(dip.level < min(morning.level, evening.level))
        #expect(morning.level > 80)

        #expect(forecast.windDown.end == forecast.bedtime)
        #expect((21 * 60...22 * 60).contains(clockTime(forecast.windDown.start)))
        let summary = forecast.summary(clock: data.clock)
        #expect(summary.hasPrefix("Morgenmüdigkeit bis " + ClockMinutes.text(clockTime(forecast.grogginessEnds))))
        #expect(summary.contains(" · Tief " + ClockMinutes.text(clockTime(dip.date)) + " · Zweites Hoch "))
        #expect(summary.hasSuffix(" · Abendroutine ab " + ClockMinutes.text(clockTime(forecast.windDown.start))))
    }

    @Test func shortNightLowersTheDayAndLengthensGrogginess() throws {
        let rested = EnergyForecast.forecast(inputs(), clock: data.clock)
        let short = EnergyForecast.forecast(inputs(onset: "2026-11-22T02:00:00+01:00", asleep: 290), clock: data.clock)
        #expect(short.wakeSleepPressure > rested.wakeSleepPressure + 0.05)
        #expect(short.grogginessEnds > rested.grogginessEnds)
        let restedPeak = try #require(rested.peaks.map(\.level).max())
        let shortPeak = try #require(short.peaks.map(\.level).max())
        #expect(shortPeak < restedPeak - 5)
        #expect(zip(short.points, rested.points).allSatisfy { $0.level <= $1.level })
    }

    @Test func sleepDebtMutesTheDay() throws {
        let rested = EnergyForecast.forecast(inputs(), clock: data.clock)
        let owing = EnergyForecast.forecast(inputs(debt: 8), clock: data.clock)
        #expect(zip(owing.points, rested.points).allSatisfy { $0.level <= $1.level })
        let restedPeak = try #require(rested.peaks.map(\.level).max())
        let owingPeak = try #require(owing.peaks.map(\.level).max())
        #expect(owingPeak < restedPeak - 2)
    }

    @Test func lateBodyClockMovesTheDayLater() throws {
        let early = EnergyForecast.forecast(inputs(), clock: data.clock)
        let late = EnergyForecast.forecast(inputs(onset: "2026-11-22T01:00:00+01:00", wake: "2026-11-22T09:00:00+01:00",
                                                  usualOnset: 60, usualWake: 540), clock: data.clock)
        #expect(late.bedtime == data.t("2026-11-23T01:00:00+01:00"))
        let earlyDip = try #require(early.dip)
        let lateDip = try #require(late.dip)
        let shift = clockTime(lateDip.date) - clockTime(earlyDip.date)
        #expect(shift >= 90 && shift <= 150)
    }

    @Test func grogginessLastsHalfAnHourToAnHourAndAHalf() {
        func groggyMinutes(_ forecast: EnergyForecast) -> Double {
            forecast.grogginessEnds.timeIntervalSince(forecast.wake) / 60
        }
        let long = groggyMinutes(EnergyForecast.forecast(inputs(onset: "2026-11-21T22:00:00+01:00", asleep: 530),
                                                         clock: data.clock))
        let rested = groggyMinutes(EnergyForecast.forecast(inputs(), clock: data.clock))
        let short = groggyMinutes(EnergyForecast.forecast(inputs(onset: "2026-11-22T02:00:00+01:00", asleep: 290, debt: 6),
                                                          clock: data.clock))
        let extreme = groggyMinutes(EnergyForecast.forecast(inputs(onset: "2026-11-22T04:00:00+01:00", asleep: 170,
                                                                   debt: 15), clock: data.clock))
        #expect(long >= 30 && long < 45)
        #expect(long < rested && rested < short)
        #expect(short > 70 && short < 90)
        #expect(extreme == 90)
    }

    @Test func forecastIsDeterministic() {
        let a = EnergyForecast.forecast(inputs(debt: 3), clock: data.clock)
        let b = EnergyForecast.forecast(inputs(debt: 3), clock: data.clock)
        #expect(a == b)
    }

    @Test func wakeOffTheQuarterHourStartsTheGridAfterIt() {
        let forecast = EnergyForecast.forecast(inputs(wake: "2026-11-22T06:50:00+01:00", asleep: 440), clock: data.clock)
        #expect(forecast.points.first?.date == data.t("2026-11-22T06:50:00+01:00"))
        #expect(forecast.points.dropFirst().first?.date == data.t("2026-11-22T07:00:00+01:00"))
    }

    @Test func inputsFromNightsUseTheCircularMean() {
        let onsets = ["23:50", "00:10", "23:40", "00:20", "23:55", "00:05"]
        let nights = zip(data.days(6), onsets).map { data.night($0.0, $0.1, "07:30", asleep: 420) }
        let given = EnergyForecast.Inputs(lastNight: nights[5], recent: nights, debtHours: 1, clock: data.clock)
        #expect(given.usualOnset == 0)
        #expect(given.usualWake == 450)
        #expect(given.usualMidpoint == 225)
        #expect(given.asleepMinutes == 420)
        #expect(given.lastWake == data.t("2026-11-22T07:30:00+01:00"))
    }

    @Test func levelBetweenPoints() throws {
        let forecast = EnergyForecast.forecast(inputs(), clock: data.clock)
        let a = forecast.points[20]
        let b = forecast.points[21]
        let middle = try #require(forecast.level(at: a.date.addingTimeInterval(450)))
        #expect(abs(middle - (a.level + b.level) / 2) < 1e-9)
        #expect(forecast.level(at: forecast.wake.addingTimeInterval(-60)) == nil)
    }

    @Test func steadyStateMatchesTheClassicModel() {
        // 16 h awake / 8 h asleep with τ 18.2 h and 4.2 h settles at about 0.09 on waking.
        let value = EnergyForecast.steadyStateWakePressure(awakeHours: 16, asleepHours: 8)
        #expect(abs(value - 0.093) < 0.002)
    }
}

@Suite("Rhythm: bedtime advisor")
struct RhythmBedtimeTests {
    let data = RhythmTestData()

    @Test func lightsOutForAWakeTarget() {
        let wake = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!
        let advice = BedtimeAdvisor.recommend(wake: wake, needMinutes: 480, latencyMinutes: 15,
                                              windDownMinutes: SerenaSettings().windDownMinutes, clock: data.clock)
        #expect(advice.lightsOut == data.t("2026-11-21T22:35:00+01:00"))
        #expect(advice.windDownAt == data.t("2026-11-21T21:50:00+01:00"))
        #expect(advice.inBedMinutes == 495)
        #expect(advice.summary == "Mit Licht aus um 22:35 bekommst du 8 h Schlaf bis 06:50, 15 min zum Einschlafen "
            + "eingerechnet. Abendroutine ab 21:50.")
    }

    @Test func lightsOutRoundsDownToFiveMinutes() {
        let wake = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!
        let advice = BedtimeAdvisor.recommend(wake: wake, needMinutes: 452, latencyMinutes: 15, windDownMinutes: 30,
                                              clock: data.clock)
        #expect(advice.lightsOut == data.t("2026-11-21T23:00:00+01:00"))
        #expect(advice.windDownAt == data.t("2026-11-21T22:30:00+01:00"))
    }

    @Test func recommendationForTheNightsPlan() throws {
        var settings = SerenaSettings()
        let monday = settings.plan(wakeDay: "2026-11-23", clock: data.clock)
        let advice = try #require(BedtimeAdvisor.recommend(plan: monday, needMinutes: 480, settings: settings,
                                                           clock: data.clock))
        #expect(advice.lightsOut == data.t("2026-11-22T22:30:00+01:00"))
        settings.overrides = [AlarmOverride(wakeDay: "2026-11-23", wake: 5 * 60 + 45)]
        let early = try #require(BedtimeAdvisor.recommend(plan: settings.plan(wakeDay: "2026-11-23", clock: data.clock),
                                                          needMinutes: 480, settings: settings, clock: data.clock))
        #expect(early.lightsOut == data.t("2026-11-22T21:30:00+01:00"))
        #expect(early.windDownAt == data.t("2026-11-22T20:45:00+01:00"))
    }

    @Test func typicalLatencyIsTheKeptMedian() {
        func nights(_ latencies: [Double?]) -> [RhythmNight] {
            zip(data.days(latencies.count), latencies).map { data.night($0.0, "23:00", "07:00", latency: $0.1) }
        }
        #expect(BedtimeAdvisor.typicalLatency(nights([10, 20, 30, 12, 18])) == 18)
        #expect(BedtimeAdvisor.typicalLatency(nights([10, 20, 30, 40])) == 25)
        #expect(BedtimeAdvisor.typicalLatency(nights([40, 50, 45])) == 30)
        #expect(BedtimeAdvisor.typicalLatency(nights([3, 4, 5])) == 10)
        #expect(BedtimeAdvisor.typicalLatency(nights([20, nil, 25, nil])) == 15)
        #expect(BedtimeAdvisor.typicalLatency([]) == 15)
    }

    @Test func scheduleCheckAgainstTheNeed() throws {
        var settings = SerenaSettings()
        settings.schedule[0].bedtime = 23 * 60 + 30
        settings.schedule[6].bedtime = 21 * 60
        let checks = BedtimeAdvisor.checkSchedule(settings: settings, needMinutes: 480, latencyMinutes: 15)
        #expect(checks.map(\.weekday) == Array(1...7))

        let monday = checks[0]
        #expect(monday.inBedMinutes == 435)
        #expect(monday.expectedSleepMinutes == 420)
        #expect(monday.balanceMinutes == -60)
        #expect(monday.status == .short)
        #expect(monday.suggestedBedtime == 22 * 60 + 30)
        #expect(monday.message == "Dein Plan für Montag gibt dir 7 h 15 min im Bett bei einem Schlafbedarf von 8 h. "
            + "Mit etwa 15 min zum Einschlafen bleiben 7 h Schlaf, 1 h zu wenig. Licht aus um 22:30 würde reichen.")

        let tuesday = checks[1]
        #expect(tuesday.inBedMinutes == 495)
        #expect(tuesday.status == .enough)
        #expect(tuesday.message.hasPrefix("Dein Plan für Dienstag gibt dir 8 h 15 min im Bett"))
        #expect(tuesday.message.hasSuffix(" – das reicht, auch mit 15 min zum Einschlafen."))

        let saturday = checks[5]
        #expect(saturday.inBedMinutes == 510)
        #expect(saturday.status == .enough)

        let sunday = checks[6]
        #expect(sunday.inBedMinutes == 660)
        #expect(sunday.status == .generous)
        #expect(sunday.message.hasPrefix("Dein Plan für Sonntag"))
        #expect(sunday.message.contains("2 h 45 min mehr, als du brauchst."))
        // No claim about light sleep, just a calmer night.
        #expect(sunday.message.contains("Lange Zeit im Bett macht den Schlaf oft unruhiger; Licht aus um "))
        #expect(!checks.contains { $0.message.lowercased().contains("leicht") })
    }

    @Test func bestScheduleFollowsTheChronotype() {
        let schedule = BedtimeAdvisor.bestSchedule(chronotype: data.chronotype(msfsc: 190), usual: nil, needMinutes: 480,
                                                   latencyMinutes: 15, settings: SerenaSettings())
        #expect(schedule.basis == .chronotype)
        #expect(!schedule.anchoredToWorkdays)
        #expect(schedule.wake == 7 * 60 + 10)
        #expect(schedule.lightsOut == 22 * 60 + 55)
        #expect(schedule.summary == "Licht aus 22:55, aufstehen 07:10")
        #expect(schedule.explanation.hasPrefix("Ausgerichtet auf die natürliche Schlafmitte deiner inneren Uhr um 03:10"))
    }

    @Test func bestScheduleFollowsWorkdaysForALateType() {
        let schedule = BedtimeAdvisor.bestSchedule(chronotype: data.chronotype(msfsc: 300), usual: nil, needMinutes: 480,
                                                   latencyMinutes: 15, settings: SerenaSettings())
        #expect(schedule.anchoredToWorkdays)
        #expect(schedule.summary == "Licht aus 22:30, aufstehen 06:45")
        #expect(schedule.naturalMidSleep == 300)
        #expect(schedule.explanation.hasPrefix("Nach deiner inneren Uhr würdest du am besten von etwa 01:00 bis 09:00 "
            + "schlafen, aber an Arbeitstagen stehst du um 06:45 auf."))
    }

    @Test func bestScheduleWithoutAChronotype() {
        let usual = UsualSleepTiming(onset: 1380, wake: 420, midpoint: 180, asleepMinutes: 450, nights: 10)
        let fromUsual = BedtimeAdvisor.bestSchedule(chronotype: nil, usual: usual, needMinutes: 480,
                                                    settings: SerenaSettings())
        #expect(fromUsual.basis == .usualTiming)
        #expect(fromUsual.summary == "Licht aus 22:45, aufstehen 07:00")
        #expect(fromUsual.explanation.hasPrefix("Ausgerichtet auf deine übliche Schlafmitte um 03:00"))

        let fromPlan = BedtimeAdvisor.bestSchedule(chronotype: nil, usual: nil, needMinutes: 450,
                                                   settings: SerenaSettings())
        #expect(fromPlan.basis == .plan)
        #expect(fromPlan.summary == "Licht aus 23:00, aufstehen 06:45")
        #expect(fromPlan.explanation.hasPrefix("Berechnet aus deiner Aufwachzeit an Arbeitstagen (06:45) und deinem "
            + "Schlafbedarf von 7 h 30 min"))
    }
}
