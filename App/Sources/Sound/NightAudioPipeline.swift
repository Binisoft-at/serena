import AVFoundation
import CoreMedia
import SoundAnalysis
import BinisoftKit
import SerenaCore

/// A clip recorded around a sound heard in the night; the morning analysis decides which ones to keep.
struct NightClipCandidate: Sendable {
    var url: URL
    var start: Date
    var end: Date
    var kind: NightSoundKind
}

/// What a night's recording produced: classifier results, loudness frames and the candidate clips.
struct NightAudioCapture: Sendable {
    var observations: [SoundObservation]
    var loudness: [LoudnessSample]
    var candidates: [NightClipCandidate]
}

/// The audio side of the night recording, off the main actor. The input tap hands over each buffer (a copy of
/// the first channel); everything else happens on one serial queue: SoundAnalysis' built-in classifier, loudness
/// per 100-ms frame (RMS in dBFS, as `NightSoundAnalyzer` expects), a few seconds of audio in a ring buffer and –
/// only when clips are kept – short AAC clips around sounds heard live. Nothing leaves the iPhone.
final class NightAudioPipeline: @unchecked Sendable {
    static let frameSeconds = 0.1
    static let preRollSeconds = 4.0
    static let postRollSeconds = 8.0
    /// Classifier results below this are dropped (Core: pass every label above a low cut).
    static let minimumConfidence = 0.3
    /// At most one candidate clip per kind in this many seconds, and a cap per night.
    static let clipSpacing = 120.0
    static let maxCandidatesPerKind = 40
    static let maxCandidates = 120

    private let queue = DispatchQueue(label: "at.binisoft.serena.night-audio", qos: .utility)
    private let clipFolder: URL?
    private let rules = NightSoundSettings.standard

    // Everything below is only touched on `queue`.
    private var observations: [SoundObservation] = []
    private var loudness: [LoudnessSample] = []
    private var candidates: [NightClipCandidate] = []
    private var segmentStart = Date()
    private var segmentFrames: Int64 = 0
    private var sampleRate = 48_000.0
    private var monoFormat: AVAudioFormat?
    private var analyzer: SNAudioStreamAnalyzer?
    private var request: SNClassifySoundRequest?
    private var observer: NightSoundObserver?
    private var squareSum = 0.0
    private var squareCount = 0
    private var frameStart: Int64 = 0
    private var frameLength = 4_800
    private var quietLevel: Double?
    private var ring: [Float] = []
    private var ringWrite = 0
    private var ringFilled = false
    private var clip: ActiveClip?
    private var lastTrigger: [NightSoundKind: Date] = [:]
    private var triggerCounts: [NightSoundKind: Int] = [:]

    private struct ActiveClip {
        var file: AVAudioFile
        var candidate: NightClipCandidate
        var framesLeft: Int
    }

    /// `clipFolder` nil: no clips at all (Settings → keep clips off).
    init(clipFolder: URL?) {
        self.clipFolder = clipFolder
    }

    // MARK: Input (any thread)

    /// Starts a new stretch of audio (the first one, or after an interruption or a route change).
    func beginSegment(sampleRate: Double, at start: Date) {
        queue.async { self.openSegment(sampleRate: sampleRate, start: start) }
    }

    /// From the input tap.
    func receive(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let samples = Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        queue.async { self.process(samples) }
    }

    /// From the classifier.
    func receive(labels: [(label: String, confidence: Double)], at time: Date, duration: Double) {
        queue.async { self.classified(labels, at: time, duration: duration) }
    }

    /// Ends the recording and hands over everything gathered.
    func finish() async -> NightAudioCapture {
        await withCheckedContinuation { (continuation: CheckedContinuation<NightAudioCapture, Never>) in
            queue.async {
                self.closeSegment()
                // Results the classifier produced while closing arrive in blocks queued meanwhile.
                self.queue.async {
                    continuation.resume(returning: NightAudioCapture(observations: self.observations,
                                                                     loudness: self.loudness,
                                                                     candidates: self.candidates))
                }
            }
        }
    }

    // MARK: Segments (queue)

    private func openSegment(sampleRate rate: Double, start: Date) {
        closeSegment()
        sampleRate = max(8_000, rate)
        segmentStart = start
        segmentFrames = 0
        frameStart = 0
        squareSum = 0
        squareCount = 0
        frameLength = max(1, Int(sampleRate * Self.frameSeconds))
        ring = [Float](repeating: 0, count: max(1, Int(sampleRate * Self.preRollSeconds)))
        ringWrite = 0
        ringFilled = false
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1,
                                         interleaved: false) else {
            monoFormat = nil
            return
        }
        monoFormat = format
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.overlapFactor = 0.5
            let analyzer = SNAudioStreamAnalyzer(format: format)
            let observer = NightSoundObserver(pipeline: self, segmentStart: start)
            try analyzer.add(request, withObserver: observer)
            self.request = request
            self.analyzer = analyzer
            self.observer = observer
        } catch {
            AppLog.warning("Sound classifier not started: \(error.localizedDescription)", category: "sound")
            analyzer = nil
            request = nil
            observer = nil
        }
    }

    private func closeSegment() {
        analyzer?.completeAnalysis()
        analyzer = nil
        request = nil
        observer = nil
        if squareCount >= frameLength / 2 { closeFrame() }
        squareSum = 0
        squareCount = 0
        finishClip()
    }

    // MARK: Audio (queue)

    private var currentTime: Date {
        segmentStart.addingTimeInterval(Double(segmentFrames) / sampleRate)
    }

    private func process(_ samples: [Float]) {
        guard let monoFormat, !samples.isEmpty else { return }
        let count = samples.count
        guard let buffer = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(count)),
              let data = buffer.floatChannelData?[0] else { return }
        for index in 0..<count { data[index] = samples[index] }
        buffer.frameLength = AVAudioFrameCount(count)
        analyzer?.analyze(buffer, atAudioFramePosition: segmentFrames)

        for (index, sample) in samples.enumerated() {
            if squareCount == 0 { frameStart = segmentFrames + Int64(index) }
            squareSum += Double(sample) * Double(sample)
            squareCount += 1
            if squareCount >= frameLength { closeFrame() }
        }

        if var active = clip {
            do {
                try active.file.write(from: buffer)
            } catch {
                AppLog.warning("Clip not written: \(error.localizedDescription)", category: "sound")
                active.framesLeft = 0
            }
            active.framesLeft -= count
            clip = active
        }
        for sample in samples {
            ring[ringWrite] = sample
            ringWrite += 1
            if ringWrite >= ring.count {
                ringWrite = 0
                ringFilled = true
            }
        }
        segmentFrames += Int64(count)
        if let active = clip, active.framesLeft <= 0 { finishClip() }
    }

    /// One loudness frame: RMS in dBFS (digital silence as −160, as Core expects).
    private func closeFrame() {
        guard squareCount > 0 else { return }
        let mean = squareSum / Double(squareCount)
        let level = mean > 1e-16 ? 10 * log10(mean) : NightSoundAnalyzer.silenceDBFS
        let time = segmentStart.addingTimeInterval(Double(frameStart) / sampleRate)
        loudness.append(LoudnessSample(time: time, dbfs: (level * 10).rounded() / 10))
        squareSum = 0
        squareCount = 0
        followQuietLevel(level, at: time)
    }

    /// A rough live quiet level (falls fast, rises slowly) – only to notice loud moments for clips; the report
    /// computes the real one in the morning.
    private func followQuietLevel(_ level: Double, at time: Date) {
        guard level > NightSoundAnalyzer.silenceDBFS else { return }
        guard let quiet = quietLevel else {
            quietLevel = level
            return
        }
        quietLevel = level < quiet ? quiet + (level - quiet) * 0.05 : quiet + (level - quiet) * 0.0005
        if level >= quiet + rules.loudAboveFloor { trigger(.loudNoise, at: time) }
    }

    private func classified(_ labels: [(label: String, confidence: Double)], at time: Date, duration: Double) {
        for item in labels where !rules.ignoredLabels.contains(item.label) {
            observations.append(SoundObservation(time: time, label: item.label, confidence: item.confidence,
                                                 duration: duration))
            if let kind = NightSoundKind.kind(forLabel: item.label, ignored: rules.ignoredLabels), kind.isBodySound,
               item.confidence >= rules.rule(for: kind).minConfidence {
                trigger(kind, at: time)
            }
        }
    }

    // MARK: Clips (queue)

    private func trigger(_ kind: NightSoundKind, at time: Date) {
        guard let folder = clipFolder, let monoFormat, clip == nil, candidates.count < Self.maxCandidates,
              triggerCounts[kind, default: 0] < Self.maxCandidatesPerKind else { return }
        if let last = lastTrigger[kind], time.timeIntervalSince(last) < Self.clipSpacing { return }
        let preRoll: [Float] = ringFilled ? Array(ring[ringWrite...]) + Array(ring[..<ringWrite]) : Array(ring[..<ringWrite])
        let now = currentTime
        let start = now.addingTimeInterval(-Double(preRoll.count) / sampleRate)
        let name = "candidate-\(Int64((time.timeIntervalSince1970 * 1000).rounded())).m4a"
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32,
                                       interleaved: false)
            if !preRoll.isEmpty,
               let buffer = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(preRoll.count)),
               let data = buffer.floatChannelData?[0] {
                for index in 0..<preRoll.count { data[index] = preRoll[index] }
                buffer.frameLength = AVAudioFrameCount(preRoll.count)
                try file.write(from: buffer)
            }
            clip = ActiveClip(file: file, candidate: NightClipCandidate(url: url, start: start, end: now, kind: kind),
                              framesLeft: Int(Self.postRollSeconds * sampleRate))
            lastTrigger[kind] = time
            triggerCounts[kind, default: 0] += 1
        } catch {
            AppLog.warning("Clip not started: \(error.localizedDescription)", category: "sound")
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func finishClip() {
        guard var active = clip else { return }
        clip = nil
        active.file.close()
        active.candidate.end = currentTime
        NightRecorder.excludeFromBackup(active.candidate.url)
        candidates.append(active.candidate)
    }
}

/// Receives SoundAnalysis results and passes the labels worth keeping to the pipeline's queue.
final class NightSoundObserver: NSObject, SNResultsObserving, @unchecked Sendable {
    private weak var pipeline: NightAudioPipeline?
    private let segmentStart: Date

    init(pipeline: NightAudioPipeline, segmentStart: Date) {
        self.pipeline = pipeline
        self.segmentStart = segmentStart
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let offset = result.timeRange.start.seconds
        let length = result.timeRange.duration.seconds
        guard offset.isFinite else { return }
        let labels = result.classifications
            .filter { $0.confidence >= NightAudioPipeline.minimumConfidence }
            .map { (label: $0.identifier, confidence: $0.confidence) }
        guard !labels.isEmpty else { return }
        pipeline?.receive(labels: labels, at: segmentStart.addingTimeInterval(offset),
                          duration: length.isFinite && length > 0 ? length : 1)
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        AppLog.warning("Sound classifier failed: \(error.localizedDescription)", category: "sound")
    }

    func requestDidComplete(_ request: SNRequest) {}
}
