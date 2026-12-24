import Foundation

/// An answer to a Buddy question (`BuddyQuestions`). "Ja" becomes a diary tag of the question's night; the
/// others go only into the device-only `QuestionLog`.
public enum QuestionAnswer: String, Codable, CaseIterable, Sendable {
    case yes, no, unsure, mute

    /// "Ja" · "Nein" · "Weiß nicht" · "Nicht mehr fragen".
    public var title: String {
        switch self {
        case .yes: "Ja"
        case .no: "Nein"
        case .unsure: "Weiß nicht"
        case .mute: "Nicht mehr fragen"
        }
    }
}

/// When a question is shown: the morning of its wake day (check-in, Heute, the watch), or the evening before
/// (Abendroutine, only for questions with an evening text).
public enum QuestionMoment: String, Codable, CaseIterable, Sendable {
    case morning, evening
}

/// Why a pinned question was settled without an answer, so it neither counts as unanswered nor comes back.
public enum QuestionDrop: String, Codable, Sendable {
    /// The tag is already on the night (check-in, Schlafnotiz, another device).
    case tagged
    /// The morning check-in is done and the tag was one of its quick tags.
    case checkIn
    /// Apple Health measured the factor for that day.
    case measured
    /// "Kurze Fragen" was turned off, or the question was muted.
    case off
}

/// What a question's past answers say (`QuestionLog.stats`).
public struct QuestionStats: Equatable, Sendable {
    /// The newest wake day the question was asked for (`Entry.wasAsked`), future pins included.
    public var lastOffered: String?
    /// The newest wake day with "Ja" (or with the tag already set when it was asked).
    public var lastYes: String?
    /// "Nein" answers in a row, newest first ("Weiß nicht" or "Ja" ends the run; unanswered days don't).
    public var noStreak: Int
    /// "Weiß nicht" answers in a row, newest first.
    public var unsureStreak: Int
    /// The wake day of the newest answer.
    public var lastAnswered: String?

    public init(lastOffered: String? = nil, lastYes: String? = nil, noStreak: Int = 0, unsureStreak: Int = 0,
                lastAnswered: String? = nil) {
        self.lastOffered = lastOffered
        self.lastYes = lastYes
        self.noStreak = noStreak
        self.unsureStreak = unsureStreak
        self.lastAnswered = lastAnswered
    }
}

/// The Buddy's question history on this iPhone: which question was pinned for which wake day and how it was
/// answered, and when a muted question was allowed again. Device-only (UserDefaults `storageKey`, never iCloud,
/// KVS or CSV) – it holds question ids, answers and times, no Health value. Lost on reinstall, which only resets
/// the back-off. Decoding is lenient (an entry this build can't read is skipped; an unknown answer reads as
/// unanswered; a log without the mute fields reads as one without mutes), and the log keeps `keepDays` days.
///
/// One entry per wake day: the question for night W is pinned on W−1 (`BuddyQuestions.pick`) and never
/// swapped, so answers don't gather on bad nights.
public struct QuestionLog: Codable, Equatable, Sendable {
    public static let storageKey = "serena.buddy.questions"
    /// Entries older than this many days are pruned.
    public static let keepDays = 180

    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        /// The question (`BuddyQuestion.id`, a `NightTag` id).
        public var questionID: String
        /// The night the question is about.
        public var wakeDay: String
        /// The calendar day it was pinned (normally the day before `wakeDay`).
        public var pinnedOn: String
        public var answer: QuestionAnswer?
        public var answeredAt: Date?
        /// Where it was answered (nil for an answer from the watch or of unknown origin).
        public var moment: QuestionMoment?
        /// Settled without an answer by the morning re-check.
        public var dropped: QuestionDrop?
        /// When the drop was stored (nil for a drop stored without a time).
        public var droppedAt: Date?

        public var id: String { wakeDay }

        public init(questionID: String, wakeDay: String, pinnedOn: String, answer: QuestionAnswer? = nil,
                    answeredAt: Date? = nil, moment: QuestionMoment? = nil, dropped: QuestionDrop? = nil,
                    droppedAt: Date? = nil) {
            self.questionID = questionID
            self.wakeDay = wakeDay
            self.pinnedOn = pinnedOn
            self.answer = answer
            self.answeredAt = answeredAt
            self.moment = moment
            self.dropped = dropped
            self.droppedAt = droppedAt
        }

        /// Pinned and still waiting: no answer and not dropped.
        public var isOpen: Bool { answer == nil && dropped == nil }

        /// Counts as asked: answered, still open, or settled by the person's own check-in or tag (it was in front
        /// of them). A drop because Health measured it or the questions were off doesn't count.
        public var wasAsked: Bool { answer != nil || dropped == nil || dropped == .tagged || dropped == .checkIn }

        private enum CodingKeys: String, CodingKey {
            case questionID, wakeDay, pinnedOn, answer, answeredAt, moment, dropped, droppedAt
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            questionID = try c.decode(String.self, forKey: .questionID)
            wakeDay = try c.decode(String.self, forKey: .wakeDay)
            pinnedOn = (try? c.decodeIfPresent(String.self, forKey: .pinnedOn)) ?? wakeDay
            answer = ((try? c.decodeIfPresent(String.self, forKey: .answer)) ?? nil).flatMap(QuestionAnswer.init(rawValue:))
            answeredAt = (try? c.decodeIfPresent(Date.self, forKey: .answeredAt)) ?? nil
            moment = ((try? c.decodeIfPresent(String.self, forKey: .moment)) ?? nil).flatMap(QuestionMoment.init(rawValue:))
            dropped = ((try? c.decodeIfPresent(String.self, forKey: .dropped)) ?? nil).flatMap(QuestionDrop.init(rawValue:))
            droppedAt = dropped == nil ? nil : (try? c.decodeIfPresent(Date.self, forKey: .droppedAt)) ?? nil
        }
    }

    /// By wake day, oldest first, at most one per wake day.
    public private(set) var entries: [Entry]
    /// The settings' muted questions the last time this iPhone looked (`followMutes`), sorted.
    public private(set) var knownMutes: [String] = []
    /// When this iPhone last saw each question allowed again after a mute (`followMutes`).
    public private(set) var mutesLifted: [String: Date] = [:]

    public init(entries: [Entry] = []) {
        self.entries = Self.normalized(entries)
    }

    private enum CodingKeys: String, CodingKey { case entries, knownMutes, mutesLifted }

    /// Lenient: entries that don't decode (no id, no valid day) are skipped, the rest stays; missing or unreadable
    /// mute fields read as none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent([Lenient].self, forKey: .entries)) ?? nil
        entries = Self.normalized((raw ?? []).compactMap(\.entry))
        knownMutes = Self.muteIDs(((try? c.decodeIfPresent([String].self, forKey: .knownMutes)) ?? nil) ?? [])
        let lifted = ((try? c.decodeIfPresent([String: Date].self, forKey: .mutesLifted)) ?? nil) ?? [:]
        mutesLifted = lifted.filter { !$0.key.isEmpty }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(entries, forKey: .entries)
        try c.encode(knownMutes, forKey: .knownMutes)
        try c.encode(mutesLifted, forKey: .mutesLifted)
    }

    private struct Lenient: Decodable {
        var entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }

    /// One entry per valid wake day (the last copy wins), oldest first.
    static func normalized(_ entries: [Entry]) -> [Entry] {
        var byDay: [String: Entry] = [:]
        for entry in entries where BinisoftExchange.isDay(entry.wakeDay) && !entry.questionID.isEmpty {
            byDay[entry.wakeDay] = entry
        }
        return byDay.values.sorted { $0.wakeDay < $1.wakeDay }
    }

    // MARK: Reading

    /// The question pinned for `wakeDay`, answered or not.
    public func pinned(for wakeDay: String) -> Entry? { entries.first { $0.wakeDay == wakeDay } }

    /// The question's history up to any day (future pins count as offered).
    public func stats(_ questionID: String) -> QuestionStats {
        var stats = QuestionStats()
        let mine = entries.filter { $0.questionID == questionID }
        stats.lastOffered = mine.last(where: \.wasAsked)?.wakeDay
        stats.lastYes = mine.last { $0.answer == .yes || ($0.answer == nil && $0.dropped == .tagged) }?.wakeDay
        let answered = mine.filter { $0.answer != nil && $0.answer != .mute }.reversed()
        stats.lastAnswered = answered.first?.wakeDay
        stats.noStreak = answered.prefix { $0.answer == .no }.count
        stats.unsureStreak = answered.prefix { $0.answer == .unsure }.count
        return stats
    }

    /// "Nein" this many times in a row …
    public static let irrelevantNoStreak = 8
    /// … and no "Ja" for this many days: the tag counts as irrelevant and the question pauses for
    /// `irrelevantPauseDays`.
    public static let irrelevantYesDays = 60
    public static let irrelevantPauseDays = 30
    /// "Weiß nicht" this many times in a row pauses the question for `unsurePauseDays`.
    public static let unsureStreak = 3
    public static let unsurePauseDays = 14
    /// This many asked wake days in a row without an answer pause every question for `ignoredPauseDays`.
    public static let ignoredStreak = 3
    public static let ignoredPauseDays = 7

    /// Tags the person said "Nein" to `irrelevantNoStreak` times in a row, with no "Ja" in the last
    /// `irrelevantYesDays` days before `today`.
    public func irrelevantTags(today: String) -> Set<String> {
        Set(Set(entries.map(\.questionID)).filter { isIrrelevant($0, on: today) })
    }

    func isIrrelevant(_ questionID: String, on day: String) -> Bool {
        let stats = stats(questionID)
        guard stats.noStreak >= Self.irrelevantNoStreak else { return false }
        guard let yes = stats.lastYes else { return true }
        return Self.days(from: yes, to: day) > Self.irrelevantYesDays
    }

    /// The first wake day the question may be asked again after a pause from its own answers; nil when it
    /// isn't paused (derived from the log, never stored).
    public func resumesOn(_ questionID: String) -> String? {
        let stats = stats(questionID)
        var resume: String?
        if stats.noStreak >= Self.irrelevantNoStreak, let last = stats.lastAnswered {
            let yesIsOld = stats.lastYes.map { Self.days(from: $0, to: last) > Self.irrelevantYesDays } ?? true
            if yesIsOld { resume = BinisoftExchange.day(last, adding: Self.irrelevantPauseDays) }
        }
        if stats.unsureStreak >= Self.unsureStreak, let last = stats.lastAnswered {
            let day = BinisoftExchange.day(last, adding: Self.unsurePauseDays)
            resume = [resume, day].compactMap { $0 }.max()
        }
        return resume
    }

    /// The first wake day questions may come again after `ignoredStreak` asked wake days in a row went
    /// unanswered and unsettled (counting the days before `today` only – on its own day a question may still be
    /// answered); nil when there is no such pause.
    public func globalResumesOn(today: String) -> String? {
        let asked = entries.filter { $0.wakeDay < today && $0.wasAsked }.suffix(Self.ignoredStreak)
        guard asked.count == Self.ignoredStreak, asked.allSatisfy(\.isOpen), let newest = asked.last else {
            return nil
        }
        return BinisoftExchange.day(newest.wakeDay, adding: Self.ignoredPauseDays)
    }

    /// Questions may be pinned for `wakeDay`: no global pause covers it.
    public func allowsQuestions(on wakeDay: String, today: String) -> Bool {
        guard let resume = globalResumesOn(today: today) else { return true }
        return wakeDay >= resume
    }

    // MARK: Writing

    /// Pins `questionID` for `wakeDay`. A day keeps its first pin – the question is never swapped. Returns
    /// true when the log changed.
    @discardableResult
    public mutating func pin(_ questionID: String, for wakeDay: String, on day: String) -> Bool {
        guard BinisoftExchange.isDay(wakeDay), !questionID.isEmpty, pinned(for: wakeDay) == nil else { return false }
        entries = Self.normalized(entries + [Entry(questionID: questionID, wakeDay: wakeDay, pinnedOn: day)])
        return true
    }

    /// An answer for the question of `wakeDay` (from the iPhone card or a watch event). Idempotent: the same
    /// answer again changes nothing. An answer always wins over a drop; a day without a pin gets one. Returns
    /// true when the log changed.
    @discardableResult
    public mutating func record(_ answer: QuestionAnswer, questionID: String, wakeDay: String, at date: Date,
                                moment: QuestionMoment? = nil) -> Bool {
        guard BinisoftExchange.isDay(wakeDay), !questionID.isEmpty else { return false }
        var entry = pinned(for: wakeDay)
            ?? Entry(questionID: questionID, wakeDay: wakeDay, pinnedOn: BinisoftExchange.day(wakeDay, adding: -1) ?? wakeDay)
        if entry.questionID == questionID, entry.answer == answer { return false }
        entry.questionID = questionID
        entry.answer = answer
        entry.answeredAt = date
        entry.moment = moment
        entry.dropped = nil
        entry.droppedAt = nil
        replace(entry)
        return true
    }

    /// "Rückgängig": the answer of `wakeDay` is removed; the pin stays, so the day keeps its question.
    /// Returns true when the log changed.
    @discardableResult
    public mutating func undo(wakeDay: String) -> Bool {
        guard var entry = pinned(for: wakeDay), entry.answer != nil else { return false }
        entry.answer = nil
        entry.answeredAt = nil
        entry.moment = nil
        replace(entry)
        return true
    }

    /// Settles the open pin of `wakeDay` without an answer (`BuddyQuestions.update`), noting when (`date`). Returns
    /// true when the log changed.
    @discardableResult
    public mutating func drop(wakeDay: String, because reason: QuestionDrop, at date: Date? = nil) -> Bool {
        guard var entry = pinned(for: wakeDay), entry.isOpen else { return false }
        entry.dropped = reason
        entry.droppedAt = date
        replace(entry)
        return true
    }

    /// Keeps the last `keepDays` days before `today` (future pins stay). Returns true when the log changed.
    @discardableResult
    public mutating func prune(today: String) -> Bool {
        guard let oldest = BinisoftExchange.day(today, adding: -Self.keepDays) else { return false }
        let kept = entries.filter { $0.wakeDay >= oldest }
        guard kept.count != entries.count else { return false }
        entries = kept
        return true
    }

    private mutating func replace(_ entry: Entry) {
        entries = Self.normalized(entries.filter { $0.wakeDay != entry.wakeDay } + [entry])
    }

    // MARK: Mutes

    /// Follows the settings' muted questions (`SerenaSettings.mutedQuestions`) as this iPhone sees them at `date`: a
    /// question muted at the last look and not any more was allowed again at `date` – a reset in Settings,
    /// „Rückgängig“ or a change from another device (seen when it arrives, so a little later than it happened).
    /// Returns true when the log changed.
    @discardableResult
    public mutating func followMutes(_ muted: [String], at date: Date) -> Bool {
        let current = Self.muteIDs(muted)
        guard current != knownMutes else { return false }
        for id in Set(knownMutes).subtracting(current) {
            mutesLifted[id] = max(date, mutesLifted[id] ?? date)
        }
        knownMutes = current
        return true
    }

    /// A „Nicht mehr fragen“ tapped at `date` on another device (the watch, which writes no settings) still goes
    /// into the settings: this iPhone hasn't seen the question allowed again since that tap. A mute is a setting,
    /// not one night's answer, so a newer answer for that night doesn't matter here – but a late or repeated
    /// event never mutes a question again after the mutes were lifted.
    public func acceptsMute(_ questionID: String, tappedAt date: Date) -> Bool {
        let id = questionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return false }
        guard let lifted = mutesLifted[id] else { return true }
        return date > lifted
    }

    /// Muted ids as the log keeps them: the settings' rule (trimmed, no blanks or repeats), sorted.
    static func muteIDs(_ ids: [String]) -> [String] {
        SerenaSettings.questionIDs(ids).sorted()
    }

    // MARK: Storage

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return (try? encoder.encode(self)) ?? Data()
    }

    /// The stored log; an empty one for missing or unreadable data.
    public static func decoded(_ data: Data?) -> QuestionLog {
        guard let data, !data.isEmpty else { return QuestionLog() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(QuestionLog.self, from: data)) ?? QuestionLog()
    }

    /// Whole days from `a` to `b` (0 for an invalid day).
    static func days(from a: String, to b: String) -> Int {
        guard let x = BinisoftExchange.civilDays(a), let y = BinisoftExchange.civilDays(b) else { return 0 }
        return y - x
    }
}
