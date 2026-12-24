import Foundation

/// The report's German texts, word for word – the only source of the report's wording (the Bericht sheet, the
/// Buddy line and the watch all use these). Links, never causes; numbers in de_AT; in the evening no points,
/// no bank and no debt (`BuddyCopy.isCalmForEvening`).
public enum ReportCopy {
    public static let title = "Bericht"
    /// The Nächte row that opens the sheet.
    public static let nightsRowSubtitle = "7, 30 oder 90 Tage im Überblick"
    public static let meanTitle = "Schlafwert im Schnitt"
    public static let chartTitle = "Schlafwert pro Nacht"
    /// The 90-day chart's line.
    public static let rollingTitle = "7-Tage-Schnitt"

    public static let summaryTitle = "So lief es"
    public static let improvedTitle = "Besser geworden"
    public static let worsenedTitle = "Weniger gut"
    public static let noChanges = "Nichts hat sich deutlich verändert."
    public static let leversTitle = "Deine größten Hebel"
    public static let stepsTitle = "Nächste Schritte"
    public static let learningTitle = "Was Serena noch lernen möchte"
    public static let learningIntro = "Für diese Einflüsse fehlen noch Nächte, bevor sich etwas sagen lässt:"

    public static let regularityTile = "Regelmäßigkeit"
    public static let bankTile = "Schlafkonto"
    public static let durationTile = "Schlafdauer"

    public static let addHabit = "Zur Abendroutine hinzufügen"
    public static let habitAdded = "In deiner Abendroutine"

    public static let footer = "Zusammenhänge, keine Ursachen: Serena vergleicht deine eigenen Nächte miteinander. Ein Hebel zeigt, wo am meisten Spielraum liegt – was du ausprobierst, entscheidest du."
    /// Added to the footer in the evening (calm: it names no bank and no debt).
    public static let eveningFooter = "Abends zeigt der Bericht nur, was für heute Abend zählt."

    public static let emptyTitle = "Noch zu wenige Nächte"
    /// "… Es fehlen noch 2."
    public static func emptyText(missing: Int) -> String {
        "Für einen Bericht braucht Serena mindestens \(TrendReports.minimumNights) Nächte mit Schlafwert in diesem Zeitraum. Es fehlen noch \(max(0, missing))."
    }

    // Watch week glance (`BuddyBrief.Week`).
    public static let weekTitle = "Deine Woche"
    public static let weekLeverTitle = "Größter Hebel"
    public static let weekStepTitle = "Nächster Schritt"
    public static let watchFooter = "Den ganzen Bericht findest du auf dem iPhone unter Nächte."

    // MARK: Headline and summary

    /// "Es geht aufwärts: …" (≥ +3), "Etwas schwächer als davor: …" (≤ −3), "Stabil: …", or without a window
    /// before "Dein Schlafwert lag im Schnitt bei 78." The evening leaves out the points.
    static func headline(_ report: TrendReport) -> String {
        guard !report.isEmpty else { return emptyTitle }
        let n = report.days
        guard let difference = report.overview.difference else {
            return "Dein Schlafwert lag im Schnitt bei \(InsightText.whole(report.meanScore ?? 0))."
        }
        let points = InsightText.whole(difference)
        if points >= TrendReports.headlineThreshold {
            return report.evening ? "Es geht aufwärts: Dein Schlafwert liegt im Schnitt über den \(n) Tagen davor."
                : "Es geht aufwärts: Dein Schlafwert liegt im Schnitt \(InsightText.points(Double(points))) über den \(n) Tagen davor."
        }
        if points <= -TrendReports.headlineThreshold {
            return report.evening ? "Etwas schwächer als davor: Dein Schlafwert liegt im Schnitt etwas darunter."
                : "Etwas schwächer als davor: Dein Schlafwert liegt im Schnitt \(InsightText.points(Double(-points))) darunter."
        }
        return "Stabil: Dein Schlafwert liegt etwa auf dem Niveau der \(n) Tage davor."
    }

    /// "So lief es": best and weakest night, sleep against the need, regularity, and (not in the evening) the bank.
    static func summary(_ report: TrendReport, clock: DayClock) -> [String] {
        guard !report.isEmpty else { return [emptyText(missing: report.nightsNeeded)] }
        var lines: [String] = []
        if let best = report.best, let worst = report.worst, best.day != worst.day, best.value != worst.value {
            lines.append("Beste Nacht: \(SerenaFormat.dayTitle(best.day, clock: clock)) mit \(InsightText.whole(best.value)). "
                + "Schwächste: \(SerenaFormat.dayTitle(worst.day, clock: clock)) mit \(InsightText.whole(worst.value)).")
        }
        if let duration = report.duration { lines.append(durationSentence(duration)) }
        if let regularity = report.regularity { lines.append(regularitySentence(regularity)) }
        if let bank = report.bank, !report.evening { lines.append(bankSentence(bank, days: report.days)) }
        return lines
    }

    /// "Geschlafen hast du im Schnitt 7 h 12 min, 18 min weniger als dein Bedarf." / "…, 12 min mehr als dein
    /// Bedarf." / "…, etwa so viel, wie du brauchst." (less than 10 min apart).
    static func durationSentence(_ duration: TrendReport.Duration) -> String {
        let head = "Geschlafen hast du im Schnitt \(SerenaFormat.duration(duration.asleepMinutes))"
        guard let difference = duration.difference else { return head + "." }
        if abs(difference) < 10 { return head + ", etwa so viel, wie du brauchst." }
        return head + ", \(SerenaFormat.duration(difference)) \(difference < 0 ? "weniger" : "mehr") als dein Bedarf."
    }

    /// "Deine Schlafzeiten waren in den letzten 7 Tagen regelmäßig (Regelmäßigkeit 82 von 100). Regelmäßiger als
    /// davor."
    static func regularitySentence(_ regularity: TrendReport.Regularity) -> String {
        let label = regularity.label.title.lowercased()
        var text = "Deine Schlafzeiten waren in den letzten \(regularity.days) Tagen \(label) "
            + "(Regelmäßigkeit \(max(0, InsightText.whole(regularity.sri))) von 100)."
        if let change = regularity.change, abs(change) >= TrendReports.regularityThreshold {
            text += change > 0 ? " Regelmäßiger als davor." : " Unregelmäßiger als davor."
        }
        return text
    }

    /// "Schlafkonto: −1 h 20 min, vor 7 Tagen −2 h 5 min." (morning and day only).
    static func bankSentence(_ bank: TrendReport.Bank, days: Int) -> String {
        guard let start = bank.start else { return "Schlafkonto: \(bankText(bank.end))." }
        return "Schlafkonto: \(bankText(bank.end)), vor \(days) Tagen \(bankText(start))."
    }

    /// "−1 h 20 min", "+45 min", "0 min" (balanced, like the trend card).
    static func bankText(_ minutes: Double) -> String {
        abs(minutes) < SleepTrends.balancedMinutes ? "0 min" : SerenaFormat.signedDuration(minutes)
    }

    // MARK: Levers

    public static let confirmedBadge = "Deutlich"
    public static let hintBadge = InsightConfidence.low.title
    /// A score part's lever in the evening.
    public static let scorePartEvening = "Hier liegt gerade der meiste Spielraum."
    /// An early hint in the evening.
    public static let hintEvening = "Deutet sich an, ist aber noch nicht sicher."

    /// "Im Schnitt 6 Punkte pro Nacht verloren, in 6 von 7 Nächten."
    static func scorePartEvidence(points: Double, nights: Int, of total: Int) -> String {
        "Im Schnitt \(InsightText.points(Double(InsightText.whole(points)))) pro Nacht verloren, in \(nights) von "
            + "\(InsightText.plural(total, "Nacht", "Nächten"))."
    }

    /// "In diesem Zeitraum an 3 von 7 Tagen."
    static func occurrence(with: Int, known: Int) -> String {
        "In diesem Zeitraum an \(with) von \(InsightText.plural(known, "Tag", "Tagen"))."
    }

    /// The insight's score sentence (or, without it, the board's difference) plus how often it happened.
    static func confirmedEvidence(_ row: ImpactRow, sentence: String?, with: Int, known: Int) -> String {
        let lead = sentence.flatMap { $0.isEmpty ? nil : $0 } ?? impactSentence(row)
        return lead + " " + occurrence(with: with, known: known)
    }

    /// The insight's line about the score in the Insights screen's words: "An Tagen mit Alkohol ist dein
    /// Schlafwert 11 % niedriger (10 gegen 35 Nächte)."; nil when the insight has no score effect (its lead may
    /// be the HRV or the pulse – the levers are about the score).
    static func scoreSentence(_ insight: FactorInsight) -> String? {
        guard let effect = insight.effect(on: .sleepScore) else { return nil }
        return "\(insight.factor.phrase) \(InsightText.effectClause(effect).inverted) "
            + "(\(effect.withCount) gegen \(InsightText.plural(effect.withoutCount, "Nacht", "Nächte")))."
    }

    /// "An Tagen mit Alkohol ist dein Schlafwert im Schnitt 6 % niedriger."
    static func impactSentence(_ row: ImpactRow) -> String {
        let percent = abs(InsightText.whole(row.impactPercent))
        return "\(row.factor.phrase) ist dein Schlafwert im Schnitt \(percent) % \(row.isPositive ? "höher" : "niedriger")."
    }

    /// "Deutet sich an, ist aber noch nicht sicher (Schlafwert −4 %). In diesem Zeitraum an 2 von 7 Tagen."
    static func hintEvidence(_ row: ImpactRow, with: Int, known: Int) -> String {
        "Deutet sich an, ist aber noch nicht sicher (Schlafwert \(row.impactText)). " + occurrence(with: with, known: known)
    }

    // MARK: Notices

    /// "Neuer Bestwert: Bester Schlafwert mit 91." / "Neuer Bestwert: Längster Schlaf mit 8 h 40 min."
    static func newBest(_ record: TrendRecord) -> String {
        "Neuer Bestwert: \(record.kind.title) mit \(record.kind.metric.formatted(record.value))."
    }

    static func scoreUp(_ points: Int) -> String {
        "Dein Schlafwert ist in den letzten 7 Tagen um \(InsightText.points(Double(points))) gestiegen."
    }

    static func scoreDown(_ points: Int) -> String {
        "Dein Schlafwert ist in den letzten 7 Tagen um \(InsightText.points(Double(points))) gesunken. "
            + "Im Bericht steht, wo der meiste Spielraum liegt."
    }

    static let moreRegular = "Deine Schlafzeiten sind regelmäßiger geworden."
    static let lessRegular = "Deine Schlafzeiten schwanken zuletzt stärker."

    /// "Dein Schlafkonto ist in den letzten 7 Tagen um 1 h 10 min gesunken." (morning and day only).
    static func bankDown(_ minutes: Double) -> String {
        "Dein Schlafkonto ist in den letzten 7 Tagen um \(SerenaFormat.duration(minutes)) gesunken."
    }
}

extension TrendReport {
    /// "Mo., 15. Dez. – So., 21. Dez."
    public func windowTitle(clock: DayClock) -> String {
        "\(SerenaFormat.dayTitle(from, clock: clock)) – \(SerenaFormat.dayTitle(to, clock: clock))"
    }

    /// "78".
    public var meanText: String? { meanScore.map { "\(InsightText.whole($0))" } }

    /// "+4 gegenüber den 7 Tagen davor", "−3 gegenüber den 30 Tagen davor", "Wie in den 7 Tagen davor"
    /// (less than a point apart), "Noch kein Vergleich mit davor".
    public var changeLine: String {
        guard let difference = overview.difference else { return "Noch kein Vergleich mit davor" }
        guard abs(difference) >= 1 else { return "Wie in den \(days) Tagen davor" }
        return "\(Self.signed(InsightText.whole(difference))) gegenüber den \(days) Tagen davor"
    }

    /// "6 von 7 Nächten mit Schlafwert".
    public var coverageLine: String { "\(scoredNights) von \(days) Nächten mit Schlafwert" }

    /// The regularity tile: "82", and its label.
    public var regularityValue: String? { regularity.map { "\(max(0, InsightText.whole($0.sri)))" } }

    /// The bank tile: "−1 h 20 min" and "+45 min in 7 Tagen" (nil in the evening).
    public var bankValue: String? { bank.map { ReportCopy.bankText($0.end) } }
    public var bankSubtitle: String? {
        guard let change = bank?.change else { return nil }
        return "\(ReportCopy.bankText(change)) in \(days) Tagen"
    }

    /// The duration tile: "7 h 12 min" and "Bedarf 7 h 30 min".
    public var durationValue: String? { duration.map { SerenaFormat.duration($0.asleepMinutes) } }
    public var durationSubtitle: String? {
        duration?.needMinutes.map { "Bedarf \(SerenaFormat.duration($0))" }
    }

    /// One row of "Was Serena noch lernen möchte": "Alkohol: Braucht noch 2 Nächte mit."
    public static func learningText(_ progress: InsightFactorProgress) -> String {
        "\(progress.factor.title): \(progress.text)"
    }

    /// The footer, with the evening's addition.
    public var footer: String { evening ? ReportCopy.footer + " " + ReportCopy.eveningFooter : ReportCopy.footer }

    /// Every text the report shows in its current mode (headline, summary, change rows, lever texts, steps) – for
    /// checks such as the evening's calm rule. Titles of factors and sections are not included.
    public var texts: [String] {
        var all = [headline] + summary + [changeLine, coverageLine]
        all += improved.map(\.sentence) + worsened.map(\.sentence)
        all += levers.map { $0.text(evening: evening) } + steps.map(\.text)
        all += learning.map(\.text)
        return all
    }

    /// "+4", "−3", "±0".
    static func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "±0"
    }
}
