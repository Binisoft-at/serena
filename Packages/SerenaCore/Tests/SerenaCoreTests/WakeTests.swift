import Foundation
import Testing
@testable import SerenaCore

private let wakeClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

/// "2026-11-21T23:10" (full, +01:00), or "06:38" / "06:38:30" on the morning of 2026-11-22.
private func wakeTime(_ text: String) -> Date {
    if text.count > 8 { return ExchangeDate.parse(text + ":00+01:00")! }
    let full = text.count == 5 ? text + ":00" : text
    return ExchangeDate.parse("2026-11-22T" + full + "+01:00")!
}

private func wakeJSONRoundTrip<T: Codable>(_ value: T) throws -> T {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    return try decoder.decode(T.self, from: encoder.encode(value))
}

@Suite("Activity counts")
struct WakeActivityCountTests {
    let start = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!

    /// A still wrist: gravity on z, sensor noise well below the dead-band.
    func still(from: Date, seconds: Double, rate: Double = 25) -> [AccelerationSample] {
        let n = Int(seconds * rate)
        return (0..<n).map { i in
            let noise = 0.002 * sin(Double(i) * 1.7)
            return AccelerationSample(time: from.addingTimeInterval(Double(i) / rate), x: noise, y: -noise, z: -1 + noise)
        }
    }

    /// The arm swinging at 1 Hz with 0.1 g on x.
    func moving(from: Date, seconds: Double, rate: Double = 25) -> [AccelerationSample] {
        let n = Int(seconds * rate)
        return (0..<n).map { i in
            let t = Double(i) / rate
            return AccelerationSample(time: from.addingTimeInterval(t), x: 0.1 * sin(2 * .pi * t), y: 0, z: -1)
        }
    }

    @Test func stillWristReadsZero() {
        let epochs = ActivityCounter.epochs(still(from: start, seconds: 120))
        #expect(epochs.count == 4)
        #expect(epochs.allSatisfy { abs($0.count) < 1e-9 })
        #expect(epochs.first?.start == start)
        #expect(epochs.first?.samples == 750)
        #expect((epochs.dropFirst().first?.coverage ?? 0) > 0.99)
    }

    @Test func movementCountsTheSameAtAnySampleRate() throws {
        let slow = try #require(ActivityCounter.epochs(moving(from: start, seconds: 30, rate: 25)).first)
        let fast = try #require(ActivityCounter.epochs(moving(from: start, seconds: 30, rate: 50)).first)
        let tiny = try #require(ActivityCounter.epochs(moving(from: start, seconds: 30, rate: 10)).first)
        // ∫|0.1 g · sin| over 30 s ≈ 1.9 g·s → about 190 counts.
        #expect(slow.count > 150 && slow.count < 230)
        #expect(abs(slow.count - fast.count) / fast.count < 0.05)
        #expect(abs(tiny.count - fast.count) / fast.count < 0.1)
    }

    @Test func turningTheWristCounts() throws {
        // Gravity moves from z to x within 2 s (turning over) – |a| stays 1 g, ENMO would miss it.
        let rate = 25.0
        let samples = (0..<Int(30 * rate)).map { i -> AccelerationSample in
            let t = Double(i) / rate
            let angle = min(1, max(0, (t - 10) / 2)) * .pi / 2
            return AccelerationSample(time: start.addingTimeInterval(t), x: sin(angle), y: 0, z: -cos(angle))
        }
        #expect(samples.allSatisfy { abs($0.magnitude - 1) < 1e-9 })
        let epoch = try #require(ActivityCounter.epochs(samples).first)
        #expect(epoch.count > 20)
    }

    @Test func streamingInChunksEqualsBatch() {
        let samples = still(from: start, seconds: 60) + moving(from: start.addingTimeInterval(60), seconds: 30)
            + still(from: start.addingTimeInterval(90), seconds: 45)
        let batch = ActivityCounter.epochs(samples)
        var counter = ActivityCounter()
        var streamed: [ActivityEpoch] = []
        for from in stride(from: 0, to: samples.count, by: 37) {
            let done = counter.add(Array(samples[from..<min(from + 37, samples.count)]))
            streamed += done
        }
        if let last = counter.flush() { streamed.append(last) }
        #expect(streamed == batch)
        #expect(batch.count == 5)
        #expect(batch[2].count > 100)
        #expect(abs(batch[0].count) < 1e-9)
        // The last epoch is partial (15 s).
        #expect(abs(batch[4].coverage - 0.5) < 0.01)
    }

    @Test func gapsShowAsLowCoverageAndDuplicatesAreIgnored() throws {
        let first = still(from: start, seconds: 10)
        let later = still(from: start.addingTimeInterval(20), seconds: 10)
        let epoch = try #require(ActivityCounter.epochs(first + later + Array(first.prefix(5))).first)
        #expect(epoch.samples == 500)
        #expect(epoch.coverage < 0.7)
        #expect(abs(epoch.count) < 1e-9)
    }

    @Test func glitchSamplesAreSkipped() throws {
        let clean = ActivityCounter.epochs(moving(from: start, seconds: 60))
        var samples = moving(from: start, seconds: 60)
        samples[10].x = .nan            // one broken reading in each epoch must not poison the filter
        samples[760].z = .infinity
        samples += [AccelerationSample(time: Date(timeIntervalSince1970: .nan), x: 0, y: 0, z: -1),
                    AccelerationSample(time: Date(timeIntervalSince1970: 1e300), x: 0, y: 0, z: -1)]
        let epochs = ActivityCounter.epochs(samples)
        #expect(epochs.count == 2)
        for (a, b) in zip(epochs, clean) {
            #expect(a.start == b.start)
            #expect(a.samples == b.samples - 1)
            #expect(abs(a.count - b.count) / b.count < 0.02)
        }
    }

    @Test func flushPeeksAndTheCompleteEpochFollows() throws {
        let samples = moving(from: start, seconds: 60)
        let batch = ActivityCounter.epochs(samples)
        var counter = ActivityCounter()
        _ = counter.add(Array(samples.prefix(375)))
        let partial = try #require(counter.flush())
        #expect(partial.start == start)
        #expect(abs(partial.coverage - 0.5) < 0.01)
        #expect(counter.flush() == partial)
        // The rest of the epoch extends it: nothing of the first half is lost.
        var streamed = counter.add(Array(samples.dropFirst(375)))
        if let last = counter.flush() { streamed.append(last) }
        #expect(streamed == batch)
        // In the engine the complete epoch replaces the partial one.
        var engine = SmartWakeEngine(plan: SmartWakePlan(windowStart: start, latest: start.addingTimeInterval(1800)))
        engine.add(partial)
        engine.add(streamed[0])
        #expect(engine.epochs == [streamed[0]])
    }

    @Test func epochDecodesLeniently() throws {
        let json = Data(#"{"start": 1795318200, "count": 12.5}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let epoch = try decoder.decode(ActivityEpoch.self, from: json)
        #expect(abs(epoch.count - 12.5) < 1e-9)
        #expect(abs(epoch.seconds - 30) < 1e-9)
        #expect(abs(epoch.coverage - 1) < 1e-9)
        #expect(epoch.samples == 0)
    }
}

@Suite("Smart wake")
struct WakeSmartWakeTests {
    let latest = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!
    let clock = wakeClock

    func plan(sleepStart: String = "2026-11-21T23:10", minimum: Int = 300) -> SmartWakePlan {
        SmartWakePlan(windowStart: wakeTime("06:20"), latest: latest, sleepStart: wakeTime(sleepStart),
                      minimumSleepMinutes: minimum)
    }

    /// 30-s epochs from `from` up to the latest time; `count` gives each epoch's count by index and start.
    func epochs(from: String = "06:20", _ count: (Int, Date) -> Double) -> [ActivityEpoch] {
        var result: [ActivityEpoch] = []
        var t = wakeTime(from)
        var i = 0
        while t < latest {
            result.append(ActivityEpoch(start: t, count: count(i, t), samples: 750))
            t = t.addingTimeInterval(30)
            i += 1
        }
        return result
    }

    /// A still night: counts of 0–2 (noise and tiny twitches).
    func quiet(_ i: Int) -> Double { [0, 1, 0, 2, 0, 0.5][i % 6] }

    @Test func burstAt0638WakesThen() {
        let data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: data)
        #expect(trigger.reason == .movement)
        #expect(trigger.evidenceAt == wakeTime("06:38"))
        #expect(trigger.at == wakeTime("06:38:30"))
        #expect(trigger.minutesBeforeTarget == 12)
        #expect(trigger.wasSmart)
        #expect(trigger.text(clock: clock) == "Bewegung um 06:38 – 12 min vor 06:50 geweckt")
    }

    @Test func liveEngineWaitsThenWakesAndLatches() {
        let data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        var engine = SmartWakeEngine(plan: plan())
        var decisions: [SmartWakeDecision] = []
        for epoch in data where epoch.start <= wakeTime("06:40") {
            engine.add(epoch)
            let decision = engine.decide(at: epoch.end)
            decisions.append(decision)
        }
        // Epochs ending 06:38:30, 06:39, 06:39:30, 06:40 and 06:40:30 all report the latched wake.
        #expect(decisions.filter(\.isWake).count == 5)
        #expect(decisions.first { $0.isWake } == .wake(reason: .movement, at: wakeTime("06:38:30")))
        let later = engine.decide(at: wakeTime("06:45"))
        #expect(later == .wake(reason: .movement, at: wakeTime("06:38:30")))
        let summary = engine.summary(wakeDay: "2026-11-22")
        #expect(summary?.minutesBeforeTarget == 12)
        #expect(summary?.reason == .movement)
        #expect(summary?.wokeAt == wakeTime("06:38:30"))
        #expect(summary?.movementEpochs == 1)
        #expect(summary?.windowEpochs == 37)
        #expect(abs((summary?.movementThreshold ?? 0) - 8) < 1e-9)
        #expect(engine.timeline().filter { $0.state == .moving }.map(\.start) == [wakeTime("06:38")])
    }

    @Test func summaryIsCodableAndLenient() throws {
        let data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        var engine = SmartWakeEngine(plan: plan())
        engine.add(data)
        _ = engine.decide(at: wakeTime("06:39"))
        let summary = try #require(engine.summary(wakeDay: "2026-11-22"))
        let copy = try wakeJSONRoundTrip(summary)
        #expect(copy == summary)
        #expect(copy.text(clock: clock) == "Bewegung um 06:38 – 11 min vor 06:50 geweckt")

        // An older or newer build's record: unknown reason, missing fields.
        let json = Data(#"{"wakeDay": "2026-11-22", "trigger": {"reason": "sunrise", "at": 1795327800, "latest": 1795327800}}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let old = try decoder.decode(SmartWakeSummary.self, from: json)
        #expect(old.reason == .latest)
        #expect(old.minutesBeforeTarget == 0)
        #expect(old.windowEpochs == 0)
        #expect(old.trigger.wasSmart)
    }

    @Test func stillNightWakesAtLatest() {
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: epochs { i, _ in quiet(i) })
        #expect(trigger.reason == .latest)
        #expect(trigger.at == latest)
        #expect(trigger.minutesBeforeTarget == 0)
        #expect(trigger.text(clock: clock) == "Um 06:50 geweckt – im Weckfenster keine Bewegung bemerkt")
    }

    @Test func twitchesBelowTheThresholdDontWake() {
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: epochs { i, _ in i % 7 == 3 ? 6 : quiet(i) })
        #expect(trigger.reason == .latest)
    }

    @Test func noDataStillRingsAtLatest() {
        var engine = SmartWakeEngine(plan: plan())
        let early = engine.decide(at: wakeTime("06:30"))
        let deadline = engine.decide(at: latest.addingTimeInterval(2))
        #expect(early == .wait)
        #expect(deadline == .wake(reason: .latest, at: latest.addingTimeInterval(2)))
    }

    @Test func gapsDontTrigger() {
        // The burst epoch has hardly any samples (watch off the wrist, delivery cut): it isn't evidence.
        var data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        if let index = data.firstIndex(where: { $0.start == wakeTime("06:38") }) { data[index].coverage = 0.2 }
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: data).reason == .latest)
    }

    @Test func movementBeforeTheMinimumSleepDoesNotWake() {
        // Asleep at 01:45 with 300 minutes minimum: smart wake only from 06:45.
        let late = plan(sleepStart: "2026-11-22T01:45")
        #expect(late.earliest == wakeTime("06:45"))
        #expect(late.isHeldBackByMinimumSleep)
        let data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        var engine = SmartWakeEngine(plan: late)
        engine.add(data)
        let atBurst = engine.decide(at: wakeTime("06:38:30"))
        let afterBurst = engine.decide(at: wakeTime("06:44:30"))
        #expect(atBurst == .wait)
        #expect(afterBurst == .wait)
        #expect(SmartWakeEngine.replay(plan: late, epochs: data).reason == .latest)

        // A movement after 06:45 does count.
        let laterBurst = epochs { i, t in t == wakeTime("06:38") || t == wakeTime("06:47") ? 45 : quiet(i) }
        let trigger = SmartWakeEngine.replay(plan: late, epochs: laterBurst)
        #expect(trigger.reason == .movement)
        #expect(trigger.at == wakeTime("06:47:30"))
    }

    @Test func shortNightHasNoSmartWindow() {
        let short = plan(sleepStart: "2026-11-22T03:00")
        #expect(!short.isSmart)
        let trigger = SmartWakeEngine.replay(plan: short, epochs: epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) })
        #expect(trigger.reason == .latest)
        #expect(!trigger.wasSmart)
        #expect(trigger.text(clock: clock) == "Um 06:50 geweckt – kurze Nacht, kein Smartes Wecken")
    }

    @Test func noWindowRingsAsPlanned() {
        let plain = SmartWakePlan(windowStart: latest, latest: latest)
        #expect(!plain.isSmart)
        let trigger = SmartWakeEngine.replay(plan: plain, epochs: epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) })
        #expect(trigger.text(clock: clock) == "Wie geplant um 06:50 geweckt")
    }

    @Test func nothingBeforeTheWindow() {
        var engine = SmartWakeEngine(plan: plan())
        engine.add(epochs(from: "06:05") { i, t in t == wakeTime("06:12") ? 60 : quiet(i) })
        let before = engine.decide(at: wakeTime("06:19:59"))
        let inWindow = engine.decide(at: wakeTime("06:30"))
        #expect(before == .wait)
        #expect(inWindow == .wait)
    }

    @Test func alreadyAwakeWithContextBeforeTheWindow() {
        // Moving since 06:10 (from the sensor recorder) – at the window start the alarm rings at once.
        let data = epochs(from: "06:10") { i, _ in [35, 45, 40, 50, 30][i % 5] }
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: data)
        #expect(trigger.reason == .alreadyAwake)
        #expect(trigger.at == wakeTime("06:20:30"))
        #expect(trigger.evidenceAt == wakeTime("06:10"))
        #expect(trigger.text(clock: clock) == "Schon wach – seit 06:10 in Bewegung, 30 min vor 06:50 geweckt")
    }

    @Test func alreadyAwakeWithoutContext() {
        // Data only from the window start: after 3 minutes of steady movement it's "awake", not "light sleep".
        let data = epochs { i, _ in [35, 45, 40, 50, 30][i % 5] }
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: data)
        #expect(trigger.reason == .alreadyAwake)
        #expect(trigger.evidenceAt == wakeTime("06:20"))
        #expect(trigger.at == wakeTime("06:24"))
        let engine = { () -> SmartWakeEngine in
            var e = SmartWakeEngine(plan: plan())
            e.add(data)
            return e
        }()
        #expect(engine.timeline().contains { $0.state == .awake })
    }

    @Test func restlessSleeperNeedsABiggerBurst() {
        let restless: [Double] = [6, 12, 8, 15, 10, 7, 14, 9, 11, 13]
        let small = epochs { i, t in t == wakeTime("06:38") ? 18 : restless[i % 10] }
        let big = epochs { i, t in t == wakeTime("06:38") ? 40 : restless[i % 10] }
        var engine = SmartWakeEngine(plan: plan())
        engine.add(small)
        // median 10.5 + 3 × 1.4826 × MAD 2.5
        #expect(abs(engine.movementThreshold - 21.62) < 0.01)
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: small).reason == .latest)
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: big).at == wakeTime("06:38:30"))
    }

    @Test func heartRateRiseWakes() {
        let data = epochs { i, _ in quiet(i) }
        var heart: [HeartRateReading] = []
        var t = wakeTime("06:20")
        while t < latest {
            heart.append(HeartRateReading(time: t, bpm: t < wakeTime("06:31") ? 54 : 60))
            t = t.addingTimeInterval(10)
        }
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: data, heartRates: heart)
        #expect(trigger.reason == .heartRate)
        #expect(trigger.evidenceAt == wakeTime("06:31"))
        #expect(trigger.at == wakeTime("06:32"))
        #expect(abs((trigger.heartRateRise ?? 0) - 0.111) < 1e-9)
        #expect(trigger.text(clock: clock) == "Puls ab 06:31 um 11 % gestiegen – 18 min vor 06:50 geweckt")
    }

    @Test func briefHeartRateSpikeOrSmallRiseDoesNotWake() {
        var spike: [HeartRateReading] = []
        var small: [HeartRateReading] = []
        var t = wakeTime("06:20")
        while t < latest {
            let inSpike = t >= wakeTime("06:31") && t < wakeTime("06:31:40")
            spike.append(HeartRateReading(time: t, bpm: inSpike ? 62 : 54))
            // +5 % for the rest of the window: below the 8 % rise.
            small.append(HeartRateReading(time: t, bpm: t < wakeTime("06:31") ? 54 : 56.7))
            t = t.addingTimeInterval(10)
        }
        let quietNight = epochs { i, _ in quiet(i) }
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: quietNight, heartRates: spike).reason == .latest)
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: quietNight, heartRates: small).reason == .latest)
    }

    @Test func movementBeatsALaterHeartRateRise() {
        let data = epochs { i, t in t == wakeTime("06:26") ? 45 : quiet(i) }
        let heart = stride(from: 0.0, to: 30 * 60, by: 10).map { s in
            HeartRateReading(time: wakeTime("06:20").addingTimeInterval(s), bpm: s < 11 * 60 ? 54 : 61)
        }
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: data, heartRates: heart)
        #expect(trigger.reason == .movement)
        #expect(trigger.at == wakeTime("06:26:30"))
    }

    @Test func sparseHeartRateBeforeTheWindowStillGivesABaseline() {
        // Background deliveries every 8 minutes before the session, then a reading every 10 s in the window.
        var heart = [-28.0, -20, -12, -4].map { HeartRateReading(time: wakeTime("06:20").addingTimeInterval($0 * 60), bpm: 54) }
        var t = wakeTime("06:20")
        while t < latest {
            heart.append(HeartRateReading(time: t, bpm: t < wakeTime("06:31") ? 54 : 60))
            t = t.addingTimeInterval(10)
        }
        var engine = SmartWakeEngine(plan: plan())
        engine.add(heartRates: heart)
        #expect(abs((engine.baselineHeartRate() ?? 0) - 54) < 1e-9)
        let trigger = SmartWakeEngine.replay(plan: plan(), epochs: epochs { i, _ in quiet(i) }, heartRates: heart)
        #expect(trigger.reason == .heartRate)
        #expect(trigger.evidenceAt == wakeTime("06:31"))
        #expect(trigger.at == wakeTime("06:32"))
        // Two readings are no baseline yet.
        var two = SmartWakeEngine(plan: plan())
        two.add(heartRates: Array(heart.prefix(2)))
        #expect(two.baselineHeartRate() == nil)
    }

    @Test func brokenInputIsIgnored() {
        var engine = SmartWakeEngine(plan: plan())
        engine.add(ActivityEpoch(start: wakeTime("06:21"), count: .nan))
        engine.add(ActivityEpoch(start: wakeTime("06:21:30"), count: -5))
        engine.add(ActivityEpoch(start: wakeTime("06:22"), count: 40, seconds: 0))
        engine.add(ActivityEpoch(start: wakeTime("06:22:30"), count: .infinity))
        engine.add(heartRate: HeartRateReading(time: wakeTime("06:23"), bpm: .nan))
        #expect(engine.epochs.isEmpty)
        #expect(engine.heartRates.isEmpty)
        // A corrupt tuning record (negative baseline length) doesn't crash: the minimum threshold applies.
        var tuning = SmartWakeTuning()
        tuning.baselineEpochs = -3
        let data = epochs { i, t in t == wakeTime("06:38") ? 45 : quiet(i) }
        #expect(SmartWakeEngine.replay(plan: plan(), epochs: data, tuning: tuning).reason == .movement)
        let odd = SmartWakeTrigger(reason: .latest, at: Date(timeIntervalSince1970: .nan), windowStart: latest, latest: latest)
        #expect(odd.minutesBeforeTarget == 0)
    }

    @Test func gapsDontLowerTheThreshold() {
        // A restless start with two epochs of the watch off the wrist (no movement measured) among them.
        let restless: [Double] = [12, 14, 0, 0, 13, 15, 12, 14, 13, 12]
        var data = epochs { i, _ in restless[i % 10] }
        data[2].coverage = 0.1
        data[3].coverage = 0.1
        var engine = SmartWakeEngine(plan: plan())
        engine.add(data)
        // median 13 + 3 × 1.4826 × MAD 1 of the eight covered epochs (with the zeros it would be 16.95).
        #expect(abs(engine.movementThreshold - (13 + 3 * 1.4826)) < 1e-9)
    }

    @Test func shorterEpochsScoreTheSameMinutes() {
        // The same movement as 30-s and as 15-s epochs: the Cole–Kripke minutes, and so the scores, agree.
        let counts: [Double] = [0, 10, 40, 30, 0, 0, 60, 20, 5, 0, 0, 0]
        let thirty = counts.enumerated().map { i, c in
            ActivityEpoch(start: wakeTime("06:20").addingTimeInterval(Double(i) * 30), count: c)
        }
        let fifteen = counts.enumerated().flatMap { i, c in
            [0.0, 15].map { ActivityEpoch(start: wakeTime("06:20").addingTimeInterval(Double(i) * 30 + $0), count: c / 2, seconds: 15) }
        }
        var a = SmartWakeEngine(plan: plan())
        a.add(thirty)
        var b = SmartWakeEngine(plan: plan())
        b.add(fifteen)
        #expect(b.epochs.count == 24)
        for i in thirty.indices {
            // 30-s epoch i ends where 15-s epoch 2i + 1 ends.
            #expect(abs(a.score(at: i) - b.score(at: 2 * i + 1)) < 1e-9)
        }
        #expect(a.score(at: 3) > 0)
    }

    @Test func planRoundTripsAndDecodesLeniently() throws {
        let night = plan()
        #expect(try wakeJSONRoundTrip(night) == night)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let old = try decoder.decode(SmartWakePlan.self, from: Data(#"{"latest": 1795327800, "sleepStart": "soon"}"#.utf8))
        #expect(old.windowStart == old.latest)
        #expect(old.sleepStart == nil)
        #expect(old.minimumSleepMinutes == 0)
        #expect(!old.isSmart)
        #expect(SmartWakeEngine(plan: night).timeline().map(\.id).isEmpty)
    }

    @Test func planFromSettings() throws {
        let settings = SerenaSettings()
        let monday = settings.plan(wakeDay: "2026-11-23", clock: clock)
        let asleep = ExchangeDate.parse("2026-11-22T22:50:00+01:00")!
        let smart = try #require(SmartWakePlan(plan: monday, settings: settings, sleepStart: asleep, clock: clock))
        #expect(smart.latest == ExchangeDate.parse("2026-11-23T06:45:00+01:00")!)
        #expect(smart.windowStart == ExchangeDate.parse("2026-11-23T06:15:00+01:00")!)
        #expect(smart.minimumSleepMinutes == 300)
        #expect(smart.isSmart)
        let capped = SmartWakePlan(plan: monday, settings: settings, sleepStart: asleep, clock: clock, windowMinutes: 25)
        #expect(capped?.windowStart == ExchangeDate.parse("2026-11-23T06:20:00+01:00")!)
        // Sunday has no alarm in the default schedule.
        let sunday = settings.plan(wakeDay: "2026-11-22", clock: clock)
        #expect(SmartWakePlan(plan: sunday, settings: settings, sleepStart: asleep, clock: clock) == nil)

        // From the watch ring of the alarm planner.
        let occurrence = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        let ring = try #require(occurrence.ring(on: .watch))
        let fromRing = SmartWakePlan(ring: ring, sleepStart: asleep, minimumSleepMinutes: settings.smartMinimumSleepMinutes)
        #expect(fromRing.windowStart == ExchangeDate.parse("2026-11-23T06:20:00+01:00")!)
        #expect(fromRing.latest == smart.latest)
    }
    @Test func reasonTitlesAndRingAtTheWakeTime() {
        #expect(SmartWakeReason.movement.title == "Bewegung")
        #expect(SmartWakeReason.heartRate.title == "Puls gestiegen")
        #expect(SmartWakeReason.alreadyAwake.title == "Schon wach")
        #expect(SmartWakeReason.latest.title == "Aufwachzeit")
        // Evidence seen but the ring came at the wake time itself (a record from another build).
        let late = SmartWakeTrigger(reason: .movement, at: latest, evidenceAt: wakeTime("06:49:30"),
                                    windowStart: wakeTime("06:20"), latest: latest)
        #expect(late.text(clock: clock) == "Bewegung um 06:49 – kurz vor 06:50 geweckt")
        // The watch sees movement and pulse, not sleep stages: no text claims light sleep.
        for reason in SmartWakeReason.allCases {
            for wasSmart in [true, false] {
                let trigger = SmartWakeTrigger(reason: reason, at: wakeTime("06:40"), evidenceAt: wakeTime("06:39"),
                                               windowStart: wakeTime("06:20"), latest: latest, heartRateRise: 0.08,
                                               wasSmart: wasSmart, heldBackByMinimumSleep: !wasSmart)
                for text in [reason.title, trigger.text(clock: clock)] {
                    #expect(!text.lowercased().contains("leicht"), "\(text)")
                    #expect(!text.lowercased().contains("schlafphase"), "\(text)")
                }
            }
        }
        let pulse = SmartWakeTrigger(reason: .heartRate, at: wakeTime("06:38:30"), evidenceAt: wakeTime("06:38"),
                                     windowStart: wakeTime("06:20"), latest: latest, heartRateRise: 0.08)
        #expect(pulse.text(clock: clock) == "Puls ab 06:38 um 8 % gestiegen – 12 min vor 06:50 geweckt")
    }
}

@Suite("Alarm planner")
struct WakeAlarmPlannerTests {
    let clock = wakeClock
    /// Sunday evening, 2026-11-22 21:00.
    let sundayEvening = ExchangeDate.parse("2026-11-22T21:00:00+01:00")!

    func at(_ text: String) -> Date { wakeTime(text) }

    @Test func nextAlarmIsMondayOnTheWatchWithPhoneBackup() throws {
        let settings = SerenaSettings()
        let next = try #require(AlarmPlanner.nextAlarm(settings: settings, now: sundayEvening, clock: clock))
        #expect(next.wakeDay == "2026-11-23")
        #expect(next.id == "serena.alarm.2026-11-23")
        #expect(next.wakeAt == at("2026-11-23T06:45"))
        let watch = try #require(next.ring(on: .watch))
        #expect(watch.id == "serena.alarm.2026-11-23.watch")
        #expect(watch.at == at("2026-11-23T06:45"))
        // The watch session lasts 30 minutes: the window is capped at 25.
        #expect(watch.smartFrom == at("2026-11-23T06:20"))
        let backup = try #require(next.ring(on: .phone))
        #expect(backup.role == .backup)
        #expect(backup.id == "serena.alarm.2026-11-23.phone-backup")
        #expect(backup.at == at("2026-11-23T06:50"))
        #expect(next.backupAt == at("2026-11-23T06:50"))
        #expect(next.text(now: sundayEvening, clock: clock) == "Morgen um 06:45 · Weckfenster ab 06:20")
        #expect(AlarmPlanner.comingText(settings: settings, now: sundayEvening, clock: clock) == "Morgen um 06:45 · Weckfenster ab 06:20")
    }

    @Test func devicesDecideTheRings() throws {
        var settings = SerenaSettings()
        settings.alarmDevices = .phone
        let phone = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        #expect(phone.rings.map(\.id) == ["serena.alarm.2026-11-23.phone"])
        #expect(phone.text(now: sundayEvening, clock: clock) == "Morgen um 06:45 · Weckfenster ab 06:15")
        #expect(phone.ring(on: .watch) == nil)

        settings.alarmDevices = .both
        let both = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        #expect(both.rings.map(\.device) == [.watch, .phone])
        #expect(both.rings.allSatisfy { $0.at == at("2026-11-23T06:45") })
        #expect(both.ring(on: .phone)?.smartFrom == nil)
        #expect(both.backupAt == nil)

        settings.smartWake = false
        settings.alarmDevices = .watch
        let plain = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        #expect(plain.smartWindowStart == nil)
        #expect(plain.rings.count == 1)
        #expect(plain.text(now: sundayEvening, clock: clock) == "Morgen um 06:45")
    }

    @Test func backupDelayFollowsTheSettings() throws {
        var settings = SerenaSettings()
        settings.phoneBackupDelayMinutes = 3
        let three = try #require(AlarmPlanner.occurrence("2026-11-24", settings: settings, clock: clock))
        #expect(three.backupAt == at("2026-11-24T06:48"))
        // 0 would ring both at once: the backup always comes at least a minute after the watch.
        settings.phoneBackupDelayMinutes = 0
        let zero = try #require(AlarmPlanner.occurrence("2026-11-24", settings: settings, clock: clock))
        #expect(zero.backupAt == at("2026-11-24T06:46"))
    }

    @Test func weekendMorningsHaveNoAlarm() {
        let settings = SerenaSettings()
        let friday = at("2026-11-27T20:00")
        #expect(AlarmPlanner.comingWakeDay(settings: settings, now: friday, clock: clock) == "2026-11-28")
        #expect(AlarmPlanner.comingText(settings: settings, now: friday, clock: clock) == "Morgen kein Wecker")
        #expect(AlarmPlanner.nextAlarmText(settings: settings, now: friday, clock: clock) == "Montag um 06:45 · Weckfenster ab 06:20")
    }

    @Test func weekAndUpcoming() {
        let settings = SerenaSettings()
        let week = AlarmPlanner.week(settings: settings, now: sundayEvening, clock: clock)
        #expect(week.map(\.wakeDay) == ["2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27",
                                        "2026-11-28", "2026-11-29"])
        #expect(week.map { $0.occurrence != nil } == [true, true, true, true, true, false, false])
        let texts = week.map { AlarmPlanner.text($0, now: sundayEvening, clock: clock) }
        #expect(texts[1] == "Dienstag um 06:45 · Weckfenster ab 06:20")
        #expect(texts[5] == "Am Samstag kein Wecker")
        #expect(texts[6] == "Am So., 29. Nov. kein Wecker")
        let upcoming = AlarmPlanner.upcoming(settings: settings, now: sundayEvening, clock: clock)
        #expect(upcoming.count == 5)
        let phoneRings = AlarmPlanner.rings(on: .phone, settings: settings, now: sundayEvening, clock: clock)
        #expect(phoneRings.count == 5)
        #expect(phoneRings.allSatisfy { $0.role == .backup })
        let watchRings = AlarmPlanner.rings(on: .watch, settings: settings, now: sundayEvening, clock: clock)
        #expect(watchRings.first?.id == "serena.alarm.2026-11-23.watch")
    }

    @Test func beforeTheWakeTimeTheAlarmIsToday() throws {
        let settings = SerenaSettings()
        let night = at("2026-11-23T01:00")
        let next = try #require(AlarmPlanner.nextAlarm(settings: settings, now: night, clock: clock))
        #expect(next.wakeDay == "2026-11-23")
        #expect(next.text(now: night, clock: clock) == "Heute um 06:45 · Weckfenster ab 06:20")
        // After the wake time it's Tuesday's.
        let morning = at("2026-11-23T07:30")
        #expect(AlarmPlanner.nextAlarm(settings: settings, now: morning, clock: clock)?.wakeDay == "2026-11-24")
    }

    @Test func noAlarmAtAll() {
        var settings = SerenaSettings()
        settings.schedule = settings.schedule.map { day in
            var d = day
            d.alarmOn = false
            return d
        }
        #expect(AlarmPlanner.nextAlarm(settings: settings, now: sundayEvening, clock: clock) == nil)
        #expect(AlarmPlanner.nextAlarmText(settings: settings, now: sundayEvening, clock: clock) == "In den nächsten 7 Tagen kein Wecker")
        #expect(AlarmPlanner.skipNext(in: settings, now: sundayEvening, clock: clock) == settings)
    }

    @Test func skipOverrideAndClear() throws {
        let settings = SerenaSettings()
        let skipped = AlarmPlanner.skipNext(in: settings, now: sundayEvening, clock: clock)
        #expect(skipped.overrides == [AlarmOverride(wakeDay: "2026-11-23", skip: true)])
        #expect(skipped.modifiedAt == sundayEvening)
        #expect(AlarmPlanner.comingText(settings: skipped, now: sundayEvening, clock: clock) == "Morgen kein Wecker – übersprungen")
        #expect(AlarmPlanner.day("2026-11-23", settings: skipped, clock: clock).isSkipped)
        #expect(AlarmPlanner.nextAlarm(settings: skipped, now: sundayEvening, clock: clock)?.wakeDay == "2026-11-24")

        // Saturday at 09:30 although Saturdays have no alarm.
        let saturday = AlarmPlanner.setWake(9 * 60 + 30, for: "2026-11-28", in: skipped, now: sundayEvening, clock: clock)
        let occurrence = try #require(AlarmPlanner.occurrence("2026-11-28", settings: saturday, clock: clock))
        #expect(occurrence.isOverride)
        #expect(occurrence.wakeAt == at("2026-11-28T09:30"))
        #expect(saturday.overrides.map(\.wakeDay) == ["2026-11-23", "2026-11-28"])
        #expect(AlarmPlanner.day("2026-11-28", settings: saturday, clock: clock).isOverride)

        // Setting Monday back to its regular time removes the one-off change.
        let regular = AlarmPlanner.setWake(6 * 60 + 45, for: "2026-11-23", in: saturday, now: sundayEvening, clock: clock)
        #expect(regular.overrides.map(\.wakeDay) == ["2026-11-28"])
        let cleared = AlarmPlanner.clearOverride("2026-11-28", in: regular, now: sundayEvening, clock: clock)
        #expect(cleared.overrides.isEmpty)

        // Skipping a morning without an alarm changes nothing; past overrides are pruned.
        var old = SerenaSettings()
        old.overrides = [AlarmOverride(wakeDay: "2026-11-20", wake: 300)]
        let sunday = AlarmPlanner.skip("2026-11-29", in: old, now: sundayEvening, clock: clock)
        #expect(sunday.overrides.isEmpty)
    }

    @Test func snoozeRingsAgainWithBackup() throws {
        let settings = SerenaSettings()
        let monday = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        let first = AlarmPlanner.snooze(monday, at: at("2026-11-23T06:41"), clock: clock)
        #expect(first.until == at("2026-11-23T06:50"))
        #expect(first.count == 1)
        #expect(first.text == "Schlummern bis 06:50")
        #expect(first.rings.map(\.id) == ["serena.alarm.2026-11-23.snooze1.watch", "serena.alarm.2026-11-23.snooze1.phone-backup"])
        #expect(first.rings.map(\.at) == [at("2026-11-23T06:50"), at("2026-11-23T06:55")])
        let second = AlarmPlanner.snooze(monday, at: at("2026-11-23T06:50"), count: 2, clock: clock)
        #expect(Set(second.rings.map(\.id)).isDisjoint(with: first.rings.map(\.id)))
        #expect(try wakeJSONRoundTrip(second) == second)

        var phoneOnly = settings
        phoneOnly.alarmDevices = .phone
        phoneOnly.snoozeMinutes = 5
        let phone = try #require(AlarmPlanner.occurrence("2026-11-23", settings: phoneOnly, clock: clock))
        let snoozed = AlarmPlanner.snooze(phone, at: at("2026-11-23T06:45"), clock: clock)
        #expect(snoozed.rings.map(\.device) == [.phone])
        #expect(snoozed.until == at("2026-11-23T06:50"))
    }

    @Test func stoppingOnTheWatchCancelsThePhone() throws {
        let settings = SerenaSettings()
        let monday = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        let snooze = AlarmPlanner.snooze(monday, at: at("2026-11-23T06:41"), clock: clock)
        let cancel = AlarmPlanner.ringsToCancel(monday, stoppedOn: .watch, snooze: snooze)
        #expect(cancel.map(\.id) == ["serena.alarm.2026-11-23.phone-backup", "serena.alarm.2026-11-23.snooze1.phone-backup"])
        #expect(AlarmPlanner.ringsToCancel(monday, stoppedOn: .phone).map(\.device) == [.watch])
    }

    @Test func idsAreStableAndDiffsAreMinimal() throws {
        let id = "serena.alarm.2026-11-23.watch"
        #expect(AlarmID.uuid(id) == AlarmID.uuid(id))
        #expect(AlarmID.uuid(id) != AlarmID.uuid("serena.alarm.2026-11-24.watch"))
        #expect(AlarmID.uuid(id) != AlarmID.uuid("serena.alarm.2026-11-23.phone-backup"))
        #expect(AlarmID.uuid(id).uuidString.dropFirst(14).first == "8")
        #expect(AlarmID.uuid(wakeDay: "2026-11-23", kind: "watch") == AlarmID.uuid(id))

        // The phone and the watch compute the same ids from the same settings, also after a round trip.
        let settings = SerenaSettings()
        let decoded = try #require(SerenaSettings.decoded(settings.encoded()))
        let fromPhone = AlarmPlanner.upcoming(settings: settings, now: sundayEvening, clock: clock).flatMap(\.rings)
        let fromWatch = AlarmPlanner.upcoming(settings: decoded, now: sundayEvening, clock: clock).flatMap(\.rings)
        #expect(fromPhone.map(\.uuid) == fromWatch.map(\.uuid))
        #expect(Set(fromPhone.map(\.uuid)).count == fromPhone.count)

        let scheduled = AlarmPlanner.rings(on: .phone, settings: settings, now: sundayEvening, clock: clock)
        let same = AlarmPlanner.diff(scheduled: scheduled, wanted: scheduled)
        #expect(same.isEmpty)
        let moved = AlarmPlanner.setWake(6 * 60, for: "2026-11-24", in: settings, now: sundayEvening, clock: clock)
        let wanted = AlarmPlanner.rings(on: .phone, settings: moved, now: sundayEvening, clock: clock)
        let diff = AlarmPlanner.diff(scheduled: scheduled, wanted: wanted)
        #expect(diff.cancel.map(\.id) == ["serena.alarm.2026-11-24.phone-backup"])
        #expect(diff.schedule.map(\.at) == [at("2026-11-24T06:05")])
    }

    @Test func backupStaysWantedAfterTheWakeTime() throws {
        let settings = SerenaSettings()
        let monday = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        let scheduled = AlarmPlanner.rings(on: .phone, settings: settings, now: sundayEvening, clock: clock)
        // 06:46: the watch rang a minute ago, its iPhone backup at 06:50 is still to come – a resync keeps it.
        let late = at("2026-11-23T06:46")
        let wanted = AlarmPlanner.rings(on: .phone, settings: settings, now: late, clock: clock)
        #expect(wanted.first?.id == "serena.alarm.2026-11-23.phone-backup")
        #expect(wanted.map(\.at) == wanted.map(\.at).sorted())
        let diff = AlarmPlanner.diff(scheduled: scheduled, wanted: wanted)
        #expect(diff.cancel.isEmpty)
        #expect(diff.schedule.map(\.id) == ["serena.alarm.2026-11-30.phone-backup"])
        // Stopped on the watch: the cancelled backup isn't scheduled again.
        let cancelled = Set(AlarmPlanner.ringsToCancel(monday, stoppedOn: .watch).map(\.id))
        let afterStop = AlarmPlanner.rings(on: .phone, settings: settings, now: late, excluding: cancelled, clock: clock)
        #expect(afterStop.first?.id == "serena.alarm.2026-11-24.phone-backup")
        // A smart wake stopped at 06:39, before the wake time: excluding the whole morning works too.
        let early = AlarmPlanner.rings(on: .phone, settings: settings, now: at("2026-11-23T06:39"), excluding: [monday.id],
                                       clock: clock)
        #expect(early.first?.id == "serena.alarm.2026-11-24.phone-backup")
        // Once it has rung, the morning drops out by itself.
        let after = AlarmPlanner.rings(on: .phone, settings: settings, now: at("2026-11-23T06:51"), clock: clock)
        #expect(after.first?.id == "serena.alarm.2026-11-24.phone-backup")
        #expect(AlarmPlanner.rings(on: .phone, settings: settings, now: late, days: 0, clock: clock).isEmpty)
    }

    @Test func oddDaysAndMinutes() {
        #expect(AlarmPlanner.relativeDay("garbage", now: sundayEvening, clock: clock) == "garbage")
        #expect(AlarmPlanner.relativeDay("2026-11-21", now: sundayEvening, clock: clock) == "Sa., 21. Nov.")
        // Austrian month names, no dot where the name is short anyway.
        #expect(AlarmPlanner.relativeDay("2027-01-04", now: sundayEvening, clock: clock) == "Mo., 4. Jän.")
        #expect(AlarmPlanner.relativeDay("2027-03-03", now: sundayEvening, clock: clock) == "Mi., 3. März")
        #expect(AlarmPlanner.relativeDay("2027-05-01", now: sundayEvening, clock: clock) == "Sa., 1. Mai")
        #expect(AlarmPlanner.relativeDay("2026-11-22", now: sundayEvening, clock: clock) == "Heute")
        #expect(AlarmPlanner.relativeDay("2026-11-27", now: sundayEvening, clock: clock) == "Freitag")
        #expect(AlarmPlanner.wakeDate(day: "2026-11-23", minutes: .max, clock: clock) == nil)
        #expect(AlarmPlanner.wakeDate(day: "2026-11-23", minutes: .min, clock: clock) == nil)
        var settings = SerenaSettings()
        settings.overrides = [AlarmOverride(wakeDay: "2026-11-24", wake: .max)]
        #expect(AlarmPlanner.occurrence("2026-11-24", settings: settings, clock: clock) == nil)
    }

    @Test func occurrenceDecodesLeniently() throws {
        let settings = SerenaSettings()
        let monday = try #require(AlarmPlanner.occurrence("2026-11-23", settings: settings, clock: clock))
        #expect(try wakeJSONRoundTrip(monday) == monday)
        let json = Data(#"{"wakeDay": "2026-11-23", "devices": "pigeon", "rings": [{"id": "x", "device": "tablet"}]}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let old = try decoder.decode(AlarmOccurrence.self, from: json)
        #expect(old.id == "serena.alarm.2026-11-23")
        #expect(old.devices == .watchWithPhoneBackup)
        #expect(old.rings.first?.device == .phone)
        #expect(old.snoozeMinutes == 9)
    }

    @Test func wakeTimeStaysOnTheClockWhenTheClocksChange() throws {
        // Vienna springs forward on Sunday 2027-03-28 and falls back on Sunday 2027-10-31.
        var settings = SerenaSettings()
        settings.overrides = [AlarmOverride(wakeDay: "2027-03-28", wake: 6 * 60 + 45),
                              AlarmOverride(wakeDay: "2027-10-31", wake: 6 * 60 + 45)]
        let spring = try #require(AlarmPlanner.occurrence("2027-03-28", settings: settings, clock: clock))
        #expect(spring.wakeAt == ExchangeDate.parse("2027-03-28T06:45:00+02:00")!)
        let autumn = try #require(AlarmPlanner.occurrence("2027-10-31", settings: settings, clock: clock))
        #expect(autumn.wakeAt == ExchangeDate.parse("2027-10-31T06:45:00+01:00")!)
        #expect(AlarmPlanner.wakeDate(day: "2026-11-23", minutes: -60, clock: clock) == at("2026-11-22T23:00"))
        #expect(AlarmPlanner.wakeDate(day: "2026-11-23", minutes: 1440 + 30, clock: clock) == at("2026-11-24T00:30"))
        #expect(AlarmPlanner.wakeDate(day: "not a day", minutes: 0, clock: clock) == nil)
    }
}

@Suite("Gentle wake")
struct WakeGentleWakeTests {
    @Test func rampRisesMonotonically() throws {
        let plan = GentleWakePlan(settings: SerenaSettings())
        let steps = plan.steps(through: 120)
        let first = try #require(steps.first)
        #expect(abs(first.offset) < 1e-9)
        #expect(first.haptic == "click")
        #expect(abs(first.intensity - 0.2) < 1e-9)
        #expect(abs(first.volume - 0.03) < 1e-9)
        let ladder = GentleWakePlan.hapticLadder
        for (a, b) in zip(steps, steps.dropFirst()) {
            #expect(a.offset < b.offset)
            #expect(a.intensity <= b.intensity)
            #expect(a.volume <= b.volume)
            #expect((ladder.firstIndex(of: a.haptic) ?? 0) <= (ladder.firstIndex(of: b.haptic) ?? 0))
        }
        #expect(steps.allSatisfy { $0.interval > 0 && $0.interval <= 60 })
        #expect(steps.allSatisfy { (0...1).contains($0.intensity) && (0...1).contains($0.volume) })
        #expect(Set(plan.ramp.map(\.haptic)) == ["click", "directionUp", "start", "notification"])
        #expect(plan.ramp.allSatisfy { $0.offset < 90 })
        // Each step's interval leads to the next step's offset.
        for (a, b) in zip(plan.ramp, plan.ramp.dropFirst()) {
            #expect(abs(a.offset + a.interval - b.offset) < 1e-9)
        }
        let full = plan.step(at: 100)
        #expect(full.haptic == "retry")
        #expect(abs(full.intensity - 1) < 1e-9)
        #expect(abs(full.volume - 1) < 1e-9)
    }

    @Test func repeatsUntilStopped() {
        let plan = GentleWakePlan(rampSeconds: 90)
        let looped = plan.steps(through: 600).filter { $0.offset >= 90 }
        #expect(looped.count == 341)
        #expect(looped.allSatisfy { $0.haptic == "retry" })
        #expect(abs(plan.step(at: 3600).offset - 3600) < 1e-9)
        #expect(plan.step(at: 30).haptic == "directionUp")
    }

    @Test func snoozedRampStartsHalfway() throws {
        let settings = SerenaSettings()
        let plan = GentleWakePlan(settings: settings).snoozed(settings: settings)
        #expect(plan.snoozeCount == 1)
        #expect(abs(plan.rampSeconds - 45) < 1e-9)
        let first = try #require(plan.ramp.first)
        #expect(first.haptic == "start")
        #expect(abs(first.intensity - 0.6) < 1e-9)
        #expect(abs(first.offset) < 1e-9)
        #expect(plan.snoozed(settings: settings).snoozeCount == 2)
    }

    @Test func silentRampAndInstantAlarm() {
        let silent = GentleWakePlan(rampSeconds: 60, withSound: false)
        #expect(silent.steps(through: 120).allSatisfy { $0.volume == 0 })
        let instant = GentleWakePlan(rampSeconds: 0)
        #expect(instant.ramp.isEmpty)
        #expect(instant.step(at: 0).haptic == "retry")
    }

    @Test func absurdValuesStayBounded() throws {
        let huge = GentleWakePlan(rampSeconds: .max)
        #expect(abs(huge.rampSeconds - Double(GentleWakePlan.maxRampSeconds)) < 1e-9)
        let plan = GentleWakePlan(rampSeconds: 90)
        let endless = plan.steps(through: .infinity)
        #expect(!endless.isEmpty && endless.count < 60_000)
        #expect(plan.steps(through: .nan).isEmpty)
        #expect(plan.step(at: .nan).haptic == "click")
        // A stored plan with a broken loop interval still repeats every 1.5 s; a missing ramp is no ramp.
        let json = Data(#"{"rampSeconds": 30, "loop": {"offset": 30, "interval": 0, "haptic": "retry"}, "snoozeCount": 1}"#.utf8)
        let decoded = try JSONDecoder().decode(GentleWakePlan.self, from: json)
        #expect(abs(decoded.loop.interval - 1.5) < 1e-9)
        #expect(decoded.ramp.isEmpty)
        #expect(decoded.steps(through: 33).count == 3)
        #expect(try wakeJSONRoundTrip(plan) == plan)
    }

    @Test func volumeFollowsLoudness() {
        #expect(abs(GentleWakePlan.volume(0) - 0.03) < 1e-9)
        #expect(abs(GentleWakePlan.volume(0.2) - 0.1) < 1e-9)
        #expect(abs(GentleWakePlan.volume(0.6) - 0.35) < 1e-9)
        #expect(abs(GentleWakePlan.volume(1) - 1) < 1e-9)
        // Halfway between keyframes in decibels, not in amplitude.
        #expect(abs(GentleWakePlan.volume(0.4) - (0.1 * 0.35).squareRoot()) < 0.001)
    }
}
