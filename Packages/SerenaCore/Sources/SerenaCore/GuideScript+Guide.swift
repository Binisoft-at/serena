import Foundation

// The guide record and its vocabularies (kind, ambience); the script itself is parsed by
// `GuideScript`.

/// What a guide is for (the Library groups by it).
public enum GuideKind: String, Codable, CaseIterable, Sendable {
    case windDown = "wind_down"
    case sleepStory = "sleep_story"
    case breathing
    case bodyScan = "body_scan"
    case morning
    case nap

    public var title: String {
        switch self {
        case .windDown: "Abendroutine"
        case .sleepStory: "Einschlafgeschichte"
        case .breathing: "Atemübung"
        case .bodyScan: "Body-Scan"
        case .morning: "Morgen"
        case .nap: "Nickerchen"
        }
    }

    public var symbol: String {
        switch self {
        case .windDown: "moon.stars.fill"
        case .sleepStory: "book.closed.fill"
        case .breathing: "wind"
        case .bodyScan: "figure.mind.and.body"
        case .morning: "sunrise.fill"
        case .nap: "powersleep"
        }
    }

    /// Lenient: "Body scan", "body-scan", "story", "breath" …
    public static func parse(_ raw: String) -> GuideKind? {
        let key = SerenaValue.token(raw)
        if let kind = GuideKind(rawValue: key) { return kind }
        switch key {
        case "winddown", "evening", "relax", "relaxation", "unwind": return .windDown
        case "story", "sleepstory", "stories", "bedtime_story": return .sleepStory
        case "breath", "breathe", "breathwork": return .breathing
        case "bodyscan", "scan", "body": return .bodyScan
        case "wake", "wake_up", "wakeup", "morning_routine": return .morning
        case "power_nap", "napping", "rest": return .nap
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = GuideKind.parse(raw) ?? .windDown
    }
}

/// Background sound under a guide (played by the app; `none` = silence).
public enum GuideAmbience: String, Codable, CaseIterable, Sendable {
    case rain
    case ocean
    case brownNoise = "brown_noise"
    case pinkNoise = "pink_noise"
    case forest
    case fire
    case none

    public var title: String {
        switch self {
        case .rain: "Regen"
        case .ocean: "Meer"
        case .brownNoise: "Braunes Rauschen"
        case .pinkNoise: "Rosa Rauschen"
        case .forest: "Wald"
        case .fire: "Kaminfeuer"
        case .none: "Ohne"
        }
    }

    public static func parse(_ raw: String) -> GuideAmbience? {
        let key = SerenaValue.token(raw)
        if let ambience = GuideAmbience(rawValue: key) { return ambience }
        switch key {
        case "brown", "brownnoise": return .brownNoise
        case "pink", "pinknoise", "noise", "white_noise": return .pinkNoise
        case "sea", "waves", "beach": return .ocean
        case "woods", "birds", "nature": return .forest
        case "fireplace", "campfire", "crackling_fire": return .fire
        case "rainfall", "rain_storm", "storm": return .rain
        case "off", "silence", "nothing", "no": return GuideAmbience.none
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = GuideAmbience.parse(raw) ?? .none
    }
}

/// An audio guide (value of the synced `Guide` record; built-in ones in `BuiltInGuides`).
public struct SleepGuide: Codable, Equatable, Sendable, Identifiable {
    /// Stable key ("body-scan-sleep"); re-importing it updates the guide.
    public var key: String
    public var title: String
    public var kind: GuideKind
    /// "" = the default voice from Settings, "apple" = an Apple voice, anything else = an ElevenLabs voice id.
    public var voice: String
    public var ambience: GuideAmbience
    /// The intended length in minutes, as written (the timeline has the estimate).
    public var durationMinutes: Int?
    /// The script with markup (`GuideScript`).
    public var script: String

    public var id: String { key }

    public init(key: String, title: String, kind: GuideKind = .windDown, voice: String = "",
                ambience: GuideAmbience = .none, durationMinutes: Int? = nil, script: String) {
        self.key = key
        self.title = title
        self.kind = kind
        self.voice = voice
        self.ambience = ambience
        self.durationMinutes = durationMinutes
        self.script = script
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, kind, voice, ambience, durationMinutes, script
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        kind = (try? c.decodeIfPresent(GuideKind.self, forKey: .kind)) ?? .windDown
        voice = (try? c.decodeIfPresent(String.self, forKey: .voice)) ?? ""
        ambience = (try? c.decodeIfPresent(GuideAmbience.self, forKey: .ambience)) ?? GuideAmbience.none
        durationMinutes = (try? c.decodeIfPresent(Int.self, forKey: .durationMinutes)) ?? nil
        script = (try? c.decodeIfPresent(String.self, forKey: .script)) ?? ""
    }

    /// An Apple voice speaks it (`voice` = "apple").
    public var usesAppleVoice: Bool { SerenaValue.token(voice) == "apple" }

    /// The ElevenLabs voice id written for this guide; nil = the default voice or an Apple voice.
    public var elevenLabsVoiceID: String? {
        let trimmed = voice.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || usesAppleVoice ? nil : trimmed
    }

    /// The playable timeline (speech, pauses, breathing, bells, ambience), starting with `ambience`.
    public func timeline(wordsPerMinute: Double = GuideScript.defaultWordsPerMinute) -> GuideTimeline {
        GuideScript.timeline(script, wordsPerMinute: wordsPerMinute, ambience: ambience)
    }
}
