import Foundation

/// The written story of a night: a headline ("Eine herausragende Nacht", "Kurze Nacht, unruhiger Schlaf")
/// and a few sentences that compare it with the night before and your typical range and name what stood
/// out. What it means for tonight – the sleep debt and tonight's lights-out – is apart (`tonightHint`), so the
/// app shows it only in the morning and the daytime (`BuddyPhase.showsSleepDebt`), never before sleep.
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
    /// The sleep debt, calmly, and tonight's lights-out ("Etwas Schlafschuld ist noch offen (1 h 20 min).
    /// Licht aus um 22:30 wäre heute ein guter Zeitpunkt."); nil below an hour of debt. Morning and daytime
    /// only – never in the evening or at night.
    public var tonightHint: String?

    public init(headline: String, body: String, mood: Mood, tonightHint: String? = nil) {
        self.headline = headline
        self.body = body
        self.mood = mood
        self.tonightHint = tonightHint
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
            return NightStory(headline: "Zu wenige Daten", body: "Serena konnte diese Nacht nicht messen.", mood: .mixed)
        }
        let earlier = history.filter { $0.wakeDay < night.wakeDay }.sorted { $0.wakeDay > $1.wakeDay }
        let recent = Array(earlier.prefix(14))
        let previous = earlier.first { clock.daysBetween($0.wakeDay, night.wakeDay) <= 2 }
        let scores = recent.compactMap { $0.score?.score }.map(Double.init)
        let typicalScore = TypicalRange.of(scores, minimum: typicalMinimum)
        let need = Double(night.need?.totalMinutes ?? Int(score.needMinutes))
        let short = m.asleepMinutes < need - 45
        // Wake-ups only count when the source could see them: one unbroken "asleep" block says nothing about
        // them (`NightMetrics.interruptionsMeasured`), so no "unruhig" and no wake-up sentence then. With the
        // time awake typed in as a total the count is unknown (`awakeningsMeasured`): `awakenings` is then
        // only the breaks Serena saw for sure, and the sentence names the time awake, not a count.
        let broken = m.interruptionsMeasured && (m.awakenings >= 4 || m.wasoMinutes >= 45)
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
            headline = "Eine herausragende Nacht"; mood = .great
        case 85...:
            headline = "Eine starke Nacht"; mood = .great
        case _ where short && broken:
            headline = "Kurze Nacht, unruhiger Schlaf"; mood = .tough
        case _ where short && goodStages:
            headline = "Gute Schlafphasen, aber zu kurz"; mood = .mixed
        case _ where broken:
            headline = "Eine unruhige Nacht"; mood = score.score >= 60 ? .mixed : .tough
        case ..<60 where drop >= 15:
            headline = "Schwächer als die Nacht davor"; mood = .tough
        case ..<60:
            headline = short ? "Eine kurze Nacht" : "Eine schwächere Nacht"; mood = .tough
        case 70...:
            headline = "Gut geschlafen"; mood = .good
        default:
            headline = short ? "Eine kurze Nacht" : "Eine durchwachsene Nacht"; mood = .mixed
        }

        // Body.
        var sentences: [String] = []
        // "Dein Schlafwert lag bei 82, 7 Punkte mehr als in der Nacht davor und über deinem typischen
        // Bereich von 70–78." – without the night before: "… lag bei 82 und damit über …".
        var first = "Dein Schlafwert lag bei \(score.score)"
        var comparedWithPrevious = false
        if let previousScore = previous?.score?.score {
            let change = score.score - previousScore
            if change >= 5 { first += ", \(SerenaFormat.plural(change, "Punkt", "Punkte")) mehr als in der Nacht davor" }
            else if change <= -5 { first += ", \(SerenaFormat.plural(-change, "Punkt", "Punkte")) weniger als in der Nacht davor" }
            else { first += ", ähnlich wie in der Nacht davor" }
            comparedWithPrevious = true
        }
        if let typicalScore {
            let range = "typischen Bereich von \(Int(typicalScore.lowerBound.rounded()))–\(Int(typicalScore.upperBound.rounded()))"
            first += comparedWithPrevious ? " und " : " und damit "
            if Double(score.score) > typicalScore.upperBound { first += "über deinem \(range)" }
            else if Double(score.score) < typicalScore.lowerBound { first += "unter deinem \(range)" }
            else { first += "in deinem \(range)" }
        }
        sentences.append(first + ".")

        if m.asleepMinutes >= need - 10 {
            sentences.append("Du hast \(SerenaFormat.duration(m.asleepMinutes)) geschlafen – genug für die \(SerenaFormat.duration(need)), die du gebraucht hast.")
        } else {
            sentences.append("Du hast \(SerenaFormat.duration(m.asleepMinutes)) geschlafen, \(SerenaFormat.duration(need - m.asleepMinutes)) weniger als die \(SerenaFormat.duration(need)), die du gebraucht hättest.")
        }

        if let stage = standoutStage(m, recent: recent) { sentences.append(stage) }

        if broken {
            let awake = SerenaFormat.duration(m.wasoMinutes)
            switch m.awakeningsMeasured ? m.awakenings : 0 {
            case 0: sentences.append("Du warst nach dem Einschlafen insgesamt \(awake) wach – das hat deinen Schlaf unterbrochen.")
            case 1: sentences.append("Du bist einmal aufgewacht und warst insgesamt \(awake) wach – das hat deinen Schlaf unterbrochen.")
            default: sentences.append("Du bist \(SerenaFormat.times(m.awakenings)) aufgewacht und warst insgesamt \(awake) wach – das hat deinen Schlaf immer wieder unterbrochen.")
            }
        }

        let onsets = recent.compactMap { $0.metrics.map { clock.minutesAfterMidnight($0.sleepOnset) } }
        if onsets.count >= typicalMinimum, let usual = ClockMinutes.mean(onsets) {
            let onset = clock.minutesAfterMidnight(m.sleepOnset)
            let late = ClockMinutes.signedDifference(onset, usual)
            if late >= 45 {
                sentences.append("Du bist um \(SerenaFormat.clock(onset)) eingeschlafen, \(SerenaFormat.duration(Double(late))) später als sonst.")
            } else if late <= -45 {
                sentences.append("Du bist um \(SerenaFormat.clock(onset)) eingeschlafen, \(SerenaFormat.duration(Double(-late))) früher als sonst.")
            }
        }

        if let dip = night.vitals?.heartRateDip, dip < 0.08 {
            sentences.append("Deine Herzfrequenz ist im Schlaf kaum gesunken (\(SerenaFormat.percent(max(0, dip)))).")
        }

        let tags = context.log?.tags ?? []
        let notable = tags.compactMap { tagSentence[$0] }
        if let tag = notable.first { sentences.append(tag) }
        if let exercise = context.exerciseMinutes, exercise >= 45, mood != .great {
            sentences.append("Dein Training gestern (\(SerenaFormat.duration(exercise))) könnte eine Rolle gespielt haben.")
        }

        // The debt, calmly and apart from the body: no "debt to pay off", just a good moment for tonight. The
        // unsigned amount is "Schlafschuld"; "Schlafkonto" is only the signed bank.
        var hint: [String] = []
        if debt >= 60 {
            hint.append("Etwas Schlafschuld ist noch offen (\(SerenaFormat.duration(debt))).")
            if let lightsOut = context.tonightLightsOut {
                hint.append("Licht aus um \(SerenaFormat.clock(lightsOut, clock: clock)) wäre heute ein guter Zeitpunkt.")
            }
        }
        return NightStory(headline: headline, body: sentences.joined(separator: " "), mood: mood,
                          tonightHint: hint.isEmpty ? nil : hint.joined(separator: " "))
    }

    /// The stage that stood out against your typical range (or the healthy range without history).
    static func standoutStage(_ m: NightMetrics, recent: [NightAnalysis]) -> String? {
        guard m.hasStages else { return nil }
        let deepHistory = recent.compactMap { $0.metrics?.hasStages == true ? $0.metrics?.deepMinutes : nil }
        let remHistory = recent.compactMap { $0.metrics?.hasStages == true ? $0.metrics?.remMinutes : nil }
        // `name` is the stage with its possessive, as the subject ("Dein Tiefschlaf").
        func compare(_ name: String, _ value: Double, _ history: [Double]) -> (String, Double)? {
            guard let range = TypicalRange.of(history, minimum: typicalMinimum) else { return nil }
            let usual = "sonst sind es zwischen \(SerenaFormat.duration(range.lowerBound)) und \(SerenaFormat.duration(range.upperBound))"
            if value > range.upperBound * 1.1 {
                return ("\(name) stach mit \(SerenaFormat.duration(value)) heraus – \(usual).", value / max(1, range.upperBound))
            }
            if value < range.lowerBound * 0.9 {
                return ("\(name) kam nur auf \(SerenaFormat.duration(value)) – \(usual).", max(1, range.lowerBound) / max(1, value))
            }
            return nil
        }
        let candidates = [compare("Dein Tiefschlaf", m.deepMinutes, deepHistory), compare("Dein REM-Schlaf", m.remMinutes, remHistory)]
            .compactMap { $0 }
        if let strongest = candidates.max(by: { $0.1 < $1.1 }) { return strongest.0 }
        // Without history: name a stage outside the healthy range.
        if deepHistory.count < typicalMinimum, let deep = m.share(of: .deep), let rem = m.share(of: .rem) {
            let ranges = SleepScore.healthyRanges(age: nil)
            if deep < ranges.deep.lowerBound { return "Dein Tiefschlaf kam nur auf \(SerenaFormat.duration(m.deepMinutes)) (\(SerenaFormat.percent(deep)))." }
            if rem < ranges.rem.lowerBound { return "Dein REM-Schlaf kam nur auf \(SerenaFormat.duration(m.remMinutes)) (\(SerenaFormat.percent(rem)))." }
            if deep >= ranges.deep.lowerBound && rem >= ranges.rem.lowerBound {
                return "Tiefschlaf und REM-Schlaf lagen beide im gesunden Bereich."
            }
        }
        return nil
    }

    /// Tags that usually explain a night, with one careful sentence each.
    static let tagSentence: [String: String] = [
        "alcohol": "Du hast Alkohol eingetragen; er kostet oft Tief- und REM-Schlaf, vor allem in der zweiten Nachthälfte.",
        "caffeine_late": "Du hast Koffein nach 14 Uhr eingetragen; es kann dich 6 Stunden und länger wach halten.",
        "late_meal": "Du hast spätes, schweres Essen eingetragen; das kann deine Herzfrequenz in der Nacht erhöht halten.",
        "late_workout": "Du hast intensives Training am Abend eingetragen; bei manchen Menschen verzögert es das Einschlafen.",
        "stress": "Du hast Stress eingetragen; er zeigt sich oft in längerem Einschlafen und unruhigerem Schlaf.",
        "worry": "Du hast Gedankenkreisen eingetragen – was dich beschäftigt, vor dem Schlafengehen aufzuschreiben, kann helfen.",
        "sick": "Du hast eingetragen, dass du krank bist; jetzt zählt Ruhe mehr als jeder Wert.",
        "pain": "Du hast Schmerzen eingetragen; sie unterbrechen den Schlaf oft.",
        "screens_late": "Du hast eingetragen, dass du im Bett noch am Bildschirm warst; ruhige Abende mit gedämpftem Licht helfen beim Einschlafen.",
        "noise": "Du hast Lärm in der Nacht eingetragen.",
        "warm_room": "Du hast ein zu warmes Zimmer eingetragen; am leichtesten schläfst du bei etwa 17–19 °C.",
        "travel": "Du hast eine Reise oder ein fremdes Bett eingetragen – neue Orte und Zeitzonen bringen den Schlaf ein paar Nächte lang durcheinander.",
        "nightmare": "Du hast einen Albtraum eingetragen.",
        "meditated": "Du hast vor dem Schlafengehen meditiert oder eine Atemübung gemacht.",
    ]
}
