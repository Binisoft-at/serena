import AVFoundation
import Observation
import SwiftData
import UIKit
import BinisoftKit
import SerenaCore

/// Night sounds ("Nachtgeräusche"): listens through the iPhone's microphone while you sleep and finds snoring,
/// coughing, sleep talking and loud noises. Started by "Ins Bett" when the setting is on, stopped by "Ich bin
/// wach". The audio itself is never stored – only the classifier's labels, loudness per 100 ms and, when clips
/// are kept, a few short clips around the night's sounds (Application Support/NightAudio, excluded from backups,
/// deleted after `clipKeepDays`). In the morning SerenaCore's `NightSoundAnalyzer` turns it into the night's
/// report, saved device-only as `NightRecording`.
///
/// Recording goes on with the screen locked (background audio); interruptions (a call, an alarm) and route
/// changes restart the input and count as gaps. `isEnabled` false (demo, tour, previews): no audio at all.
@MainActor
@Observable
final class NightRecorder {
    /// Shorter recordings (an "Ins Bett" tapped by mistake) are not kept.
    static let minimumMinutes = 5.0
    private static let maxRestartAttempts = 8

    let isEnabled: Bool
    private(set) var isRecording = false
    /// The morning analysis is running.
    private(set) var isAnalyzing = false
    /// The microphone was refused (Settings → Serena → Mikrofon).
    private(set) var permissionDenied = false
    private(set) var startedAt: Date?
    private(set) var wakeDay: String?

    private let context: ModelContext
    private let settings: SettingsStore
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var pipeline: NightAudioPipeline?
    @ObservationIgnored private var gaps: [DateInterval] = []
    @ObservationIgnored private var gapStart: Date?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var restartAttempts = 0
    /// Changes with every start and stop, so a stop while `start` still waits for the microphone wins.
    @ObservationIgnored private var generation = 0
    /// Held while a stopped night is analysed and saved (`stop`). With the iPhone locked only the recording
    /// kept Serena running, and `stop` ends it: an alarm stopped on the lock screen (the stop intent, a watch
    /// event) would otherwise lose the night's report when iOS suspends Serena mid-analysis.
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// Stops whose analysis is still running: a new night may be stopped while the last one is analysed.
    @ObservationIgnored private var finishing = 0

    init(context: ModelContext, settings: SettingsStore, isEnabled: Bool) {
        self.context = context
        self.settings = settings
        self.isEnabled = isEnabled
    }

    /// Recording is possible: a real launch and the microphone not refused (not asked yet counts as possible –
    /// `start` asks).
    var canRecord: Bool {
        guard isEnabled else { return false }
        return AVAudioApplication.shared.recordPermission != .denied
    }

    // MARK: Start and stop

    func start(wakeDay: String) async {
        guard isEnabled, !isRecording else { return }
        generation += 1
        let attempt = generation
        guard await microphoneAllowed() else {
            permissionDenied = true
            AppLog.notice("Night recording: microphone not allowed", category: "sound")
            return
        }
        permissionDenied = false
        // Stopped ("Rückgängig", "Ich bin wach") or started again while the permission prompt was open.
        guard attempt == generation, !isRecording else { return }
        applyRetention()
        guard SoundSession.shared.setRecording(true) else {
            SoundSession.shared.setRecording(false)
            return
        }
        let folder = settings.value.keepClips ? Self.folder(wakeDay: wakeDay) : nil
        if let folder { Self.prepare(folder) }
        pipeline = NightAudioPipeline(clipFolder: folder)
        gaps = []
        gapStart = nil
        restartAttempts = 0
        let now = Date()
        guard startEngine() else {
            pipeline = nil
            SoundSession.shared.setRecording(false)
            return
        }
        self.wakeDay = wakeDay
        startedAt = now
        isRecording = true
        addObservers()
        AppLog.info("Night recording started (\(wakeDay), clips \(folder == nil ? "off" : "on"))", category: "sound")
    }

    /// Ends the recording, analyses the night and saves its report (replacing an earlier one of the same night).
    func stop() async {
        generation += 1
        guard isRecording, let pipeline, let startedAt, let wakeDay else { return }
        // Before the audio session ends, which is what kept a locked iPhone running Serena.
        beginFinishing()
        defer { endFinishing() }
        isRecording = false
        restartTask?.cancel()
        restartTask = nil
        removeObservers()
        stopEngine()
        closeGap()
        self.pipeline = nil
        self.startedAt = nil
        self.wakeDay = nil
        SoundSession.shared.setRecording(false)
        let end = Date()
        // Taken before the await: a new start while the night is analysed resets them.
        let gaps = self.gaps
        self.gaps = []
        isAnalyzing = true
        defer { isAnalyzing = false }
        let capture = await pipeline.finish()
        let report = await Task.detached(priority: .utility) {
            NightSoundAnalyzer.analyze(observations: capture.observations, loudness: capture.loudness,
                                       from: startedAt, to: end, gaps: gaps)
        }.value
        guard report.recordedMinutes >= Self.minimumMinutes else {
            Self.delete(capture.candidates.map(\.url))
            AppLog.info("Night recording too short (\(Int(report.recordedMinutes)) min) – not kept", category: "sound")
            return
        }
        let clips = keep(report: report, candidates: capture.candidates, wakeDay: wakeDay)
        save(report: report, clips: clips, wakeDay: wakeDay, startedAt: startedAt, endedAt: end)
        applyRetention()
        // Counts only: the log goes out with test notes, and no sleep values belong in it.
        AppLog.info("Night recording saved: \(report.events.count) events, \(clips.count) clips", category: "sound")
    }

    /// Keeps Serena running until the stopped night is saved – also when stopped in the foreground, in case
    /// the iPhone is locked right after "Ich bin wach". The recording's logic stays as it is.
    private func beginFinishing() {
        finishing += 1
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Night sounds") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endFinishing() {
        finishing = max(0, finishing - 1)
        if finishing == 0 { endBackgroundTask() }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func microphoneAllowed() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return false
        }
    }

    // MARK: Engine

    private func startEngine() -> Bool {
        guard let pipeline else { return false }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            AppLog.warning("Night recording: no microphone input", category: "sound")
            return false
        }
        pipeline.beginSegment(sampleRate: format.sampleRate, at: Date())
        Self.installTap(on: input, format: format, pipeline: pipeline)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            AppLog.error("Night recording not started: \(error.localizedDescription)", category: "sound")
            return false
        }
        self.engine = engine
        return true
    }

    /// The tap block runs on an audio thread – built outside the main actor.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat,
                                               pipeline: NightAudioPipeline) {
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
            pipeline.receive(buffer)
        }
    }

    private func stopEngine() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// After an interruption, a route change or a media-services reset: a new engine and a new segment.
    private func restart(after reason: String) {
        guard isRecording else { return }
        restartTask?.cancel()
        restartTask = nil
        stopEngine()
        if gapStart == nil { gapStart = Date() }
        SoundSession.shared.setRecording(true)
        if startEngine() {
            closeGap()
            restartAttempts = 0
            AppLog.info("Night recording resumed after \(reason)", category: "sound")
            return
        }
        restartAttempts += 1
        guard restartAttempts < Self.maxRestartAttempts else {
            AppLog.warning("Night recording paused until morning after \(reason)", category: "sound")
            return
        }
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.restart(after: reason)
        }
    }

    private func closeGap() {
        guard let start = gapStart else { return }
        gaps.append(DateInterval(start: start, end: max(start, Date())))
        gapStart = nil
    }

    // MARK: Interruptions and routes

    private func addObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                            queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                switch type {
                case .began:
                    if self.gapStart == nil { self.gapStart = Date() }
                    AppLog.info("Night recording interrupted", category: "sound")
                case .ended:
                    self.restart(after: "an interruption")
                @unknown default:
                    break
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRecording, self.engine?.isRunning != true else { return }
                self.restart(after: "a route change")
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil,
                                            queue: .main) { [weak self] note in
            let changed = note.object as? AVAudioEngine
            MainActor.assumeIsolated {
                guard let self, let engine = self.engine, let changed, changed === engine else { return }
                self.restart(after: "a configuration change")
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restart(after: "a media services reset")
            }
        })
    }

    private func removeObservers() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }

    // MARK: Saving

    /// Renames the candidate clips of the events the report keeps to "<event id>.m4a", deletes the rest.
    private func keep(report: NightSoundReport, candidates: [NightClipCandidate], wakeDay: String) -> [NightSoundClip] {
        var unused = candidates
        var kept: [NightSoundClip] = []
        if settings.value.keepClips {
            for id in report.clipEventIDs {
                guard let event = report.events.first(where: { $0.id == id }) else { continue }
                let from = event.start.addingTimeInterval(-2)
                let to = event.end.addingTimeInterval(2)
                func overlap(_ candidate: NightClipCandidate) -> Double {
                    max(0, min(candidate.end, to).timeIntervalSince(max(candidate.start, from)))
                }
                guard let index = unused.indices.filter({ overlap(unused[$0]) > 0 })
                    .max(by: { overlap(unused[$0]) < overlap(unused[$1]) }) else { continue }
                let candidate = unused.remove(at: index)
                let target = Self.clipURL(wakeDay: wakeDay, eventID: id)
                do {
                    if FileManager.default.fileExists(atPath: target.path) {
                        try FileManager.default.removeItem(at: target)
                    }
                    try FileManager.default.moveItem(at: candidate.url, to: target)
                    Self.excludeFromBackup(target)
                    kept.append(NightSoundClip(id: id, recordedAt: candidate.start))
                } catch {
                    AppLog.warning("Clip not kept: \(error.localizedDescription)", category: "sound")
                }
            }
        }
        Self.delete(unused.map(\.url))
        return kept
    }

    private func save(report: NightSoundReport, clips: [NightSoundClip], wakeDay: String, startedAt: Date, endedAt: Date) {
        let keptIDs = Set(clips.map(\.id))
        for old in recordings(wakeDay: wakeDay) {
            let stale = old.soundClips.filter { !keptIDs.contains($0.id) }
            Self.delete(stale.map { Self.clipURL(wakeDay: wakeDay, eventID: $0.id) })
            context.delete(old)
        }
        let record = NightRecording(wakeDay: wakeDay, startedAt: startedAt)
        record.endedAt = endedAt
        record.soundReport = report
        record.soundClips = clips
        context.insert(record)
        do {
            try context.save()
        } catch {
            AppLog.error("Night recording not saved: \(error.localizedDescription)", category: "sound")
        }
        SerenaStore(context: context).updateExtras(wakeDay: wakeDay) { extras in
            extras.snoreMinutes = report.snoreMinutes
            extras.snoreScore = report.snoreScore
        }
    }

    private func recordings(wakeDay: String) -> [NightRecording] {
        let day = wakeDay
        let descriptor = FetchDescriptor<NightRecording>(predicate: #Predicate { $0.wakeDay == day })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Deletes clips older than `clipKeepDays` (all of them with keep clips off; starred ones stay) and folders
    /// no recording points to any more (an interrupted night).
    private func applyRetention(now: Date = Date()) {
        let all = (try? context.fetch(FetchDescriptor<NightRecording>())) ?? []
        var changed = false
        for record in all {
            let clips = record.soundClips
            let expired = ClipRetention.expired(clips, now: now, settings: settings.value)
            guard !expired.isEmpty else { continue }
            Self.delete(expired.map { Self.clipURL(wakeDay: record.wakeDay, eventID: $0.id) })
            let gone = Set(expired.map(\.id))
            record.soundClips = clips.filter { !gone.contains($0.id) }
            changed = true
        }
        if changed {
            do {
                try context.save()
            } catch {
                AppLog.warning("Clip list not saved: \(error.localizedDescription)", category: "sound")
            }
        }
        let manager = FileManager.default
        let keepDays = Set(all.filter { !$0.soundClips.isEmpty }.map(\.wakeDay)).union(wakeDay.map { [$0] } ?? [])
        let folders = (try? manager.contentsOfDirectory(at: Self.audioFolder, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where !keepDays.contains(folder.lastPathComponent) {
            try? manager.removeItem(at: folder)
        }
    }

    // MARK: Files

    /// Application Support/NightAudio.
    nonisolated static var audioFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("NightAudio", isDirectory: true)
    }

    nonisolated static func folder(wakeDay: String) -> URL {
        audioFolder.appendingPathComponent(wakeDay, isDirectory: true)
    }

    /// The kept clip of an event: NightAudio/<wake day>/<event id>.m4a.
    nonisolated static func clipURL(wakeDay: String, eventID: String) -> URL {
        folder(wakeDay: wakeDay).appendingPathComponent(eventID + ".m4a")
    }

    nonisolated static func excludeFromBackup(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try? target.setResourceValues(values)
    }

    nonisolated private static func prepare(_ folder: URL) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            AppLog.warning("Night audio folder not created: \(error.localizedDescription)", category: "sound")
        }
        excludeFromBackup(audioFolder)
        excludeFromBackup(folder)
    }

    nonisolated private static func delete(_ urls: [URL]) {
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

extension NightRecording {
    /// The night's sound report (SerenaCore), from `summaryData`.
    var soundReport: NightSoundReport? {
        get { summaryData.flatMap { try? JSONDecoder().decode(NightSoundReport.self, from: $0) } }
        set { summaryData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// The clips kept on this iPhone, from `clipsData`.
    var soundClips: [NightSoundClip] {
        get { clipsData.flatMap { try? JSONDecoder().decode([NightSoundClip].self, from: $0) } ?? [] }
        set { clipsData = try? JSONEncoder().encode(newValue) }
    }
}
