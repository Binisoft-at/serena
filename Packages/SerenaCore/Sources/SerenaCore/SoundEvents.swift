import Foundation

// The optional night recording on the iPhone: SoundAnalysis results and loudness in, a night's sound report
// out – snoring, coughing, sleep talking, loud noises, a 0–100 snore score, a timeline and the clips to keep.
// Raw results stay in memory during the night; only the report (a few KB) is kept and synced, clips stay on
// the iPhone. The analysis itself is in `NightSoundAnalyzer` (SoundEventsAnalysis.swift).

/// One classification of SoundAnalysis' built-in classifier (`SNClassifierIdentifier.version1`): a window of
/// audio, a label as the classifier names it ("snoring", "cough", "speech", "breathing", "gasp", "sneeze",
/// "laughter", …) and its confidence. Confidences are independent per label and don't sum to 1 – pass every
/// label above a low cut (say 0.3), not only the top one.
public struct SoundObservation: Codable, Equatable, Sendable {
    /// Window start.
    public var time: Date
    /// Window length in seconds (Serena uses 1-s windows with 50 % overlap).
    public var duration: Double
    public var label: String
    /// 0…1.
    public var confidence: Double

    public init(time: Date, label: String, confidence: Double, duration: Double = 1) {
        self.time = time
        self.label = label
        self.confidence = confidence
        self.duration = duration
    }

    public var end: Date { time.addingTimeInterval(duration) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        time = c.wakeSoundField(.time, Date(timeIntervalSince1970: 0))
        duration = c.wakeSoundField(.duration, 1)
        label = c.wakeSoundField(.label, "")
        confidence = c.wakeSoundField(.confidence, 0)
    }
}

/// Level of a short audio frame (RMS in dBFS: 0 = full scale, a quiet bedroom about −60…−70; 100-ms frames).
/// Relative values – above the room's quiet level – are what matter: a phone microphone is no sound level meter.
public struct LoudnessSample: Codable, Equatable, Sendable {
    public var time: Date
    public var dbfs: Double

    public init(time: Date, dbfs: Double) {
        self.time = time
        self.dbfs = dbfs
    }
}

/// What Serena reports a sound as.
public enum NightSoundKind: String, Codable, CaseIterable, Sendable {
    case snoring
    case coughing
    /// Sleep talking and other vocal sounds (laughing, crying, shouting in sleep).
    case talking
    /// Clearly louder than the room's quiet level and not a body sound (a door, a dog, traffic).
    case loudNoise
    case other

    public var title: String {
        switch self {
        case .snoring: "Schnarchen"
        case .coughing: "Husten"
        case .talking: "Sprechen"
        case .loudNoise: "Lautes Geräusch"
        case .other: "Andere Geräusche"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .snoring: "zzz"
        case .coughing: "lungs.fill"
        case .talking: "bubble.left.fill"
        case .loudNoise: "speaker.wave.3.fill"
        case .other: "waveform"
        }
    }

    /// Body sounds of the sleeper (a loud noise during one of them is the sound itself, not a disturbance).
    public var isBodySound: Bool { self == .snoring || self == .coughing || self == .talking }

    /// Classifier labels of each kind (identifiers of `.version1`). Labels not listed are "other".
    public static let snoringLabels: Set<String> = ["snoring"]
    public static let coughingLabels: Set<String> = ["cough"]
    public static let talkingLabels: Set<String> = [
        "speech", "whispering", "shout", "yell", "screaming", "humming", "laughter", "giggling", "snicker",
        "chuckle_chortle", "belly_laugh", "crying_sobbing",
    ]

    /// The kind of a classifier label; nil for labels in `ignored` (silence, plain breathing).
    public static func kind(forLabel label: String,
                            ignored: Set<String> = NightSoundSettings.standard.ignoredLabels) -> NightSoundKind? {
        if ignored.contains(label) { return nil }
        if snoringLabels.contains(label) { return .snoring }
        if coughingLabels.contains(label) { return .coughing }
        if talkingLabels.contains(label) { return .talking }
        return .other
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NightSoundKind(rawValue: raw) ?? .other
    }
}

/// How loud a snoring episode was against the room's quiet level (Serena's own classes, like the
/// quiet/light/loud/epic split snore apps show).
public enum SnoreIntensity: String, Codable, CaseIterable, Sendable {
    /// Less than 10 dB above the room.
    case light
    /// 10–20 dB above.
    case loud
    /// More than 20 dB above.
    case epic

    /// Weight in the snore score.
    public var weight: Double {
        switch self {
        case .light: 1
        case .loud: 2
        case .epic: 3
        }
    }

    public var title: String {
        switch self {
        case .light: "Leicht"
        case .loud: "Laut"
        case .epic: "Sehr laut"
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SnoreIntensity(rawValue: raw) ?? .light
    }
}

/// One detected sound (a snoring episode, a coughing fit, a bit of sleep talking, a noise).
public struct NightSoundEvent: Codable, Equatable, Sendable, Identifiable {
    /// Stable: kind and start in milliseconds ("snoring-1795318080000") – also the clip's file name.
    public var id: String
    public var kind: NightSoundKind
    /// The classifier label that dominated ("speech", "dog_bark"); empty for an unclassified noise.
    public var label: String
    public var start: Date
    public var end: Date
    /// Detections merged into the event (snores of an episode – a run heard without a break counts one per
    /// `NightSoundRule.secondsPerDetection` –, coughs of a fit).
    public var detections: Int
    public var peakConfidence: Double
    public var meanConfidence: Double
    /// Loudest frame and energy average while the sound was on (dBFS), when loudness was measured.
    public var peakDBFS: Double?
    public var leqDBFS: Double?
    /// Energy average above the room's quiet level (dB).
    public var aboveFloor: Double?
    /// Snoring only.
    public var intensity: SnoreIntensity?

    public init(id: String? = nil, kind: NightSoundKind, label: String, start: Date, end: Date, detections: Int = 1,
                peakConfidence: Double = 0, meanConfidence: Double = 0, peakDBFS: Double? = nil, leqDBFS: Double? = nil,
                aboveFloor: Double? = nil, intensity: SnoreIntensity? = nil) {
        self.id = id ?? NightSoundEvent.makeID(kind: kind, start: start)
        self.kind = kind
        self.label = label
        self.start = start
        self.end = end
        self.detections = detections
        self.peakConfidence = peakConfidence
        self.meanConfidence = meanConfidence
        self.peakDBFS = peakDBFS
        self.leqDBFS = leqDBFS
        self.aboveFloor = aboveFloor
        self.intensity = intensity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.wakeSoundField(.kind, .other)
        label = c.wakeSoundField(.label, "")
        start = c.wakeSoundField(.start, Date(timeIntervalSince1970: 0))
        end = c.wakeSoundField(.end, start)
        id = c.wakeSoundField(.id, NightSoundEvent.makeID(kind: kind, start: start))
        detections = c.wakeSoundField(.detections, 1)
        peakConfidence = c.wakeSoundField(.peakConfidence, 0)
        meanConfidence = c.wakeSoundField(.meanConfidence, 0)
        peakDBFS = c.wakeSoundOptional(.peakDBFS)
        leqDBFS = c.wakeSoundOptional(.leqDBFS)
        aboveFloor = c.wakeSoundOptional(.aboveFloor)
        intensity = c.wakeSoundOptional(.intensity)
    }

    public var duration: Double { max(0, end.timeIntervalSince(start)) }

    /// "snoring-1795318080000" (a start that isn't a finite date reads as 0). Two events of a night can share
    /// it (two labels heard in the same window); `NightSoundAnalyzer` then appends "-2", "-3", ….
    public static func makeID(kind: NightSoundKind, start: Date) -> String {
        let milliseconds = (start.timeIntervalSince1970 * 1000).rounded()
        let value = milliseconds.isFinite ? Int64(max(-9e15, min(9e15, milliseconds))) : 0
        return "\(kind.rawValue)-\(value)"
    }
}

/// When classifier windows of one kind become an event.
public struct NightSoundRule: Codable, Equatable, Sendable {
    public var minConfidence: Double
    /// Windows closer than this (s) are one detection (one snore, one cough).
    public var joinGap: Double
    /// Detections closer than this (s) are one event (an episode, a fit).
    public var mergeGap: Double
    public var minDuration: Double
    /// Longer stretches are dropped (talking: a TV or podcast – the classifier has no "television" label) …
    public var maxDuration: Double?
    /// … where detections up to this far apart (s) are one stretch – the pauses between a TV's lines are longer
    /// than `mergeGap` and would cut it into "sleep talking"; nil: `mergeGap`.
    public var maxDurationGap: Double?
    public var minDetections: Int
    /// A detection longer than this (s) counts as one per this many seconds for `minDetections` and
    /// `NightSoundEvent.detections` (snoring: the classifier often hears a whole run of snores as one sound,
    /// one snore per breath is about every 4 s); nil: every detection counts once.
    public var secondsPerDetection: Double?

    public init(minConfidence: Double, joinGap: Double = 1.5, mergeGap: Double, minDuration: Double = 0,
                maxDuration: Double? = nil, maxDurationGap: Double? = nil, minDetections: Int = 1,
                secondsPerDetection: Double? = nil) {
        self.minConfidence = minConfidence
        self.joinGap = joinGap
        self.mergeGap = mergeGap
        self.minDuration = minDuration
        self.maxDuration = maxDuration
        self.maxDurationGap = maxDurationGap
        self.minDetections = minDetections
        self.secondsPerDetection = secondsPerDetection
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minConfidence = c.wakeSoundField(.minConfidence, 0.5)
        joinGap = c.wakeSoundField(.joinGap, 1.5)
        mergeGap = c.wakeSoundField(.mergeGap, 3)
        minDuration = c.wakeSoundField(.minDuration, 0)
        maxDuration = c.wakeSoundOptional(.maxDuration)
        maxDurationGap = c.wakeSoundOptional(.maxDurationGap)
        minDetections = c.wakeSoundField(.minDetections, 1)
        secondsPerDetection = c.wakeSoundOptional(.secondsPerDetection)
    }
}

/// The analysis' constants – starting points to tune on recorded nights.
public struct NightSoundSettings: Codable, Equatable, Sendable {
    /// Snoring: an episode is ≥ 3 snores no more than 10 s apart (the episode definition of a 2022 Sci Rep
    /// study on smartphone snore recordings, PMC9042919); single snores don't count as snoring time. Snoring
    /// heard without a break counts one snore per 4 s (a breath).
    public var snoring = NightSoundRule(minConfidence: 0.5, mergeGap: 10, minDetections: 3, secondsPerDetection: 4)
    public var coughing = NightSoundRule(minConfidence: 0.5, mergeGap: 5)
    /// Talking: speech that goes on for more than 3 minutes with pauses under 30 s is media or an awake
    /// conversation, not sleep talking.
    public var talking = NightSoundRule(minConfidence: 0.6, mergeGap: 3, minDuration: 0.5, maxDuration: 180,
                                        maxDurationGap: 30)
    /// Other labels merge per label ("dog_bark" and "rain" stay apart).
    public var other = NightSoundRule(minConfidence: 0.6, mergeGap: 3, minDuration: 1)
    /// Labels that never become events.
    public var ignoredLabels: Set<String> = ["silence", "breathing"]
    /// A loud noise: at least this far above the quiet level (dB) …
    public var loudAboveFloor: Double = 15
    /// … for at least this long (s); loud frames closer than `loudMergeGap` (s) are one noise.
    public var loudMinDuration: Double = 0.2
    public var loudMergeGap: Double = 2
    /// The quiet level ("noise floor", L90): the 10th percentile of the levels of each 5-minute block.
    public var floorBlockSeconds: Double = 300
    public var floorPercentile: Double = 0.1
    /// Snore intensity classes (dB above the quiet level): light < 10 ≤ loud < 20 ≤ epic.
    public var loudFrom: Double = 10
    public var epicFrom: Double = 20
    /// Chart bins (s).
    public var binSeconds: Double = 300
    public var loudestCount = 5
    /// Loudest moments at least this far apart (s) …
    public var loudestSpacing: Double = 60
    /// … and at least this far above the quiet level (dB) – the room's own hum is no moment.
    public var loudestMinAboveFloor: Double = 6
    /// Clips kept per kind and per night.
    public var clipsPerKind = 3
    public var maxClips = 20

    public init() {}

    public static let standard = NightSoundSettings()

    public func rule(for kind: NightSoundKind) -> NightSoundRule {
        switch kind {
        case .snoring: snoring
        case .coughing: coughing
        case .talking: talking
        case .loudNoise, .other: other
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NightSoundSettings()
        snoring = c.wakeSoundField(.snoring, d.snoring)
        coughing = c.wakeSoundField(.coughing, d.coughing)
        talking = c.wakeSoundField(.talking, d.talking)
        other = c.wakeSoundField(.other, d.other)
        ignoredLabels = c.wakeSoundField(.ignoredLabels, d.ignoredLabels)
        loudAboveFloor = c.wakeSoundField(.loudAboveFloor, d.loudAboveFloor)
        loudMinDuration = c.wakeSoundField(.loudMinDuration, d.loudMinDuration)
        loudMergeGap = c.wakeSoundField(.loudMergeGap, d.loudMergeGap)
        floorBlockSeconds = c.wakeSoundField(.floorBlockSeconds, d.floorBlockSeconds)
        floorPercentile = c.wakeSoundField(.floorPercentile, d.floorPercentile)
        loudFrom = c.wakeSoundField(.loudFrom, d.loudFrom)
        epicFrom = c.wakeSoundField(.epicFrom, d.epicFrom)
        binSeconds = c.wakeSoundField(.binSeconds, d.binSeconds)
        loudestCount = c.wakeSoundField(.loudestCount, d.loudestCount)
        loudestSpacing = c.wakeSoundField(.loudestSpacing, d.loudestSpacing)
        loudestMinAboveFloor = c.wakeSoundField(.loudestMinAboveFloor, d.loudestMinAboveFloor)
        clipsPerKind = c.wakeSoundField(.clipsPerKind, d.clipsPerKind)
        maxClips = c.wakeSoundField(.maxClips, d.maxClips)
    }
}

/// One of the loudest moments of the night (one per event, at least a minute apart).
public struct LoudMoment: Codable, Equatable, Sendable, Identifiable {
    public var time: Date
    public var dbfs: Double
    public var aboveFloor: Double?
    /// The event it belongs to, if any.
    public var kind: NightSoundKind?
    public var label: String?

    public init(time: Date, dbfs: Double, aboveFloor: Double?, kind: NightSoundKind?, label: String?) {
        self.time = time
        self.dbfs = dbfs
        self.aboveFloor = aboveFloor
        self.kind = kind
        self.label = label
    }

    /// The time (the loudest moments of a night are at least `loudestSpacing` apart).
    public var id: Date { time }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        time = c.wakeSoundField(.time, Date(timeIntervalSince1970: 0))
        dbfs = c.wakeSoundField(.dbfs, -160)
        aboveFloor = c.wakeSoundOptional(.aboveFloor)
        kind = c.wakeSoundOptional(.kind)
        label = c.wakeSoundOptional(.label)
    }
}

/// A slice of the night (5 minutes on the clock grid) for the chart.
public struct NightSoundBin: Codable, Equatable, Sendable, Identifiable {
    public var start: Date
    public var seconds: Double
    public var snoreSeconds: Double
    /// Events starting in the bin.
    public var coughs: Int
    public var talks: Int
    public var loudNoises: Int
    public var others: Int
    /// Energy average and loudest frame (dBFS); nil without loudness in the bin.
    public var leqDBFS: Double?
    public var peakDBFS: Double?

    public init(start: Date, seconds: Double, snoreSeconds: Double = 0, coughs: Int = 0, talks: Int = 0,
                loudNoises: Int = 0, others: Int = 0, leqDBFS: Double? = nil, peakDBFS: Double? = nil) {
        self.start = start
        self.seconds = seconds
        self.snoreSeconds = snoreSeconds
        self.coughs = coughs
        self.talks = talks
        self.loudNoises = loudNoises
        self.others = others
        self.leqDBFS = leqDBFS
        self.peakDBFS = peakDBFS
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.wakeSoundField(.start, Date(timeIntervalSince1970: 0))
        seconds = c.wakeSoundField(.seconds, 300)
        snoreSeconds = c.wakeSoundField(.snoreSeconds, 0)
        coughs = c.wakeSoundField(.coughs, 0)
        talks = c.wakeSoundField(.talks, 0)
        loudNoises = c.wakeSoundField(.loudNoises, 0)
        others = c.wakeSoundField(.others, 0)
        leqDBFS = c.wakeSoundOptional(.leqDBFS)
        peakDBFS = c.wakeSoundOptional(.peakDBFS)
    }

    public var end: Date { start.addingTimeInterval(seconds) }
    public var id: Date { start }
    /// Share of the bin spent snoring, 0…1 (the bar height of the chart).
    public var snoreShare: Double { seconds > 0 ? min(1, snoreSeconds / seconds) : 0 }
}

/// How much someone snored, in words (from the snore score).
public enum SnoreLevel: String, Codable, Sendable {
    case none, quiet, mild, moderate, heavy

    public init(score: Int) {
        switch score {
        case ..<1: self = .none
        case 1...10: self = .quiet
        case 11...25: self = .mild
        case 26...50: self = .moderate
        default: self = .heavy
        }
    }

    public var title: String {
        switch self {
        case .none: "Kein Schnarchen"
        case .quiet: "Kaum Schnarchen"
        case .mild: "Etwas Schnarchen"
        case .moderate: "Mäßiges Schnarchen"
        case .heavy: "Starkes Schnarchen"
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SnoreLevel(rawValue: raw) ?? .none
    }
}

/// The night's sounds.
public struct NightSoundReport: Codable, Equatable, Sendable {
    /// The recorded span.
    public var start: Date
    public var end: Date
    /// Minutes actually recorded (the span minus interruptions) – the base of `snorePercent`.
    public var recordedMinutes: Double
    /// Every event, in time order.
    public var events: [NightSoundEvent]
    public var snoreMinutes: Double
    /// Share of the recorded time spent snoring, 0…100.
    public var snorePercent: Double
    public var lightSnoreMinutes: Double
    public var loudSnoreMinutes: Double
    public var epicSnoreMinutes: Double
    /// 0…100, see `NightSoundAnalyzer.snoreScore`.
    public var snoreScore: Int
    /// The room's quiet level and the energy average of the night (dBFS).
    public var noiseFloorDBFS: Double?
    public var leqDBFS: Double?
    public var loudest: [LoudMoment]
    public var bins: [NightSoundBin]
    /// Events whose clips to keep (the rest are deleted in the morning), best first.
    public var clipEventIDs: [String]

    public init(start: Date, end: Date, recordedMinutes: Double, events: [NightSoundEvent], snoreMinutes: Double,
                snorePercent: Double, lightSnoreMinutes: Double, loudSnoreMinutes: Double, epicSnoreMinutes: Double,
                snoreScore: Int, noiseFloorDBFS: Double?, leqDBFS: Double?, loudest: [LoudMoment],
                bins: [NightSoundBin], clipEventIDs: [String]) {
        self.start = start
        self.end = end
        self.recordedMinutes = recordedMinutes
        self.events = events
        self.snoreMinutes = snoreMinutes
        self.snorePercent = snorePercent
        self.lightSnoreMinutes = lightSnoreMinutes
        self.loudSnoreMinutes = loudSnoreMinutes
        self.epicSnoreMinutes = epicSnoreMinutes
        self.snoreScore = snoreScore
        self.noiseFloorDBFS = noiseFloorDBFS
        self.leqDBFS = leqDBFS
        self.loudest = loudest
        self.bins = bins
        self.clipEventIDs = clipEventIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.wakeSoundField(.start, Date(timeIntervalSince1970: 0))
        end = c.wakeSoundField(.end, start)
        recordedMinutes = c.wakeSoundField(.recordedMinutes, max(0, end.timeIntervalSince(start) / 60))
        events = c.wakeSoundField(.events, [])
        snoreMinutes = c.wakeSoundField(.snoreMinutes, 0)
        snorePercent = c.wakeSoundField(.snorePercent, 0)
        lightSnoreMinutes = c.wakeSoundField(.lightSnoreMinutes, 0)
        loudSnoreMinutes = c.wakeSoundField(.loudSnoreMinutes, 0)
        epicSnoreMinutes = c.wakeSoundField(.epicSnoreMinutes, 0)
        snoreScore = c.wakeSoundField(.snoreScore, 0)
        noiseFloorDBFS = c.wakeSoundOptional(.noiseFloorDBFS)
        leqDBFS = c.wakeSoundOptional(.leqDBFS)
        loudest = c.wakeSoundField(.loudest, [])
        bins = c.wakeSoundField(.bins, [])
        clipEventIDs = c.wakeSoundField(.clipEventIDs, [])
    }

    public var snoreLevel: SnoreLevel { SnoreLevel(score: snoreScore) }
    public func events(_ kind: NightSoundKind) -> [NightSoundEvent] { events.filter { $0.kind == kind } }
    public func count(_ kind: NightSoundKind) -> Int { events.lazy.filter { $0.kind == kind }.count }

    /// The intensity with the most snoring minutes; nil without snoring.
    public var mainSnoreIntensity: SnoreIntensity? {
        let minutes: [(SnoreIntensity, Double)] = [(.light, lightSnoreMinutes), (.loud, loudSnoreMinutes),
                                                   (.epic, epicSnoreMinutes)]
        guard let top = minutes.max(by: { $0.1 < $1.1 }), top.1 > 0 else { return nil }
        return top.0
    }

    /// "Schnarchen 47 min (10 %), meist laut · 4× Sprechen · 2× Husten · 1 lautes Geräusch", or "Eine ruhige
    /// Nacht".
    public var summaryText: String {
        var parts: [String] = []
        if snoreMinutes >= 1 {
            var snore = "Schnarchen \(SerenaFormat.duration(snoreMinutes)) (\(Int(snorePercent.rounded())) %)"
            if let main = mainSnoreIntensity { snore += ", meist " + main.title.lowercased() }
            parts.append(snore)
        }
        let talks = count(.talking), coughs = count(.coughing), noises = count(.loudNoise)
        if talks > 0 { parts.append("\(talks)× Sprechen") }
        if coughs > 0 { parts.append("\(coughs)× Husten") }
        if noises > 0 { parts.append(noises == 1 ? "1 lautes Geräusch" : "\(noises) laute Geräusche") }
        return parts.isEmpty ? "Eine ruhige Nacht" : parts.joined(separator: " · ")
    }
}
