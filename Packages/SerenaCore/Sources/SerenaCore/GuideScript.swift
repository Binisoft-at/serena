import Foundation

// Audio guides: a script in plain sentences with a little markup, turned into a timeline the app
// plays (speech, pauses, paced breathing, bells, ambience changes). Speech goes to ElevenLabs
// text-to-speech or an Apple voice in chunks of at most 2,500 characters; each chunk has a content
// hash, so the audio file is generated once and reused until the words change (as in Maria's
// voice-clip cache).

/// One phase of paced breathing.
public enum BreathPhase: String, Codable, Sendable, CaseIterable {
    case inhale
    /// Hold with full lungs.
    case holdIn = "hold"
    case exhale
    /// Hold with empty lungs (box breathing).
    case holdOut = "hold_out"

    /// What a voice or caption says at the start of the phase.
    public var cue: String {
        switch self {
        case .inhale: "Einatmen"
        case .holdIn, .holdOut: "Halten"
        case .exhale: "Ausatmen"
        }
    }
}

/// A breathing pattern: `[breathe in 4 hold 7 out 8 x4]` (seconds per phase, number of rounds).
public struct BreathPattern: Codable, Equatable, Sendable {
    public var inhale: Double
    public var holdIn: Double
    public var exhale: Double
    public var holdOut: Double
    public var cycles: Int

    public init(inhale: Double, holdIn: Double = 0, exhale: Double, holdOut: Double = 0, cycles: Int = 1) {
        self.inhale = inhale
        self.holdIn = holdIn
        self.exhale = exhale
        self.holdOut = holdOut
        self.cycles = cycles
    }

    /// The phases of one round that last longer than zero, in order.
    public var phases: [(phase: BreathPhase, seconds: Double)] {
        [(BreathPhase.inhale, inhale), (.holdIn, holdIn), (.exhale, exhale), (.holdOut, holdOut)].filter { $0.1 > 0 }
    }

    public var cycleSeconds: Double { inhale + holdIn + exhale + holdOut }
    public var totalSeconds: Double { cycleSeconds * Double(cycles) }

    /// Breaths per minute (6 ≈ the slow "resonance" pace, Lehrer & Gevirtz 2014).
    public var breathsPerMinute: Double { cycleSeconds > 0 ? 60 / cycleSeconds : 0 }
}

/// What happens at one step of a guide.
public enum GuideAction: Equatable, Sendable {
    /// Speak one chunk (≤ 2,500 characters) – the unit of a TTS request and of the audio cache.
    case speak(GuideSpeechChunk)
    /// Silence (the ambience keeps playing).
    case pause
    /// One breathing phase; `cycle` counts from 1 to `cycles`.
    case breathe(BreathPhase, cycle: Int, cycles: Int)
    /// A soft bell.
    case bell
    /// Switch the background sound.
    case ambience(GuideAmbience)
    /// Fade the ambience (and the guide) out.
    case fadeOut
}

/// One step on the guide's timeline (seconds from the start).
public struct GuideStep: Equatable, Sendable {
    public var action: GuideAction
    public var start: Double
    public var duration: Double

    public init(action: GuideAction, start: Double, duration: Double) {
        self.action = action
        self.start = start
        self.duration = duration
    }

    public var end: Double { start + duration }
}

/// A piece of speech for one TTS request, with a content hash for the audio cache.
public struct GuideSpeechChunk: Equatable, Sendable, Identifiable {
    /// 0-based position among the guide's chunks.
    public var index: Int
    /// The words, whitespace collapsed (what is sent to the voice).
    public var text: String
    /// `ExchangeHash.hex` of the text: the same words always give the same hash, on every device.
    public var hash: String

    public init(index: Int, text: String) {
        self.index = index
        self.text = text
        self.hash = ExchangeHash.hex(text)
    }

    public var id: String { "\(index)-\(hash)" }
    public var characters: Int { text.count }

    /// Cache key of the audio for one voice and model: changes when the words, the voice or the model change.
    public func cacheKey(voice: String, model: String = "") -> String {
        ExchangeHash.hex("serena-guide-audio|v1|\(voice)|\(model)|\(text)")
    }

    /// File name of the cached audio ("<cacheKey>.mp3").
    public func audioFileName(voice: String, model: String = "", fileExtension: String = "mp3") -> String {
        cacheKey(voice: voice, model: model) + "." + fileExtension
    }
}

/// A parsed guide: steps in order, total length, the speech chunks and anything the parser didn't understand.
public struct GuideTimeline: Equatable, Sendable {
    public var steps: [GuideStep]
    /// Ambience at the start (the guide's own; `[ambience …]` steps change it).
    public var startAmbience: GuideAmbience
    /// Estimated length in seconds.
    public var duration: Double
    /// Markup that was not understood ("Unknown marker [laugh]").
    public var warnings: [String]

    public init(steps: [GuideStep], startAmbience: GuideAmbience, duration: Double, warnings: [String]) {
        self.steps = steps
        self.startAmbience = startAmbience
        self.duration = duration
        self.warnings = warnings
    }

    /// The speech chunks in order (each is one TTS request).
    public var chunks: [GuideSpeechChunk] {
        steps.compactMap { step in
            if case .speak(let chunk) = step.action { return chunk }
            return nil
        }
    }

    /// Estimated length in whole minutes (at least 1 for a guide with any content).
    public var minutes: Int {
        guard duration > 0, duration.isFinite else { return 0 }
        return max(1, Int((min(duration, 1e9) / 60).rounded()))
    }

    public var wordCount: Int { chunks.map { GuideScript.wordCount($0.text) }.reduce(0, +) }

    /// The step playing at `second` (nil before the start and after the end).
    public func step(at second: Double) -> GuideStep? {
        steps.last { $0.start <= second && second < $0.end }
    }
}

/// The guide markup.
///
/// - Plain sentences are spoken (estimated at ~130 words per minute, a calm narration pace).
/// - `[pause 5s]`, `[pause 1m]`, `[pause 1m30s]`, `[pause]` (2 s): silence.
/// - `[breathe in 4 hold 7 out 8 x4]`: paced breathing, seconds per phase, `x4` rounds (also
///   `in 4 out 6 for 2m`, `in 4 hold 4 out 4 hold 4 x6` for box breathing).
/// - `[bell]`, `[ambience rain]` (any `GuideAmbience`), `[fade out]` / `[fade out 30s]`.
public enum GuideScript {
    public static let defaultWordsPerMinute: Double = 130
    /// ElevenLabs accepts longer texts, but shorter requests fail less and regenerate less after an edit.
    public static let maxChunkCharacters = 2500
    public static let defaultPauseSeconds: Double = 2
    public static let bellSeconds: Double = 4
    public static let fadeOutSeconds: Double = 20
    /// Longest single pause and longest breathing block Serena accepts.
    public static let maxPauseSeconds: Double = 600
    public static let maxBreathingSeconds: Double = 1800

    /// Parses `script` into a timeline.
    public static func timeline(_ script: String, wordsPerMinute: Double = defaultWordsPerMinute,
                                ambience: GuideAmbience = .none) -> GuideTimeline {
        let pace = max(40, min(260, wordsPerMinute))
        var steps: [GuideStep] = []
        var warnings: [String] = []
        var clock = 0.0
        var chunkIndex = 0

        func add(_ action: GuideAction, _ duration: Double) {
            steps.append(GuideStep(action: action, start: clock, duration: duration))
            clock += duration
        }

        func speak(_ text: String) {
            // Pieces without a word ("…" between two markers) would be TTS requests for silence.
            for piece in chunks(text) where wordCount(piece) > 0 {
                add(.speak(GuideSpeechChunk(index: chunkIndex, text: piece)), speechSeconds(piece, wordsPerMinute: pace))
                chunkIndex += 1
            }
        }

        for token in tokens(script) {
            switch token {
            case .text(let text):
                speak(text)
            case .marker(let inner):
                guard let marker = marker(inner) else {
                    warnings.append("Unbekannte Markierung [\(inner)] – weggelassen")
                    continue
                }
                switch marker {
                case .pause(let seconds):
                    if seconds > maxPauseSeconds {
                        warnings.append("[\(inner)] ist länger als 10 Minuten – gekürzt")
                    }
                    let length = min(seconds, maxPauseSeconds)
                    if case .pause? = steps.last?.action {
                        steps[steps.count - 1].duration += length
                        clock += length
                    } else {
                        add(.pause, length)
                    }
                case .breathe(var pattern):
                    if pattern.totalSeconds > maxBreathingSeconds {
                        warnings.append("[\(inner)] dauert länger als 30 Minuten – weniger Runden")
                        pattern.cycles = max(1, Int(maxBreathingSeconds / max(1, pattern.cycleSeconds)))
                    }
                    for cycle in 1...max(1, pattern.cycles) {
                        for (phase, seconds) in pattern.phases {
                            add(.breathe(phase, cycle: cycle, cycles: pattern.cycles), seconds)
                        }
                    }
                case .bell:
                    add(.bell, bellSeconds)
                case .ambience(let sound):
                    add(.ambience(sound), 0)
                case .fadeOut(let seconds):
                    add(.fadeOut, seconds)
                }
            }
        }
        return GuideTimeline(steps: steps, startAmbience: ambience, duration: clock, warnings: warnings)
    }

    /// The spoken words only, markup removed (for a transcript or a quick read).
    public static func plainText(_ script: String) -> String {
        tokens(script).compactMap { token -> String? in
            if case .text(let text) = token { return text }
            return nil
        }
        .joined(separator: " ")
    }

    /// Splits speech into pieces of at most `limit` characters at sentence ends; a sentence that is
    /// longer on its own is split at commas, then between words.
    public static func chunks(_ text: String, limit: Int = maxChunkCharacters) -> [String] {
        let limit = max(1, limit)
        let cleaned = collapse(text)
        guard !cleaned.isEmpty else { return [] }
        guard cleaned.count > limit else { return [cleaned] }
        return pack(sentences(cleaned).flatMap { split($0, limit: limit) }, limit: limit)
    }

    /// Words in `text` (anything between spaces that has a letter or digit).
    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            .count
    }

    /// Estimated speaking time of `text`.
    public static func speechSeconds(_ text: String, wordsPerMinute: Double = defaultWordsPerMinute) -> Double {
        let words = wordCount(text)
        guard words > 0 else { return 0 }
        return Double(words) / max(1, wordsPerMinute) * 60
    }

    /// "5s", "5 s", "1m", "1 min", "1m30s", "1:30", "90", "1.5m", "2,5s" → seconds; nil for anything
    /// else (also negative, "nan" or "inf").
    public static func seconds(_ raw: String) -> Double? {
        let t = raw.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty else { return nil }
        if t.contains(":") {
            let parts = t.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } }),
                  let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
            return m * 60 + s
        }
        var total = 0.0
        var number = ""
        var matched = false
        var index = t.startIndex
        while index < t.endIndex {
            let c = t[index]
            if c.isNumber || c == "." {
                number.append(c)
                index = t.index(after: index)
                continue
            }
            if c == " " {
                index = t.index(after: index)
                continue
            }
            var unit = ""
            while index < t.endIndex, t[index].isLetter {
                unit.append(t[index])
                index = t.index(after: index)
            }
            guard let value = Double(number) else { return nil }
            switch unit {
            case "s", "sec", "secs", "second", "seconds", "sek", "sekunden": total += value
            case "m", "min", "mins", "minute", "minutes", "minuten": total += value * 60
            case "h", "hr", "hour", "hours": total += value * 3600
            default: return nil
            }
            matched = true
            number = ""
        }
        if !number.isEmpty {
            guard let value = Double(number) else { return nil }
            total += value
            matched = true
        }
        return matched && total.isFinite ? total : nil
    }

    /// `in 4 hold 7 out 8 x4` (the words after "breathe"): nil when it isn't a breathing pattern.
    public static func breathPattern(_ raw: String) -> BreathPattern? {
        var words = raw.lowercased().replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if let first = words.first, ["breathe", "breath", "breathing", "atme", "atmen"].contains(first) {
            words.removeFirst()
        }
        var inhale = 0.0, holdIn = 0.0, exhale = 0.0, holdOut = 0.0
        var cycles: Int?
        var total: Double?
        var lastWasOut = false
        var i = 0
        func value(at index: Int) -> Double? {
            guard index < words.count else { return nil }
            return seconds(words[index])
        }
        while i < words.count {
            let word = words[i]
            if word.hasPrefix("x"), let n = Int(word.dropFirst()) {
                cycles = n
                i += 1
                continue
            }
            if word.hasSuffix("x"), let n = Int(word.dropLast()) {
                cycles = n
                i += 1
                continue
            }
            switch word {
            case "in", "inhale", "ein":
                guard let v = value(at: i + 1) else { return nil }
                inhale = v
                lastWasOut = false
                i += 2
            case "hold", "halt", "halten", "pause":
                guard let v = value(at: i + 1) else { return nil }
                if lastWasOut { holdOut = v } else { holdIn = v }
                i += 2
            case "out", "exhale", "aus":
                guard let v = value(at: i + 1) else { return nil }
                exhale = v
                lastWasOut = true
                i += 2
            case "times", "rounds", "cycles", "mal", "breaths":
                i += 1
            case "for", "für":
                guard let v = value(at: i + 1) else { return nil }
                total = v
                i += 2
            default:
                if let n = Int(word), i + 1 < words.count, ["times", "rounds", "cycles", "mal", "breaths"].contains(words[i + 1]) {
                    cycles = n
                    i += 2
                } else {
                    return nil
                }
            }
        }
        // A breath in or out of less than a second is no pace anyone can follow (and would let a
        // pattern fill the timeline with millions of steps).
        guard inhale >= 1, exhale >= 1, [inhale, holdIn, exhale, holdOut].allSatisfy({ $0 >= 0 && $0 <= 30 }) else { return nil }
        var pattern = BreathPattern(inhale: inhale, holdIn: holdIn, exhale: exhale, holdOut: holdOut)
        if let cycles {
            pattern.cycles = max(1, cycles)
        } else if let total {
            // Capped before counting: `timeline` shortens anything over `maxBreathingSeconds` anyway.
            let rounds = (min(total, maxBreathingSeconds * 2) / pattern.cycleSeconds).rounded(.up)
            pattern.cycles = max(1, Int(rounds))
        }
        return pattern
    }

    // MARK: Internals

    enum Token: Equatable {
        case text(String)
        case marker(String)
    }

    enum Marker: Equatable {
        case pause(Double)
        case breathe(BreathPattern)
        case bell
        case ambience(GuideAmbience)
        case fadeOut(Double)
    }

    /// Text and `[markers]` in order; text keeps its sentences, markers are lower-cased and trimmed.
    static func tokens(_ script: String) -> [Token] {
        var result: [Token] = []
        var buffer = ""
        var index = script.startIndex
        func flush() {
            let text = collapse(buffer)
            if !text.isEmpty { result.append(.text(text)) }
            buffer = ""
        }
        while index < script.endIndex {
            let c = script[index]
            if c == "[", let close = script[index...].firstIndex(of: "]") {
                let inner = script[script.index(after: index)..<close]
                if !inner.contains("[") {
                    flush()
                    result.append(.marker(inner.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()))
                    index = script.index(after: close)
                    continue
                }
            }
            buffer.append(c)
            index = script.index(after: index)
        }
        flush()
        return result
    }

    static func marker(_ inner: String) -> Marker? {
        let words = inner.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let head = words.first else { return nil }
        let rest = words.dropFirst().joined(separator: " ")
        switch head {
        case "pause", "silence", "wait", "break", "stille":
            if rest.isEmpty { return .pause(defaultPauseSeconds) }
            guard let value = seconds(rest), value > 0 else { return nil }
            return .pause(value)
        case "breathe", "breath", "breathing":
            return breathPattern(rest).map(Marker.breathe)
        case "bell", "chime", "gong", "glocke":
            return .bell
        case "ambience", "ambient", "sound", "soundscape", "background":
            return GuideAmbience.parse(rest).map(Marker.ambience)
        case "fade", "fadeout", "fade_out":
            var tail = rest
            if tail.hasPrefix("out") { tail = String(tail.dropFirst(3)).trimmingCharacters(in: .whitespaces) }
            if tail.isEmpty { return .fadeOut(fadeOutSeconds) }
            guard let value = seconds(tail), value >= 0 else { return nil }
            return .fadeOut(min(value, 120))
        default:
            return nil
        }
    }

    static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Sentences, each keeping its end mark ("Rest here." "Good…").
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            current.append(c)
            let isEnd = ".!?…".contains(c)
            let nextIsBreak = i + 1 >= chars.count || chars[i + 1] == " "
            if isEnd && nextIsBreak {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { result.append(trimmed) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(rest) }
        return result
    }

    /// A sentence longer than `limit`: at commas first, then between words, then hard.
    static func split(_ sentence: String, limit: Int) -> [String] {
        guard sentence.count > limit else { return [sentence] }
        var clauses: [String] = []
        var current = ""
        for c in sentence {
            current.append(c)
            if c == "," {
                clauses.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { clauses.append(rest) }
        let units = clauses.flatMap { clause -> [String] in
            guard clause.count > limit else { return [clause] }
            return clause.split(separator: " ").flatMap { word -> [String] in
                var pieces: [String] = []
                var remaining = Substring(word)
                while remaining.count > limit {
                    pieces.append(String(remaining.prefix(limit)))
                    remaining = remaining.dropFirst(limit)
                }
                if !remaining.isEmpty { pieces.append(String(remaining)) }
                return pieces
            }
        }
        return pack(units, limit: limit)
    }

    /// Joins pieces with spaces as long as they stay within `limit`.
    static func pack(_ units: [String], limit: Int) -> [String] {
        var result: [String] = []
        var current = ""
        for unit in units {
            if current.isEmpty {
                current = unit
            } else if current.count + 1 + unit.count <= limit {
                current += " " + unit
            } else {
                result.append(current)
                current = unit
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
