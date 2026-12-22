import Foundation

// Programs: a few days to a few weeks of small daily steps (a checklist, a guide, habits to focus
// on, optional bedtime and wake targets). Behaviour change sticks better as small, repeated,
// concrete actions than as advice (Michie et al. 2011, behaviour change wheel), and circadian shifts
// need to be gradual: the clock moves about an hour a day at most, less without bright light
// (Eastman & Burgess 2009) – which is why programs move targets step by step.

/// What a program is about (the Library groups by it).
public enum ProgramCategory: String, Codable, CaseIterable, Sendable {
    case sleep
    case recovery
    case jetLag = "jet_lag"
    case shiftWork = "shift_work"
    case performance
    case windDown = "wind_down"
    case custom

    public var title: String {
        switch self {
        case .sleep: "Schlaf"
        case .recovery: "Erholung"
        case .jetLag: "Jetlag"
        case .shiftWork: "Schichtarbeit"
        case .performance: "Leistung"
        case .windDown: "Abendroutine"
        case .custom: "Eigenes"
        }
    }

    public var symbol: String {
        switch self {
        case .sleep: "bed.double.fill"
        case .recovery: "heart.circle.fill"
        case .jetLag: "airplane"
        case .shiftWork: "clock.badge.exclamationmark"
        case .performance: "bolt.heart.fill"
        case .windDown: "moon.stars.fill"
        case .custom: "sparkles"
        }
    }

    public static func parse(_ raw: String) -> ProgramCategory? {
        let key = SerenaValue.token(raw)
        if let category = ProgramCategory(rawValue: key) { return category }
        switch key {
        case "jetlag", "travel": return .jetLag
        case "shift", "shifts", "shiftwork", "night_shift": return .shiftWork
        case "winddown", "evening", "relax": return .windDown
        case "sport", "training", "athlete", "focus": return .performance
        case "rest", "readiness": return .recovery
        case "insomnia", "rhythm", "schedule": return .sleep
        case "other", "own", "personal": return .custom
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ProgramCategory.parse(raw) ?? .custom
    }
}

/// One day of a program.
///
/// Times follow the day as people read it: `wake` is this morning's wake-up, `bedtime` tonight's
/// lights-out (so it shapes the night that ends on the next day). `shiftMinutes` moves both relative
/// to the person's own schedule when a program can't know their times (jet lag: -30, -60, -90).
public struct ProgramDay: Codable, Equatable, Sendable, Identifiable {
    /// 1 = the start day.
    public var day: Int
    public var title: String
    public var instructions: String
    /// Checklist items, in order (their ids come from `SleepProgram.tasks(day:)`).
    public var tasks: [String]
    /// Tonight's target bedtime, minutes after midnight.
    public var bedtime: Int?
    /// This morning's target wake-up, minutes after midnight.
    public var wake: Int?
    /// Minutes to move this morning's wake-up and tonight's bedtime (negative = earlier) when no fixed time is set.
    public var shiftMinutes: Int?
    /// Key of a guide to listen to today.
    public var guide: String?
    /// Habits to focus on (built-in ids or routine refs).
    public var habits: [String]

    public var id: Int { day }

    public init(day: Int, title: String = "", instructions: String = "", tasks: [String] = [], bedtime: Int? = nil,
                wake: Int? = nil, shiftMinutes: Int? = nil, guide: String? = nil, habits: [String] = []) {
        self.day = day
        self.title = title
        self.instructions = instructions
        self.tasks = tasks
        self.bedtime = bedtime
        self.wake = wake
        self.shiftMinutes = shiftMinutes
        self.guide = guide
        self.habits = habits
    }

    private enum CodingKeys: String, CodingKey {
        case day, title, instructions, tasks, bedtime, wake, shiftMinutes, guide, habits
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = max(1, (try? c.decodeIfPresent(Int.self, forKey: .day)) ?? 1)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        instructions = (try? c.decodeIfPresent(String.self, forKey: .instructions)) ?? ""
        tasks = (try? c.decodeIfPresent([String].self, forKey: .tasks)) ?? []
        bedtime = (try? c.decodeIfPresent(Int.self, forKey: .bedtime)) ?? nil
        wake = (try? c.decodeIfPresent(Int.self, forKey: .wake)) ?? nil
        shiftMinutes = (try? c.decodeIfPresent(Int.self, forKey: .shiftMinutes)) ?? nil
        guide = (try? c.decodeIfPresent(String.self, forKey: .guide)) ?? nil
        habits = (try? c.decodeIfPresent([String].self, forKey: .habits)) ?? []
    }

    /// The day changes the alarm or the bedtime target.
    public var changesSchedule: Bool { bedtime != nil || wake != nil || (shiftMinutes ?? 0) != 0 }
}

/// One checklist item of a program day, with an id that stays the same as long as the program's
/// key, the day and the item's position don't change.
public struct ProgramTask: Equatable, Hashable, Sendable, Identifiable {
    /// "<program>-d<day>-t<n>" (n from 1).
    public let id: String
    public let program: String
    public let day: Int
    /// 1-based position in the day's list.
    public let number: Int
    public let title: String

    public init(program: String, day: Int, number: Int, title: String) {
        self.id = SleepProgram.taskID(program: program, day: day, number: number)
        self.program = program
        self.day = day
        self.number = number
        self.title = title
    }
}

/// Where a program stands on a given day.
public enum ProgramStatus: Equatable, Sendable {
    /// No start day yet.
    case notStarted
    /// Starts in `inDays` days.
    case upcoming(inDays: Int)
    /// Today is day `day` (1-based).
    case running(day: Int)
    case finished
}

/// A program (value of the synced `Program` record; built-in ones in `BuiltInPrograms`).
public struct SleepProgram: Codable, Equatable, Sendable, Identifiable {
    /// Stable key ("reset-rhythm"); program days and task ids use it.
    public var key: String
    public var title: String
    public var summary: String
    public var goal: String
    public var category: ProgramCategory
    public var symbol: String
    /// Length in days.
    public var length: Int
    /// First day ("2026-11-22"); nil = not started.
    public var startDay: String?
    /// Day contents, sorted by day number (a day without an entry has no special content).
    public var days: [ProgramDay]

    public var id: String { key }

    public init(key: String, title: String, summary: String = "", goal: String = "", category: ProgramCategory = .sleep,
                symbol: String = "", length: Int? = nil, startDay: String? = nil, days: [ProgramDay] = []) {
        self.key = key
        self.title = title
        self.summary = summary
        self.goal = goal
        self.category = category
        self.symbol = symbol
        let sorted = days.sorted { $0.day < $1.day }
        self.days = sorted
        self.length = max(1, length ?? sorted.last?.day ?? 1)
        self.startDay = startDay
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, summary, goal, category, symbol, length, startDay, days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        goal = (try? c.decodeIfPresent(String.self, forKey: .goal)) ?? ""
        category = (try? c.decodeIfPresent(ProgramCategory.self, forKey: .category)) ?? .custom
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? ""
        days = ((try? c.decodeIfPresent([ProgramDay].self, forKey: .days)) ?? []).sorted { $0.day < $1.day }
        length = max(1, (try? c.decodeIfPresent(Int.self, forKey: .length)) ?? days.last?.day ?? 1)
        startDay = (try? c.decodeIfPresent(String.self, forKey: .startDay)) ?? nil
    }

    /// The program's own symbol, else its category's.
    public var displaySymbol: String { symbol.isEmpty ? category.symbol : symbol }

    /// "<program>-d<day>-t<n>".
    public static func taskID(program: String, day: Int, number: Int) -> String {
        "\(program)-d\(day)-t\(number)"
    }

    // MARK: Days

    /// The content of day `number` (nil when the program has none for it).
    public func programDay(_ number: Int) -> ProgramDay? {
        days.first { $0.day == number }
    }

    /// Last day ("2026-12-05"), when started.
    public func endDay(clock: DayClock) -> String? {
        guard let startDay, BinisoftExchange.isDay(startDay) else { return nil }
        return clock.day(startDay, adding: max(1, length) - 1)
    }

    /// Days from the start day to `day` (0 = the start day); nil when not started or when either
    /// isn't a real date (an empty `startDay` from an older record must not read as "day 1 forever").
    func daysSinceStart(_ day: String) -> Int? {
        guard let startDay, let start = BinisoftExchange.civilDays(startDay),
              let target = BinisoftExchange.civilDays(day) else { return nil }
        return target - start
    }

    /// The program day that `day` is (1-based), or nil before the start, after the end or when not started.
    public func dayNumber(on day: String, clock: DayClock) -> Int? {
        guard let offset = daysSinceStart(day), offset >= 0, offset < length else { return nil }
        return offset + 1
    }

    public func status(on day: String, clock: DayClock) -> ProgramStatus {
        guard let offset = daysSinceStart(day) else { return .notStarted }
        if offset < 0 { return .upcoming(inDays: -offset) }
        if offset < length { return .running(day: offset + 1) }
        return .finished
    }

    public func isRunning(on day: String, clock: DayClock) -> Bool {
        dayNumber(on: day, clock: clock) != nil
    }

    /// A copy that starts on `day`. Task ids stay the same on a restart, so clear the ticks of the
    /// earlier run first (`ownsTask`).
    public func started(on day: String) -> SleepProgram {
        var copy = self
        copy.startDay = day
        return copy
    }

    // MARK: Tasks

    /// The checklist of day `number`.
    public func tasks(day number: Int) -> [ProgramTask] {
        guard let content = programDay(number) else { return [] }
        return content.tasks.enumerated().map { index, title in
            ProgramTask(program: key, day: number, number: index + 1, title: title)
        }
    }

    /// Every task of the program, day by day.
    public var allTasks: [ProgramTask] {
        days.filter { $0.day <= length }.flatMap { tasks(day: $0.day) }
    }

    /// Today's checklist (empty when the program isn't running today).
    public func todayTasks(on day: String, clock: DayClock) -> [ProgramTask] {
        dayNumber(on: day, clock: clock).map { tasks(day: $0) } ?? []
    }

    /// The task id is one of this program's ("<key>-d<day>-t<n>"), also of a day a revision removed –
    /// to clear its ticks when the program restarts. Another program's key that merely starts the
    /// same way ("reset" and "reset-d2-plan") doesn't count.
    public func ownsTask(_ id: String) -> Bool {
        guard id.hasPrefix(key + "-d") else { return false }
        return id.dropFirst(key.count + 2).wholeMatch(of: #/\d+-t\d+/#) != nil
    }

    /// Every task of day `number` is ticked (a day without tasks counts as done).
    public func isDayComplete(_ number: Int, completed: Set<String>) -> Bool {
        tasks(day: number).allSatisfy { completed.contains($0.id) }
    }

    /// Ticked tasks / all tasks, 0…1. A program without tasks has no task progress (0).
    public func progress(completed: Set<String>) -> Double {
        let all = allTasks
        guard !all.isEmpty else { return 0 }
        return Double(all.filter { completed.contains($0.id) }.count) / Double(all.count)
    }

    /// `progress` as a whole percentage.
    public func progressPercent(completed: Set<String>) -> Int {
        Int((progress(completed: completed) * 100).rounded())
    }

    /// Share of the program's days that have passed (today counts), 0…1.
    public func dayProgress(on day: String, clock: DayClock) -> Double {
        switch status(on: day, clock: clock) {
        case .notStarted, .upcoming: return 0
        case .running(let number): return Double(number) / Double(length)
        case .finished: return 1
        }
    }

    // MARK: Schedule

    /// The night plan for `wakeDay` while this program runs: this morning's wake-up from the wake
    /// day's program day, tonight's bedtime from the day before; a one-off change in Settings
    /// ("tomorrow at 05:45") still wins over the program's wake-up.
    public func plan(wakeDay: String, settings: SerenaSettings, clock: DayClock) -> NightPlan {
        var plan = settings.plan(wakeDay: wakeDay, clock: clock)
        let userWake = settings.overrides.first { $0.wakeDay == wakeDay }?.wake != nil
        // Values from a synced record are wrapped onto the clock, so a stray 2000 or Int.max can't
        // overflow or put the alarm on another day.
        if !userWake, let number = dayNumber(on: wakeDay, clock: clock), let morning = programDay(number) {
            if let wake = morning.wake {
                plan.wake = Self.wrap(wake)
            } else if let shift = morning.shiftMinutes {
                plan.wake = Self.wrap(Self.wrap(plan.wake) + Self.wrap(shift))
            }
        }
        let evening = clock.day(wakeDay, adding: -1)
        if let number = dayNumber(on: evening, clock: clock), let content = programDay(number) {
            if let bedtime = content.bedtime {
                plan.bedtime = Self.wrap(bedtime)
            } else if let shift = content.shiftMinutes {
                plan.bedtime = Self.wrap(Self.wrap(plan.bedtime) + Self.wrap(shift))
            }
        }
        return plan
    }

    /// The program that shapes `wakeDay`'s plan: of the programs running that morning or the evening
    /// before, the one started last.
    public static func active(_ programs: [SleepProgram], wakeDay: String, clock: DayClock) -> SleepProgram? {
        let evening = clock.day(wakeDay, adding: -1)
        return programs
            .filter { $0.isRunning(on: wakeDay, clock: clock) || $0.isRunning(on: evening, clock: clock) }
            .max { ($0.startDay ?? "", $0.key) < ($1.startDay ?? "", $1.key) }
    }

    /// `settings.plan(wakeDay:)` with the active program's targets applied (the plan the alarm uses).
    public static func effectivePlan(wakeDay: String, settings: SerenaSettings, programs: [SleepProgram],
                                     clock: DayClock) -> NightPlan {
        guard let program = active(programs, wakeDay: wakeDay, clock: clock) else {
            return settings.plan(wakeDay: wakeDay, clock: clock)
        }
        return program.plan(wakeDay: wakeDay, settings: settings, clock: clock)
    }

    static func wrap(_ minutes: Int) -> Int { ((minutes % 1440) + 1440) % 1440 }
}
