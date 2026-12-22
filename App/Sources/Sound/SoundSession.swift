import AVFoundation
import BinisoftKit

/// The one audio session of the app, shared by the night recording, the sound/guide player and clip playback.
///
/// - While the night is recorded: `.playAndRecord`, mode `.measurement` (no voice processing on the microphone),
///   mixing with other apps and playing through the speaker – sounds and guides keep playing on top.
/// - While only something plays: `.playback`, so sounds go on with the screen locked and the Lock Screen shows
///   the player.
/// - Nothing running: the session is deactivated and other apps' audio comes back.
@MainActor
final class SoundSession {
    static let shared = SoundSession()

    private(set) var isRecording = false
    private(set) var isPlaying = false
    private(set) var isPlayingClip = false

    private init() {}

    @discardableResult
    func setRecording(_ on: Bool) -> Bool {
        isRecording = on
        return apply()
    }

    @discardableResult
    func setPlaying(_ on: Bool) -> Bool {
        isPlaying = on
        return apply()
    }

    @discardableResult
    func setPlayingClip(_ on: Bool) -> Bool {
        isPlayingClip = on
        return apply()
    }

    /// Sets the category for what is running now and (de)activates the session.
    @discardableResult
    func apply() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            if isRecording {
                try configure(session, category: .playAndRecord, mode: .measurement,
                              options: [.mixWithOthers, .defaultToSpeaker])
                try session.setActive(true, options: [])
            } else if isPlaying || isPlayingClip {
                try configure(session, category: .playback, mode: .default, options: [])
                try session.setActive(true, options: [])
            } else {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            }
            return true
        } catch {
            AppLog.warning("Audio session not set: \(error.localizedDescription)", category: "sound")
            return false
        }
    }

    /// Changing the category stops running engines – only change it when it really differs.
    private func configure(_ session: AVAudioSession, category: AVAudioSession.Category, mode: AVAudioSession.Mode,
                           options: AVAudioSession.CategoryOptions) throws {
        guard session.category != category || session.mode != mode || session.categoryOptions != options else { return }
        try session.setCategory(category, mode: mode, options: options)
    }
}
