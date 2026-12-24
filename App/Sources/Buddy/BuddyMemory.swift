import Foundation
import Observation
import SerenaCore

/// What the Heute card remembers on this device (UserDefaults, never synced, no file dates): which Buddy hints
/// were closed, the hint about quieter hints, when the figure last moved, the previous app opening (for the
/// re-entry sentence), that tonight's evening routine was finished while the habit „Abendroutine“ is off, the
/// day the Bericht was opened, and the day's trend line (`TrendNotice`) as its kind and day only – the sentence
/// is rebuilt from the analysis, so no Health-derived number is stored.
///
/// Demo launches and the tour's practice page use an in-memory copy (`practice`), so nothing done there reaches
/// the real app.
@MainActor
@Observable
final class BuddyMemory {
    static let shared = BuddyMemory(defaults: .standard)
    /// Demo launches and the tour: in memory only.
    static let practice = BuddyMemory(defaults: nil)

    /// The memory for `app`.
    static func of(_ app: AppModel) -> BuddyMemory {
        app.isSandbox || app.launch.isDemo ? practice : shared
    }

    /// After this many closes within `closeWindow`, the hint about quieter Buddy hints shows once.
    static let closesForHint = 3
    static let closeWindow: TimeInterval = 7 * 24 * 3600
    /// The figure moves on appearance at most once per session, and not again within this time.
    static let gestureCooldown: TimeInterval = 30 * 60
    /// Closed rows kept (about a week of days and phases).
    static let hiddenLimit = 40

    enum ReduceHint: Int {
        case none = 0
        /// Due: the next Buddy row is the hint.
        case pending = 1
        /// Shown once; never again.
        case shown = 2
    }

    private enum Key {
        static let hidden = "serena.buddy.hidden"
        static let closes = "serena.buddy.closes"
        static let reduceHint = "serena.buddy.reduceHint"
        static let lastGesture = "serena.buddy.lastGesture"
        static let lastOpenDay = "serena.buddy.lastOpenDay"
        static let gapDay = "serena.buddy.gapDay"
        static let gap = "serena.buddy.gap"
        static let routineDone = "serena.eveningRoutine.doneDay"
        static let reportSeen = "serena.buddy.reportSeen"
        /// "<day>|<TrendNotice.Kind>".
        static let notice = "serena.buddy.notice"
    }

    private let defaults: UserDefaults?
    /// Closed rows: "<day>|<phase>".
    private(set) var hidden: Set<String>
    private(set) var reduceHint: ReduceHint
    /// The wake day whose evening routine was finished ("Abendroutine erledigt").
    private(set) var eveningRoutineDoneDay: String?
    /// The calendar day the Bericht was last opened (the report day's line "Dein Wochenbericht ist da." goes
    /// then).
    private(set) var reportSeenDay: String?
    /// The day's trend line, pinned so it doesn't change during the day. Read while a view is drawn, so not
    /// observed.
    @ObservationIgnored private var notice: (day: String, kind: TrendNotice.Kind)?
    /// The day the gap was measured, and the whole days since the opening before it.
    private var gapDay: String?
    private var gap: Int?
    @ObservationIgnored private var closes: [Date]
    @ObservationIgnored private var lastGesture: Date?
    @ObservationIgnored private var lastOpenDay: String?
    @ObservationIgnored private var gesturedThisSession = false

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        hidden = Set(defaults?.stringArray(forKey: Key.hidden) ?? [])
        reduceHint = ReduceHint(rawValue: defaults?.integer(forKey: Key.reduceHint) ?? 0) ?? .none
        eveningRoutineDoneDay = defaults?.string(forKey: Key.routineDone)
        reportSeenDay = defaults?.string(forKey: Key.reportSeen)
        notice = Self.notice(from: defaults?.string(forKey: Key.notice))
        gapDay = defaults?.string(forKey: Key.gapDay)
        gap = defaults?.object(forKey: Key.gap) as? Int
        closes = ((defaults?.array(forKey: Key.closes) as? [Double]) ?? []).map { Date(timeIntervalSince1970: $0) }
        lastGesture = (defaults?.object(forKey: Key.lastGesture) as? Double).map { Date(timeIntervalSince1970: $0) }
        lastOpenDay = defaults?.string(forKey: Key.lastOpenDay)
    }

    // MARK: Closing hints

    /// The key of a row: one per day and part of the day.
    static func key(day: String, phase: BuddyPhase) -> String {
        day + "|" + phase.rawValue
    }

    func isHidden(_ key: String) -> Bool {
        hidden.contains(key)
    }

    /// „Hinweis ausblenden“: hides the row for this part of the day. The third close within seven days makes
    /// the hint about quieter Buddy hints due (once).
    func close(_ key: String, now: Date) {
        hidden.insert(key)
        if hidden.count > Self.hiddenLimit {
            // Keys start with the day, so the smallest are the oldest.
            hidden = Set(hidden.sorted().suffix(Self.hiddenLimit))
        }
        closes = closes.filter { now.timeIntervalSince($0) < Self.closeWindow && $0 <= now } + [now]
        if reduceHint == .none, closes.count >= Self.closesForHint {
            reduceHint = .pending
        }
        save()
    }

    /// The hint about quieter Buddy hints was closed or followed: never again.
    func finishReduceHint() {
        reduceHint = .shown
        save()
    }

    // MARK: Motion

    /// The figure may tilt on appearance: once per session, and not within 30 minutes of the last time.
    func mayGesture(now: Date) -> Bool {
        guard !gesturedThisSession else { return false }
        guard let lastGesture, lastGesture <= now else { return true }
        return now.timeIntervalSince(lastGesture) >= Self.gestureCooldown
    }

    func didGesture(now: Date) {
        gesturedThisSession = true
        lastGesture = now
        save()
    }

    // MARK: Openings

    /// Call when Heute shows (launch, back in the foreground). The first opening on a new day measures the
    /// whole days since the opening before; the Buddy's re-entry sentence reads them that day.
    func registerOpen(today: String, clock: DayClock) {
        guard lastOpenDay != today else { return }
        if let last = lastOpenDay {
            gap = max(0, clock.daysBetween(last, today))
            gapDay = today
        }
        lastOpenDay = today
        save()
    }

    /// Whole days between the previous opening and today's first; nil when unknown or not measured today.
    func daysSinceLastOpen(today: String) -> Int? {
        gapDay == today ? gap : nil
    }

    // MARK: Evening routine

    /// „Abendroutine erledigt“ for the night of `wakeDay` (kept for when the habit „Abendroutine“ is off).
    func markEveningRoutineDone(wakeDay: String) {
        eveningRoutineDoneDay = wakeDay
        save()
    }

    func isEveningRoutineDone(wakeDay: String) -> Bool {
        eveningRoutineDoneDay == wakeDay
    }

    // MARK: Report

    /// The Bericht was opened on `day`.
    func markReportSeen(day: String) {
        guard reportSeenDay != day else { return }
        reportSeenDay = day
        save()
    }

    func isReportSeen(day: String) -> Bool {
        reportSeenDay == day
    }

    /// The kind of the trend line pinned for `day`; nil when none was pinned that day.
    func pinnedNotice(day: String) -> TrendNotice.Kind? {
        notice.flatMap { $0.day == day ? $0.kind : nil }
    }

    /// Pins the day's trend line by its kind (the first one found that day stays all day).
    func pinNotice(_ kind: TrendNotice.Kind, day: String) {
        guard pinnedNotice(day: day) == nil else { return }
        notice = (day, kind)
        save()
    }

    /// "<day>|<kind>" as stored; nil for anything else.
    private static func notice(from stored: String?) -> (day: String, kind: TrendNotice.Kind)? {
        guard let parts = stored?.split(separator: "|", omittingEmptySubsequences: false), parts.count == 2,
              let kind = TrendNotice.Kind(rawValue: String(parts[1])) else { return nil }
        return (String(parts[0]), kind)
    }

    // MARK: Storage

    private func save() {
        guard let defaults else { return }
        defaults.set(hidden.sorted(), forKey: Key.hidden)
        defaults.set(reduceHint.rawValue, forKey: Key.reduceHint)
        defaults.set(closes.map(\.timeIntervalSince1970), forKey: Key.closes)
        if let lastGesture {
            defaults.set(lastGesture.timeIntervalSince1970, forKey: Key.lastGesture)
        }
        if let lastOpenDay {
            defaults.set(lastOpenDay, forKey: Key.lastOpenDay)
        }
        if let gapDay, let gap {
            defaults.set(gapDay, forKey: Key.gapDay)
            defaults.set(gap, forKey: Key.gap)
        }
        if let eveningRoutineDoneDay {
            defaults.set(eveningRoutineDoneDay, forKey: Key.routineDone)
        }
        if let reportSeenDay {
            defaults.set(reportSeenDay, forKey: Key.reportSeen)
        }
        if let notice {
            defaults.set(notice.day + "|" + notice.kind.rawValue, forKey: Key.notice)
        }
    }
}
