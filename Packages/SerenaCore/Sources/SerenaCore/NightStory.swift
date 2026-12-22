import Foundation

/// The written story of a night: a headline ("A standout night", "Short night, broken sleep") and a few
/// sentences that compare it with the night before and your typical range, name what stood out, and
/// what it means for tonight.
///
/// Written by fixed rules from the analysis, so it works offline, is the same on every device and never
/// claims more than the numbers show. Only facts Serena has go in: stages only with stages, heart rate
/// only with a watch, training only when Apple Health had a workout, tags only when you logged them.
public struct NightStory: Codable, Equatable, Sendable {
    public enum Mood: String, Codable, CaseIterable, Sendable {
        case great, good, mixed, tough
    }

    public var headline: String
    public var body: String
    public var mood: Mood

    public init(headline: String, body: String, mood: Mood) {
        self.headline = headline
        self.body = body
        self.mood = mood
    }

    /// What the story may mention besides the analysis.
    public struct Context: Sendable {
        /// The diary night (tags, quality).
        public var log: NightLog?
        /// Training of the day before (minutes), when Apple Health has workouts.
        public var exerciseMinutes: Double?
        /// Tonight's recommended lights-out, for the closing advice.
        public var tonightLightsOut: Date?

        public init(log: NightLog? = nil, exerciseMinutes: Double? = nil, tonightLightsOut: Date? = nil) {
            self.log = log
            self.exerciseMinutes = exerciseMinutes
            self.tonightLightsOut = tonightLightsOut
        }
    }

    /// Nights needed before the story speaks of a "typical range".
    public static let typicalMinimum = 5

    /// The story of `night`, with `history` (any order; earlier nights are picked) for comparisons.
    public static func write(for night: NightAnalysis, history: [NightAnalysis], context: Context = Context(),
                             clock: DayClock) -> NightStory {
        guard let m = night.metrics, let score = night.score else {
            return NightStory(headline: "Not enough data", body: "Serena couldn't measure this night.", mood: .mixed)
        }
        let earlier = history.filter { $0.wakeDay < night.wakeDay }.sorted { $0.wakeDay > $1.wakeDay }
        let recent = Array(earlier.prefix(14))
        let previous = earlier.first { clock.daysBetween($0.wakeDay, night.wakeDay) <= 2 }
        let scores = recent.compactMap { $0.score?.score }.map(Double.init)
        let typicalScore = TypicalRange.of(scores, minimum: typicalMinimum)
        let need = Double(night.need?.totalMinutes ?? Int(score.needMinutes))
        let short = m.asleepMinutes < need - 45
        let broken = m.awakenings >= 4 || m.wasoMinutes >= 45
        let debt = night.debt?.minutes ?? 0
        let ranges = SleepScore.healthyRanges(age: nil)
        let goodStages = m.hasStages && (m.share(of: .deep).map { $0 >= ranges.deep.lowerBound } ?? false)
            && (m.share(of: .rem).map { $0 >= ranges.rem.lowerBound } ?? false)
        let best = scores.isEmpty ? false : Double(score.score) > (scores.max() ?? 100)
        let drop = previous?.score.map { $0.score - score.score } ?? 0

        // Headline.
        let headline: String
        let mood: Mood
        switch score.score {
        case 88... where best && scores.count >= 4:
            headline = "A standout night"; mood = .great
        case 85...:
            headline = debt >= 60 ? "One strong night, debt still remains" : "A strong night"; mood = .great
        case _ where short && broken:
            headline = "Short night, broken sleep"; mood = .tough
        case _ where short && goodStages:
            headline = "Great stages, short night"; mood = .mixed
        case _ where broken:
            headline = "Broken-up night"; mood = score.score >= 60 ? .mixed : .tough
        case ..<60 where drop >= 15:
            headline = "Sleep took a hit"; mood = .tough
        case ..<60:
            headline = "A tough night"; mood = .tough
        case 70...:
            headline = "A good night"; mood = .good
        default:
            headline = short ? "A short night" : "A mixed night"; mood = .mixed
        }

        // Body.
        var sentences: [String] = []
        var first = "Your sleep score was \(score.score)"
        if let previousScore = previous?.score?.score {
            let change = score.score - previousScore
            if change >= 5 { first += ", up \(change) from the night before" }
            else if change <= -5 { first += ", down \(-change) from the night before" }
            else { first += ", on par with the night before" }
        }
        if let typicalScore {
            let low = Int(typicalScore.lowerBound.rounded())
            let high = Int(typicalScore.upperBound.rounded())
            if Double(score.score) > typicalScore.upperBound { first += " and above your typical \(low)–\(high)" }
            else if Double(score.score) < typicalScore.lowerBound { first += " and below your typical \(low)–\(high)" }
            else { first += ", within your typical \(low)–\(high)" }
        }
        sentences.append(first + ".")

        if m.asleepMinutes >= need - 10 {
            sentences.append("You slept \(SerenaFormat.duration(m.asleepMinutes)), enough for the \(SerenaFormat.duration(need)) you needed.")
        } else {
            sentences.append("You slept \(SerenaFormat.duration(m.asleepMinutes)), \(SerenaFormat.duration(need - m.asleepMinutes)) short of the \(SerenaFormat.duration(need)) you needed.")
        }

        if let stage = standoutStage(m, recent: recent) { sentences.append(stage) }

        if broken {
            sentences.append("You woke up \(m.awakenings == 1 ? "once" : "\(m.awakenings) times") and spent \(SerenaFormat.duration(m.wasoMinutes)) awake, which broke the night up.")
        }

        let onsets = recent.compactMap { $0.metrics.map { clock.minutesAfterMidnight($0.sleepOnset) } }
        if onsets.count >= typicalMinimum, let usual = ClockMinutes.mean(onsets) {
            let onset = clock.minutesAfterMidnight(m.sleepOnset)
            let late = ClockMinutes.signedDifference(onset, usual)
            if late >= 45 {
                sentences.append("You fell asleep at \(SerenaFormat.clock(onset)), \(SerenaFormat.duration(Double(late))) later than usual.")
            } else if late <= -45 {
                sentences.append("You fell asleep at \(SerenaFormat.clock(onset)), \(SerenaFormat.duration(Double(-late))) earlier than usual.")
            }
        }

        if let dip = night.vitals?.heartRateDip, dip < 0.08 {
            sentences.append("Your heart rate barely dropped while you slept (\(SerenaFormat.percent(max(0, dip)))).")
        }

        let tags = context.log?.tags ?? []
        let notable = tags.compactMap { tagSentence[$0] }
        if let tag = notable.first { sentences.append(tag) }
        if let exercise = context.exerciseMinutes, exercise >= 45, mood != .great {
            sentences.append("Yesterday's \(SerenaFormat.duration(exercise)) of training may have played a part.")
        }

        if debt >= 60 {
            var closing = "Your sleep bank still shows \(SerenaFormat.duration(debt)) of debt"
            if let lightsOut = context.tonightLightsOut {
                closing += " – lights out by \(SerenaFormat.clock(lightsOut, clock: clock)) tonight helps pay it back"
            }
            sentences.append(closing + ".")
        }
        return NightStory(headline: headline, body: sentences.joined(separator: " "), mood: mood)
    }

    /// The stage that stood out against your typical range (or the healthy range without history).
    static func standoutStage(_ m: NightMetrics, recent: [NightAnalysis]) -> String? {
        guard m.hasStages else { return nil }
        let deepHistory = recent.compactMap { $0.metrics?.hasStages == true ? $0.metrics?.deepMinutes : nil }
        let remHistory = recent.compactMap { $0.metrics?.hasStages == true ? $0.metrics?.remMinutes : nil }
        func compare(_ name: String, _ value: Double, _ history: [Double]) -> (String, Double)? {
            guard let range = TypicalRange.of(history, minimum: typicalMinimum) else { return nil }
            let usual = "\(SerenaFormat.duration(range.lowerBound)) – \(SerenaFormat.duration(range.upperBound))"
            if value > range.upperBound * 1.1 {
                return ("\(name) stood out at \(SerenaFormat.duration(value)), above your usual \(usual).", value / max(1, range.upperBound))
            }
            if value < range.lowerBound * 0.9 {
                return ("\(name) was just \(SerenaFormat.duration(value)), below your usual \(usual).", max(1, range.lowerBound) / max(1, value))
            }
            return nil
        }
        let candidates = [compare("Deep sleep", m.deepMinutes, deepHistory), compare("REM sleep", m.remMinutes, remHistory)]
            .compactMap { $0 }
        if let strongest = candidates.max(by: { $0.1 < $1.1 }) { return strongest.0 }
        // Without history: name a stage outside the healthy range.
        if deepHistory.count < typicalMinimum, let deep = m.share(of: .deep), let rem = m.share(of: .rem) {
            let ranges = SleepScore.healthyRanges(age: nil)
            if deep < ranges.deep.lowerBound { return "Deep sleep was only \(SerenaFormat.duration(m.deepMinutes)) (\(SerenaFormat.percent(deep)))." }
            if rem < ranges.rem.lowerBound { return "REM sleep was only \(SerenaFormat.duration(m.remMinutes)) (\(SerenaFormat.percent(rem)))." }
            if deep >= ranges.deep.lowerBound && rem >= ranges.rem.lowerBound {
                return "Deep and REM sleep were both in the healthy range."
            }
        }
        return nil
    }

    /// Tags that usually explain a night, with one careful sentence each.
    static let tagSentence: [String: String] = [
        "alcohol": "You logged alcohol, which often costs deep and REM sleep later in the night.",
        "caffeine_late": "You logged late caffeine; it can keep you alert for 6 hours or more.",
        "late_meal": "You logged a late meal, which can keep your heart rate up at night.",
        "late_workout": "You logged a late workout, which can delay sleep for some people.",
        "stress": "You logged stress, which often shows as a slower start and lighter sleep.",
        "worry": "You logged worries – writing them down before bed can help.",
        "sick": "You logged being unwell; rest counts more than any score now.",
        "pain": "You logged pain, which often breaks sleep up.",
        "screens_late": "You logged late screens; dimmer, calmer evenings help you drift off.",
        "noise": "You logged noise in the night.",
        "warm_room": "You logged a warm room; about 17–19 °C is easiest to sleep in.",
        "travel": "You logged travel – new places and time zones unsettle sleep for a few nights.",
        "nightmare": "You logged a nightmare.",
        "meditated": "You meditated before bed.",
    ]
}
