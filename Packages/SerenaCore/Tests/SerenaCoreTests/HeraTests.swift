import Foundation
import Testing
@testable import SerenaCore

/// Serena → Hera sleep file: neutral, invented example data only.
private let heraClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let heraWatch = SleepSource(id: "watch", name: "Apple Watch", kind: .appleWatch)

private func heraAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

private func heraPart(_ factor: SleepScore.Factor, _ score: Int) -> ScoreContributor {
    ScoreContributor(id: factor.rawValue, title: factor.title, score: score, weight: factor.weight / 100, valueText: "",
                     explanation: "")
}

/// A debt of `minutes` after the night of `day`, with one night in its window (so it has data).
private func heraDebt(_ minutes: Double, day: String, balances: [Double]? = nil) -> SleepDebt {
    let list = (balances ?? [-minutes]).enumerated().map { index, balance in
        SleepDebt.Night(wakeDay: heraClock.day(day, adding: index - (balances?.count ?? 1) + 1), sleptMinutes: 480 + balance,
                        balanceMinutes: balance, weight: 1, debtAfterMinutes: minutes)
    }
    return SleepDebt(minutes: minutes, level: SleepDebt.Level(minutes: minutes), needMinutes: 480, nights: list)
}

private func heraNeed(_ day: String, payback: Int) -> SleepNeed {
    SleepNeed(wakeDay: day, base: SleepNeed.Base(minutes: 480, goalMinutes: 480), debtPaybackMinutes: payback)
}

/// 21 Dec.: from the diary, 23:40–06:55 (435 min) as one sleep block: no stages, no latency and – since score
/// version 2 – no continuity (nothing around the block was measured). `diaryNightFollowsTheFormula` checks the
/// numbers against `SleepScore`.
private func diaryNight() -> NightAnalysis {
    let metrics = NightMetrics(segments: [StageSegment(start: heraAt("2026-12-20T23:40:00+01:00"),
                                                       end: heraAt("2026-12-21T06:55:00+01:00"), stage: .asleep)])!
    let score = SleepScore(score: 80, label: .good,
                           contributors: [heraPart(.duration, 78), heraPart(.timing, 86)],
                           asleepMinutes: 435, needMinutes: 489, hasStages: false)
    return NightAnalysis(wakeDay: "2026-12-21", metrics: metrics, score: score, need: heraNeed("2026-12-21", payback: 9),
                         debt: heraDebt(105, day: "2026-12-21"), usesDiaryTimes: true)
}

/// 22 Dec.: from Apple Health, 23:12–06:49 with 20 min awake (437 min asleep), every part judged.
private func healthNight(vitals: NightVitals? = nil) -> NightAnalysis {
    let segments = [
        StageSegment(start: heraAt("2026-12-21T23:12:00+01:00"), end: heraAt("2026-12-22T00:40:00+01:00"), stage: .core),
        StageSegment(start: heraAt("2026-12-22T00:40:00+01:00"), end: heraAt("2026-12-22T02:00:00+01:00"), stage: .deep),
        StageSegment(start: heraAt("2026-12-22T02:00:00+01:00"), end: heraAt("2026-12-22T02:20:00+01:00"), stage: .awake),
        StageSegment(start: heraAt("2026-12-22T02:20:00+01:00"), end: heraAt("2026-12-22T05:30:00+01:00"), stage: .core),
        StageSegment(start: heraAt("2026-12-22T05:30:00+01:00"), end: heraAt("2026-12-22T06:49:00+01:00"), stage: .rem),
    ]
    let night = HealthNight(wakeDay: "2026-12-22", source: heraWatch, segments: segments)
    let score = SleepScore(score: 83, label: .good,
                           contributors: [heraPart(.duration, 77), heraPart(.continuity, 78), heraPart(.timing, 74),
                                          heraPart(.depth, 95), heraPart(.latency, 100)],
                           asleepMinutes: 437, needMinutes: 495, hasStages: true)
    return NightAnalysis(wakeDay: "2026-12-22", night: night, metrics: NightMetrics(night: night), vitals: vitals,
                         score: score, need: heraNeed("2026-12-22", payback: 15), debt: heraDebt(148, day: "2026-12-22"))
}

private func heraTonight() -> TonightOutlook {
    TonightOutlook(wakeDay: "2026-12-23", plan: SerenaSettings().plan(wakeDay: "2026-12-23", clock: heraClock),
                   need: heraNeed("2026-12-23", payback: 21), debt: heraDebt(148, day: "2026-12-22"), bedtime: nil)
}

private let heraNow = heraAt("2026-12-22T07:05:00+01:00")

private func heraFile(_ nights: [NightAnalysis], tonight: TonightOutlook? = heraTonight(), now: Date = heraNow) -> HeraSleepFile {
    HeraFeed.file(nights: nights, tonight: tonight, today: heraClock.day(now), now: now, clock: heraClock, appVersion: "1.0.0")
}

private func heraText(_ file: HeraSleepFile) throws -> String {
    try String(decoding: HeraSleep.encode(file), as: UTF8.self)
}

@Suite("Hera file")
struct HeraFileTests {
    func fixtureData() throws -> Data {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        var data = try Data(contentsOf: root.appendingPathComponent("hera/sleep.json"))
        // An editor may add a final newline; the file Serena writes has none.
        while data.last == 0x0A || data.last == 0x0D { data.removeLast() }
        return data
    }

    @Test func fixtureBytes() throws {
        let fixture = try fixtureData()
        let file = heraFile([diaryNight(), healthNight()])
        #expect(try HeraSleep.encode(file) == fixture)
        #expect(try file.encoded() == fixture)
        // Input order doesn't matter.
        #expect(try HeraSleep.encode(heraFile([healthNight(), diaryNight()])) == fixture)
        // Hera's reader gets the same values back.
        guard case .success(let read) = HeraSleepReader.read(fixture) else {
            Issue.record("fixture refused")
            return
        }
        #expect(read.file == file)
        #expect(read.skipped.isEmpty)
        #expect(read.file.night("2026-12-22")?.isFromHealth == true)
        #expect(read.file.night("2026-12-21")?.isFromHealth == false)
        #expect(read.file.night("2026-12-22")?.sleepEndDate == heraAt("2026-12-22T06:49:00+01:00"))
        #expect(read.file.generatedDate == heraNow)
        #expect(read.file.tonight == HeraSleepFile.Tonight(day: "2026-12-23", needMin: 501, baseNeedMin: 480, debtMin: 148))
        #expect(read.file.scoreVersion == HeraFeed.scoreVersion)
        #expect(read.file.scoreVersion == 3)
    }

    /// The fixture's diary night is what score version 3 gives for it: one sleep block with nothing around it
    /// has no continuity, so duration (40) and timing (10) share the score.
    @Test func diaryNightFollowsTheFormula() throws {
        let night = diaryNight()
        let metrics = try #require(night.metrics)
        #expect(!metrics.efficiencyMeasured)
        #expect(!metrics.interruptionsMeasured)
        #expect(!metrics.awakeningsMeasured)
        // Midpoint 03:17, usual 02:44: 33 min later → timing 86.
        let score = SleepScore.compute(metrics: metrics, needMinutes: 489, regularMidpoint: 2 * 60 + 44, clock: heraClock)
        #expect(score.contributors.map(\.id) == ["duration", "timing"])
        #expect(score.contributor(.continuity) == nil)
        // 435 of 489 min: 100 − 200 · (1 − 435/489) = 77.9.
        #expect(score.contributor(.duration)?.score == 78)
        #expect(score.contributor(.timing)?.score == 86)
        #expect(score.score == 80)
        #expect(score.label == .good)
        let entry = try #require(HeraFeed.night(night, clock: heraClock))
        #expect(entry.score == score.score)
        #expect(entry.components == HeraSleepFile.Components(duration: score.contributor(.duration)?.score,
                                                             timing: score.contributor(.timing)?.score))
        #expect(HeraFeed.scoreVersion == 3)
    }

    @Test func windowIsTodayAndTheSixtyTwoDaysBefore() throws {
        func night(_ day: String) -> NightAnalysis {
            var n = diaryNight()
            n.wakeDay = day
            return n
        }
        let kept = heraClock.day("2026-12-22", adding: -62)
        let dropped = heraClock.day("2026-12-22", adding: -63)
        let file = heraFile([night("2026-12-22"), night(dropped), night(kept), night("2026-12-01")])
        #expect(kept == "2026-10-21")
        #expect(file.nights.map(\.day) == [kept, "2026-12-01", "2026-12-22"])
        // A night without score, need or metrics is left out (never estimated, never 0).
        var empty = night("2026-12-10")
        empty.score = nil
        #expect(heraFile([empty]).nights.isEmpty)
        #expect(heraFile([], tonight: nil).nights.isEmpty)
        #expect(heraFile([], tonight: nil).tonight == nil)
    }

    @Test func noVitalsStagesOrDiaryTextGoOut() throws {
        let vitals = NightVitals(heartRate: 52, heartRateMin: 47, restingHeartRate: 55, hrv: 48, respiratoryRate: 14.2,
                                 oxygen: 0.96, oxygenMin: 0.92, wristTemperature: 0.3, breathingDisturbances: 2,
                                 daytimeHeartRate: 66)
        let text = try heraText(heraFile([healthNight(vitals: vitals)]))
        let lower = text.lowercased()
        for word in ["recovery", "hrv", "heartrate", "respiratory", "oxygen", "temperature", "vitals", "deep", "rem",
                     "note", "tags", "quality", "apple watch"] {
            #expect(!lower.contains(word), "\(word)")
        }
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["app", "appVersion", "generatedAt", "nights", "scoreVersion", "source", "timeZone",
                                     "tonight", "v"])
        let night = try #require((object["nights"] as? [[String: Any]])?.first)
        #expect(Set(night.keys) == ["asleepMin", "bankMin", "baseNeedMin", "components", "day", "debtMin", "needMin", "score",
                                    "sleepEnd", "sleepStart", "source"])
    }

    @Test func bankDebtAndRounding() throws {
        let debt = try #require(heraFile([healthNight()]).nights.first)
        #expect(debt.debtMin == 148)
        #expect(debt.bankMin == -148)

        // Under 15 min of debt the bank shows the recent surplus, at most +2 h.
        var credit = healthNight()
        credit.debt = heraDebt(10.4, day: "2026-12-22", balances: [200, 150, 160])
        let night = try #require(heraFile([credit]).nights.first)
        #expect(night.debtMin == 10)
        #expect(night.bankMin == 120)
        var small = healthNight()
        small.debt = heraDebt(0, day: "2026-12-22", balances: [-5, 20, 25])
        #expect(heraFile([small]).nights.first?.bankMin == 13)

        // Minutes are rounded to the nearest whole minute, halves away from zero.
        var half = diaryNight()
        half.metrics = NightMetrics(segments: [StageSegment(start: heraAt("2026-12-20T23:00:00+01:00"),
                                                            end: heraAt("2026-12-21T06:17:30+01:00"), stage: .asleep)])
        #expect(half.metrics?.asleepMinutes == 437.5)
        #expect(heraFile([half]).nights.first?.asleepMin == 438)
        #expect(HeraFeed.whole(-147.5) == -148)
        #expect(HeraFeed.whole(.nan) == 0)
    }

    @Test func missingPartsStayMissing() throws {
        var night = diaryNight()
        night.debt = SleepDebt(minutes: 0, level: .low, needMinutes: 480, nights: [])
        let file = heraFile([night], tonight: nil)
        let entry = try #require(file.nights.first)
        #expect(entry.components == HeraSleepFile.Components(duration: 78, timing: 86))
        #expect(entry.debtMin == nil)
        #expect(entry.bankMin == nil)
        #expect(entry.source == "diary")
        let text = try heraText(file)
        #expect(text.contains(#""components":{"duration":78,"timing":86}"#))
        #expect(!text.contains("continuity"))
        #expect(!text.contains("debtMin"))
        #expect(!text.contains("bankMin"))
        #expect(!text.contains("depth"))
        #expect(!text.contains("latency"))
        #expect(!text.contains("tonight"))
        // Tonight without debt data: no debtMin either.
        var tonight = heraTonight()
        tonight.debt = SleepDebt(minutes: 0, level: .low, needMinutes: 480, nights: [])
        #expect(HeraFeed.tonight(tonight).debtMin == nil)
    }

    @Test func writerWritesOnChangeAndOnceADay() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("serena-hera-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appFolder = root.appendingPathComponent("Serena", isDirectory: true)
        let url = HeraWriter.fileURL(appFolder: appFolder)
        #expect(url.path.hasSuffix("/Serena/hera/sleep.json"))

        let first = heraFile([diaryNight(), healthNight()])
        #expect(try HeraWriter.write(first, appFolder: appFolder))
        let written = try Data(contentsOf: url)
        #expect(try HeraSleep.encode(first) == written)

        // Same content 10 minutes later: left alone.
        let later = heraFile([diaryNight(), healthNight()], now: heraAt("2026-12-22T07:15:00+01:00"))
        #expect(try !HeraWriter.write(later, appFolder: appFolder))
        #expect(try Data(contentsOf: url) == written)

        // Changed content the same day: written.
        var changed = healthNight()
        changed.score?.score = 80
        let update = heraFile([diaryNight(), changed], now: heraAt("2026-12-22T07:20:00+01:00"))
        #expect(try HeraWriter.write(update, appFolder: appFolder))
        #expect(try HeraSleepReader.read(Data(contentsOf: url)).get().file == update)

        // Same content the next local day: written again (heartbeat).
        var heartbeat = update
        heartbeat.generatedAt = "2026-12-23T00:05:00+01:00"
        #expect(try HeraWriter.write(heartbeat, appFolder: appFolder))
        #expect(try HeraSleepReader.read(Data(contentsOf: url)).get().file.generatedAt == "2026-12-23T00:05:00+01:00")

        // A broken file on disk is replaced.
        try Data("nope".utf8).write(to: url)
        #expect(try HeraWriter.write(heartbeat, appFolder: appFolder))

        // No temp files left, one compact line, slashes and the zone unescaped.
        let names = try FileManager.default.contentsOfDirectory(atPath: HeraSleep.folder(appFolder: appFolder).path)
        #expect(names == ["sleep.json"])
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains("\n"))
        #expect(text.contains(#""timeZone":"Europe/Vienna""#))
        #expect(!text.contains("\\/"))

        // Switched off: the file and the empty folder go; a second remove has nothing to do.
        #expect(try HeraWriter.remove(appFolder: appFolder))
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(!FileManager.default.fileExists(atPath: HeraSleep.folder(appFolder: appFolder).path))
        #expect(FileManager.default.fileExists(atPath: appFolder.path))
        #expect(try !HeraWriter.remove(appFolder: appFolder))
    }

    @Test func readerIsTolerant() throws {
        let json = #"""
        {"v":1,"source":"Serena","app":"Serena","appVersion":"1.1.0","generatedAt":"2026-12-22T07:05:00+01:00",
         "timeZone":"Europe/Vienna","scoreVersion":2,"future":{"x":1},
         "nights":[
          {"day":"2026-13-40","score":80,"asleepMin":400,"needMin":480,"baseNeedMin":480,"sleepStart":"","sleepEnd":"","source":"health"},
          {"score":80,"asleepMin":400,"needMin":480,"baseNeedMin":480},
          {"day":"2026-12-22","score":"81","asleepMin":437.5,"needMin":495,"baseNeedMin":480,"debtMin":148.4,"bankMin":-148.4,
           "components":{"duration":82.4,"timing":null,"depth":"95","sleepiness":3},"sleepStart":"2026-12-21T23:12:00+01:00",
           "sleepEnd":"2026-12-22T06:49:00.250+01:00","source":"HEALTH","mood":"ok"},
          {"day":"2026-12-21","score":89,"asleepMin":435,"needMin":489},
          7
         ],
         "tonight":{"day":"2026-12-23","needMin":501,"baseNeedMin":480}}
        """#
        guard case .success(let read) = HeraSleepReader.read(Data(json.utf8)) else {
            Issue.record("refused")
            return
        }
        #expect(read.file.nights.map(\.day) == ["2026-12-22"])
        let night = try #require(read.file.nights.first)
        #expect(night.score == 81)
        #expect(night.asleepMin == 438)
        #expect(night.debtMin == 148)
        #expect(night.bankMin == -148)
        #expect(night.components == HeraSleepFile.Components(duration: 82, depth: 95))
        #expect(night.isFromHealth)
        #expect(night.sleepEndDate != nil)
        #expect(read.file.scoreVersion == 2)
        #expect(read.file.tonight?.debtMin == nil)
        #expect(read.skipped == [
            "Nacht 1: \u{201E}2026-13-40\u{201C} ist kein Tag (erwartet JJJJ-MM-TT).",
            "Nacht 2: Das Feld \u{201E}day\u{201C} fehlt.",
            "Nacht 2026-12-21: Das Feld \u{201E}baseNeedMin\u{201C} fehlt.",
            "Nacht 5: Kein JSON-Objekt.",
        ])

        func failure(_ text: String) -> HeraSleepReadError? {
            if case .failure(let error) = HeraSleepReader.read(Data(text.utf8)) { return error }
            return nil
        }
        #expect(failure(#"{"v":2,"source":"serena","nights":[]}"#) == .newerVersion(2))
        #expect(failure(#"{"v":2,"source":"serena"}"#)?.reason.contains("neuere Formatversion") == true)
        #expect(failure(#"{"v":0,"source":"serena"}"#) == .unsupportedVersion(0))
        #expect(failure(#"{"v":1,"source":"thalia"}"#) == .wrongSource("thalia"))
        #expect(failure(#"{"v":1}"#) == .missingField("source"))
        #expect(failure("") == .empty)
        #expect(failure(" \n") == .empty)
        #expect(failure("nope") == .notJSON)
        #expect(failure("[]") == .notAnObject)
        #expect(HeraSleepReadError.missingField("source").reason == "Das Feld \u{201E}source\u{201C} fehlt.")
        // Without v the file counts as v1.
        if case .success(let plain) = HeraSleepReader.read(Data(#"{"source":"serena","nights":[]}"#.utf8)) {
            #expect(plain.file.v == 1)
            #expect(plain.file.nights.isEmpty)
        } else {
            Issue.record("a file without v was refused")
        }
    }

    @Test func followsTheAnalysis() throws {
        // Two Health nights, one diary night and an open night (in bed since 22:45, not up yet).
        func health(_ day: String, onset: String, end: String) -> HealthNight {
            let start = heraAt("\(heraClock.day(day, adding: -1))T\(onset):00+01:00")
            let stop = heraAt("\(day)T\(end):00+01:00")
            let middle = start.addingTimeInterval(stop.timeIntervalSince(start) / 2)
            return HealthNight(wakeDay: day, source: heraWatch, segments: [
                StageSegment(start: start, end: middle, stage: .core),
                StageSegment(start: middle, end: middle.addingTimeInterval(600), stage: .awake),
                StageSegment(start: middle.addingTimeInterval(600), end: stop, stage: .deep),
            ])
        }
        let diary = NightLog(wakeDay: "2026-12-22", inBedAt: heraAt("2026-12-21T23:30:00+01:00"),
                             wokeAt: heraAt("2026-12-22T06:30:00+01:00"), origin: .tapped)
        let open = NightLog(wakeDay: "2026-12-23", inBedAt: heraAt("2026-12-22T22:45:00+01:00"), origin: .tapped)
        let now = heraAt("2026-12-22T23:30:00+01:00")
        let analysis = DayAnalysis.run(AnalysisInput(
            nights: [health("2026-12-20", onset: "23:10", end: "06:40"), health("2026-12-21", onset: "23:40", end: "06:50")],
            logs: [diary, open], clock: heraClock, now: now))
        let file = HeraFeed.file(nights: Array(analysis.nights.values), tonight: analysis.tonight, today: heraClock.day(now),
                                 now: now, clock: heraClock, appVersion: "1.0.0")
        #expect(file.nights.map(\.day) == ["2026-12-20", "2026-12-21", "2026-12-22"])
        #expect(file.nights.map(\.source) == ["health", "health", "diary"])
        for night in file.nights {
            let source = try #require(analysis.nights[night.day])
            #expect(night.score == source.score?.score)
            #expect(night.needMin == source.need?.totalMinutes)
            #expect(night.baseNeedMin == source.need?.base.minutes)
            #expect(night.asleepMin == Int((source.metrics?.asleepMinutes ?? -1).rounded()))
            #expect(night.sleepStart == source.metrics.map { heraClock.stamp($0.sleepOnset) })
        }
        #expect(file.tonight?.day == analysis.tonight.wakeDay)
        #expect(file.tonight?.day == "2026-12-23")
        #expect(file.tonight?.needMin == analysis.tonight.need.totalMinutes)
        #expect(file.night("2026-12-23") == nil)
        #expect(file.generatedAt == "2026-12-22T23:30:00+01:00")
        #expect(file.timeZone == "Europe/Vienna")
        #expect(try HeraSleepReader.read(file.encoded()).get().file == file)
    }
}
