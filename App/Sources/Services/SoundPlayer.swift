import AVFoundation
import MediaPlayer
import Observation
import BinisoftKit
import SerenaCore

/// Sounds and audio guides.
///
/// - Sounds (`play(ambience:minutes:)`): made on the fly (noise shaped into rain, waves, wind, fire – no audio
///   files) with an optional sleep timer that fades out over the last minute.
/// - Guides (`play(guide:allowNetwork:)`): the `GuideScript` timeline step by step – speech, pauses, paced
///   breathing with soft cues, bells, ambience changes and fades. Speech comes from a German Apple voice, or
///   from ElevenLabs when the person stored an API key and the guide names an ElevenLabs voice; the audio is
///   cached per chunk and any error falls back to the Apple voice.
///
/// `isPlaying` stays true while a sound or guide is loaded, also when paused (`isPaused`).
@MainActor
@Observable
final class SoundPlayer {
    /// Seconds of the sleep timer's fade-out.
    static let timerFadeSeconds: Double = 60
    /// UserDefaults key of an optional default ElevenLabs voice id for guides without their own voice.
    static let defaultVoiceKey = "serena.guides.defaultVoice"

    private(set) var isPlaying = false
    private(set) var isPaused = false
    private(set) var title: String?
    /// The background sound playing now (`.none` = silence).
    private(set) var ambience: GuideAmbience = .none
    /// The guide playing, nil for a plain sound.
    private(set) var guideKey: String?
    /// Estimated length of the guide (s) and where it is.
    private(set) var duration: Double = 0
    private(set) var elapsed: Double = 0
    /// The words being spoken now.
    private(set) var caption: String?
    /// Paced breathing: the phase, its length (s) and a counter that changes with every phase.
    private(set) var breath: BreathPhase?
    private(set) var breathSeconds: Double = 0
    private(set) var breathStep = 0
    private(set) var breathCycle = 0
    private(set) var breathCycles = 0
    /// When the sleep timer ends (nil: no timer).
    private(set) var timerEndsAt: Date?
    /// The guide speaks with an ElevenLabs voice.
    private(set) var usesNaturalVoice = false
    /// Volume of the background sound, 0…1 (`setAmbienceVolume(_:)`).
    private(set) var ambienceVolume: Float = 0.7

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var ambienceNode: AVAudioSourceNode?
    @ObservationIgnored private var tonePlayer: AVAudioPlayerNode?
    @ObservationIgnored private var guideTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    private let synthesizer = AVSpeechSynthesizer()
    private let speechDelegate = SoundSpeechDelegate()
    private let fileDelegate = SoundVoiceFileDelegate()
    @ObservationIgnored private var voicePlayer: AVAudioPlayer?
    @ObservationIgnored private var speechContinuation: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var currentUtterance: AVSpeechUtterance?
    @ObservationIgnored private var appleVoice: AVSpeechSynthesisVoice?
    @ObservationIgnored private var elevenLabs: (key: String, voice: String)?
    @ObservationIgnored private var voiceFetches: [String: Task<URL?, Never>] = [:]
    @ObservationIgnored private var stepEnd: Double = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var remoteTargets: [Any] = []
    @ObservationIgnored private var bell: AVAudioPCMBuffer?

    init() {
        speechDelegate.player = self
        synthesizer.delegate = speechDelegate
        fileDelegate.onFinish = { [weak self] id in
            guard let self, let voicePlayer = self.voicePlayer, ObjectIdentifier(voicePlayer) == id else { return }
            self.finishSpeech()
        }
    }

    // MARK: Playing

    /// Plays a sound, with a sleep timer when `minutes` is set (fades out over the last minute).
    func play(ambience sound: GuideAmbience, minutes: Int?) {
        stop()
        guard sound != .none, startEngine() else { return }
        title = sound.title
        setAmbience(sound, fade: 3)
        fadeMaster(to: 1, over: 2)
        isPlaying = true
        isPaused = false
        setTimer(minutes: minutes)
        updateNowPlaying()
        AppLog.info("Sound \(sound.rawValue) started (timer \(minutes.map(String.init) ?? "off"))", category: "sound")
    }

    /// Plays a guide. `allowNetwork` is false in demo launches and the tour: then only the Apple voice speaks.
    func play(guide: SleepGuide, allowNetwork: Bool) {
        stop()
        let timeline = guide.timeline()
        guard !timeline.steps.isEmpty, startEngine() else { return }
        title = guide.title
        guideKey = guide.key
        duration = timeline.duration
        elapsed = 0
        appleVoice = SoundVoice.german()
        elevenLabs = nil
        if allowNetwork, !LaunchOptions.current.isDemo, let key = SecureStore.elevenLabsKey,
           let voice = guide.elevenLabsVoiceID ?? Self.defaultVoice(for: guide) {
            elevenLabs = (key, voice)
        }
        usesNaturalVoice = elevenLabs != nil
        bell = SoundTones.bell()
        if timeline.startAmbience != .none { setAmbience(timeline.startAmbience, fade: 3) }
        fadeMaster(to: 1, over: 1.5)
        isPlaying = true
        isPaused = false
        updateNowPlaying()
        startTicking()
        guideTask = Task { [weak self] in
            await self?.run(timeline)
        }
        AppLog.info("Guide \(guide.key) started (\(usesNaturalVoice ? "ElevenLabs" : "Apple voice"))", category: "sound")
    }

    func pause() {
        guard isPlaying, !isPaused else { return }
        isPaused = true
        engine?.pause()
        if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
        voicePlayer?.pause()
        updateNowPlaying()
    }

    func resume() {
        guard isPlaying, isPaused else { return }
        SoundSession.shared.setPlaying(true)
        do {
            try engine?.start()
        } catch {
            AppLog.warning("Sound engine not resumed: \(error.localizedDescription)", category: "sound")
        }
        isPaused = false
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
        voicePlayer?.play()
        updateNowPlaying()
    }

    func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    /// Stops everything at once.
    func stop() {
        guideTask?.cancel()
        guideTask = nil
        timerTask?.cancel()
        timerTask = nil
        tickTask?.cancel()
        tickTask = nil
        fadeTask?.cancel()
        fadeTask = nil
        for task in voiceFetches.values { task.cancel() }
        voiceFetches = [:]
        if synthesizer.isSpeaking || synthesizer.isPaused { synthesizer.stopSpeaking(at: .immediate) }
        voicePlayer?.stop()
        voicePlayer = nil
        currentUtterance = nil
        finishSpeech()
        tonePlayer?.stop()
        engine?.stop()
        engine = nil
        ambienceNode = nil
        tonePlayer = nil
        let wasPlaying = isPlaying
        isPlaying = false
        isPaused = false
        title = nil
        ambience = .none
        guideKey = nil
        duration = 0
        elapsed = 0
        caption = nil
        breath = nil
        breathCycle = 0
        breathCycles = 0
        timerEndsAt = nil
        usesNaturalVoice = false
        elevenLabs = nil
        removeObservers()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if wasPlaying { SoundSession.shared.setPlaying(false) }
    }

    /// Fades out gently, then stops.
    func fadeOutAndStop(seconds: Double = 8) {
        guard isPlaying else { return }
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            await self?.fadeMasterNow(to: 0, over: seconds)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    /// Sets or clears the sleep timer (minutes from now; nil or 0: off).
    func setTimer(minutes: Int?) {
        timerTask?.cancel()
        timerTask = nil
        guard isPlaying || engine != nil, let minutes, minutes > 0 else {
            timerEndsAt = nil
            return
        }
        let total = Double(minutes) * 60
        let end = Date().addingTimeInterval(total)
        timerEndsAt = end
        timerTask = Task { [weak self] in
            let wait = max(0, total - Self.timerFadeSeconds)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            await self.fadeMasterNow(to: 0, over: min(Self.timerFadeSeconds, total))
            guard !Task.isCancelled else { return }
            AppLog.info("Sleep timer ended", category: "sound")
            self.stop()
        }
    }

    func setAmbienceVolume(_ volume: Float) {
        ambienceVolume = max(0, min(1, volume))
        ambienceNode?.volume = ambienceVolume
    }

    /// Switches the background sound (also while a guide plays).
    func switchAmbience(_ sound: GuideAmbience) {
        guard isPlaying else {
            play(ambience: sound, minutes: nil)
            return
        }
        setAmbience(sound, fade: 2)
        if guideKey == nil { title = sound == .none ? title : sound.title }
        updateNowPlaying()
    }

    /// Progress of a guide, 0…1.
    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, elapsed / duration))
    }

    // MARK: Engine

    private func startEngine() -> Bool {
        guard SoundSession.shared.setPlaying(true) else { return false }
        let engine = AVAudioEngine()
        let tones = AVAudioPlayerNode()
        engine.attach(tones)
        if let format = SoundTones.format {
            engine.connect(tones, to: engine.mainMixerNode, format: format)
        }
        engine.mainMixerNode.outputVolume = 0
        engine.prepare()
        do {
            try engine.start()
        } catch {
            AppLog.error("Sound engine not started: \(error.localizedDescription)", category: "sound")
            SoundSession.shared.setPlaying(false)
            return false
        }
        self.engine = engine
        tonePlayer = tones
        addObservers()
        setUpRemoteCommands()
        return true
    }

    private var ambienceFormat: AVAudioFormat? {
        AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
    }

    /// Replaces the ambience node: the old one fades out, the new one fades in.
    private func setAmbience(_ sound: GuideAmbience, fade: Double) {
        guard let engine, let format = ambienceFormat else { return }
        let old = ambienceNode
        ambience = sound
        if sound == .none {
            ambienceNode = nil
        } else {
            let node = Self.makeNode(SoundAmbienceSynth(kind: sound, sampleRate: format.sampleRate), format: format)
            node.volume = 0
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            ambienceNode = node
            ramp(node, to: ambienceVolume, over: fade)
        }
        if let old {
            ramp(old, to: 0, over: fade) {
                // Only from the engine it belongs to (a new sound may have started meanwhile).
                guard engine.attachedNodes.contains(old) else { return }
                engine.disconnectNodeOutput(old)
                engine.detach(old)
            }
        }
    }

    /// Built outside the main actor: the render block runs on the audio thread.
    nonisolated private static func makeNode(_ synth: SoundAmbienceSynth, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { isSilence, _, frameCount, audioBufferList -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(audioBufferList)
            isSilence.pointee = ObjCBool(synth.render(frames: Int(frameCount), into: list))
            return noErr
        }
    }

    /// Moves a node's volume in small steps.
    private func ramp(_ node: AVAudioSourceNode, to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        let start = node.volume
        let steps = max(1, Int(seconds * 20))
        Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(50))
                guard self?.engine != nil else { return }
                node.volume = start + (target - start) * Float(step) / Float(steps)
            }
            done?()
        }
    }

    private func fadeMaster(to target: Float, over seconds: Double) {
        Task { [weak self] in await self?.fadeMasterNow(to: target, over: seconds) }
    }

    private func fadeMasterNow(to target: Float, over seconds: Double) async {
        guard let mixer = engine?.mainMixerNode else { return }
        let start = mixer.outputVolume
        let steps = max(1, Int(seconds * 10))
        for step in 1...steps {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, engine != nil else { return }
            mixer.outputVolume = start + (target - start) * Float(step) / Float(steps)
        }
    }

    private func playTone(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer, let tonePlayer, engine?.isRunning == true else { return }
        tonePlayer.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !tonePlayer.isPlaying { tonePlayer.play() }
    }

    // MARK: Guide timeline

    private func run(_ timeline: GuideTimeline) async {
        let steps = timeline.steps
        var fadedOut = false
        for (index, step) in steps.enumerated() {
            guard !Task.isCancelled else { return }
            elapsed = step.start
            stepEnd = step.end
            switch step.action {
            case .speak(let chunk):
                caption = chunk.text
                breath = nil
                prefetch(steps, from: index)
                await speak(chunk)
            case .pause:
                caption = nil
                breath = nil
                await wait(step.duration)
            case .breathe(let phase, let cycle, let cycles):
                caption = nil
                breath = phase
                breathSeconds = step.duration
                breathCycle = cycle
                breathCycles = cycles
                breathStep += 1
                playTone(SoundTones.breath(phase, seconds: step.duration))
                if cycle == 1, elevenLabs == nil {
                    synthesizer.speak(SoundVoice.utterance(phase.cue, voice: appleVoice))
                }
                await wait(step.duration)
            case .bell:
                playTone(bell)
                await wait(step.duration)
            case .ambience(let sound):
                setAmbience(sound, fade: 3)
            case .fadeOut:
                caption = nil
                breath = nil
                await fadeMasterNow(to: 0, over: step.duration)
                fadedOut = true
            }
        }
        guard !Task.isCancelled else { return }
        elapsed = timeline.duration
        caption = nil
        breath = nil
        AppLog.info("Guide finished", category: "sound")
        if fadedOut || ambience == .none {
            stop()
        } else if timerEndsAt == nil {
            // The sound goes on for a little while, then fades away.
            await wait(30)
            guard !Task.isCancelled else { return }
            fadeOutAndStop(seconds: 20)
        }
    }

    /// Waits `seconds` of playing time (pauses don't count).
    private func wait(_ seconds: Double) async {
        var left = seconds
        while left > 0, !Task.isCancelled {
            let slice = min(0.25, left)
            try? await Task.sleep(for: .milliseconds(Int(slice * 1000)))
            if !isPaused { left -= slice }
        }
    }

    private func speak(_ chunk: GuideSpeechChunk) async {
        if let elevenLabs, let url = await voiceFile(chunk, voice: elevenLabs.voice, key: elevenLabs.key) {
            guard !Task.isCancelled else { return }
            if await playVoiceFile(url) { return }
        }
        guard !Task.isCancelled else { return }
        let utterance = SoundVoice.utterance(chunk.text, voice: appleVoice)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            speechContinuation = continuation
            currentUtterance = utterance
            synthesizer.speak(utterance)
        }
        currentUtterance = nil
    }

    /// The synthesizer finished or cancelled an utterance (breathing cues and stale ones don't count).
    func utteranceEnded(_ id: ObjectIdentifier) {
        guard let currentUtterance, ObjectIdentifier(currentUtterance) == id else { return }
        self.currentUtterance = nil
        finishSpeech()
    }

    /// Lets the waiting timeline go on (speech ended, or everything stopped).
    private func finishSpeech() {
        let continuation = speechContinuation
        speechContinuation = nil
        continuation?.resume()
    }

    private func playVoiceFile(_ url: URL) async -> Bool {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = fileDelegate
            voicePlayer = player
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                speechContinuation = continuation
                if isPaused { player.prepareToPlay() } else if !player.play() { finishSpeech() }
            }
            voicePlayer = nil
            return true
        } catch {
            AppLog.warning("Voice file not played: \(error.localizedDescription)", category: "sound")
            voicePlayer = nil
            return false
        }
    }

    /// The ElevenLabs audio of a chunk, or nil (then the Apple voice speaks – and keeps speaking for the rest of
    /// the guide, so the voice doesn't switch back and forth).
    private func voiceFile(_ chunk: GuideSpeechChunk, voice: String, key: String) async -> URL? {
        let task = voiceFetches[chunk.id] ?? fetchTask(chunk, voice: voice, key: key)
        voiceFetches[chunk.id] = task
        let url = await task.value
        if url == nil, elevenLabs != nil {
            elevenLabs = nil
            usesNaturalVoice = false
        }
        return url
    }

    /// Starts loading the next chunk while this one plays.
    private func prefetch(_ steps: [GuideStep], from index: Int) {
        guard let elevenLabs else { return }
        let next = steps[(index + 1)...].lazy.compactMap { step -> GuideSpeechChunk? in
            if case .speak(let chunk) = step.action { return chunk }
            return nil
        }.first
        guard let next, voiceFetches[next.id] == nil else { return }
        voiceFetches[next.id] = fetchTask(next, voice: elevenLabs.voice, key: elevenLabs.key)
    }

    private func fetchTask(_ chunk: GuideSpeechChunk, voice: String, key: String) -> Task<URL?, Never> {
        Task.detached(priority: .userInitiated) {
            do {
                return try await SoundElevenLabs.audioFile(for: chunk, voiceID: voice, apiKey: key)
            } catch {
                AppLog.warning("ElevenLabs speech not loaded (\(String(describing: error))) – Apple voice instead",
                               category: "sound")
                return nil
            }
        }
    }

    /// A guide with an empty voice uses the default ElevenLabs voice, if one is set; "apple" never does.
    private static func defaultVoice(for guide: SleepGuide) -> String? {
        guard !guide.usesAppleVoice else { return nil }
        let value = UserDefaults.standard.string(forKey: defaultVoiceKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? nil : value
    }

    /// Moves `elapsed` along while a guide plays.
    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled else { return }
                if !self.isPaused, self.guideKey != nil {
                    self.elapsed = min(self.stepEnd, self.elapsed + 0.5)
                }
            }
        }
    }

    // MARK: Interruptions, Lock Screen

    private func addObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                            queue: .main) { [weak self] note in
            let info = note.userInfo
            var type: AVAudioSession.InterruptionType?
            if let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt {
                type = AVAudioSession.InterruptionType(rawValue: raw)
            }
            var shouldResume = false
            if let raw = info?[AVAudioSessionInterruptionOptionKey] as? UInt {
                shouldResume = AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume)
            }
            let resume = shouldResume
            let kind = type
            MainActor.assumeIsolated {
                self?.handleInterruption(type: kind, shouldResume: resume)
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartEngineIfNeeded() }
        })
    }

    private func removeObservers() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }

    private func handleInterruption(type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        guard isPlaying, let type else { return }
        switch type {
        case .began:
            if !isPaused { pause() }
        case .ended:
            if shouldResume { resume() }
        @unknown default:
            break
        }
    }

    /// The recorder changed the session (or a route changed): the engine stopped and is started again.
    private func restartEngineIfNeeded() {
        guard isPlaying, !isPaused, let engine, !engine.isRunning else { return }
        SoundSession.shared.setPlaying(true)
        do {
            try engine.start()
        } catch {
            AppLog.warning("Sound engine not restarted: \(error.localizedDescription)", category: "sound")
        }
    }

    private func updateNowPlaying() {
        guard isPlaying, let title else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Serena",
            MPNowPlayingInfoPropertyPlaybackRate: isPaused ? 0.0 : 1.0,
        ]
        if guideKey != nil, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setUpRemoteCommands() {
        guard remoteTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        remoteTargets.append(center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        })
        remoteTargets.append(center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        })
        remoteTargets.append(center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePause() }
            return .success
        })
        remoteTargets.append(center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        })
    }
}
