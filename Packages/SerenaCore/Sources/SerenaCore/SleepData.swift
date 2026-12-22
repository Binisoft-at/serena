import Foundation

/// Sleep stages as Apple Health stores them (HKCategoryValueSleepAnalysis), plus Serena's own.
public enum SleepStage: String, Codable, CaseIterable, Sendable {
    case awake
    case rem
    case core
    case deep
    /// Asleep, stage unknown (older watches, iPhone-only apps, Serena's own diary).
    case asleep
    /// In bed, not necessarily asleep (the iPhone's bedtime, some apps).
    case inBed

    public var isAsleep: Bool {
        switch self {
        case .rem, .core, .deep, .asleep: true
        case .awake, .inBed: false
        }
    }

    /// Stages that come from a staging algorithm (Apple Watch, some rings and bands).
    public var isStaged: Bool { self == .rem || self == .core || self == .deep }

    public var title: String {
        switch self {
        case .awake: "Wach"
        case .rem: "REM-Schlaf"
        case .core: "Kernschlaf"
        case .deep: "Tiefschlaf"
        case .asleep: "Schlaf"
        case .inBed: "Im Bett"
        }
    }

    /// Row in a hypnogram, top to bottom: awake 0, REM 1, core 2, deep 3 (unknown asleep sits with core).
    public var row: Int {
        switch self {
        case .awake, .inBed: 0
        case .rem: 1
        case .core, .asleep: 2
        case .deep: 3
        }
    }

    /// Which stage wins where samples of one source overlap: a real stage beats "asleep", which beats "in bed".
    var specificity: Int {
        switch self {
        case .deep, .rem, .core, .awake: 3
        case .asleep: 2
        case .inBed: 1
        }
    }

    /// Lenient decoding: unknown values become "asleep".
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SleepStage(rawValue: raw) ?? .asleep
    }
}

/// What kind of device or app a source is – decides the default priority.
public enum SourceKind: String, Codable, Sendable, CaseIterable {
    case appleWatch
    case iPhone
    case ring
    case band
    case app
    case serena

    public var title: String {
        switch self {
        case .appleWatch: "Apple Watch"
        case .iPhone: "iPhone"
        case .ring: "Ring"
        case .band: "Armband"
        case .app: "App"
        case .serena: "Serena"
        }
    }

    /// Default rank (lower = preferred): the watch measures heart and motion on the wrist all night.
    public var defaultRank: Int {
        switch self {
        case .appleWatch: 0
        case .ring: 1
        case .band: 2
        case .app: 3
        case .serena: 4
        case .iPhone: 5
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SourceKind(rawValue: raw) ?? .app
    }

    /// A best guess from a Health source's bundle id and name ("com.apple.health.<uuid>" is a watch or iPhone).
    public static func guess(bundleID: String, name: String, productType: String? = nil) -> SourceKind {
        let id = bundleID.lowercased()
        let n = name.lowercased()
        if let product = productType?.lowercased() {
            if product.hasPrefix("watch") { return .appleWatch }
            if product.hasPrefix("iphone") { return .iPhone }
        }
        if id.hasPrefix("com.apple.health") || id == "com.apple.sleep" {
            if n.contains("watch") { return .appleWatch }
            if n.contains("iphone") { return .iPhone }
            return .appleWatch
        }
        if id.hasPrefix("at.binisoft.serena") { return .serena }
        if n.contains("oura") || id.contains("oura") || n.contains("ring") { return .ring }
        if n.contains("whoop") || id.contains("whoop") || n.contains("fitbit") || n.contains("garmin") { return .band }
        return .app
    }
}

/// A sleep data source (an Apple Health source: the watch, the iPhone, an app).
public struct SleepSource: Codable, Hashable, Sendable, Identifiable {
    /// Bundle identifier (Health) or "serena".
    public var id: String
    public var name: String
    public var kind: SourceKind

    public init(id: String, name: String, kind: SourceKind) {
        self.id = id
        self.name = name
        self.kind = kind
    }
}

/// One sleep sample: a stage over a time span, from one source.
public struct SleepSample: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    /// `SleepSource.id`
    public var source: String

    public init(start: Date, end: Date, stage: SleepStage, source: String) {
        self.start = start
        self.end = end
        self.stage = stage
        self.source = source
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

/// A stretch of one stage in a night's hypnogram (no overlaps, in time order).
public struct StageSegment: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage

    public init(start: Date, end: Date, stage: SleepStage) {
        self.start = start
        self.end = end
        self.stage = stage
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

/// Turns overlapping samples into one clean timeline.
public enum Hypnogram {
    /// One source's samples as a timeline without overlaps: where samples overlap the more specific stage
    /// wins (deep/REM/core/awake over "asleep" over "in bed"); touching segments of one stage are joined.
    public static func timeline(_ samples: [SleepSample]) -> [StageSegment] {
        let valid = samples.filter { $0.end > $0.start }
        guard !valid.isEmpty else { return [] }
        var bounds = Set<Date>()
        for s in valid {
            bounds.insert(s.start)
            bounds.insert(s.end)
        }
        let points = bounds.sorted()
        var result: [StageSegment] = []
        let sorted = valid.sorted { $0.start < $1.start }
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            var best: SleepSample?
            for s in sorted {
                if s.start > a { break }
                guard s.end >= b else { continue }
                if best == nil || s.stage.specificity > best!.stage.specificity
                    || (s.stage.specificity == best!.stage.specificity && s.start > best!.start) {
                    best = s
                }
            }
            guard let best else { continue }
            if var last = result.last, last.stage == best.stage, last.end == a {
                last.end = b
                result[result.count - 1] = last
            } else {
                result.append(StageSegment(start: a, end: b, stage: best.stage))
            }
        }
        return result
    }

    /// Minutes asleep in a timeline.
    public static func asleepMinutes(_ segments: [StageSegment]) -> Double {
        segments.filter { $0.stage.isAsleep }.map(\.minutes).reduce(0, +)
    }

    /// Picks the source a night is read from: the first source in `priority` that has asleep data in the
    /// night, else the one with real stages and the most sleep, else the one with the most sleep.
    public static func primarySource(_ samples: [SleepSample], sources: [SleepSource], priority: [String],
                                     ignored: Set<String> = []) -> String? {
        let usable = samples.filter { !ignored.contains($0.source) }
        let bySource = Dictionary(grouping: usable, by: \.source)
        let asleep = bySource.mapValues { asleepMinutes(timeline($0)) }.filter { $0.value >= 1 }
        guard !asleep.isEmpty else { return nil }
        for id in priority where asleep[id] != nil { return id }
        let kinds = Dictionary(sources.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
        func staged(_ id: String) -> Bool { bySource[id]?.contains { $0.stage.isStaged } ?? false }
        return asleep.keys.sorted { a, b in
            let sa = staged(a), sb = staged(b)
            if sa != sb { return sa }
            let ra = kinds[a]?.defaultRank ?? SourceKind.app.defaultRank
            let rb = kinds[b]?.defaultRank ?? SourceKind.app.defaultRank
            if ra != rb { return ra < rb }
            if asleep[a]! != asleep[b]! { return asleep[a]! > asleep[b]! }
            return a < b
        }.first
    }
}
