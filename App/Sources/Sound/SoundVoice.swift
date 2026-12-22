import AVFoundation
import BinisoftKit
import SerenaCore

/// The Apple voice for guides: German, Austrian if the iPhone has one, the best quality installed.
enum SoundVoice {
    /// A calm narration pace (the system default is 0.5).
    static let rate: Float = AVSpeechUtteranceDefaultSpeechRate * 0.84

    static func german() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            !voice.voiceTraits.contains(.isNoveltyVoice) && !voice.voiceTraits.contains(.isPersonalVoice)
        }
        for language in ["de-AT", "de-DE", "de-CH"] {
            let matching = voices.filter { $0.language == language }
            if let best = matching.max(by: { rank($0.quality) < rank($1.quality) }) { return best }
        }
        return AVSpeechSynthesisVoice(language: "de-DE")
    }

    static func utterance(_ text: String, voice: AVSpeechSynthesisVoice?) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = rate
        utterance.pitchMultiplier = 0.95
        utterance.volume = 1
        utterance.preUtteranceDelay = 0.1
        utterance.postUtteranceDelay = 0.35
        return utterance
    }

    private static func rank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: 3
        case .enhanced: 2
        case .default: 1
        @unknown default: 0
        }
    }
}

/// Tells the player when the synthesizer finished or cancelled an utterance. Delegate callbacks arrive on the
/// synthesizer's own queue; the player is told on the main actor – by the utterance's identity, so no
/// non-Sendable object crosses actors.
final class SoundSpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    weak var player: SoundPlayer?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        ended(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        ended(ObjectIdentifier(utterance))
    }

    private func ended(_ id: ObjectIdentifier) {
        let player = self.player
        Task { @MainActor in player?.utteranceEnded(id) }
    }
}

/// Says when an `AVAudioPlayer` (an ElevenLabs speech file, a night clip) is done. The callbacks are
/// `nonisolated` – that satisfies the protocol whether or not the SDK marks it `@MainActor` – and hand the
/// player's identity to the main actor.
@MainActor
final class SoundVoiceFileDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: ((ObjectIdentifier) -> Void)?

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finished(ObjectIdentifier(player))
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finished(ObjectIdentifier(player))
    }

    nonisolated private func finished(_ id: ObjectIdentifier) {
        Task { @MainActor in self.onFinish?(id) }
    }
}

/// ElevenLabs text-to-speech for guides, with the person's own API key (Keychain, `SecureStore`). Each speech
/// chunk is generated once and kept in Caches/Guides under its content key (words + voice + model), so a guide
/// costs credits only the first time it is played. Never called in demo launches or the tour.
enum SoundElevenLabs {
    static let model = "eleven_multilingual_v2"

    enum Failure: Error {
        case invalidVoice
        case badResponse(Int)
        case emptyAudio
    }

    static var cacheFolder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("Guides", isDirectory: true)
    }

    static func cachedFile(for chunk: GuideSpeechChunk, voiceID: String) -> URL {
        cacheFolder.appendingPathComponent(chunk.audioFileName(voice: voiceID, model: model))
    }

    /// The audio of a chunk: from the cache, else from ElevenLabs (then cached).
    static func audioFile(for chunk: GuideSpeechChunk, voiceID: String, apiKey: String) async throws -> URL {
        let target = cachedFile(for: chunk, voiceID: voiceID)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        guard !voiceID.isEmpty, voiceID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let endpoint = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voiceID)") else {
            throw Failure.invalidVoice
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        let body: [String: Any] = [
            "text": chunk.text,
            "model_id": model,
            "voice_settings": ["stability": 0.6, "similarity_boost": 0.75],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.badResponse(status) }
        guard data.count > 512 else { throw Failure.emptyAudio }
        try FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target
    }
}
