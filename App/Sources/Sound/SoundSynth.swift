import AVFoundation
import SerenaCore

// Serena's sounds are made, not recorded: noise shaped by a few filters and slow movements – no audio files.
// Everything here runs on the audio render thread (the ambience) or builds short buffers once (bell, breath
// tones).

extension GuideAmbience {
    /// SF Symbol of the sound (Library tiles, player).
    var soundSymbol: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .ocean: "water.waves"
        case .brownNoise: "waveform.path"
        case .pinkNoise: "waveform"
        case .forest: "tree.fill"
        case .fire: "flame.fill"
        case .none: "speaker.slash.fill"
        }
    }

    /// The sounds the Library offers (everything but silence).
    static var playable: [GuideAmbience] { allCases.filter { $0 != .none } }
}

/// One ambience, generated sample by sample. Used only by its source node's render block (one thread), so the
/// mutable state needs no lock.
final class SoundAmbienceSynth: @unchecked Sendable {
    let kind: GuideAmbience
    private let sampleRate: Double

    private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
    // Pink noise (Paul Kellet's filter bank) and brown noise (leaky integrator).
    private var p0 = 0.0, p1 = 0.0, p2 = 0.0, p3 = 0.0, p4 = 0.0, p5 = 0.0, p6 = 0.0
    private var brown = 0.0
    // One-pole filters.
    private var low1 = 0.0, low2 = 0.0, low3 = 0.0
    // Seconds since the start (slow movements).
    private var time = 0.0
    // Rain drops, fire crackles.
    private var dropEnvelope = 0.0
    private var dropLevel = 0.0
    private var crackleEnvelope = 0.0
    private var crackleLevel = 0.0
    // Forest: a rare, soft bird call (a short sine sweep).
    private var chirpLeft = 0.0
    private var chirpLength = 0.0
    private var chirpPhase = 0.0
    private var chirpFrequency = 0.0

    init(kind: GuideAmbience, sampleRate: Double) {
        self.kind = kind
        self.sampleRate = max(8000, sampleRate)
    }

    /// Fills every buffer of the list (non-interleaved float) with the same signal.
    func render(frames: Int, into list: UnsafeMutableAudioBufferListPointer) -> Bool {
        let silent = kind == .none
        for buffer in list {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for index in 0..<frames { data[index] = 0 }
        }
        guard !silent, let first = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return true }
        for index in 0..<frames {
            first[index] = Float(max(-0.95, min(0.95, next())))
        }
        for buffer in list.dropFirst() {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for index in 0..<frames { data[index] = first[index] }
        }
        return false
    }

    // MARK: Sources

    private func white() -> Double {
        // xorshift64*
        seed ^= seed >> 12
        seed ^= seed << 25
        seed ^= seed >> 27
        let value = seed &* 2_685_821_657_736_338_717
        return Double(value >> 11) / Double(UInt64(1) << 53) * 2 - 1
    }

    private func unit() -> Double { (white() + 1) / 2 }

    private func pink(_ w: Double) -> Double {
        p0 = 0.99886 * p0 + w * 0.0555179
        p1 = 0.99332 * p1 + w * 0.0750759
        p2 = 0.96900 * p2 + w * 0.1538520
        p3 = 0.86650 * p3 + w * 0.3104856
        p4 = 0.55000 * p4 + w * 0.5329522
        p5 = -0.7616 * p5 - w * 0.0168980
        let value = p0 + p1 + p2 + p3 + p4 + p5 + p6 + w * 0.5362
        p6 = w * 0.115926
        return value * 0.11
    }

    private func brownNoise(_ w: Double) -> Double {
        brown = (brown + 0.02 * w) / 1.02
        return brown * 3.5
    }

    /// One-pole low-pass coefficient for a cut-off frequency.
    private func coefficient(_ hertz: Double) -> Double {
        1 - exp(-2 * Double.pi * hertz / sampleRate)
    }

    // MARK: Ambiences

    private func next() -> Double {
        time += 1 / sampleRate
        let w = white()
        switch kind {
        case .brownNoise:
            return brownNoise(w) * 0.8
        case .pinkNoise:
            return pink(w) * 0.7
        case .rain:
            return rain(w)
        case .ocean:
            return ocean(w)
        case .forest:
            return forest(w)
        case .fire:
            return fire(w)
        case .none:
            return 0
        }
    }

    /// A steady hiss (pink noise without its lowest part) with many soft drops and a slow breath in the level.
    private func rain(_ w: Double) -> Double {
        let p = pink(w)
        low1 += coefficient(400) * (p - low1)
        let hiss = p - low1
        // About 60 drops a second, each a few milliseconds of brighter noise.
        if unit() < 60 / sampleRate {
            dropEnvelope = 1
            dropLevel = 0.15 + 0.5 * unit()
        }
        dropEnvelope *= exp(-1 / (0.005 * sampleRate))
        low2 += coefficient(3500) * (w * dropEnvelope * dropLevel - low2)
        let swell = 0.85 + 0.15 * sin(2 * Double.pi * time / 23)
        return (hiss * 0.9 + low2 * 0.8) * swell
    }

    /// Waves: deep noise whose level and brightness rise and fall about every 11 seconds.
    private func ocean(_ w: Double) -> Double {
        let p = pink(w)
        let b = brownNoise(w)
        let cycle = 0.5 - 0.5 * cos(2 * Double.pi * time / 11.3)
        let slow = 0.5 - 0.5 * cos(2 * Double.pi * time / 37)
        let swell = pow(cycle, 1.6) * (0.75 + 0.25 * slow)
        low1 += coefficient(180 + 900 * swell) * (p - low1)
        return low1 * (0.25 + 1.3 * swell) + b * 0.25
    }

    /// Wind in leaves with now and then a quiet bird call.
    private func forest(_ w: Double) -> Double {
        let p = pink(w)
        let slowGust: Double = 0.3 * sin(2 * Double.pi * time / 17)
        let quickGust: Double = 0.15 * sin(2 * Double.pi * time / 5.3)
        let gust = 0.55 + slowGust + quickGust
        low1 += coefficient(700 + 500 * gust) * (p - low1)
        low2 += coefficient(120) * (low1 - low2)
        let leaves = (low1 - low2) * gust * 0.9
        var bird = 0.0
        if chirpLeft <= 0, unit() < 0.12 / sampleRate {
            chirpLength = 0.08 + 0.1 * unit()
            chirpLeft = chirpLength
            chirpFrequency = 2400 + 1400 * unit()
            chirpPhase = 0
        }
        if chirpLeft > 0 {
            let progress = 1 - chirpLeft / chirpLength
            let frequency = chirpFrequency * (1 + 0.25 * progress)
            chirpPhase += 2 * Double.pi * frequency / sampleRate
            bird = sin(chirpPhase) * sin(Double.pi * progress) * 0.05
            chirpLeft -= 1 / sampleRate
        }
        return leaves + bird
    }

    /// A low, warm rumble with crackles.
    private func fire(_ w: Double) -> Double {
        let b = brownNoise(w)
        low1 += coefficient(300) * (b - low1)
        if unit() < 9 / sampleRate {
            crackleEnvelope = 1
            crackleLevel = 0.1 + 0.6 * pow(unit(), 2)
        }
        crackleEnvelope *= exp(-1 / (0.0025 * sampleRate))
        let crack = w * crackleEnvelope * crackleLevel
        low2 += coefficient(5000) * (crack - low2)
        let flicker = 0.8 + 0.2 * sin(2 * Double.pi * time / 3.7)
        return low1 * 0.9 * flicker + (crack - low2 * 0.3) * 0.8
    }
}

/// Short sounds rendered once into buffers: the bell and the breathing cues.
enum SoundTones {
    static let sampleRate = 44_100.0

    static var format: AVAudioFormat? {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
    }

    /// A soft bell: a few decaying partials around G4.
    static func bell() -> AVAudioPCMBuffer? {
        let partials: [(ratio: Double, level: Double, decay: Double)] = [
            (1, 0.32, 1.6), (2.0, 0.14, 1.0), (2.76, 0.08, 0.7), (5.4, 0.03, 0.35),
        ]
        return render(seconds: 4) { t in
            let attack: Double = min(1, t / 0.008)
            var sum = 0.0
            for partial in partials {
                let envelope: Double = partial.level * exp(-t / partial.decay)
                let angle: Double = 2 * Double.pi * 392 * partial.ratio * t
                sum += envelope * sin(angle)
            }
            return sum * attack
        }
    }

    /// A gentle cue for a breathing phase: rising for in, falling for out, one soft note for holding.
    static func breath(_ phase: BreathPhase, seconds: Double) -> AVAudioPCMBuffer? {
        let length = max(0.6, min(seconds, 4))
        let range: (from: Double, to: Double) = switch phase {
        case .inhale: (196, 294)
        case .exhale: (294, 196)
        case .holdIn, .holdOut: (247, 247)
        }
        var phaseAngle = 0.0
        return render(seconds: length) { t in
            let progress = t / length
            let frequency = range.from + (range.to - range.from) * progress
            phaseAngle += 2 * Double.pi * frequency / sampleRate
            let envelope = sin(Double.pi * progress)
            return sin(phaseAngle) * envelope * 0.12
        }
    }

    private static func render(seconds: Double, sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        guard let format, seconds > 0 else { return nil }
        let frames = AVAudioFrameCount(seconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for index in 0..<Int(frames) {
            data[index] = Float(sample(Double(index) / sampleRate))
        }
        return buffer
    }
}
