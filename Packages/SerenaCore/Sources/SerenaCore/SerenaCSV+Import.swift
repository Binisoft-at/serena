import BinisoftKitCore
import Foundation

/// The preview of a Serena CSV import: for every record type what will be created, updated or stay
/// unchanged (matched by stable key), the settings after the import, and every row problem with its
/// reason. Nothing is saved here – the app saves `changedRecords` of each plan and `settings`.
///
/// Rules (docs/CSV_FORMAT.md):
/// - Keys: nights by wake day, routines by key, habit checks by habit + wake day, programs, guides and
///   notes by key; program_day rows fill their program.
/// - An empty cell keeps what is there: an import adds and changes, it never deletes.
/// - Times compare to the minute (a CSV has no seconds), so re-importing an export changes nothing.
/// - New nights get the origin `.imported`; existing records keep their id and origin.
public struct SerenaImport {
    public let nights: ImportPlan<NightLog>
    public let routines: ImportPlan<CustomRoutine>
    public let habitChecks: ImportPlan<HabitCheck>
    public let programs: ImportPlan<SleepProgram>
    public let guides: ImportPlan<SleepGuide>
    public let notes: ImportPlan<CoachNote>
    /// The settings after the import (the existing ones when the file has no setting rows).
    public let settings: SerenaSettings
    public let settingChanges: [SettingChange]
    /// Row problems, by row. Errors skipped their row; warnings imported it with the change described.
    public let issues: [SerenaImportIssue]
    /// Data rows read (without the header and empty rows).
    public let rowCount: Int

    public init(csv: String, existing: SerenaRecords, clock: DayClock) {
        var builder = SerenaImportBuilder(existing: existing, clock: clock)
        builder.read(csv)
        nights = builder.plan(builder.nights, existing: existing.nights.map { ($0.wakeDay, $0) }, type: .night)
        routines = builder.plan(builder.routines, existing: existing.routines.map { ($0.id.uuidString, $0) }, type: .routine)
        habitChecks = builder.plan(builder.checks, existing: existing.habitChecks.map { (SerenaImportBuilder.checkKey($0), $0) },
                                   type: .habitCheck)
        // Keys compare normalized ("Evening-Unwind" = "evening-unwind"), as the import writes them.
        programs = builder.plan(builder.programs, existing: existing.programs.map { (SerenaCSV.normalizedKey($0.key), $0) },
                                type: .program)
        guides = builder.plan(builder.guides, existing: existing.guides.map { (SerenaCSV.normalizedKey($0.key), $0) }, type: .guide)
        notes = builder.plan(builder.notes, existing: existing.notes.map { (SerenaCSV.normalizedKey($0.key), $0) }, type: .note)
        let applied = existing.settings.applying(builder.settingEntries.map(\.entry))
        for problem in applied.problems {
            builder.error(builder.settingEntries[problem.entry].row, .setting, problem.message)
        }
        settings = applied.settings
        settingChanges = applied.changes
        issues = Self.ordered(builder.issues)
        rowCount = builder.rowCount
    }

    /// By row, errors before warnings, otherwise in the order found (a stable order, so the preview
    /// doesn't jump); the same message twice for one row (two `[laugh]` markers) is listed once.
    static func ordered(_ issues: [SerenaImportIssue]) -> [SerenaImportIssue] {
        var seen = Set<String>()
        let unique = issues.filter { seen.insert($0.id).inserted }
        return unique.enumerated().sorted { a, b in
            let left = (a.element.row, a.element.isError ? 0 : 1, a.offset)
            let right = (b.element.row, b.element.isError ? 0 : 1, b.offset)
            return left < right
        }
        .map(\.element)
    }

    public var errors: [SerenaImportIssue] { issues.filter(\.isError) }
    public var warnings: [SerenaImportIssue] { issues.filter { !$0.isError } }

    /// Rows skipped because of an error.
    public var skipped: Int { Set(errors.filter { $0.row > 0 }.map(\.row)).count }

    public var creates: Int {
        nights.creates + routines.creates + habitChecks.creates + programs.creates + guides.creates + notes.creates
    }

    public var updates: Int {
        nights.updates + routines.updates + habitChecks.updates + programs.updates + guides.updates + notes.updates
    }

    public var unchanged: Int {
        nights.unchanged + routines.unchanged + habitChecks.unchanged + programs.unchanged + guides.unchanged
            + notes.unchanged
    }

    public var hasChanges: Bool { creates + updates > 0 || !settingChanges.isEmpty }

    /// "3 neu · 1 geändert · 5 unverändert · 2 Einstellungen geändert · 1 übersprungen"
    public var summary: String {
        var parts = ["\(creates) neu", "\(updates) geändert", "\(unchanged) unverändert"]
        if !settingChanges.isEmpty {
            parts.append(SerenaFormat.plural(settingChanges.count, "Einstellung", "Einstellungen") + " geändert")
        }
        if skipped > 0 { parts.append("\(skipped) übersprungen") }
        return parts.joined(separator: " · ")
    }

    /// New / updated / unchanged per record type, for the preview's tiles (types without rows left out).
    public var counts: [SerenaImportCount] {
        let all = [
            SerenaImportCount(type: .night, new: nights.creates, updated: nights.updates, unchanged: nights.unchanged),
            SerenaImportCount(type: .routine, new: routines.creates, updated: routines.updates, unchanged: routines.unchanged),
            SerenaImportCount(type: .habitCheck, new: habitChecks.creates, updated: habitChecks.updates,
                              unchanged: habitChecks.unchanged),
            SerenaImportCount(type: .program, new: programs.creates, updated: programs.updates, unchanged: programs.unchanged),
            SerenaImportCount(type: .guide, new: guides.creates, updated: guides.updates, unchanged: guides.unchanged),
            SerenaImportCount(type: .note, new: notes.creates, updated: notes.updates, unchanged: notes.unchanged),
            SerenaImportCount(type: .setting, new: 0, updated: settingChanges.count, unchanged: 0),
        ]
        return all.filter { $0.new + $0.updated + $0.unchanged > 0 }
    }

    /// Every record the file describes (new, changed and unchanged) with the resulting settings.
    public var records: SerenaRecords {
        SerenaRecords(nights: nights.entries.map(\.record), routines: routines.entries.map(\.record),
                      habitChecks: habitChecks.entries.map(\.record), programs: programs.entries.map(\.record),
                      guides: guides.entries.map(\.record), notes: notes.entries.map(\.record), settings: settings)
    }

    /// New and changed nights with `modifiedAt` set (the plan keeps the old stamp so that unchanged
    /// nights compare equal).
    public func nightsToSave(modifiedAt now: Date) -> [NightLog] {
        nights.changedRecords.map { night in
            var stamped = night
            stamped.modifiedAt = now
            return stamped
        }
    }
}

// The preview can be built off the main actor and handed to the UI: every stored value is a value
// type (BinisoftKit's `ImportPlan` holds only its entries' keys, records and actions, and strings),
// it just doesn't declare Sendable itself.
extension SerenaImport: @unchecked Sendable {}

/// One tile of the import preview.
public struct SerenaImportCount: Equatable, Sendable, Identifiable {
    public var type: SerenaRowType
    public var new: Int
    public var updated: Int
    public var unchanged: Int

    public init(type: SerenaRowType, new: Int, updated: Int, unchanged: Int) {
        self.type = type
        self.new = new
        self.updated = updated
        self.unchanged = unchanged
    }

    public var id: SerenaRowType { type }
}

/// Reads rows into records, overlaying each row onto the record with the same key (from earlier
/// rows, else from the app).
struct SerenaImportBuilder {
    let existing: SerenaRecords
    let clock: DayClock

    var nights = KeyedRecords<NightLog>()
    var routines = KeyedRecords<CustomRoutine>()
    var checks = KeyedRecords<HabitCheck>()
    var programs = KeyedRecords<SleepProgram>()
    var guides = KeyedRecords<SleepGuide>()
    var notes = KeyedRecords<CoachNote>()
    var settingEntries: [(row: Int, entry: SettingEntry)] = []
    var issues: [SerenaImportIssue] = []
    var rowCount = 0

    /// Routine keys and titles of this file → routine id (for habit_check and program_day rows).
    var routineKeys: [String: UUID] = [:]
    /// Programs whose length the file set explicitly.
    var explicitLength: Set<String> = []
    /// Guide references to check once every row is read.
    var guideReferences: [(row: Int, key: String)] = []
    /// The row of each program day this file sets ("<program>|<day>"), for warnings about the days.
    var dayRows: [String: Int] = [:]

    init(existing: SerenaRecords, clock: DayClock) {
        self.existing = existing
        self.clock = clock
    }

    mutating func error(_ row: Int, _ type: SerenaRowType?, _ message: String) {
        issues.append(SerenaImportIssue(row: row, type: type, severity: .error, message: message))
    }

    mutating func warn(_ row: Int, _ type: SerenaRowType?, _ message: String) {
        issues.append(SerenaImportIssue(row: row, type: type, severity: .warning, message: message))
    }

    /// Order in which types are read, so that references point back (routines before habit checks,
    /// programs before their days); issues are sorted by row afterwards.
    static let readOrder: [SerenaRowType] = [.setting, .routine, .program, .guide, .programDay, .night, .habitCheck, .note]

    mutating func read(_ csv: String) {
        let read = SerenaCSV.readRows(csv)
        rowCount = read.rows.count
        guard !read.rows.isEmpty else {
            error(0, nil, "Die Datei hat unter der Kopfzeile keine Zeilen")
            return
        }
        if !read.unknownColumns.isEmpty {
            warn(1, nil, "Ignorierte Spalte\(read.unknownColumns.count == 1 ? "" : "n"): \(read.unknownColumns.joined(separator: ", "))")
        }
        if !read.hasTypeColumn {
            warn(1, nil, "Keine Spalte type – die Art jeder Zeile wird aus ihren Spalten erraten")
        }
        var typed: [(type: SerenaRowType, row: SerenaCSVRow)] = []
        for row in read.rows {
            if row.has("type") {
                guard let type = SerenaRowType.parse(row["type"]) else {
                    error(row.number, nil, "Unbekannter type „\(row["type"])“ – möglich sind "
                        + SerenaRowType.allCases.map(\.rawValue).joined(separator: ", "))
                    continue
                }
                typed.append((type, row))
            } else if let type = Self.guessType(row) {
                if read.hasTypeColumn { warn(row.number, type, "Kein type – gelesen als \(type.rawValue)") }
                typed.append((type, row))
            } else {
                error(row.number, nil, "Kein type – schreib night, routine, habit_check, program, program_day, guide, setting oder note")
            }
        }
        for type in Self.readOrder {
            for item in typed where item.type == type {
                switch type {
                case .night: night(item.row)
                case .routine: routine(item.row)
                case .habitCheck: habitCheck(item.row)
                case .program: program(item.row)
                case .programDay: programDay(item.row)
                case .guide: guide(item.row)
                case .setting: setting(item.row)
                case .note: note(item.row)
                }
            }
        }
        finishPrograms()
        checkGuideReferences()
    }

    /// A row without a type: guessed from the columns it fills.
    static func guessType(_ row: SerenaCSVRow) -> SerenaRowType? {
        if row.has("value") && row.has("key") { return .setting }
        if row.has("program") && row.has("day") { return .programDay }
        if ["in_bed", "asleep", "woke", "out_of_bed", "awake_min", "quality", "energy"].contains(where: row.has) {
            return .night
        }
        if row.has("habit") && row.has("wake_day") { return .habitCheck }
        if row.has("text") && (row.has("kind") || row.has("ambience") || row.has("voice")) { return .guide }
        if row.has("steps") && row.has("title") && !row.has("program") { return .routine }
        if row.has("wake_day") && row.has("tags") { return .night }
        return nil
    }

    /// An ImportPlan from the records read, compared with the app's.
    func plan<Record: Equatable>(_ records: KeyedRecords<Record>, existing: [(String, Record)],
                                 type: SerenaRowType) -> ImportPlan<Record> {
        let current = Dictionary(existing, uniquingKeysWith: { first, _ in first })
        let skipped = issues.filter { $0.isError && $0.type == type }.map(\.text)
        return ImportPlan(incoming: records.ordered, existing: current, skipped: skipped)
    }

    static func checkKey(_ check: HabitCheck) -> String { check.habit + "|" + check.wakeDay }

    // MARK: Shared value helpers

    /// Keeps `old` when `new` only differs in surrounding whitespace (cells are trimmed).
    static func sameText(_ old: String, _ new: String) -> String {
        old.trimmingCharacters(in: .whitespacesAndNewlines) == new ? old : new
    }

    /// Keeps `old` when `new` is the same minute (CSV times have no seconds).
    static func sameMinute(_ old: Date?, _ new: Date?) -> Date? {
        guard let new else { return old }
        guard let old else { return new }
        let a = (old.timeIntervalSince1970 / 60).rounded(.down)
        let b = (new.timeIntervalSince1970 / 60).rounded(.down)
        return a == b ? old : new
    }

    /// A time cell placed on the wake day: clock times from `eveningFrom` on are the evening before.
    func resolve(_ value: SerenaTimeValue?, wakeDay: String, eveningFrom: Int) -> Date? {
        switch value {
        case .none: return nil
        case .moment(let date): return date
        case .clock(let minutes):
            let day = minutes >= eveningFrom ? clock.day(wakeDay, adding: -1) : wakeDay
            return clock.date(day: day, minutes: minutes)
        }
    }

    /// Reads a time cell; an unreadable one is reported and gives `.failure`.
    mutating func timeCell(_ row: SerenaCSVRow, _ column: String, fallback: String? = nil,
                           type: SerenaRowType) -> Result<SerenaTimeValue?, ImportCellError> {
        var raw = row[column]
        if raw.isEmpty, let fallback { raw = row[fallback] }
        guard !raw.isEmpty else { return .success(nil) }
        guard let value = SerenaValue.time(raw, clock: clock) else {
            error(row.number, type, "\(column) „\(raw)“ ist keine Uhrzeit – schreib HH:MM oder 2026-11-22T06:50:00+01:00")
            return .failure(ImportCellError())
        }
        return .success(value)
    }

    /// The routine a habit reference means: a routine of this file or of the app, by key, ref or title.
    func routineRef(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let key = SerenaCSV.normalizedKey(trimmed)
        if let id = routineKeys[key] { return HabitCatalog.routineRef(id) }
        let id = SerenaCSV.routineID(forKey: trimmed)
        if routines.value(id.uuidString) != nil || existing.routines.contains(where: { $0.id == id }) {
            return HabitCatalog.routineRef(id)
        }
        if let match = existing.routines.first(where: { $0.title.lowercased() == trimmed.lowercased() }) {
            return match.ref
        }
        return nil
    }

    /// A habit reference: a built-in id or title, or a routine; nil when unknown.
    func habitID(_ raw: String) -> (id: String, timing: HabitTiming)? {
        let token = SerenaValue.token(raw)
        if let habit = HabitCatalog.builtIn(token) { return (habit.id, habit.timing) }
        if let habit = HabitCatalog.builtIn.first(where: { $0.title.lowercased() == raw.lowercased().trimmingCharacters(in: .whitespaces) }) {
            return (habit.id, habit.timing)
        }
        guard let ref = routineRef(raw) else { return nil }
        let routine = routines.value(String(ref.dropFirst(8)).uppercased())
            ?? existing.routines.first { $0.ref == ref }
        return (ref, routine?.timing ?? .evening)
    }
}

struct ImportCellError: Error {}

/// Records by key in the order their keys first appeared.
struct KeyedRecords<Record> {
    private(set) var order: [String] = []
    private var values: [String: Record] = [:]

    func value(_ key: String) -> Record? { values[key] }

    mutating func set(_ key: String, _ record: Record) {
        if values[key] == nil { order.append(key) }
        values[key] = record
    }

    var keys: [String] { order }

    var ordered: [(key: String, record: Record)] {
        order.compactMap { key in values[key].map { (key, $0) } }
    }
}
