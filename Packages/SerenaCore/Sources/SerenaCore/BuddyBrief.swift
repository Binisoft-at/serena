import Foundation

/// What the Buddy hands the watch with the brief: the open question for a morning and the week at a glance.
/// Every string is built on the iPhone in German (`BuddyQuestions`, `TrendReports`), so the watch only shows
/// them. It rides over WatchConnectivity between the person's own devices and is stripped before the brief
/// goes to the widgets and complications (`SerenaBrief.forWidgets`). Decoding is lenient: a part this build
/// can't read is nil, and an older payload without it decodes too.
public struct BuddyBrief: Codable, Equatable, Sendable {
    /// The question for the morning of `wakeDay` (`QuestionOffer`, moment `.morning`).
    public struct Question: Codable, Equatable, Sendable {
        /// The question id, a `NightTag` id – "Ja" sets this tag on the night.
        public var id: String
        public var wakeDay: String
        public var text: String
        /// "Warum diese Frage?"
        public var why: String

        public init(id: String, wakeDay: String, text: String, why: String) {
            self.id = id
            self.wakeDay = wakeDay
            self.text = text
            self.why = why
        }

        /// The morning offer as it travels to the watch; nil for an evening offer (the watch asks in the morning).
        public init?(offer: QuestionOffer) {
            guard offer.moment == .morning else { return nil }
            self.init(id: offer.questionID, wakeDay: offer.wakeDay, text: offer.text, why: offer.why)
        }

        /// One of the check-in's quick tags: shown there as the highlighted tag, not as a row of its own.
        public var inCheckIn: Bool { NightTag.quickCheckInIDs.contains(id) }

        private enum CodingKeys: String, CodingKey { case id, wakeDay, text, why }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            wakeDay = try c.decode(String.self, forKey: .wakeDay)
            text = try c.decode(String.self, forKey: .text)
            why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? QuestionCopy.whyGeneral
        }
    }

    /// The 7-day report at a glance ("Deine Woche", the watch's week row and view).
    public struct Week: Codable, Equatable, Sendable {
        /// The report's last wake day.
        public var endDay: String
        /// The day the week row shows (the report day); nil = whenever there is a week.
        public var reportDay: String?
        /// "15.–21. Dez."
        public var windowText: String
        /// Mean score, "78".
        public var mean: Int?
        /// "+4", "−3", "±0"; nil without a window before.
        public var changeText: String?
        public var headline: String
        /// The biggest lever's title ("Schlafzeitpunkt").
        public var lever: String?
        /// The first next step.
        public var step: String?

        public init(endDay: String, reportDay: String? = nil, windowText: String, mean: Int?, changeText: String?,
                    headline: String, lever: String? = nil, step: String? = nil) {
            self.endDay = endDay
            self.reportDay = reportDay
            self.windowText = windowText
            self.mean = mean
            self.changeText = changeText
            self.headline = headline
            self.lever = lever
            self.step = step
        }

        /// The glance of a report (make it for the day, so it carries the day texts); nil when the report is
        /// empty.
        public init?(report: TrendReport, reportDay: String? = nil) {
            guard !report.isEmpty else { return nil }
            self.init(endDay: report.to, reportDay: reportDay, windowText: ScoreOverview.rangeText(report.from, report.to),
                      mean: report.meanScore.map(InsightText.whole),
                      changeText: report.overview.difference.map { TrendReport.signed(InsightText.whole($0)) },
                      headline: report.headline, lever: report.levers.first?.title, step: report.steps.first?.text)
        }

        /// "Ø 78 · +4" for the week row.
        public var summaryText: String? {
            guard let mean else { return nil }
            return ["Ø \(mean)", changeText].compactMap { $0 }.joined(separator: " · ")
        }

        private enum CodingKeys: String, CodingKey {
            case endDay, reportDay, windowText, mean, changeText, headline, lever, step
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            endDay = try c.decode(String.self, forKey: .endDay)
            reportDay = (try? c.decodeIfPresent(String.self, forKey: .reportDay)) ?? nil
            windowText = (try? c.decodeIfPresent(String.self, forKey: .windowText)) ?? ""
            mean = (try? c.decodeIfPresent(Int.self, forKey: .mean)) ?? nil
            changeText = (try? c.decodeIfPresent(String.self, forKey: .changeText)) ?? nil
            headline = (try? c.decodeIfPresent(String.self, forKey: .headline)) ?? ""
            lever = (try? c.decodeIfPresent(String.self, forKey: .lever)) ?? nil
            step = (try? c.decodeIfPresent(String.self, forKey: .step)) ?? nil
        }
    }

    public var question: Question?
    public var week: Week?

    public init(question: Question? = nil, week: Week? = nil) {
        self.question = question
        self.week = week
    }

    /// Nothing to hand over.
    public var isEmpty: Bool { question == nil && week == nil }

    private enum CodingKeys: String, CodingKey { case question, week }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        question = (try? c.decodeIfPresent(Question.self, forKey: .question)) ?? nil
        week = (try? c.decodeIfPresent(Week.self, forKey: .week)) ?? nil
    }
}
