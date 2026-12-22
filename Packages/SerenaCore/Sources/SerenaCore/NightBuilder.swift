import Foundation

/// A night read from Apple Health (or another sleep source): one wake-up day, one primary source,
/// a clean hypnogram. Lives on the device only – Health data never goes to iCloud.
public struct HealthNight: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    /// The source the hypnogram comes from (the one with the most of it when episodes of the night were
    /// read from different sources).
    public var source: SleepSource
    /// Every other source that wrote sleep or in-bed time in this night (for "also recorded by …").
    public var otherSources: [SleepSource]
    public var segments: [StageSegment]
    /// The night's one in-bed window, from one source (`inBedOrigin` says which kind), when there is one.
    public var inBedStart: Date?
    public var inBedEnd: Date?
    /// Where the in-bed window comes from; nil without one (and in caches written before Serena chose one
    /// window per night – those are treated like `.device`).
    public var inBedOrigin: InBedOrigin?

    public var id: String { wakeDay }

    public init(wakeDay: String, source: SleepSource, otherSources: [SleepSource] = [], segments: [StageSegment],
                inBedStart: Date? = nil, inBedEnd: Date? = nil, inBedOrigin: InBedOrigin? = nil) {
        self.wakeDay = wakeDay
        self.source = source
        self.otherSources = otherSources
        self.segments = segments
        self.inBedStart = inBedStart
        self.inBedEnd = inBedEnd
        self.inBedOrigin = inBedOrigin
    }

    public var hasStages: Bool { segments.contains { $0.stage.isStaged } }
    public var firstAsleep: Date? { segments.first { $0.stage.isAsleep }?.start }
    public var lastAsleep: Date? { segments.last { $0.stage.isAsleep }?.end }
    public var asleepMinutes: Double { Hypnogram.asleepMinutes(segments) }
}

/// Where a night's in-bed window comes from, in the order Serena trusts it. The diary's lights-out comes
/// between `.tracker` and `.device` (`DayAnalysis.metrics(for:log:)`).
public enum InBedOrigin: String, Codable, Sendable {
    /// The primary source's own "in bed" (an app that tracked the night from lights-out).
    case primary
    /// Another app, ring or band whose "in bed" overlaps the night's sleep.
    case tracker
    /// An Apple device's "in bed" (the iPhone's bedtime) – the diary's times win over it.
    case device

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = InBedOrigin(rawValue: raw) ?? .device
    }
}

/// A night for which a source wrote only "in bed" and no sleep (an older app version, or Health access to
/// in-bed time only). Without sleep time there is no score; the app shows it as an incomplete night.
public struct InBedOnlyNight: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    public var start: Date
    public var end: Date
    /// The source that wrote it (shown by name, "Sleep Cycle").
    public var source: SleepSource

    public var id: String { wakeDay }
    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }

    /// "Für diese Nacht liegt nur die Zeit im Bett vor (Sleep Cycle) – ohne Schlafzeit gibt es keinen
    /// Schlafwert." – the night's own text in every Buddy presence (`BuddyCopy.inBedOnly`). Never copy the
    /// times into the diary: they would sync to iCloud and reach Thalia.
    public var message: String { BuddyCopy.inBedOnly(source: source.displayName) }

    public init(wakeDay: String, start: Date, end: Date, source: SleepSource) {
        self.wakeDay = wakeDay
        self.start = start
        self.end = end
        self.source = source
    }
}

/// A daytime nap (ends between 12:00 and 18:00, or too short and separate from the night).
public struct Nap: Codable, Equatable, Sendable {
    public var day: String
    public var start: Date
    public var end: Date
    public var asleepMinutes: Double
    public var source: String

    public init(day: String, start: Date, end: Date, asleepMinutes: Double, source: String) {
        self.day = day
        self.start = start
        self.end = end
        self.asleepMinutes = asleepMinutes
        self.source = source
    }
}

/// Groups sleep samples into nights (by wake-up day) and naps.
///
/// Sources are never mixed inside one sleep episode: each episode is read from one primary source
/// (`Hypnogram.primarySource`, with its coverage rule), and a night joins the episodes of its wake day.
/// The in-bed window also comes from one source: the primary's own, else an app, ring or band that tracked
/// the same sleep, else an Apple device's (the diary's lights-out beats that one, see `DayAnalysis`).
public enum NightBuilder {
    /// Samples further apart than this belong to different sleep episodes.
    public static let episodeGap: TimeInterval = 90 * 60
    /// A late riser's sleep that ends after 12:00 still counts as the night when it began 18:00–06:00 and
    /// lasted this long.
    public static let lateNightMinimumMinutes: Double = 180
    /// An in-bed window counts only when it starts at most this long before the first minute asleep (and
    /// ends at most this long after the last), the same tolerance as the diary's times.
    public static var inBedTolerance: TimeInterval { DayAnalysis.diaryTolerance }

    public struct Result: Equatable, Sendable {
        public var nights: [HealthNight]
        public var naps: [Nap]
        /// Wake days without a night for which a source wrote only "in bed" (no score).
        public var inBedOnly: [InBedOnlyNight]
    }

    public static func build(_ samples: [SleepSample], sources: [SleepSource], priority: [String] = [],
                             ignored: Set<String> = [], clock: DayClock) -> Result {
        let usable = samples.filter { $0.end > $0.start && !ignored.contains($0.source) }
        let sourceByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func source(_ id: String) -> SleepSource { sourceByID[id] ?? SleepSource(id: id, name: id, kind: .app) }

        // 1. Episodes: samples (any source) chained while the gaps stay short.
        let sorted = usable.sorted { $0.start < $1.start }
        var episodes: [[SleepSample]] = []
        var current: [SleepSample] = []
        var currentEnd = Date.distantPast
        for s in sorted {
            if !current.isEmpty, s.start > currentEnd.addingTimeInterval(episodeGap) {
                episodes.append(current)
                current = []
            }
            current.append(s)
            currentEnd = max(currentEnd, s.end)
            if current.count == 1 { currentEnd = s.end }
        }
        if !current.isEmpty { episodes.append(current) }

        // 2. Each episode is part of a night (of its wake-up day), a nap, or – with only "in bed" – a
        //    candidate for an in-bed-only night.
        var nightEpisodes: [String: [[SleepSample]]] = [:]
        var inBedOnly: [String: InBedOnlyNight] = [:]
        var naps: [Nap] = []
        for episode in episodes {
            let asleep = episode.filter { $0.stage.isAsleep }
            guard let end = asleep.map(\.end).max(), let start = asleep.map(\.start).min() else {
                if let candidate = inBedOnlyNight(episode, sources: sourceByID, priority: priority, clock: clock),
                   candidate.minutes > (inBedOnly[candidate.wakeDay]?.minutes ?? 0) {
                    inBedOnly[candidate.wakeDay] = candidate
                }
                continue
            }
            let minutes = Hypnogram.asleepMinutes(Hypnogram.timeline(asleep))
            if let day = wakeDay(start: start, end: end, asleepMinutes: minutes, clock: clock) {
                nightEpisodes[day, default: []].append(episode)
            } else {
                naps.append(Nap(day: clock.day(end), start: start, end: end, asleepMinutes: minutes,
                                source: asleep.first?.source ?? ""))
            }
        }

        // 3. Per night: each episode's primary hypnogram, joined; one in-bed window.
        var nights: [HealthNight] = []
        for (day, dayEpisodes) in nightEpisodes {
            var segments: [StageSegment] = []
            var primaryMinutes: [String: Double] = [:]
            for episode in dayEpisodes.sorted(by: { ($0.first?.start ?? .distantPast) < ($1.first?.start ?? .distantPast) }) {
                guard let primary = Hypnogram.primarySource(episode, sources: sources, priority: priority,
                                                            ignored: ignored) else { continue }
                let own = Hypnogram.timeline(episode.filter { $0.source == primary }).filter { $0.stage != .inBed }
                segments += own
                primaryMinutes[primary, default: 0] += Hypnogram.asleepMinutes(own)
            }
            segments = trimmedAwake(segments.sorted { $0.start < $1.start })
            guard let main = primaryMinutes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) })?.key,
                  let firstAsleep = segments.first(where: { $0.stage.isAsleep })?.start,
                  let lastAsleep = segments.last(where: { $0.stage.isAsleep })?.end
            else { continue }
            let list = dayEpisodes.flatMap { $0 }
            let window = inBedWindow(list, primaries: Set(primaryMinutes.keys), sleep: firstAsleep...lastAsleep,
                                     sources: sourceByID, priority: priority)
            let others = Set(list.map(\.source)).subtracting([main]).sorted().map(source)
            nights.append(HealthNight(
                wakeDay: day,
                source: source(main),
                otherSources: others,
                segments: segments,
                inBedStart: window?.start,
                inBedEnd: window?.end,
                inBedOrigin: window?.origin
            ))
        }
        let nightDays = Set(nights.map(\.wakeDay))
        return Result(nights: nights.sorted { $0.wakeDay < $1.wakeDay }, naps: naps.sorted { $0.start < $1.start },
                      inBedOnly: inBedOnly.values.filter { !nightDays.contains($0.wakeDay) }.sorted { $0.wakeDay < $1.wakeDay })
    }

    /// The night's one in-bed window: the primary's own "in bed", else that of an app, ring or band whose
    /// "in bed" overlaps the sleep, else an Apple device's. A window counts only when it overlaps the sleep
    /// and starts at most `inBedTolerance` before the first minute asleep; an end more than that after the
    /// last minute asleep is left out.
    static func inBedWindow(_ samples: [SleepSample], primaries: Set<String>, sleep: ClosedRange<Date>,
                            sources: [String: SleepSource], priority: [String])
        -> (start: Date, end: Date?, origin: InBedOrigin)? {
        let inBed = Dictionary(grouping: samples.filter { $0.stage == .inBed }, by: \.source)
        func origin(_ id: String) -> InBedOrigin {
            if primaries.contains(id) { return .primary }
            switch sources[id]?.kind ?? .app {
            case .app, .ring, .band: return .tracker
            case .appleWatch, .iPhone, .serena: return .device
            }
        }
        let ranked = inBed.keys.sorted { a, b in
            let oa = order(origin(a)), ob = order(origin(b))
            if oa != ob { return oa < ob }
            let pa = priority.firstIndex(of: a) ?? Int.max, pb = priority.firstIndex(of: b) ?? Int.max
            if pa != pb { return pa < pb }
            let ra = sources[a]?.kind.defaultRank ?? SourceKind.app.defaultRank
            let rb = sources[b]?.kind.defaultRank ?? SourceKind.app.defaultRank
            if ra != rb { return ra < rb }
            return a < b
        }
        for id in ranked {
            guard let pieces = inBed[id], let start = pieces.map(\.start).min(), let end = pieces.map(\.end).max(),
                  start < sleep.upperBound, end > sleep.lowerBound,
                  sleep.lowerBound.timeIntervalSince(start) <= inBedTolerance
            else { continue }
            let keptEnd = end.timeIntervalSince(sleep.upperBound) <= inBedTolerance ? end : nil
            return (start, keptEnd, origin(id))
        }
        return nil
    }

    private static func order(_ origin: InBedOrigin) -> Int {
        switch origin {
        case .primary: 0
        case .tracker: 1
        case .device: 2
        }
    }

    /// An episode with only "in bed" as an in-bed-only night of its wake day (nil when it is daytime).
    /// The source is chosen like a primary: `priority`, then kind, then the most time in bed.
    static func inBedOnlyNight(_ episode: [SleepSample], sources: [String: SleepSource], priority: [String],
                               clock: DayClock) -> InBedOnlyNight? {
        let bySource = Dictionary(grouping: episode.filter { $0.stage == .inBed }, by: \.source)
        let minutes = bySource.mapValues { Hypnogram.timeline($0).map(\.minutes).reduce(0, +) }.filter { $0.value >= 1 }
        let chosen = priority.first { minutes[$0] != nil } ?? minutes.keys.sorted { a, b in
            let ra = sources[a]?.kind.defaultRank ?? SourceKind.app.defaultRank
            let rb = sources[b]?.kind.defaultRank ?? SourceKind.app.defaultRank
            if ra != rb { return ra < rb }
            if minutes[a]! != minutes[b]! { return minutes[a]! > minutes[b]! }
            return a < b
        }.first
        guard let id = chosen, let pieces = bySource[id], let start = pieces.map(\.start).min(),
              let end = pieces.map(\.end).max(),
              let day = wakeDay(start: start, end: end, asleepMinutes: minutes[id] ?? 0, clock: clock)
        else { return nil }
        return InBedOnlyNight(wakeDay: day, start: start, end: end,
                              source: sources[id] ?? SleepSource(id: id, name: id, kind: .app))
    }

    /// The wake day of an episode, or nil for a nap.
    static func wakeDay(start: Date, end: Date, asleepMinutes: Double, clock: DayClock) -> String? {
        if let day = clock.wakeDay(forNightEndingAt: end) { return day }
        let startHour = clock.hour(start)
        let beganAtNight = startHour >= DayClock.nightStartHour || startHour < 6
        if beganAtNight && asleepMinutes >= lateNightMinimumMinutes { return clock.day(end) }
        return nil
    }

    /// Long awake stretches before the first or after the last sleep belong to the evening/morning, not the night.
    static func trimmedAwake(_ segments: [StageSegment]) -> [StageSegment] {
        var s = segments
        while let first = s.first, !first.stage.isAsleep, first.minutes > 60 { s.removeFirst() }
        while let last = s.last, !last.stage.isAsleep, last.minutes > 60 { s.removeLast() }
        return s
    }
}
