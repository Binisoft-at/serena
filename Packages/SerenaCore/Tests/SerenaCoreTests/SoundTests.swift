import Foundation
import Testing
@testable import SerenaCore

/// A synthetic hour of night recording, 05:50–06:50 on 2026-11-22 (Vienna), seconds counted from 05:50.
private enum SoundNightFixture {
    static let anchor = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!
    static let start = anchor.addingTimeInterval(-3600)
    static let end = anchor

    static func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// Snores of the episode: every 4 s from 06:00:00 (600 s), 1.5 s each, 75 of them (last ends 06:04:57.5).
    static let snoreStarts: [Double] = (0..<75).map { 600 + Double($0) * 4 }

    /// The level of the frame at `s` seconds (dBFS).
    static func level(_ s: Double, index: Int) -> Double {
        if snoreStarts.contains(where: { s >= $0 && s < $0 + 1.5 }) { return -50 }
        if s >= 1800 && s < 1801.5 { return -50 }                                   // a single snore at 06:20
        if [1200.0, 1203, 1206].contains(where: { s >= $0 && s < $0 + 1 }) { return -40 } // coughs at 06:10
        if s >= 1500 && s < 1506 { return -55 }                                     // talking at 06:15
        if s >= 2400 && s < 2402.5 { return -35 }                                   // dog at 06:30
        if s >= 3000 && s < 3001 { return -30 }                                     // door at 06:40
        return -65 + sin(Double(index) * 0.7)
    }

    /// 0.5-s frames over the hour.
    static let loudness: [LoudnessSample] = (0..<7200).map { i in
        let s = Double(i) * 0.5
        return LoudnessSample(time: at(s), dbfs: level(s, index: i))
    }

    /// Classifier windows (1 s, 50 % overlap) of `label` covering [from, to).
    static func windows(_ label: String, from: Double, to: Double, confidence: Double) -> [SoundObservation] {
        stride(from: from, through: to - 1, by: 0.5).map { SoundObservation(time: at($0), label: label, confidence: confidence) }
    }

    static let observations: [SoundObservation] = {
        var result: [SoundObservation] = []
        for s in snoreStarts { result += windows("snoring", from: s, to: s + 1.5, confidence: 0.8) }
        result += windows("snoring", from: 1800, to: 1801.5, confidence: 0.8)
        for s in [1200.0, 1203, 1206] { result += windows("cough", from: s, to: s + 1, confidence: 0.9) }
        result += windows("speech", from: 1500, to: 1506, confidence: 0.8)
        result += windows("speech", from: 120, to: 330, confidence: 0.9)              // a TV for 3.5 minutes
        result += windows("dog_bark", from: 2400, to: 2402.5, confidence: 0.9)
        result += windows("breathing", from: 2700, to: 2720, confidence: 0.9)         // ignored
        result += windows("cough", from: 1560, to: 1561, confidence: 0.3)             // too unsure
        result += windows("silence", from: 3300, to: 3400, confidence: 0.95)          // ignored
        return result
    }()

    static func report(gaps: [DateInterval] = [], settings: NightSoundSettings = .standard) -> NightSoundReport {
        NightSoundAnalyzer.analyze(observations: observations, loudness: loudness, from: start, to: end, gaps: gaps,
                                   settings: settings)
    }
}

@Suite("Night sounds")
struct SoundNightTests {
    let report = SoundNightFixture.report()

    @Test func eventsPerKind() throws {
        #expect(report.events.map(\.kind) == [.snoring, .coughing, .talking, .loudNoise, .loudNoise])
        let snore = try #require(report.events(.snoring).first)
        #expect(snore.start == SoundNightFixture.at(600))
        #expect(abs(snore.end.timeIntervalSince(SoundNightFixture.at(897.5))) < 1e-6)
        #expect(snore.detections == 75)
        #expect(snore.label == "snoring")
        #expect(snore.intensity == .loud)
        #expect(abs((snore.peakDBFS ?? 0) + 50) < 1e-9)
        // Measured while the snores sound, not over the pauses between them.
        #expect(abs((snore.leqDBFS ?? 0) + 50) < 0.05)
        #expect(snore.id == NightSoundEvent.makeID(kind: .snoring, start: SoundNightFixture.at(600)))

        let cough = try #require(report.events(.coughing).first)
        #expect(cough.detections == 3)
        #expect(abs(cough.duration - 7) < 1e-6)
        #expect(abs((cough.aboveFloor ?? 0) - 25) < 1.5)

        let talk = try #require(report.events(.talking).first)
        #expect(abs(talk.duration - 6) < 1e-6)
        #expect(talk.label == "speech")
        // The TV (3.5 minutes of speech) isn't sleep talking.
        #expect(report.count(.talking) == 1)
        #expect(report.count(.other) == 0)
    }

    @Test func loudNoisesTakeTheirLabelAndBodySoundsAreNoNoise() throws {
        let noises = report.events(.loudNoise)
        #expect(noises.count == 2)
        let dog = try #require(noises.first)
        #expect(dog.label == "dog_bark")
        #expect(dog.start == SoundNightFixture.at(2400))
        #expect(abs(dog.duration - 2.5) < 1e-6)
        #expect(abs(dog.peakConfidence - 0.9) < 1e-9)
        let door = try #require(noises.last)
        #expect(door.label == "")
        #expect(door.start == SoundNightFixture.at(3000))
        #expect((door.aboveFloor ?? 0) > 30)
        // Coughs, snores and the single snore at 06:20 are loud too, but they are body sounds.
        #expect(!noises.contains { $0.start >= SoundNightFixture.at(1790) && $0.start <= SoundNightFixture.at(1810) })
    }

    @Test func snoreMinutesPercentAndScore() {
        #expect(abs(report.recordedMinutes - 60) < 1e-9)
        #expect(abs(report.snoreMinutes - 5.0) < 1e-9)
        #expect(abs(report.snorePercent - 8.3) < 1e-9)
        #expect(abs(report.loudSnoreMinutes - 5.0) < 1e-9)
        #expect(abs(report.lightSnoreMinutes) < 1e-9)
        #expect(abs(report.epicSnoreMinutes) < 1e-9)
        let expected = NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 297.5 / 60, epicMinutes: 0,
                                                     recordedMinutes: 60)
        #expect(report.snoreScore == expected)
        #expect(report.snoreScore == 23)
        #expect(report.snoreLevel == .mild)
        #expect(report.mainSnoreIntensity == .loud)
        #expect(report.summaryText == "Snoring 5 min (8 %), mostly loud · 1× talking · 1× coughing · 2 loud noises")
    }

    @Test func snoreScoreScale() {
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 24, loudMinutes: 0, epicMinutes: 0, recordedMinutes: 480) == 13)
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 47, epicMinutes: 0, recordedMinutes: 480) == 26)
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 120, epicMinutes: 0, recordedMinutes: 480) == 41)
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 0, epicMinutes: 480, recordedMinutes: 480) == 100)
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 0, epicMinutes: 0, recordedMinutes: 480) == 0)
        #expect(NightSoundAnalyzer.snoreScore(lightMinutes: 10, loudMinutes: 0, epicMinutes: 0, recordedMinutes: 0) == 0)
        // Louder snoring of the same length scores higher.
        let light = NightSoundAnalyzer.snoreScore(lightMinutes: 60, loudMinutes: 0, epicMinutes: 0, recordedMinutes: 480)
        let epic = NightSoundAnalyzer.snoreScore(lightMinutes: 0, loudMinutes: 0, epicMinutes: 60, recordedMinutes: 480)
        #expect(light < epic)
        #expect(SnoreLevel(score: 0) == .none)
        #expect(SnoreLevel(score: 60) == .heavy)
    }

    @Test func gapsDontCountAsRecordedTime() {
        let gaps = [DateInterval(start: SoundNightFixture.at(3300), end: SoundNightFixture.at(3600)),
                    DateInterval(start: SoundNightFixture.at(3420), end: SoundNightFixture.at(3900))]
        let withGaps = SoundNightFixture.report(gaps: gaps)
        #expect(abs(withGaps.recordedMinutes - 55) < 1e-9)
        #expect(abs(withGaps.snorePercent - 9.0) < 1e-9)
    }

    @Test func roomLevelsAndLoudestMoments() throws {
        let floor = try #require(report.noiseFloorDBFS)
        #expect(floor > -66.1 && floor < -64.5)
        #expect(report.loudest.count == 5)
        #expect(report.loudest.map(\.time) == [SoundNightFixture.at(3000), SoundNightFixture.at(2400),
                                               SoundNightFixture.at(1200), SoundNightFixture.at(600),
                                               SoundNightFixture.at(1800)])
        #expect(report.loudest.map(\.kind) == [.loudNoise, .loudNoise, .coughing, .snoring, nil])
        #expect(report.loudest.first?.label == "")
        #expect(report.loudest[1].label == "dog_bark")
        #expect(abs(report.loudest[0].dbfs + 30) < 1e-9)
        // Every pair of loudest moments is at least a minute apart.
        for (i, a) in report.loudest.enumerated() {
            for b in report.loudest.dropFirst(i + 1) {
                #expect(abs(a.time.timeIntervalSince(b.time)) >= 60)
            }
        }
    }

    @Test func fiveMinuteTimeline() throws {
        let bins = report.bins
        #expect(bins.count == 12)
        #expect(bins.first?.start == SoundNightFixture.start)
        #expect(bins.allSatisfy { abs($0.seconds - 300) < 1e-9 })
        let snoring = try #require(bins.first { $0.start == SoundNightFixture.at(600) })
        #expect(abs(snoring.snoreSeconds - 297.5) < 1e-9)
        #expect(abs(snoring.snoreShare - 297.5 / 300) < 1e-9)
        #expect(bins.first { $0.start == SoundNightFixture.at(1200) }?.coughs == 1)
        #expect(bins.first { $0.start == SoundNightFixture.at(1500) }?.talks == 1)
        #expect(bins.first { $0.start == SoundNightFixture.at(2400) }?.loudNoises == 1)
        #expect(bins.first { $0.start == SoundNightFixture.at(3000) }?.loudNoises == 1)
        #expect(bins.reduce(0) { $0 + $1.coughs + $1.talks + $1.loudNoises + $1.others } == 4)
        let quiet = try #require(bins.first { $0.start == SoundNightFixture.at(3300) })
        #expect(abs(quiet.snoreSeconds) < 1e-9)
        #expect((quiet.peakDBFS ?? 0) < -63.9)
        // The energy average of the snoring bin is far above the plain arithmetic mean of its frames.
        #expect((snoring.leqDBFS ?? -100) > -55)
    }

    @Test func clipsBestPerKind() {
        #expect(report.clipEventIDs.count == 5)
        let ids = report.events.map(\.id)
        // Round robin: snoring, talking, coughing, the loudest noise (door) – then the longest noise (dog).
        #expect(report.clipEventIDs == [ids[0], ids[2], ids[1], ids[4], ids[3]])
        let limited = NightSoundAnalyzer.clipEventIDs(report.events, perKind: 1, maxTotal: 3)
        #expect(limited == [ids[0], ids[2], ids[1]])
        #expect(NightSoundAnalyzer.clipEventIDs([], perKind: 3, maxTotal: 20).isEmpty)
    }

    @Test func manySnoringEpisodesKeepOnlyTheBest() {
        let base = SoundNightFixture.start
        let events = (0..<6).map { (i: Int) -> NightSoundEvent in
            let offset = Double(i) * 600
            let length = 30 + Double(i)
            let above = Double(10 + (i * 7) % 11)
            return NightSoundEvent(kind: .snoring, label: "snoring", start: base.addingTimeInterval(offset),
                                   end: base.addingTimeInterval(offset + length), detections: 8,
                                   peakConfidence: 0.7, meanConfidence: 0.6, aboveFloor: above)
        }
        let ids = NightSoundAnalyzer.clipEventIDs(events, perKind: 3, maxTotal: 20)
        #expect(ids.count == 3)
        // The loudest (i = 3: 20 dB above the room) and the longest (i = 5: 35 s) come first.
        #expect(ids[0] == events[3].id)
        #expect(ids[1] == events[5].id)
    }

    @Test func loudTelevisionIsNoiseNotTalking() {
        // 4 minutes of loud speech (a TV): too long for sleep talking, so its loudness is a noise.
        let start = SoundNightFixture.start
        let loudness = (0..<1200).map { i -> LoudnessSample in
            let s = Double(i) * 0.5
            return LoudnessSample(time: start.addingTimeInterval(s), dbfs: s >= 60 && s < 300 ? -42 : -65 + sin(Double(i)))
        }
        let speech = SoundNightFixture.windows("speech", from: 60, to: 300, confidence: 0.9)
        let night = NightSoundAnalyzer.analyze(observations: speech, loudness: loudness, from: start,
                                               to: start.addingTimeInterval(600))
        #expect(night.count(.talking) == 0)
        #expect(night.events(.loudNoise).map(\.start) == [start.addingTimeInterval(60)])
        #expect(abs((night.events(.loudNoise).first?.duration ?? 0) - 240) < 1e-6)
    }

    @Test func twoHoursOfHeavySnoring() {
        // 10 Hz loudness, a snore every 4 s for 2 hours: one long episode, nothing else.
        let start = SoundNightFixture.start
        let loudness = (0..<72_000).map { i -> LoudnessSample in
            let s = Double(i) / 10
            let snoring = s.truncatingRemainder(dividingBy: 4) < 1.5
            return LoudnessSample(time: start.addingTimeInterval(s), dbfs: snoring ? -40 : -64 + 0.5 * sin(Double(i)))
        }
        var observations: [SoundObservation] = []
        for k in 0..<1800 {
            observations += SoundNightFixture.windows("snoring", from: Double(k) * 4, to: Double(k) * 4 + 1.5, confidence: 0.7)
        }
        let night = NightSoundAnalyzer.analyze(observations: observations, loudness: loudness, from: start,
                                               to: start.addingTimeInterval(7200))
        #expect(night.events.map(\.kind) == [.snoring])
        #expect(night.events.first?.detections == 1800)
        #expect(night.events.first?.intensity == .epic)
        #expect(night.snorePercent > 99)
        #expect(night.snoreScore > 95)
        #expect(night.snoreLevel == .heavy)
        #expect(night.bins.count == 24)
        #expect(night.loudest.count == 1)
    }

    @Test func labelsMapToKinds() {
        #expect(NightSoundKind.kind(forLabel: "snoring") == .snoring)
        #expect(NightSoundKind.kind(forLabel: "cough") == .coughing)
        #expect(NightSoundKind.kind(forLabel: "speech") == .talking)
        #expect(NightSoundKind.kind(forLabel: "laughter") == .talking)
        #expect(NightSoundKind.kind(forLabel: "gasp") == .other)
        #expect(NightSoundKind.kind(forLabel: "sneeze") == .other)
        #expect(NightSoundKind.kind(forLabel: "breathing") == nil)
        #expect(NightSoundKind.kind(forLabel: "silence") == nil)
        #expect(NightSoundKind.kind(forLabel: "dog_bark", ignored: ["dog_bark"]) == nil)
    }

    @Test func emptyNightIsQuiet() {
        let empty = NightSoundAnalyzer.analyze(observations: [], loudness: [], from: SoundNightFixture.start,
                                               to: SoundNightFixture.end)
        #expect(empty.events.isEmpty)
        #expect(empty.snoreScore == 0)
        #expect(empty.noiseFloorDBFS == nil)
        #expect(empty.loudest.isEmpty)
        #expect(empty.bins.count == 12)
        #expect(empty.bins.allSatisfy { $0.leqDBFS == nil })
        #expect(empty.summaryText == "A quiet night")
    }

    @Test func reportIsCodableAndLenient() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let copy = try decoder.decode(NightSoundReport.self, from: encoder.encode(report))
        #expect(copy == report)

        let json = Data(#"""
        {"start": 1795327800, "end": 1795331400, "snoreScore": 12,
         "events": [{"kind": "wheeze", "start": 1795328000, "end": 1795328004, "intensity": "thunderous"}]}
        """#.utf8)
        let old = try decoder.decode(NightSoundReport.self, from: json)
        #expect(abs(old.recordedMinutes - 60) < 1e-9)
        #expect(old.snoreScore == 12)
        #expect(old.events.first?.kind == .other)
        #expect(old.events.first?.intensity == .light)
        #expect(abs((old.events.first?.duration ?? 0) - 4) < 1e-9)
        #expect(old.events.first?.id == NightSoundEvent.makeID(kind: .other, start: Date(timeIntervalSince1970: 1795328000)))
        #expect(old.bins.isEmpty)

        var settings = NightSoundSettings()
        settings.clipsPerKind = 1
        let settingsCopy = try decoder.decode(NightSoundSettings.self, from: encoder.encode(settings))
        #expect(settingsCopy == settings)
        let partial = try decoder.decode(NightSoundSettings.self, from: Data(#"{"maxClips": 5}"#.utf8))
        #expect(partial.maxClips == 5)
        #expect(partial.snoring == NightSoundSettings.standard.snoring)
    }
}

@Suite("Clip retention")
struct SoundClipRetentionTests {
    let now = ExchangeDate.parse("2026-11-22T06:50:00+01:00")!

    func clip(_ id: String, daysAgo: Double, starred: Bool = false) -> NightSoundClip {
        NightSoundClip(id: id, recordedAt: now.addingTimeInterval(-daysAgo * 86_400), isStarred: starred)
    }

    @Test func olderThanTheKeepDaysGo() {
        let clips = [clip("new", daysAgo: 1), clip("edge", daysAgo: 14), clip("old", daysAgo: 20),
                     clip("starred", daysAgo: 40, starred: true)]
        #expect(ClipRetention.expired(clips, now: now, keepDays: 14).map(\.id) == ["edge", "old"])
        #expect(ClipRetention.expired(clips, now: now, settings: SerenaSettings()).map(\.id) == ["edge", "old"])
        #expect(ClipRetention.expired(clips, now: now, keepDays: 0).isEmpty)
        // "Keep short clips" off: everything but the starred ones goes.
        var settings = SerenaSettings()
        settings.keepClips = false
        #expect(ClipRetention.expired(clips, now: now, settings: settings).map(\.id) == ["new", "edge", "old"])
    }
}
