import BinisoftKitCore
import Foundation

// The export writes the import's own format, so a file can be edited in a spreadsheet or by an AI
// and imported again: every record keeps its key, so the second import updates instead of
// duplicating, and an untouched export imports as "all unchanged".

public extension SerenaCSV {
    /// Serena's data as one CSV (UTF-8, comma, every column in `columns` order).
    /// - Parameters:
    ///   - types: the row types to write (default: all; `.programDay` follows `.program`).
    static func export(_ records: SerenaRecords, clock: DayClock,
                       types: Set<SerenaRowType> = Set(SerenaRowType.allCases)) -> String {
        let table = rows(records, clock: clock, types: types).map { row in columns.map { row[$0] ?? "" } }
        return CSV.write([columns] + table)
    }

    /// The export as rows (column → cell), in export order: settings, routines, programs with their
    /// days, guides, nights, habit checks, notes.
    static func rows(_ records: SerenaRecords, clock: DayClock,
                     types: Set<SerenaRowType> = Set(SerenaRowType.allCases)) -> [[String: String]] {
        var rows: [[String: String]] = []
        if types.contains(.setting) {
            rows += records.settings.csvEntries.map { ["type": SerenaRowType.setting.rawValue, "key": $0.key, "value": $0.value] }
        }
        if types.contains(.routine) {
            // By title, then id: two routines with one title still export in the same order every time.
            rows += records.routines.sorted { a, b in
                switch a.title.localizedCaseInsensitiveCompare(b.title) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: return a.id.uuidString < b.id.uuidString
                }
            }
            .map(row(routine:))
        }
        if types.contains(.program) || types.contains(.programDay) {
            for program in records.programs.sorted(by: { $0.key < $1.key }) {
                if types.contains(.program) { rows.append(row(program: program)) }
                if types.contains(.programDay) {
                    rows += program.days.sorted { $0.day < $1.day }.map { row(day: $0, program: program.key) }
                }
            }
        }
        if types.contains(.guide) {
            rows += records.guides.sorted { $0.key < $1.key }.map(row(guide:))
        }
        if types.contains(.night) {
            rows += records.nights.sorted { $0.wakeDay < $1.wakeDay }.map { row(night: $0, clock: clock) }
        }
        if types.contains(.habitCheck) {
            let timings = Dictionary(records.routines.map { ($0.ref, $0.timing) }, uniquingKeysWith: { first, _ in first })
            // Step ticks (`routine-<uuid>-step-…`) stay in the app: the import knows no step ids, and the routine's
            // own tick already stands for the whole routine.
            rows += records.habitChecks.filter { !HabitCatalog.isStepRef($0.habit) }
                .sorted { ($0.wakeDay, $0.habit) < ($1.wakeDay, $1.habit) }
                .map { row(check: $0, timing: timings[$0.habit], clock: clock) }
        }
        if types.contains(.note) {
            rows += records.notes.sorted { $0.key < $1.key }.map(row(note:))
        }
        return rows
    }

    static func row(night: NightLog, clock: DayClock) -> [String: String] {
        var row: [String: String] = ["type": SerenaRowType.night.rawValue, "wake_day": night.wakeDay]
        let evening = 12 * 60
        let morning = DayClock.nightStartHour * 60
        row["in_bed"] = timeText(night.inBedAt, wakeDay: night.wakeDay, eveningFrom: evening, clock: clock)
        row["asleep"] = timeText(night.asleepAt, wakeDay: night.wakeDay, eveningFrom: evening, clock: clock)
        row["woke"] = timeText(night.wokeAt, wakeDay: night.wakeDay, eveningFrom: morning, clock: clock)
        row["out_of_bed"] = timeText(night.outOfBedAt, wakeDay: night.wakeDay, eveningFrom: morning, clock: clock)
        row["awake_min"] = night.awakeMinutes.map(SerenaValue.minutesText)
        row["quality"] = night.quality.map(String.init)
        row["energy"] = night.energy.map(String.init)
        // Custom tags as their words: the import turns them back into the same "custom:" id.
        row["tags"] = night.tags.map { $0.hasPrefix("custom:") ? NightTag.title(of: $0) : $0 }.joined(separator: "|")
        row["text"] = night.note
        return row
    }

    static func row(routine: CustomRoutine) -> [String: String] {
        ["type": SerenaRowType.routine.rawValue, "key": routine.ref, "title": routine.title, "symbol": routine.symbol,
         "timing": routine.timing.rawValue, "steps": routine.steps.joined(separator: "|"),
         "active": routine.isActive ? "yes" : "no"]
    }

    static func row(check: HabitCheck, clock: DayClock) -> [String: String] {
        row(check: check, timing: nil, clock: clock)
    }

    /// `timing` of a routine's check (built-in habits know their own; unknown = evening).
    internal static func row(check: HabitCheck, timing: HabitTiming?, clock: DayClock) -> [String: String] {
        let timing = HabitCatalog.builtIn(check.habit)?.timing ?? timing ?? .evening
        // The import's rule: evening habits from 12:00 on, morning habits from 18:00 on are the evening before.
        let eveningFrom = timing == .evening ? DayClock.nightEndHour * 60 : DayClock.nightStartHour * 60
        return ["type": SerenaRowType.habitCheck.rawValue, "habit": check.habit, "wake_day": check.wakeDay,
                "time": timeText(check.doneAt, wakeDay: check.wakeDay, eveningFrom: eveningFrom, clock: clock) ?? ""]
    }

    static func row(program: SleepProgram) -> [String: String] {
        ["type": SerenaRowType.program.rawValue, "key": program.key, "title": program.title,
         "category": program.category.rawValue, "goal": program.goal, "days": String(program.length),
         "start_day": program.startDay ?? "", "symbol": program.symbol, "text": program.summary]
    }

    static func row(day: ProgramDay, program: String) -> [String: String] {
        ["type": SerenaRowType.programDay.rawValue, "program": program, "day": String(day.day), "title": day.title,
         "text": day.instructions, "steps": day.tasks.joined(separator: "|"),
         "bedtime": day.bedtime.map(ClockMinutes.text) ?? "", "wake": day.wake.map(ClockMinutes.text) ?? "",
         "shift_min": day.shiftMinutes.map(String.init) ?? "", "guide": day.guide ?? "",
         "habit": day.habits.joined(separator: "|")]
    }

    static func row(guide: SleepGuide) -> [String: String] {
        ["type": SerenaRowType.guide.rawValue, "key": guide.key, "title": guide.title, "kind": guide.kind.rawValue,
         "voice": guide.voice, "ambience": guide.ambience.rawValue,
         "duration_min": guide.durationMinutes.map(String.init) ?? "", "text": guide.script]
    }

    static func row(note: CoachNote) -> [String: String] {
        ["type": SerenaRowType.note.rawValue, "key": note.key, "title": note.title, "category": note.category.rawValue,
         "wake_day": note.wakeDay ?? "", "text": note.body]
    }

    /// "23:10" when the import puts that clock time back on the same minute, else the full ISO stamp.
    internal static func timeText(_ date: Date?, wakeDay: String, eveningFrom: Int, clock: DayClock) -> String? {
        guard let date else { return nil }
        let minutes = clock.minutesAfterMidnight(date)
        let day = minutes >= eveningFrom ? clock.day(wakeDay, adding: -1) : wakeDay
        if let back = clock.date(day: day, minutes: minutes),
           (back.timeIntervalSince1970 / 60).rounded(.down) == (date.timeIntervalSince1970 / 60).rounded(.down) {
            return ClockMinutes.text(minutes)
        }
        return clock.stamp(date)
    }
}
