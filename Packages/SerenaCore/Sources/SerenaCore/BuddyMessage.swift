import Foundation

// The Buddy: Serena's quiet companion, a lavender crescent moon hugging a small cloud. It has one anchor –
// a row on the Heute card (plus the empty states) – and says at most one calm thing at a time: no debt or
// points in the evening, nothing at night, no praise for things that didn't happen. This file decides the
// phase of the day and what the Buddy says, from plain values, so the rules are tested on Linux; the
// figure, its poses and motion live in the iOS app.
//
// Texts follow the Buddy handoff's microcopy (07_MICROCOPY_DE) word for word where one fits.

/// How present the Buddy is ("Buddy-Hinweise" in the settings, synced with `SerenaSettings`).
public enum BuddyPresence: String, Codable, CaseIterable, Sendable {
    /// Figure and comments, plus a one-line preview of the evening during the day.
    case full
    /// Figure and comments when there is something to say (default).
    case compact
    /// No figure and no proactive comments. Every function stays, and so do the screens' own texts
    /// (`BuddyCopy`, `BuddyMessage.empty`).
    case quiet

    public var title: String {
        switch self {
        case .full: "Ausführlich"
        case .compact: "Kompakt"
        case .quiet: "Leise"
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BuddyPresence(rawValue: raw) ?? .compact
    }
}

/// The figure's pose. The app maps it to its images (eyes closed for `resting`, open for the others) and
/// falls back to the neutral one for poses it has no image for.
public enum BuddyPose: String, CaseIterable, Sendable {
    /// Eyes closed: evening, night, empty states.
    case resting
    /// Eyes open: the day.
    case neutral
    /// Eyes open with a small nod: the morning.
    case morning
    /// Calm and steady: old data, an incomplete night.
    case supportive
    /// One short gesture, only after a confirmed save and never at night.
    case celebrating
}

/// The part of the day the Heute card and the Buddy follow. One function for every screen: the Heute card,
/// the Buddy row and the debt row (hidden in the evening and at night).
public enum BuddyPhase: String, CaseIterable, Sendable {
    /// A night is open ("Ins Bett"), or lights-out has passed and nobody woke up since.
    case night
    /// After waking up, until 12:00.
    case morning
    /// 12:00 until the evening.
    case day
    /// From an hour before the wind-down (18:00 without a plan) until the night.
    case evening

    /// The evening starts this long before the wind-down.
    public static let eveningLead: TimeInterval = 3600
    /// Without a plan the evening starts at 18:00 (`DayClock.nightStartHour`).
    public static let eveningHour = DayClock.nightStartHour
    /// Before 05:00 without a wake-up it is still night (the same hour `DayAnalysis.tonightWakeDay` uses).
    public static let morningHour = 5
    /// A lights-out, wake-up or evening start longer ago than this doesn't decide the phase any more.
    public static let reach: TimeInterval = 12 * 3600

    /// The phase at `now`.
    /// - Parameters:
    ///   - openNightSince: "Ins Bett" of the night that is still open.
    ///   - windDownAt: tonight's wind-down (`TonightOutlook.bedtime`); nil without a plan.
    ///   - lightsOutAt: tonight's lights-out.
    ///   - wokeAt: the wake-up of the most recent night.
    ///
    /// In order: an open night is night; after lights-out it stays night until a wake-up (at the latest
    /// until the next 05:00, so a plan the app hasn't refreshed since the evening doesn't hold the morning
    /// back); a wake-up in the last 12 hours before 12:00 is morning; from the wind-down − 60 min (18:00
    /// without a plan) it is evening; before 05:00 it is night; before 12:00 morning; otherwise day.
    public static func phase(now: Date, openNightSince: Date?, windDownAt: Date?, lightsOutAt: Date?, wokeAt: Date?,
                             clock: DayClock) -> BuddyPhase {
        if let since = openNightSince, since <= now { return .night }
        let woke = wokeAt.flatMap { $0 <= now && now.timeIntervalSince($0) < reach ? $0 : nil }
        if let lightsOut = lightsOutAt, lightsOut <= now, now.timeIntervalSince(lightsOut) < reach,
           morning(after: lightsOut, clock: clock).map({ now < $0 }) ?? true,
           !(woke.map { $0 >= lightsOut } ?? false) {
            return .night
        }
        let hour = clock.hour(now)
        if woke != nil, hour < DayClock.nightEndHour { return .morning }
        let start = windDownAt.map { $0.addingTimeInterval(-eveningLead) }
            ?? clock.date(day: clock.day(now), minutes: eveningHour * 60)
        if let start, start <= now, now.timeIntervalSince(start) < reach,
           hour >= DayClock.nightEndHour || (lightsOutAt.map { now < $0 } ?? false) {
            return .evening
        }
        if hour < morningHour { return .night }
        if hour < DayClock.nightEndHour { return .morning }
        return .day
    }

    /// Sleep debt may show (morning and day): never in the evening, when it would only add pressure, and
    /// not at night.
    public var showsSleepDebt: Bool { self == .morning || self == .day }

    /// The first `morningHour` (05:00) after `date`.
    static func morning(after date: Date, clock: DayClock) -> Date? {
        let day = clock.day(date)
        if let sameDay = clock.date(day: day, minutes: morningHour * 60), sameDay > date { return sameDay }
        return clock.date(day: clock.day(day, adding: 1), minutes: morningHour * 60)
    }
}

/// What the app knows at a moment – plain values, so the rules run anywhere.
public struct BuddyContext: Sendable {
    /// The most recent night Serena has.
    public struct LastNight: Equatable, Sendable {
        public var wakeDay: String
        /// Serena has the whole night (its times and a score). False for a diary night without times or a
        /// night the story calls "Zu wenige Daten".
        public var isComplete: Bool
        /// The night story's headline, for the card's title.
        public var headline: String?
        /// The night has only a source's time in bed and no sleep (`SleepAnalysis.inBedOnly`): the source's
        /// name to show (`SleepSource.displayName`, "Sleep Cycle"). Such a night is never complete.
        public var inBedOnlySource: String?

        public init(wakeDay: String, isComplete: Bool, headline: String? = nil, inBedOnlySource: String? = nil) {
            self.wakeDay = wakeDay
            self.isComplete = isComplete && inBedOnlySource == nil
            self.headline = headline
            self.inBedOnlySource = inBedOnlySource
        }
    }

    public var now: Date
    public var clock: DayClock
    /// "Ins Bett" of the night that is still open.
    public var openNightSince: Date?
    /// Serena has at least one night (Apple Health or the diary).
    public var hasNights: Bool
    /// Serena reads sleep from Apple Health.
    public var healthConnected: Bool
    /// The last successful Apple Health read. nil means unknown (not read yet since launch) – never stale.
    public var lastRefresh: Date?
    public var lastNight: LastNight?
    /// Tonight's wind-down and lights-out (`TonightOutlook.bedtime`).
    public var windDownAt: Date?
    public var lightsOutAt: Date?
    /// The wake-up of the most recent night.
    public var wokeAt: Date?
    /// Tonight's evening routine is ticked off (`HabitCatalog.windDown`).
    public var windDownDone: Bool
    /// Whole days between the previous app opening and this one (device-only); nil when unknown.
    public var daysSinceLastOpen: Int?
    /// The evening action of the top score lever (`ScoreCoach`), passed in by the app. The evening message
    /// uses it instead of the default sentence – unless it speaks of debt, a bank or points.
    public var eveningAction: String?
    /// The report line for the day (`TrendReports.buddyLine`): "Dein Wochenbericht ist da." on the report
    /// day, else at most one trend sentence (`TrendNotice`); nil = nothing to report.
    public var reportLine: String?

    public init(now: Date, clock: DayClock, openNightSince: Date? = nil, hasNights: Bool = true,
                healthConnected: Bool = false, lastRefresh: Date? = nil, lastNight: LastNight? = nil,
                windDownAt: Date? = nil, lightsOutAt: Date? = nil, wokeAt: Date? = nil, windDownDone: Bool = false,
                daysSinceLastOpen: Int? = nil, eveningAction: String? = nil, reportLine: String? = nil) {
        self.now = now
        self.clock = clock
        self.openNightSince = openNightSince
        self.hasNights = hasNights
        self.healthConnected = healthConnected
        self.lastRefresh = lastRefresh
        self.lastNight = lastNight
        self.windDownAt = windDownAt
        self.lightsOutAt = lightsOutAt
        self.wokeAt = wokeAt
        self.windDownDone = windDownDone
        self.daysSinceLastOpen = daysSinceLastOpen
        self.eveningAction = eveningAction
        self.reportLine = reportLine
    }

    public var phase: BuddyPhase {
        BuddyPhase.phase(now: now, openNightSince: openNightSince, windDownAt: windDownAt, lightsOutAt: lightsOutAt,
                         wokeAt: wokeAt, clock: clock)
    }

    /// Apple Health is connected and its last read is older than `BuddyMessage.staleAfter`. An unknown last
    /// read is not stale.
    public var isStale: Bool {
        guard healthConnected, let lastRefresh else { return false }
        return now.timeIntervalSince(lastRefresh) > BuddyMessage.staleAfter
    }

    /// The local day of `now`.
    public var today: String { clock.day(now) }
}

/// What a Buddy button does. The app routes it (sheet, tab, settings page).
public enum BuddyAction: Hashable, Sendable {
    /// The Abendroutine sheet.
    case openRoutine
    /// The Schlafnotiz sheet for a night.
    case addNote(wakeDay: String)
    /// The night's detail.
    case showNight(wakeDay: String)
    /// Complete a night: the check-in, or the night editor when there are no diary times.
    case completeNight(wakeDay: String)
    /// Settings › Apple Health, where the last read shows.
    case showDataStatus
    /// Settings › Buddy.
    case openSettings
    /// Enter a night by hand.
    case addNight
    /// The Bericht sheet (7 days).
    case showReport

    public var title: String {
        switch self {
        case .openRoutine: "Abendroutine öffnen"
        case .addNote: "Schlafnotiz hinzufügen"
        case .showNight: "Details ansehen"
        case .completeNight: "Angaben ergänzen"
        case .showDataStatus: "Datenstand ansehen"
        case .openSettings: "Einstellungen"
        case .addNight: "Nacht eintragen"
        case .showReport: "Bericht ansehen"
        }
    }
}

/// The handoff's sentences (07_MICROCOPY_DE), word for word. The screens use them as their own texts in
/// every presence – "Leise" included – the Buddy only adds its figure next to them.
public enum BuddyCopy {
    /// No night yet (Heute, Nächte, widgets).
    public static let empty = "Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt."
    /// After three or more days away.
    public static let reentry = "Du kannst heute wieder mit einer kleinen Abendroutine beginnen."
    /// Last night is missing or incomplete.
    public static let incomplete = "Für diese Nacht liegt noch keine vollständige Aufzeichnung vor."
    /// The morning offer.
    public static let offer = "Die Nacht ist erfasst. Möchtest du den Verlauf ansehen oder eine kurze Notiz ergänzen?"
    /// Apple Health hasn't been read for a while.
    public static let stale = "Die angezeigten Daten sind noch nicht aktuell. Den letzten Stand findest du bei der Quelle."
    /// Only after the store confirmed the save.
    public static let noteSaved = "Deine Schlafnotiz ist gespeichert."
    /// The save failed; the sheet stays open with the input.
    public static let saveFailed = "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da."
    public static let saveRetry = "Erneut speichern"
    /// Once after the Buddy row was closed three times in seven days (action: `BuddyAction.openSettings`).
    public static let reduceHints = "Du kannst die Buddy-Hinweise jederzeit leiser stellen."
    /// After a correction, once it is saved.
    public static let correctionSaved = "Danke, ich verwende die korrigierte Angabe."
    /// A night with only a source's time in bed (`InBedOnlyNight.message`), in every presence.
    public static func inBedOnly(source: String) -> String {
        "Für diese Nacht liegt nur die Zeit im Bett vor (\(source)) – ohne Schlafzeit gibt es keinen Schlafwert."
    }
    /// The evening without a lever from the app.
    public static let evening = "Deine Abendroutine ist bereit, wann immer du magst."
    /// Settings footer for "Buddy-Hinweise".
    public static let presenceFooter = "Leise blendet den Buddy aus. Alle Funktionen bleiben gleich."
    /// The day line on the report day (action: `BuddyAction.showReport`).
    public static let reportReady = "Dein Wochenbericht ist da."

    /// Never said (handoff, "Nicht verwenden"), compared without case.
    public static let bannedPhrases = [
        "Du hast mich enttäuscht", "Schon wieder versagt", "Du musst für mich weitermachen", "Garantiert klappt das",
        "Ich weiß genau, wie du dich fühlst",
    ]

    /// Words that put pressure on an evening: debt, a bank, points (compared without case, as parts of words).
    public static let eveningPressureWords = ["schuld", "konto", "punkt", "garantiert", "versagt", "enttäusch"]

    /// The text is calm enough for the evening and the night: no debt, bank or points, no banned phrase.
    public static func isCalmForEvening(_ text: String) -> Bool {
        let lower = text.lowercased()
        return !eveningPressureWords.contains { lower.contains($0) }
            && !bannedPhrases.contains { lower.contains($0.lowercased()) }
    }
}

/// One thing the Buddy says on the Heute card: a short text in the handoff's words, a pose and at most one
/// action. `message(for:presence:)` decides which, or nothing.
public struct BuddyMessage: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case stale
        case incomplete
        case offer
        case reentry
        case evening
        case report
        case preview
        case empty
    }

    public var kind: Kind
    public var pose: BuddyPose
    public var text: String
    public var action: BuddyAction?

    public init(kind: Kind, pose: BuddyPose, text: String, action: BuddyAction? = nil) {
        self.kind = kind
        self.pose = pose
        self.text = text
        self.action = action
    }

    /// Stable per kind; the app keys "Hinweis ausblenden" by it plus the phase and the day.
    public var id: String { kind.rawValue }

    /// Apple Health data older than this counts as not current.
    public static let staleAfter: TimeInterval = 12 * 3600
    /// The app wasn't opened for this many days: the re-entry sentence.
    public static let reentryDays = 3

    /// The empty state. A screen without nights shows this text and action in every presence; in "Leise" it
    /// just has no figure.
    public static let empty = BuddyMessage(kind: .empty, pose: .resting, text: BuddyCopy.empty, action: .openRoutine)

    /// What the Buddy says now, or nil.
    ///
    /// - "Leise" (`.quiet`): always nil – no proactive comment at all. The screens keep their own texts:
    ///   the empty state (`BuddyMessage.empty`), an incomplete night (`BuddyCopy.incomplete`), save results.
    /// - Otherwise, the first that applies:
    ///   1. night: nil (the night stays still);
    ///   2. Apple Health not read for 12 h (unknown is fine): the data-status sentence;
    ///   3. morning: no nights at all → the empty state; this morning's night complete → the offer to look at
    ///      it or add a note; this morning's night in bed only → `BuddyCopy.inBedOnly`; else → "keine
    ///      vollständige Aufzeichnung";
    ///   4. three or more days away: the re-entry sentence;
    ///   5. evening: nothing once the routine is ticked off; else the app's lever text when it is calm, or
    ///      the default sentence – never debt or points;
    ///   6. day: the empty state without nights; then the report line when the app has one (the report
    ///      day's "Dein Wochenbericht ist da." or one trend sentence, with "Bericht ansehen"); else with
    ///      "Ausführlich" a one-line preview of the evening; with "Kompakt" nothing.
    public static func message(for context: BuddyContext, presence: BuddyPresence) -> BuddyMessage? {
        guard presence != .quiet else { return nil }
        let phase = context.phase
        guard phase != .night else { return nil }
        if context.isStale {
            return BuddyMessage(kind: .stale, pose: .supportive, text: BuddyCopy.stale, action: .showDataStatus)
        }
        let today = context.today
        if phase == .morning {
            guard context.hasNights else { return empty }
            let last = context.lastNight.flatMap { $0.wakeDay == today ? $0 : nil }
            if let last, last.isComplete {
                return BuddyMessage(kind: .offer, pose: .morning, text: BuddyCopy.offer, action: .showNight(wakeDay: today))
            }
            let text = last?.inBedOnlySource.map { BuddyCopy.inBedOnly(source: $0) } ?? BuddyCopy.incomplete
            return BuddyMessage(kind: .incomplete, pose: .supportive, text: text, action: .completeNight(wakeDay: today))
        }
        if let days = context.daysSinceLastOpen, days >= reentryDays {
            return BuddyMessage(kind: .reentry, pose: .neutral, text: BuddyCopy.reentry, action: .openRoutine)
        }
        if phase == .evening {
            guard !context.windDownDone else { return nil }
            return BuddyMessage(kind: .evening, pose: .resting, text: eveningText(context.eveningAction), action: .openRoutine)
        }
        guard context.hasNights else { return empty }
        if let line = reportText(context.reportLine) {
            return BuddyMessage(kind: .report, pose: .neutral, text: line, action: .showReport)
        }
        guard presence == .full, let preview = previewText(context) else { return nil }
        return BuddyMessage(kind: .preview, pose: .neutral, text: preview)
    }

    /// The app's lever text when it is calm enough for the evening, else the default sentence.
    static func eveningText(_ action: String?) -> String {
        let text = action?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty, BuddyCopy.isCalmForEvening(text) else { return BuddyCopy.evening }
        return text
    }

    /// The app's report line, trimmed; nil when blank or when it holds a banned phrase.
    static func reportText(_ line: String?) -> String? {
        let text = line?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lower = text.lowercased()
        guard !text.isEmpty, !BuddyCopy.bannedPhrases.contains(where: { lower.contains($0.lowercased()) }) else { return nil }
        return text
    }

    /// "Heute Abend: Abendroutine ab 21:45 · Licht aus 22:30." – nil without a plan.
    static func previewText(_ context: BuddyContext) -> String? {
        func time(_ date: Date) -> String { ClockMinutes.text(context.clock.minutesAfterMidnight(date)) }
        var parts: [String] = []
        if let windDown = context.windDownAt { parts.append("Abendroutine ab \(time(windDown))") }
        if let lightsOut = context.lightsOutAt { parts.append("Licht aus \(time(lightsOut))") }
        guard !parts.isEmpty else { return nil }
        return "Heute Abend: " + parts.joined(separator: " · ") + "."
    }
}
