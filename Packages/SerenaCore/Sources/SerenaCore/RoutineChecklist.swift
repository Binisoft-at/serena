import Foundation

// Checkable routine steps. Every step of an own routine is ticked on its own: one HabitLog per step, with an id
// built here from the routine and the step's text, so every device computes the same id from the synced steps.
// The one rule: a routine with steps counts as done exactly when all its steps are ticked. `RoutineChecklist.toggle`
// keeps the routine's own tick (`routine-<uuid>`, the one Thalia, the CSV and the counts know) in line with it at
// every tap; `RoutineChecklist.repair` brings it back in line where no tap saw it (ticks from two devices that only
// meet after the sync, an edit of the steps, an import).
// Nothing here ticks „Abendroutine“ (wind_down) by itself: that stays the sheet's „Abendroutine erledigt“.

// MARK: Step ids

public extension HabitCatalog {
    /// Between a routine's ref and a step's hash: `routine-<uuid>-step-<16 hex>`.
    static let stepSeparator = "-step-"

    /// A step's HabitLog id: `routine-<uuid>-step-` plus the 16 hex digits of `ExchangeHash.hex(key)`.
    /// `key` is the step's `stepKey`, with "#2", "#3" … for the second, third … step of the same text
    /// (`CustomRoutine.checklist` does that).
    static func stepRef(routine id: UUID, key: String) -> String {
        routineRef(id) + stepSeparator + ExchangeHash.hex(key)
    }

    /// The text a step id hashes: canonical Unicode, lower case, trimmed, inner whitespace collapsed to one space.
    /// So a step keeps its tick when it moves or its case or spacing changes; a new wording starts it fresh.
    static func stepKey(_ text: String) -> String {
        text.lowercased().precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// True for a step id (`routine-<uuid>-step-<16 hex>`); false for built-in habits, `routine-<uuid>` and
    /// program task ids.
    static func isStepRef(_ id: String) -> Bool { routine(ofStep: id) != nil }

    /// The routine ref (`routine-<uuid>`) of a step id; nil when `id` is no step id.
    static func routine(ofStep id: String) -> String? {
        let prefix = "routine-"
        let uuidLength = 36
        let hexLength = 16
        guard id.hasPrefix(prefix) else { return nil }
        let rest = Array(id.utf8.dropFirst(prefix.utf8.count))
        let separator = Array(stepSeparator.utf8)
        guard rest.count == uuidLength + separator.count + hexLength,
              Array(rest[uuidLength ..< uuidLength + separator.count]) == separator,
              rest[(uuidLength + separator.count)...].allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let text = String(bytes: rest[..<uuidLength], encoding: .utf8),
              let uuid = UUID(uuidString: text) else { return nil }
        return routineRef(uuid)
    }
}

/// One checkable step of an own routine.
public struct RoutineStep: Equatable, Hashable, Sendable, Identifiable {
    /// The HabitLog id a tick writes (`HabitCatalog.stepRef`).
    public let id: String
    /// The routine's ref (`routine-<uuid>`).
    public let routine: String
    /// Position in the routine, from 1 (blank steps are not counted).
    public let number: Int
    /// The step as written, trimmed.
    public let title: String

    public init(id: String, routine: String, number: Int, title: String) {
        self.id = id
        self.routine = routine
        self.number = number
        self.title = title
    }
}

public extension CustomRoutine {
    /// The steps to tick, in their order; blank steps are left out. Two steps with the same text get distinct
    /// ids: the second one's key ends in "#2", the third one's in "#3" (and so on, past any key already taken).
    var checklist: [RoutineStep] {
        var used: Set<String> = []
        var result: [RoutineStep] = []
        for text in steps {
            let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = HabitCatalog.stepKey(title)
            guard !base.isEmpty else { continue }
            var key = base
            var n = 1
            while used.contains(key) {
                n += 1
                key = base + "#\(n)"
            }
            used.insert(key)
            result.append(RoutineStep(id: HabitCatalog.stepRef(routine: id, key: key), routine: ref,
                                      number: result.count + 1, title: title))
        }
        return result
    }

    /// True when the routine has at least one step to tick.
    var hasChecklist: Bool { steps.contains { !HabitCatalog.stepKey($0).isEmpty } }
}

// MARK: Progress

/// How far a list of steps is: „1 von 2“.
public struct ChecklistProgress: Equatable, Sendable {
    public let done: Int
    public let total: Int

    public init(done: Int, total: Int) {
        self.total = max(0, total)
        self.done = min(max(0, done), self.total)
    }

    public var isEmpty: Bool { total == 0 }
    /// All ticked (and at least one item).
    public var isComplete: Bool { total > 0 && done == total }
    public var open: Int { total - done }

    /// A routine's header or row: „1 von 2“, „Erledigt“ when complete.
    public var shortText: String {
        if isEmpty { return "Keine Schritte" }
        return isComplete ? "Erledigt" : "\(done) von \(total)"
    }

    /// The whole evening list's header: „3 von 5“, „Alles erledigt“ when complete.
    public var overallText: String {
        if isEmpty { return "Keine Schritte" }
        return isComplete ? "Alles erledigt" : "\(done) von \(total)"
    }

    /// One line: „5 Schritte“ / „1 Schritt“ (nothing ticked), „3 von 5 Schritten erledigt“,
    /// „Alle 5 Schritte erledigt“ / „Beide Schritte erledigt“, „Erledigt“ (one of one).
    public var text: String {
        if isEmpty { return "Keine Schritte" }
        if isComplete { return completeText }
        if done == 0 { return SerenaFormat.plural(total, "Schritt", "Schritte") }
        return "\(done) von \(total) Schritten erledigt"
    }

    /// For VoiceOver: „1 von 2 Schritten erledigt“, „Noch nicht erledigt“ (one step, open), „Erledigt“.
    public var spokenText: String {
        if isEmpty { return "Keine Schritte" }
        if isComplete { return completeText }
        if total == 1 { return "Noch nicht erledigt" }
        return "\(done) von \(total) Schritten erledigt"
    }

    private var completeText: String {
        switch total {
        case 1: return "Erledigt"
        case 2: return "Beide Schritte erledigt"
        default: return "Alle \(total) Schritte erledigt"
        }
    }
}

// MARK: Ticking

/// What one tap writes: the HabitLog ids to tick and to untick, derived ticks included. Relative to the ticked set
/// it was computed from: `add` holds only ids that are not ticked yet, `remove` only ids that are.
public struct ChecklistChange: Equatable, Sendable {
    /// Insert a HabitLog for each (doneAt = now).
    public var add: Set<String>
    /// Soft-delete every HabitLog of each.
    public var remove: Set<String>

    public init(add: Set<String> = [], remove: Set<String> = []) {
        self.add = add
        self.remove = remove
    }

    public var isEmpty: Bool { add.isEmpty && remove.isEmpty }

    /// The ticked set after the change.
    public func applied(to ticked: Set<String>) -> Set<String> { ticked.subtracting(remove).union(add) }
}

/// The routine rule, the same on every surface (the „Abendroutine“ sheet, Heute, the watch): a routine with steps
/// is done exactly when all its steps are ticked. `ticked` is always the set of HabitLog ids of one wake day (the
/// routine's day, `HabitCatalog.wakeDay(for: routine.definition, …)`; its steps share it).
public enum RoutineChecklist {
    /// The routine behind a habit id when it has steps to tick; nil for built-in habits and step-less routines.
    public static func routineWithSteps(_ habit: String, in routines: [CustomRoutine]) -> CustomRoutine? {
        routines.first { $0.ref == habit && $0.hasChecklist }
    }

    /// A routine's steps ticked so far.
    public static func progress(_ routine: CustomRoutine, ticked: Set<String>) -> ChecklistProgress {
        let steps = routine.checklist
        return ChecklistProgress(done: steps.filter { ticked.contains($0.id) }.count, total: steps.count)
    }

    /// Done: all its steps are ticked; a routine without steps when its own tick is there.
    public static func isDone(_ routine: CustomRoutine, ticked: Set<String>) -> Bool {
        let steps = routine.checklist
        guard !steps.isEmpty else { return ticked.contains(routine.ref) }
        return steps.allSatisfy { ticked.contains($0.id) }
    }

    /// Whether a habit row shows as done: a routine with steps by its steps, anything else by its own tick.
    public static func isDone(habit: String, ticked: Set<String>, routines: [CustomRoutine]) -> Bool {
        if let routine = routineWithSteps(habit, in: routines) { return isDone(routine, ticked: ticked) }
        return ticked.contains(habit)
    }

    /// What a tap on `id` writes.
    /// - A step: it flips; then the routine's own tick follows (added when the last step is ticked, removed when a
    ///   step is unticked).
    /// - A routine with steps as a whole (no surface offers that; kept consistent all the same): open → every step
    ///   and the routine ticked; done → every step and the routine unticked.
    /// - Anything else (built-in habits, step-less routines, unknown ids): it flips.
    public static func toggle(_ id: String, ticked: Set<String>, routines: [CustomRoutine]) -> ChecklistChange {
        if let routine = routineWithSteps(id, in: routines) {
            let all = Set(routine.checklist.map(\.id)).union([routine.ref])
            return isDone(routine, ticked: ticked)
                ? ChecklistChange(remove: all.intersection(ticked))
                : ChecklistChange(add: all.subtracting(ticked))
        }
        var change = ticked.contains(id) ? ChecklistChange(remove: [id]) : ChecklistChange(add: [id])
        if let ref = HabitCatalog.routine(ofStep: id), let routine = routines.first(where: { $0.ref == ref }) {
            let derived = reconcile([routine], ticked: change.applied(to: ticked))
            change.add.formUnion(derived.add)
            change.remove.formUnion(derived.remove)
        }
        return change
    }

    /// The routine ticks that bring `routines` (those with steps) back in line with their steps: add the
    /// routine's tick when all steps are ticked, remove it when one is open. Step-less routines are left alone.
    public static func reconcile(_ routines: [CustomRoutine], ticked: Set<String>) -> ChecklistChange {
        var change = ChecklistChange()
        for routine in routines where routine.hasChecklist {
            let done = isDone(routine, ticked: ticked)
            let has = ticked.contains(routine.ref)
            if done && !has { change.add.insert(routine.ref) }
            if !done && has { change.remove.insert(routine.ref) }
        }
        return change
    }
}

// MARK: Repair

/// One routine's own tick (`routine-<uuid>`) on one wake day.
public struct RoutineTick: Hashable, Comparable, Sendable {
    /// The routine's ref.
    public let routine: String
    public let wakeDay: String

    public init(routine: String, wakeDay: String) {
        self.routine = routine
        self.wakeDay = wakeDay
    }

    public static func < (a: RoutineTick, b: RoutineTick) -> Bool {
        (a.wakeDay, a.routine) < (b.wakeDay, b.routine)
    }
}

/// What a reconcile writes over many wake days: routine ticks to add and to remove. Only ever routine ticks of
/// routines with steps; steps, built-in habits and step-less routines are never touched.
public struct ChecklistRepair: Equatable, Sendable {
    /// Insert a HabitLog for each, with this `doneAt`: when the routine's last step was ticked that night.
    public var add: [RoutineTick: Date]
    /// Soft-delete every HabitLog of each.
    public var remove: Set<RoutineTick>

    public init(add: [RoutineTick: Date] = [:], remove: Set<RoutineTick> = []) {
        self.add = add
        self.remove = remove
    }

    public var isEmpty: Bool { add.isEmpty && remove.isEmpty }

    /// `checks` after the repair (every copy of a removed tick goes), for a snapshot that is not written back.
    public func applied(to checks: [HabitCheck]) -> [HabitCheck] {
        var result = checks.filter { !remove.contains(RoutineTick(routine: $0.habit, wakeDay: $0.wakeDay)) }
        for (tick, doneAt) in add.sorted(by: { $0.key < $1.key }) {
            result.append(HabitCheck(habit: tick.routine, wakeDay: tick.wakeDay, doneAt: doneAt))
        }
        return result
    }
}

public extension RoutineChecklist {
    /// The wake day a routine's steps are ticked for at `now` – its timing's night, like every habit
    /// (`HabitCatalog.wakeDay`): an evening routine's until 12:00 the next day, a morning routine's until 18:00.
    static func currentDay(of routine: CustomRoutine, at now: Date, clock: DayClock) -> String {
        HabitCatalog.wakeDay(for: routine.definition, doneAt: now, clock: clock)
    }

    /// The earlier wake days a reconcile looks at: today and the days before it that Thalia's day files cover
    /// (`ThaliaExchangeWriter.coveredDays`). Each routine's current day comes on top (`repair`).
    static func recentDays(at now: Date, clock: DayClock) -> Set<String> {
        Set(ThaliaExchangeWriter.coveredDays(today: clock.day(now)))
    }

    /// The routine ticks that bring `routines` back in line with their steps (done exactly when all its steps are
    /// ticked) on many wake days, for what no single tap saw: ticks two devices wrote at the same time that only
    /// meet after the iCloud sync, an edit of a routine's steps or timing, an import.
    ///
    /// - Each routine's current day (`currentDay`) and the days in `fully` are repaired as they are: a routine
    ///   tick with a step open goes, a missing one with every step ticked comes.
    /// - Any other day of `days` only when that night was ticked step by step against the steps as they are now:
    ///   at least one tick of one of the routine's current steps there, none of a step it no longer has, and the
    ///   routine not edited after that night's last tick of it. So a tick of the whole routine from before its
    ///   steps could be ticked (or from an import) stays, and a step reworded, added or removed later never
    ///   turns past nights done or not done.
    ///
    /// - Parameters:
    ///   - checks: the ticks not in the trash (copies allowed) of at least these days.
    ///   - editedAt: when each routine (`routine-<uuid>`) was last edited; a routine without one counts as unedited.
    ///   - fully: further days to repair as they are (an edited routine's current day under its old timing).
    static func repair(_ routines: [CustomRoutine], checks: [HabitCheck], days: Set<String>, at now: Date,
                       clock: DayClock, editedAt: [String: Date] = [:], fully: Set<RoutineTick> = []) -> ChecklistRepair {
        var result = ChecklistRepair()
        let byDay = Dictionary(grouping: checks, by: \.wakeDay)
        for routine in routines where routine.hasChecklist {
            let ref = routine.ref
            let stepIDs = Set(routine.checklist.map(\.id))
            let asTheyAre = Set(fully.filter { $0.routine == ref }.map(\.wakeDay))
                .union([currentDay(of: routine, at: now, clock: clock)])
            for day in days.union(asTheyAre) {
                let dayChecks = byDay[day] ?? []
                if !asTheyAre.contains(day) {
                    let steps = dayChecks.filter { HabitCatalog.routine(ofStep: $0.habit) == ref }
                    guard !steps.isEmpty, steps.allSatisfy({ stepIDs.contains($0.habit) }) else { continue }
                    if let edited = editedAt[ref] {
                        let last = dayChecks.filter { $0.habit == ref || stepIDs.contains($0.habit) }.map(\.doneAt).max()
                        guard let last, edited <= last else { continue }
                    }
                }
                let change = reconcile([routine], ticked: Set(dayChecks.map(\.habit)))
                let tick = RoutineTick(routine: ref, wakeDay: day)
                if change.add.contains(ref) {
                    result.add[tick] = dayChecks.filter { stepIDs.contains($0.habit) }.map(\.doneAt).max() ?? now
                }
                if change.remove.contains(ref) { result.remove.insert(tick) }
            }
        }
        return result
    }

    /// The steps an imported tick of a whole routine ticks with it, so the routine counts as done: the CSV carries
    /// no step ticks (the export leaves them out), and a routine with steps is done exactly when all of them are.
    /// Empty for built-in habits, step-less routines and when every step is ticked already.
    static func stepsToTick(withRoutineTick habit: String, ticked: Set<String>,
                            routines: [CustomRoutine]) -> Set<String> {
        guard let routine = routineWithSteps(habit, in: routines) else { return [] }
        return Set(routine.checklist.map(\.id)).subtracting(ticked)
    }

    /// The records as the CSV export writes them, so its summary counts the same: each routine's tick of its current
    /// day in line with its steps (as the iPhone's reconcile leaves the store), and no step ticks (the import knows
    /// no step ids; the routine's own tick stands for the whole routine). Earlier nights stay as the store has them:
    /// only the store knows when a routine was edited (`repair`'s `editedAt`).
    static func exportRecords(_ records: SerenaRecords, at now: Date, clock: DayClock) -> SerenaRecords {
        var result = records
        let fix = Self.repair(records.routines, checks: records.habitChecks, days: [], at: now, clock: clock)
        result.habitChecks = fix.applied(to: records.habitChecks).filter { !HabitCatalog.isStepRef($0.habit) }
        return result
    }
}

// MARK: Evening list

/// One row to tick: a habit (a built-in one or a step-less routine) or a routine's step.
public struct ChecklistItem: Equatable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case habit
        case step
    }

    /// The HabitLog id a tick writes.
    public let id: String
    public let kind: Kind
    public let title: String
    /// The habit's symbol; a step shows its routine's.
    public let symbol: String
    /// A step's routine ref; nil for a habit.
    public let routine: String?

    public init(id: String, kind: Kind, title: String, symbol: String, routine: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.routine = routine
    }
}

/// A section of the evening list: „Deine Schritte“, or one routine with its steps.
public struct ChecklistGroup: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case habits
        case routine
    }

    /// `EveningChecklist.habitsGroupID` or the routine's ref.
    public let id: String
    public let kind: Kind
    public let title: String
    public let symbol: String
    public let items: [ChecklistItem]

    public init(id: String, kind: Kind, title: String, symbol: String, items: [ChecklistItem]) {
        self.id = id
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.items = items
    }

    public func progress(ticked: Set<String>) -> ChecklistProgress {
        ChecklistProgress(done: items.filter { ticked.contains($0.id) }.count, total: items.count)
    }
}

/// The „Abendroutine“ sheet's list for one evening.
public enum EveningChecklist {
    public static let habitsGroupID = "habits"

    /// First „Deine Schritte“ (always there, maybe empty): the built-in evening habits you tick yourself that are
    /// on, without „Abendroutine“ itself, then the active evening routines without steps. Then one group per
    /// active evening routine with steps, its steps in order. Routines in `HabitCatalog.active` order (by title);
    /// morning and paused routines and automatic habits are left out.
    public static func groups(settings: SerenaSettings, routines: [CustomRoutine]) -> [ChecklistGroup] {
        let byRef = Dictionary(routines.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        var habits: [ChecklistItem] = []
        var stepped: [ChecklistGroup] = []
        for habit in HabitCatalog.active(settings: settings, routines: routines)
        where habit.timing == .evening && !habit.isAutomatic && habit.id != HabitCatalog.windDown {
            let steps = byRef[habit.id]?.checklist ?? []
            if let routine = byRef[habit.id], !steps.isEmpty {
                stepped.append(ChecklistGroup(
                    id: routine.ref, kind: .routine, title: routine.title, symbol: routine.symbol,
                    items: steps.map { ChecklistItem(id: $0.id, kind: .step, title: $0.title, symbol: routine.symbol,
                                                     routine: routine.ref) }))
            } else {
                habits.append(ChecklistItem(id: habit.id, kind: .habit, title: habit.title, symbol: habit.symbol))
            }
        }
        return [ChecklistGroup(id: habitsGroupID, kind: .habits, title: "Deine Schritte", symbol: "checklist",
                               items: habits)] + stepped
    }

    /// Every item of every group.
    public static func progress(_ groups: [ChecklistGroup], ticked: Set<String>) -> ChecklistProgress {
        let items = groups.flatMap(\.items)
        return ChecklistProgress(done: items.filter { ticked.contains($0.id) }.count, total: items.count)
    }
}
