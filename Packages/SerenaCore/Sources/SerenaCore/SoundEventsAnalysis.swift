import Foundation

/// Turns a night's classifier results and loudness into a `NightSoundReport`. Deterministic and cheap: one
/// pass over sorted data plus a few sorts – fine for 8 h of 100-ms loudness frames on an iPhone in the morning.
///
/// - Classifier windows of a kind become *detections* (windows ≤ 1.5 s apart: one snore, one cough), detections
///   become *events* (per-kind merge gap: a snoring episode, a coughing fit; "other" labels merge per label),
///   then the rule's minimum duration, minimum detections and maximum duration apply. Talking that goes on too
///   long, pauses of up to 30 s included, is media (a TV, a podcast) and dropped as a whole; snoring heard
///   without a break counts one snore per breath.
/// - The room's quiet level (L90 in acoustics) is the 10th percentile of each 5-minute block (the night's
///   10th percentile for blocks with few frames). Levels are compared against it, never as absolute dB – a
///   phone microphone isn't calibrated (Kardous & Shaw 2014, JASA-EL, on smartphone sound meters). dB values are
///   averaged as energy (Leq = 10·log10(mean 10^(L/10))), never arithmetically.
/// - An event's loudness is measured while its detections sound, not over the pauses between them – a
///   snoring episode is as loud as its snores.
/// - A loud noise is ≥ 15 dB above the quiet level for ≥ 0.2 s; a noise mostly inside snoring, coughing or
///   talking is that sound, a noise during an "other" sound takes its label ("dog_bark").
/// - Everything is limited to the recorded span; interruptions (`gaps`) don't count as recorded time. Levels
///   that aren't finite numbers and digital silence (≤ −160 dBFS: no sound came in at all) are skipped – they
///   would drag the quiet level down and make the room itself a "loud noise".
/// - Event ids are unique within the report (a second event with the same kind and start gets "-2").
public enum NightSoundAnalyzer {
    /// Levels at or below this (dBFS; `AVAudioRecorder`'s metering floor, and what an RMS of 0 clamps to) are
    /// digital silence – an interrupted microphone, not a quiet room (a real one reads about −100 or more).
    public static let silenceDBFS = -160.0

    public static func analyze(observations: [SoundObservation], loudness: [LoudnessSample], from start: Date,
                               to end: Date, gaps: [DateInterval] = [],
                               settings: NightSoundSettings = .standard) -> NightSoundReport {
        let end = max(start, end)
        let levels = loudness
            .filter { $0.time >= start && $0.time <= end && $0.dbfs.isFinite && $0.dbfs > silenceDBFS }
            .sorted { $0.time < $1.time }
        let floor = NoiseFloor(levels, settings: settings)
        let classified = classifiedEvents(observations, from: start, to: end, settings: settings)
        // Unique ids before the noises absorb "other" events by id.
        var events = uniqueIDs(classified.events
            .map { withLoudness($0.event, spans: $0.spans, levels: levels, floor: floor, settings: settings) })
        events = reconciled(events, noises: loudNoises(levels, floor: floor, settings: settings),
                            bodySpans: classified.bodySpans)
        events.sort { ($0.start, $0.kind.rawValue, $0.label) < ($1.start, $1.kind.rawValue, $1.label) }
        events = uniqueIDs(events)

        var light = 0.0, loud = 0.0, epic = 0.0, unmeasured = 0.0
        for snore in events where snore.kind == .snoring {
            let minutes = snore.duration / 60
            switch snore.intensity {
            case .light?: light += minutes
            case .loud?: loud += minutes
            case .epic?: epic += minutes
            case nil: unmeasured += minutes
            }
        }
        let recordedMinutes = recordedSeconds(from: start, to: end, gaps: gaps) / 60
        let snoreMinutes = light + loud + epic + unmeasured
        return NightSoundReport(
            start: start, end: end, recordedMinutes: round1(recordedMinutes), events: events,
            snoreMinutes: round1(snoreMinutes),
            snorePercent: recordedMinutes > 0 ? round1(min(100, snoreMinutes / recordedMinutes * 100)) : 0,
            lightSnoreMinutes: round1(light), loudSnoreMinutes: round1(loud), epicSnoreMinutes: round1(epic),
            snoreScore: snoreScore(lightMinutes: light + unmeasured, loudMinutes: loud, epicMinutes: epic,
                                   recordedMinutes: recordedMinutes),
            noiseFloorDBFS: floor.night.map(round1), leqDBFS: energyMean(levels.map(\.dbfs)).map(round1),
            loudest: loudestMoments(levels, floor: floor, events: events, settings: settings),
            bins: bins(from: start, to: end, events: events, levels: levels, settings: settings),
            clipEventIDs: clipEventIDs(events, perKind: settings.clipsPerKind, maxTotal: settings.maxClips))
    }

    /// Serena's snore score, 0–100: intensity-weighted snoring time (light ×1, loud ×2, epic ×3 – the
    /// intensity × duration idea of snore apps' scores, as Serena's own bounded formula) as a share of the most
    /// possible (a whole night of epic snoring), square-rooted so short snoring still shows:
    /// score = 100 · √((light + 2·loud + 3·epic) / (3 · recorded minutes)).
    /// 24 light minutes in 8 h → 13; 47 loud minutes → 26; 2 loud hours → 41; a whole night epic → 100.
    public static func snoreScore(lightMinutes: Double, loudMinutes: Double, epicMinutes: Double,
                                  recordedMinutes: Double) -> Int {
        guard recordedMinutes > 0 else { return 0 }
        let weighted = max(0, lightMinutes) + 2 * max(0, loudMinutes) + 3 * max(0, epicMinutes)
        let share = min(1, weighted / (3 * recordedMinutes))
        return Int((100 * share.squareRoot()).rounded())
    }

    /// Events in report order with unique ids: a repeated id gets "-2", "-3", … (two "other" labels heard in the
    /// same window start at the same moment).
    static func uniqueIDs(_ events: [NightSoundEvent]) -> [NightSoundEvent] {
        var seen = Set<String>()
        return events.map { event in
            var e = event
            var n = 1
            while seen.contains(e.id) {
                n += 1
                e.id = event.id + "-\(n)"
            }
            seen.insert(e.id)
            return e
        }
    }

    /// Seconds of the span [from, to] not covered by gaps (overlapping gaps count once).
    static func recordedSeconds(from start: Date, to end: Date, gaps: [DateInterval]) -> Double {
        var total = max(0, end.timeIntervalSince(start))
        var coveredUntil = start
        for gap in gaps.sorted(by: { $0.start < $1.start }) {
            let from = max(gap.start, coveredUntil, start)
            let to = min(gap.end, end)
            if to > from { total -= to.timeIntervalSince(from) }
            coveredUntil = max(coveredUntil, min(gap.end, end))
        }
        return max(0, total)
    }

    // MARK: Events

    private struct Detection {
        var start: Date
        var end: Date
        var peak: Double
        var sum: Double
        var windows: Int
        var labels: [String: Double]
        var spans: [SoundSpan]

        init(_ o: SoundObservation, start: Date, end: Date) {
            self.start = start
            self.end = end
            peak = o.confidence
            sum = o.confidence
            windows = 1
            labels = [o.label: o.confidence]
            spans = [(start, end)]
        }

        /// Adds a later detection; `join` extends the last span (the same sound), else a new span starts.
        mutating func add(_ other: Detection, join: Bool) {
            if join, let last = spans.last {
                spans[spans.count - 1] = (last.start, max(last.end, other.end))
            } else {
                spans += other.spans
            }
            end = max(end, other.end)
            peak = max(peak, other.peak)
            sum += other.sum
            windows += other.windows
            labels.merge(other.labels, uniquingKeysWith: +)
        }
    }

    typealias SoundSpan = (start: Date, end: Date)

    /// Classifier windows → events (not yet with loudness) with the spans in which each sound was on, and the
    /// spans of every body-sound detection – also of those that didn't make an event (a single snore), but not of
    /// talking too long to be sleep talking.
    static func classifiedEvents(_ observations: [SoundObservation], from start: Date, to end: Date,
                                 settings: NightSoundSettings)
        -> (events: [(event: NightSoundEvent, spans: [SoundSpan])], bodySpans: [SoundSpan]) {
        var groups: [String: (kind: NightSoundKind, items: [SoundObservation])] = [:]
        for o in observations where o.duration.isFinite && o.duration >= 0 && o.end > start && o.time < end {
            guard let kind = NightSoundKind.kind(forLabel: o.label, ignored: settings.ignoredLabels),
                  o.confidence >= settings.rule(for: kind).minConfidence else { continue }
            let key = kind == .other ? "other|" + o.label : kind.rawValue
            groups[key, default: (kind, [])].items.append(o)
        }
        var result: [(event: NightSoundEvent, spans: [SoundSpan])] = []
        var bodySpans: [SoundSpan] = []
        for key in groups.keys.sorted() {
            guard let group = groups[key] else { continue }
            let rule = settings.rule(for: group.kind)
            var detections: [Detection] = []
            for o in group.items.sorted(by: { ($0.time, $0.label) < ($1.time, $1.label) }) {
                let d = Detection(o, start: max(o.time, start), end: min(o.end, end))
                if let last = detections.last, d.start.timeIntervalSince(last.end) <= rule.joinGap {
                    detections[detections.count - 1].add(d, join: true)
                } else {
                    detections.append(d)
                }
            }
            if let maxDuration = rule.maxDuration {
                detections = withoutMedia(detections, maxDuration: maxDuration,
                                          gap: max(rule.mergeGap, rule.maxDurationGap ?? rule.mergeGap))
            }
            // How many sounds a detection stands for (a run of snores heard as one: one per breath).
            func sounds(_ d: Detection) -> Int {
                guard let per = rule.secondsPerDetection, per > 0 else { return 1 }
                return max(1, Int(min(1e6, (d.end.timeIntervalSince(d.start) / per).rounded(.down))))
            }
            var merged: [(event: Detection, count: Int)] = []
            for d in detections {
                if let last = merged.last, d.start.timeIntervalSince(last.event.end) <= rule.mergeGap {
                    merged[merged.count - 1].event.add(d, join: false)
                    merged[merged.count - 1].count += sounds(d)
                } else {
                    merged.append((d, sounds(d)))
                }
            }
            for (d, count) in merged {
                let duration = d.end.timeIntervalSince(d.start)
                let notTooLong = duration <= (rule.maxDuration ?? .infinity)
                // Body sounds count even when too few or too short for an event; too long is media (a TV).
                if group.kind.isBodySound && notTooLong { bodySpans += d.spans }
                guard count >= rule.minDetections, duration >= rule.minDuration, notTooLong else { continue }
                let label = d.labels.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
                let event = NightSoundEvent(kind: group.kind, label: label, start: d.start, end: d.end, detections: count,
                                            peakConfidence: round3(d.peak), meanConfidence: round3(d.sum / Double(d.windows)))
                result.append((event, d.spans))
            }
        }
        return (result, bodySpans)
    }

    /// The detections minus those in stretches (detections up to `gap` apart) longer than `maxDuration`.
    private static func withoutMedia(_ detections: [Detection], maxDuration: Double, gap: Double) -> [Detection] {
        var kept: [Detection] = []
        var stretch: [Detection] = []
        var stretchEnd = Date.distantPast
        func close() {
            if let first = stretch.first, stretchEnd.timeIntervalSince(first.start) <= maxDuration { kept += stretch }
            stretch = []
        }
        for d in detections {
            if !stretch.isEmpty, d.start.timeIntervalSince(stretchEnd) > gap { close() }
            stretchEnd = stretch.isEmpty ? d.end : max(stretchEnd, d.end)
            stretch.append(d)
        }
        close()
        return kept
    }

    /// Adds peak, Leq, level above the quiet level and (snoring) the intensity, measured while the sound was on.
    static func withLoudness(_ event: NightSoundEvent, spans: [SoundSpan], levels: [LoudnessSample],
                             floor: NoiseFloor, settings: NightSoundSettings) -> NightSoundEvent {
        // Frames from each span's start up to (not including) its end – a frame at the end belongs to what follows.
        var frames = spans.flatMap { span in
            slice(levels, from: span.start, to: span.end).filter { $0.time < span.end || span.end <= span.start }.map(\.dbfs)
        }
        if frames.isEmpty { frames = slice(levels, from: event.start, to: event.end).map(\.dbfs) }
        guard let peak = frames.max(), let leq = energyMean(frames) else { return event }
        var e = event
        e.peakDBFS = round1(peak)
        e.leqDBFS = round1(leq)
        if let quiet = floor.at(event.start.addingTimeInterval(event.duration / 2)) {
            let above = round1(leq - quiet)
            e.aboveFloor = above
            if e.kind == .snoring {
                e.intensity = above >= settings.epicFrom ? .epic : above >= settings.loudFrom ? .loud : .light
            }
        }
        return e
    }

    /// Loud stretches of the loudness track.
    static func loudNoises(_ levels: [LoudnessSample], floor: NoiseFloor, settings: NightSoundSettings) -> [NightSoundEvent] {
        var result: [NightSoundEvent] = []
        var current: (start: Date, end: Date, peak: Double, values: [Double])?
        func close() {
            guard let c = current, c.end.timeIntervalSince(c.start) >= settings.loudMinDuration,
                  let leq = energyMean(c.values) else { return }
            let quiet = floor.at(c.start)
            result.append(NightSoundEvent(kind: .loudNoise, label: "", start: c.start, end: c.end, peakDBFS: round1(c.peak),
                                          leqDBFS: round1(leq), aboveFloor: quiet.map { round1(leq - $0) }))
        }
        for (i, sample) in levels.enumerated() {
            guard let quiet = floor.at(sample.time), sample.dbfs >= quiet + settings.loudAboveFloor else { continue }
            // A frame lasts until the next one (at most 1 s; the last one 0.1 s).
            let next = i + 1 < levels.count ? levels[i + 1].time : sample.time.addingTimeInterval(0.1)
            let frameEnd = min(next, sample.time.addingTimeInterval(1))
            if var c = current, sample.time.timeIntervalSince(c.end) <= settings.loudMergeGap {
                c.end = frameEnd
                c.peak = max(c.peak, sample.dbfs)
                c.values.append(sample.dbfs)
                current = c
            } else {
                close()
                current = (sample.time, frameEnd, sample.dbfs, [sample.dbfs])
            }
        }
        close()
        return result
    }

    /// Loud noises mostly (≥ 50 %) inside body-sound detections are those sounds (dropped); during a short
    /// "other" sound they take it over (its label, its span), during a long one they only take its label.
    static func reconciled(_ events: [NightSoundEvent], noises: [NightSoundEvent], bodySpans: [SoundSpan]) -> [NightSoundEvent] {
        let pad = 0.5
        func overlap(_ a: NightSoundEvent, _ start: Date, _ end: Date) -> Double {
            max(0, min(a.end, end.addingTimeInterval(pad)).timeIntervalSince(max(a.start, start.addingTimeInterval(-pad))))
        }
        // Body spans sorted by start: only those starting within the longest span before the noise can overlap it.
        let spans = bodySpans.sorted { $0.start < $1.start }
        let longest = spans.map { $0.end.timeIntervalSince($0.start) }.max() ?? 0
        func inBody(_ noise: NightSoundEvent) -> Double {
            let from = noise.start.addingTimeInterval(-longest - pad)
            var lo = 0, hi = spans.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if spans[mid].start < from { lo = mid + 1 } else { hi = mid }
            }
            var total = 0.0
            let until = noise.end.addingTimeInterval(pad)
            while lo < spans.count, spans[lo].start <= until {
                total += overlap(noise, spans[lo].start, spans[lo].end)
                lo += 1
            }
            return total
        }
        var absorbed = Set<String>()
        var kept: [NightSoundEvent] = []
        for var noise in noises {
            if inBody(noise) >= 0.5 * max(noise.duration, 0.1) { continue }
            let around = events.filter { $0.kind == .other && overlap(noise, $0.start, $0.end) > 0 }
            if let other = around.max(by: { ($0.peakConfidence, $1.id) < ($1.peakConfidence, $0.id) }) {
                noise.label = other.label
                noise.peakConfidence = other.peakConfidence
                noise.meanConfidence = other.meanConfidence
                if other.duration <= 30, !absorbed.contains(other.id) {
                    absorbed.insert(other.id)
                    noise.start = min(noise.start, other.start)
                    noise.end = max(noise.end, other.end)
                    noise.id = NightSoundEvent.makeID(kind: .loudNoise, start: noise.start)
                }
            }
            kept.append(noise)
        }
        return events.filter { !absorbed.contains($0.id) } + kept
    }

    // MARK: Report parts

    static func loudestMoments(_ levels: [LoudnessSample], floor: NoiseFloor, events: [NightSoundEvent],
                               settings: NightSoundSettings) -> [LoudMoment] {
        // The event each frame belongs to (a named sound before "other", the earlier one first).
        let preferred = events.indices.sorted {
            (events[$0].kind == .other ? 1 : 0, events[$0].start) < (events[$1].kind == .other ? 1 : 0, events[$1].start)
        }
        var owner = [Int?](repeating: nil, count: levels.count)
        for k in preferred {
            for j in slice(levels, from: events[k].start, to: events[k].end).indices where owner[j] == nil { owner[j] = k }
        }
        let order = levels.indices.sorted {
            (levels[$0].dbfs, levels[$1].time) > (levels[$1].dbfs, levels[$0].time)
        }
        // One moment per event (the snoring episode once, not every snore), spaced apart in time.
        var picked: [Int] = []
        var usedEvents = Set<Int>()
        for i in order where picked.count < settings.loudestCount {
            let time = levels[i].time
            if let quiet = floor.at(time), levels[i].dbfs < quiet + settings.loudestMinAboveFloor { continue }
            if let k = owner[i], usedEvents.contains(k) { continue }
            guard picked.allSatisfy({ abs(levels[$0].time.timeIntervalSince(time)) >= settings.loudestSpacing }) else { continue }
            picked.append(i)
            if let k = owner[i] { usedEvents.insert(k) }
        }
        return picked.map { i in
            let s = levels[i]
            let event = owner[i].map { events[$0] }
            return LoudMoment(time: s.time, dbfs: round1(s.dbfs), aboveFloor: floor.at(s.time).map { round1(s.dbfs - $0) },
                              kind: event?.kind, label: event?.label)
        }
    }

    /// The night in bins (5 minutes on the clock grid) for the chart.
    static func bins(from start: Date, to end: Date, events: [NightSoundEvent], levels: [LoudnessSample],
                     settings: NightSoundSettings) -> [NightSoundBin] {
        let size = max(60, settings.binSeconds)
        guard end > start else { return [] }
        var t = (start.timeIntervalSince1970 / size).rounded(.down) * size
        var result: [NightSoundBin] = []
        while t < end.timeIntervalSince1970 {
            let from = Date(timeIntervalSince1970: t)
            let to = Date(timeIntervalSince1970: t + size)
            var bin = NightSoundBin(start: from, seconds: size)
            for e in events {
                if e.kind == .snoring {
                    bin.snoreSeconds += max(0, min(e.end, to).timeIntervalSince(max(e.start, from)))
                }
                guard e.start >= from, e.start < to else { continue }
                switch e.kind {
                case .coughing: bin.coughs += 1
                case .talking: bin.talks += 1
                case .loudNoise: bin.loudNoises += 1
                case .other: bin.others += 1
                case .snoring: break
                }
            }
            bin.snoreSeconds = round1(bin.snoreSeconds)
            let frames = slice(levels, from: from, to: to).filter { $0.time < to }.map(\.dbfs)
            bin.leqDBFS = energyMean(frames).map(round1)
            bin.peakDBFS = frames.max().map(round1)
            result.append(bin)
            t += size
        }
        return result
    }

    /// The events whose clips to keep, best first: per kind the loudest, the longest, then the best by
    /// confidence, loudness and length (`perKind` each), taken in turns across the kinds (snoring, talking,
    /// coughing, loud noise, other) up to `maxTotal`.
    public static func clipEventIDs(_ events: [NightSoundEvent], perKind: Int, maxTotal: Int) -> [String] {
        func loudness(_ e: NightSoundEvent) -> Double { e.aboveFloor ?? e.peakDBFS ?? -1000 }
        func score(_ e: NightSoundEvent) -> Double {
            e.peakConfidence + max(0, e.aboveFloor ?? 0) / 20 + min(e.duration, 30) / 30
        }
        var lists: [[String]] = []
        for kind in [NightSoundKind.snoring, .talking, .coughing, .loudNoise, .other] {
            let list = events.filter { $0.kind == kind }
            guard let loudest = list.max(by: { (loudness($0), $1.id) < (loudness($1), $0.id) }),
                  let longest = list.max(by: { ($0.duration, $1.id) < ($1.duration, $0.id) }) else { continue }
            let rest = list.sorted { (score($0), $1.id) > (score($1), $0.id) }
            var ordered: [String] = []
            for e in [loudest, longest] + rest where !ordered.contains(e.id) { ordered.append(e.id) }
            lists.append(Array(ordered.prefix(max(0, perKind))))
        }
        var result: [String] = []
        var round = 0
        while result.count < maxTotal, lists.contains(where: { $0.count > round }) {
            for list in lists where list.count > round && result.count < maxTotal { result.append(list[round]) }
            round += 1
        }
        return result
    }

    // MARK: Helpers

    /// The quiet level per block of the night.
    struct NoiseFloor {
        let night: Double?
        let blocks: [Int64: Double]
        let blockSeconds: Double

        init(_ levels: [LoudnessSample], settings: NightSoundSettings) {
            blockSeconds = max(1, settings.floorBlockSeconds)
            night = NightSoundAnalyzer.percentile(levels.map(\.dbfs), settings.floorPercentile)
            let size = blockSeconds
            let grouped = Dictionary(grouping: levels) { Int64(($0.time.timeIntervalSince1970 / size).rounded(.down)) }
            blocks = grouped.compactMapValues { list in
                list.count >= 10 ? NightSoundAnalyzer.percentile(list.map(\.dbfs), settings.floorPercentile) : nil
            }
        }

        func at(_ time: Date) -> Double? {
            blocks[Int64((time.timeIntervalSince1970 / blockSeconds).rounded(.down))] ?? night
        }
    }

    /// The `p` quantile (0…1, clamped) by the nearest-rank-below rule.
    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let q = p.isNaN ? 0 : min(1, max(0, p))
        return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * q).rounded(.down)))]
    }

    /// Energy average of levels in dB: 10·log10(mean(10^(L/10))) – dB values never average arithmetically.
    static func energyMean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let mean = values.map { pow(10, $0 / 10) }.reduce(0, +) / Double(values.count)
        return 10 * log10(mean)
    }

    /// The frames in [from, to] of time-sorted levels (binary search).
    static func slice(_ levels: [LoudnessSample], from: Date, to: Date) -> ArraySlice<LoudnessSample> {
        func firstIndex(_ isAfter: (Date) -> Bool) -> Int {
            var lo = 0, hi = levels.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if isAfter(levels[mid].time) { hi = mid } else { lo = mid + 1 }
            }
            return lo
        }
        let lower = firstIndex { $0 >= from }
        let upper = firstIndex { $0 > to }
        return lower < upper ? levels[lower..<upper] : []
    }

    static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
    static func round3(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }
}

/// A clip file on the iPhone (`Application Support/NightAudio/…`), as the app's local index knows it.
public struct NightSoundClip: Codable, Equatable, Sendable, Identifiable {
    /// The event id (`NightSoundEvent.id`).
    public var id: String
    public var recordedAt: Date
    /// Starred clips are never deleted automatically.
    public var isStarred: Bool

    public init(id: String, recordedAt: Date, isStarred: Bool = false) {
        self.id = id
        self.recordedAt = recordedAt
        self.isStarred = isStarred
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.wakeSoundField(.id, "")
        recordedAt = c.wakeSoundField(.recordedAt, Date(timeIntervalSince1970: 0))
        isStarred = c.wakeSoundField(.isStarred, false)
    }
}

/// Which clips to delete. Recordings stay on this iPhone only and go away after `clipKeepDays` – privacy for the
/// sleeper and for whoever else was in the room.
public enum ClipRetention {
    /// Clips older than `keepDays` days (0 or less: keep forever); with `keepClips` off, every clip. Starred
    /// clips always stay.
    public static func expired(_ clips: [NightSoundClip], now: Date, keepDays: Int,
                               keepClips: Bool = true) -> [NightSoundClip] {
        clips.filter { clip in
            guard !clip.isStarred else { return false }
            guard keepClips else { return true }
            guard keepDays > 0 else { return false }
            return now.timeIntervalSince(clip.recordedAt) >= Double(keepDays) * 86_400
        }
    }

    /// With the user's settings (`keepClips`, `clipKeepDays`).
    public static func expired(_ clips: [NightSoundClip], now: Date, settings: SerenaSettings) -> [NightSoundClip] {
        expired(clips, now: now, keepDays: settings.clipKeepDays, keepClips: settings.keepClips)
    }
}
