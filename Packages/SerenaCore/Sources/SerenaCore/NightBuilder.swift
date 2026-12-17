import Foundation

/// A night read from Apple Health (or another sleep source): one wake-up day, one primary source,
/// a clean hypnogram. Lives on the device only – Health data never goes to iCloud.
public struct HealthNight: Codable, Equatable, Sendable, Identifiable {
    public var wakeDay: String
    /// The source the hypnogram comes from.
    public var source: SleepSource
    /// Every source that had sleep in this night (for "also recorded by …").
    public var otherSources: [SleepSource]
    public var segments: [StageSegment]
    /// In bed from another source (the iPhone's bedtime), when there is one.
    public var inBedStart: Date?
    public var inBedEnd: Date?

    public var id: String { wakeDay }

    public init(wakeDay: String, source: SleepSource, otherSources: [SleepSource] = [], segments: [StageSegment],
                inBedStart: Date? = nil, inBedEnd: Date? = nil) {
        self.wakeDay = wakeDay
        self.source = source
        self.otherSources = otherSources
        self.segments = segments
        self.inBedStart = inBedStart
        self.inBedEnd = inBedEnd
    }

    public var hasStages: Bool { segments.contains { $0.stage.isStaged } }
    public var firstAsleep: Date? { segments.first { $0.stage.isAsleep }?.start }
    public var lastAsleep: Date? { segments.last { $0.stage.isAsleep }?.end }
    public var asleepMinutes: Double { Hypnogram.asleepMinutes(segments) }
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
public enum NightBuilder {
    /// Samples further apart than this belong to different sleep episodes.
    public static let episodeGap: TimeInterval = 90 * 60
    /// A late riser's sleep that ends after 12:00 still counts as the night when it began 18:00–06:00 and
    /// lasted this long.
    public static let lateNightMinimumMinutes: Double = 180

    public struct Result: Equatable, Sendable {
        public var nights: [HealthNight]
        public var naps: [Nap]
    }

    public static func build(_ samples: [SleepSample], sources: [SleepSource], priority: [String] = [],
                             ignored: Set<String> = [], clock: DayClock) -> Result {
        let usable = samples.filter { $0.end > $0.start && !ignored.contains($0.source) }
        let sourceByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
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

        // 2. Each episode is a night (of its wake-up day) or a nap.
        var nightSamples: [String: [SleepSample]] = [:]
        var naps: [Nap] = []
        for episode in episodes {
            let asleep = episode.filter { $0.stage.isAsleep }
            guard let end = asleep.map(\.end).max(), let start = asleep.map(\.start).min() else { continue }
            let minutes = Hypnogram.asleepMinutes(Hypnogram.timeline(asleep))
            if let day = wakeDay(start: start, end: end, asleepMinutes: minutes, clock: clock) {
                nightSamples[day, default: []] += episode
            } else {
                naps.append(Nap(day: clock.day(end), start: start, end: end, asleepMinutes: minutes,
                                source: asleep.first?.source ?? ""))
            }
        }

        // 3. Per night: the primary source's hypnogram, plus in-bed times from any source.
        var nights: [HealthNight] = []
        for (day, list) in nightSamples {
            guard let primary = Hypnogram.primarySource(list, sources: sources, priority: priority, ignored: ignored)
            else { continue }
            let own = list.filter { $0.source == primary }
            let segments = Hypnogram.timeline(own).filter { $0.stage != .inBed }
            guard !segments.isEmpty else { continue }
            let inBed = list.filter { $0.stage == .inBed }
            let others = Set(list.map(\.source)).subtracting([primary]).sorted()
                .map { sourceByID[$0] ?? SleepSource(id: $0, name: $0, kind: .app) }
            nights.append(HealthNight(
                wakeDay: day,
                source: sourceByID[primary] ?? SleepSource(id: primary, name: primary, kind: .app),
                otherSources: others,
                segments: trimmedAwake(segments),
                inBedStart: inBed.map(\.start).min(),
                inBedEnd: inBed.map(\.end).max()
            ))
        }
        return Result(nights: nights.sorted { $0.wakeDay < $1.wakeDay }, naps: naps.sorted { $0.start < $1.start })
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
