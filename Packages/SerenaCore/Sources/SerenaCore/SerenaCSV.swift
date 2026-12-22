import BinisoftKitCore
import Foundation

// Serena's one CSV format (docs/CSV_FORMAT.md): a `type` column says what a row is, every other
// column is shared by the row types that need it. The same format is imported (with a preview,
// `SerenaImport`), exported (`SerenaCSV.export`) and asked of other AIs (`AIPrompts`), so a file
// can travel app → spreadsheet → AI → app without losing anything. Like the sibling apps (Maria,
// George) the format is wide but forgiving: header case and order don't matter, unknown columns
// are ignored, aliases catch the names AIs like to invent.

/// What one CSV row is.
public enum SerenaRowType: String, CaseIterable, Codable, Sendable {
    /// A night of Serena's own diary (→ `NightLog`, origin `.imported`).
    case night
    /// A custom routine (→ `CustomRoutine`).
    case routine
    /// A habit ticked for a night (→ `HabitCheck`).
    case habitCheck = "habit_check"
    /// A sleep or performance program (→ `SleepProgram`).
    case program
    /// One day of a program (→ `ProgramDay`).
    case programDay = "program_day"
    /// An audio guide script (→ `SleepGuide`).
    case guide
    /// One key/value pair of the settings (→ `SerenaSettings`).
    case setting
    /// A coach note or tip (→ `CoachNote`).
    case note

    public var title: String {
        switch self {
        case .night: "Nächte"
        case .routine: "Routinen"
        case .habitCheck: "Abgehakte Gewohnheiten"
        case .program: "Programme"
        case .programDay: "Programmtage"
        case .guide: "Anleitungen"
        case .setting: "Einstellungen"
        case .note: "Notizen"
        }
    }

    /// Lenient: case, spaces and dashes don't matter, and the names AIs (or older files) use are
    /// understood ("diary", "habit", "day", "coach_note", "tip", "alarm").
    public static func parse(_ raw: String) -> SerenaRowType? {
        let key = SerenaValue.token(raw)
        if let type = SerenaRowType(rawValue: key) { return type }
        switch key {
        case "nights", "diary", "sleep", "sleep_log", "log", "entry": return .night
        case "routines", "custom_routine", "routine_step": return .routine
        case "habit", "habits", "check", "habit_log", "habitcheck", "tick": return .habitCheck
        case "programs", "plan", "course": return .program
        case "day", "programday", "program_task", "task", "lesson": return .programDay
        case "guides", "audio", "audio_guide", "script", "meditation", "story": return .guide
        case "settings", "config", "alarm", "schedule": return .setting
        case "notes", "coach_note", "tip", "insight", "coach": return .note
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SerenaRowType.parse(raw) ?? .note
    }
}

/// One column as a row type uses it (the docs, the AI prompts and the export are built from these).
public struct SerenaCSVField: Equatable, Sendable {
    public let column: String
    public let meaning: String
    public let required: Bool

    public init(_ column: String, _ meaning: String, required: Bool = false) {
        self.column = column
        self.meaning = meaning
        self.required = required
    }
}

public enum SerenaCSV {
    /// Bumped only for changes an older Serena can't read.
    public static let formatVersion = 1

    /// Every column in export order. Long text comes last so spreadsheets stay readable.
    public static let columns: [String] = [
        "type", "key", "title", "wake_day", "in_bed", "asleep", "woke", "out_of_bed", "awake_min", "quality",
        "energy", "tags", "habit", "time", "program", "day", "category", "goal", "days", "start_day", "bedtime",
        "wake", "shift_min", "guide", "kind", "voice", "ambience", "duration_min", "symbol", "timing", "steps",
        "active", "value", "text",
    ]

    /// Header names other apps and AIs use, mapped to Serena's column (lower-case, `_` for spaces).
    public static let aliases: [String: String] = [
        "row_type": "type", "record": "type", "record_type": "type",
        "id": "key", "slug": "key", "setting": "key", "setting_key": "key",
        "name": "title", "label": "title", "heading": "title",
        "date": "wake_day", "night": "wake_day", "wake_date": "wake_day", "night_of": "wake_day", "wakeday": "wake_day",
        "in_bed_at": "in_bed", "lights_off": "in_bed", "went_to_bed": "in_bed", "inbed": "in_bed", "bed": "in_bed",
        "fell_asleep": "asleep", "asleep_at": "asleep", "sleep_onset": "asleep", "sleep_start": "asleep",
        "woke_up": "woke", "wake_up": "woke", "woke_at": "woke", "final_wake": "woke", "wake_onset": "woke",
        "sleep_end": "woke",
        "got_up": "out_of_bed", "up": "out_of_bed", "out_of_bed_at": "out_of_bed", "rise": "out_of_bed",
        "awake": "awake_min", "awake_minutes": "awake_min", "waso": "awake_min", "minutes_awake": "awake_min",
        "rating": "quality", "sleep_quality": "quality",
        "morning_energy": "energy", "mood": "energy",
        "tag": "tags", "factors": "tags",
        "habits": "habit", "habit_id": "habit", "habit_ids": "habit", "focus": "habit", "focus_habits": "habit",
        "done_at": "time", "at": "time", "clock": "time",
        "program_key": "program", "program_id": "program",
        "day_number": "day", "day_no": "day",
        "length": "days", "duration_days": "days", "length_days": "days", "number_of_days": "days",
        "start": "start_day", "starts": "start_day", "start_date": "start_day",
        "bedtime_target": "bedtime", "target_bedtime": "bedtime",
        "wake_target": "wake", "target_wake": "wake", "wake_time": "wake",
        "shift": "shift_min", "shift_minutes": "shift_min",
        "guide_key": "guide", "guide_id": "guide",
        "guide_kind": "kind", "guide_type": "kind",
        "voice_id": "voice", "speaker": "voice",
        "soundscape": "ambience", "sound": "ambience", "background": "ambience", "ambient": "ambience",
        "music": "ambience",
        "duration": "duration_min", "minutes": "duration_min", "length_min": "duration_min",
        "duration_minutes": "duration_min",
        "icon": "symbol", "sf_symbol": "symbol",
        "when": "timing",
        "tasks": "steps", "checklist": "steps", "items": "steps", "todo": "steps", "step": "steps",
        "enabled": "active", "is_active": "active",
        "setting_value": "value",
        "note": "text", "notes": "text", "body": "text", "script": "text", "instructions": "text",
        "summary": "text", "description": "text", "comment": "text", "comments": "text", "content": "text",
        "message": "text",
    ]

    /// The canonical column for a header cell ("Wake Day" → "wake_day", "Notes" → "text"); nil when
    /// Serena doesn't use it.
    public static func column(forHeader header: String) -> String? {
        let key = SerenaValue.token(header)
        if columns.contains(key) { return key }
        return aliases[key]
    }

    /// The columns a row type uses, with what they mean for it.
    public static func fields(_ type: SerenaRowType) -> [SerenaCSVField] {
        switch type {
        case .night:
            return [
                SerenaCSVField("wake_day", "Date of the morning the night ended, YYYY-MM-DD (Monday night to Tuesday = Tuesday). May be empty when woke is a full timestamp.", required: true),
                SerenaCSVField("in_bed", "Went to bed / lights out: HH:MM (from 12:00 on = the evening before wake_day) or ISO 8601"),
                SerenaCSVField("asleep", "Fell asleep: HH:MM or ISO 8601"),
                SerenaCSVField("woke", "Final wake-up: HH:MM (before 18:00 = on wake_day) or ISO 8601"),
                SerenaCSVField("out_of_bed", "Got up: HH:MM or ISO 8601"),
                SerenaCSVField("awake_min", "Minutes awake during the night (not counting falling asleep)"),
                SerenaCSVField("quality", "How the night felt, 1–5 (5 = very good)"),
                SerenaCSVField("energy", "Morning energy, 1–5 (5 = full of energy)"),
                SerenaCSVField("tags", "Factor tags separated by |: Serena's tag ids (alcohol, caffeine_late, stress …) or short words of your own"),
                SerenaCSVField("text", "The night's note"),
            ]
        case .routine:
            return [
                SerenaCSVField("key", "Stable id (lowercase-with-dashes). Re-importing the same key updates the routine.", required: true),
                SerenaCSVField("title", "Name of the routine", required: true),
                SerenaCSVField("symbol", "SF Symbol name, e.g. moon.stars, book, cup.and.saucer (default sparkles)"),
                SerenaCSVField("timing", "evening (before the night, the default) or morning (after it)"),
                SerenaCSVField("steps", "Steps of the routine separated by |"),
                SerenaCSVField("active", "yes/no – whether it shows as a habit (default yes)"),
            ]
        case .habitCheck:
            return [
                SerenaCSVField("habit", "A built-in habit id (wind_down, morning_light …) or a routine key", required: true),
                SerenaCSVField("wake_day", "The night it counts for, YYYY-MM-DD (the morning after)", required: true),
                SerenaCSVField("time", "When it was done, HH:MM (from 12:00 on = the evening before wake_day) or ISO 8601; empty = 21:00 for evening habits, 08:00 for morning habits"),
            ]
        case .program:
            return [
                SerenaCSVField("key", "Stable id, lowercase-with-dashes. program_day rows point to it.", required: true),
                SerenaCSVField("title", "Name, e.g. \"Reset your rhythm – 14 days\"", required: true),
                SerenaCSVField("category", "sleep, recovery, jet_lag, shift_work, performance, wind_down or custom"),
                SerenaCSVField("goal", "What the program is for, one sentence"),
                SerenaCSVField("days", "Length in days (default: the highest day number)"),
                SerenaCSVField("start_day", "First day, YYYY-MM-DD (empty = start it in the app)"),
                SerenaCSVField("symbol", "SF Symbol name (optional)"),
                SerenaCSVField("text", "Summary shown on the program's card"),
            ]
        case .programDay:
            return [
                SerenaCSVField("program", "Key of the program", required: true),
                SerenaCSVField("day", "Day number, 1 = the start day", required: true),
                SerenaCSVField("title", "Short title of the day"),
                SerenaCSVField("text", "Instructions for the day (line breaks allowed)"),
                SerenaCSVField("steps", "Checklist tasks separated by |"),
                SerenaCSVField("bedtime", "Target bedtime tonight, HH:MM (overrides the schedule while the program runs)"),
                SerenaCSVField("wake", "Target wake-up this morning, HH:MM (overrides the schedule)"),
                SerenaCSVField("shift_min", "Instead of fixed times: minutes to move today's wake-up and tonight's bedtime (-30 = 30 minutes earlier)"),
                SerenaCSVField("guide", "Key of a guide to listen to today"),
                SerenaCSVField("habit", "Habits to focus on, built-in ids or routine keys separated by |"),
            ]
        case .guide:
            return [
                SerenaCSVField("key", "Stable id, lowercase-with-dashes", required: true),
                SerenaCSVField("title", "Name of the guide", required: true),
                SerenaCSVField("kind", "wind_down, sleep_story, breathing, body_scan, morning or nap"),
                SerenaCSVField("voice", "Empty = your default voice, apple = an Apple voice, or an ElevenLabs voice id"),
                SerenaCSVField("ambience", "rain, ocean, brown_noise, pink_noise, forest, fire or none"),
                SerenaCSVField("duration_min", "Intended length in minutes (Serena also estimates it from the script)"),
                SerenaCSVField("text", "The script with markup: [pause 5s], [breathe in 4 hold 7 out 8 x4], [bell], [ambience rain], [fade out]", required: true),
            ]
        case .setting:
            return [
                SerenaCSVField("key", "Setting name, e.g. sleep_goal_min, wake.mon, bedtime.weekdays, alarm.sat, smart_wake", required: true),
                SerenaCSVField("value", "The value: minutes, HH:MM, yes/no or a | list", required: true),
            ]
        case .note:
            return [
                SerenaCSVField("key", "Stable id (empty = made from the title)"),
                SerenaCSVField("title", "Short headline", required: true),
                SerenaCSVField("category", "tip, science, plan, habit, recovery, health or encouragement"),
                SerenaCSVField("wake_day", "Day the note is about, YYYY-MM-DD (optional)"),
                SerenaCSVField("text", "The note itself", required: true),
            ]
        }
    }

    /// The columns of `types` in export order, `type` first – a narrower header for one task.
    public static func header(for types: [SerenaRowType]) -> [String] {
        let used = Set(types.flatMap { fields($0).map(\.column) } + ["type"])
        return columns.filter { used.contains($0) }
    }

    /// Removes what AIs and spreadsheets add around a CSV: a byte-order mark, Markdown code fences
    /// with chatter around them, Excel's `sep=;` line and `#` comment lines before the header.
    public static func sanitize(_ raw: String) -> String {
        // Byte-order marks can sit inside a pasted code fence too; they are never content.
        let text = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = text.components(separatedBy: "\n")
        let fences = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        if fences.count >= 2 {
            lines = Array(lines[(fences[0] + 1)..<fences[1]])
        } else if let fence = fences.first {
            // One fence: the closing one when a header comes before it (keep what is before), else
            // the opening one of an answer that was cut off (keep what follows).
            let before = lines[..<fence]
            lines = before.prefix(10).contains(where: looksLikeHeader) ? Array(before) : Array(lines[(fence + 1)...])
        }
        while let first = lines.first {
            let trimmed = first.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.lowercased().hasPrefix("sep=") {
                lines.removeFirst()
            } else {
                break
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Reads the rows of a Serena CSV: canonical column names, the row type, the row number.
    /// Rows starting with `#` and empty rows are left out; unknown columns are reported once.
    static func readRows(_ raw: String) -> (rows: [SerenaCSVRow], unknownColumns: [String], hasTypeColumn: Bool) {
        let text = headerFirst(sanitize(raw))
        guard let headerLine = text.split(separator: "\n", omittingEmptySubsequences: true).first else {
            return ([], [], false)
        }
        let delimiter = CSV.detectDelimiter(String(headerLine))
        let table = records(text, delimiter: delimiter)
        guard let header = table.first else { return ([], [], false) }
        let names = header.map { column(forHeader: $0) }
        let unknown = zip(header, names).compactMap { cell, name in
            name == nil && !cell.trimmingCharacters(in: .whitespaces).isEmpty ? cell : nil
        }
        var rows: [SerenaCSVRow] = []
        // Blank records stay in `table`, so `index + 2` is the row a spreadsheet shows (header = 1).
        for (index, cells) in table.dropFirst().enumerated() {
            var values: [String: String] = [:]
            for (column, cell) in zip(names, cells) {
                guard let column else { continue }
                let value = cell.trimmingCharacters(in: .whitespacesAndNewlines)
                // An alias and the canonical column in one file: the first filled one wins.
                if values[column]?.isEmpty ?? true { values[column] = value }
            }
            guard values.values.contains(where: { !$0.isEmpty }) else { continue }
            if values["type"]?.hasPrefix("#") == true { continue }
            rows.append(SerenaCSVRow(number: index + 2, values: values))
        }
        return (rows, unknown, names.contains("type"))
    }

    /// Drops chatter before the header when an AI wrote some without a code fence: the header is the
    /// first of the leading lines that names at least two of Serena's columns (else the first line).
    static func headerFirst(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard let index = lines.prefix(10).firstIndex(where: looksLikeHeader), index > 0 else { return text }
        return lines[index...].joined(separator: "\n")
    }

    /// A line that names at least two of Serena's columns.
    static func looksLikeHeader(_ line: String) -> Bool {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let delimiter = CSV.detectDelimiter(line)
        let known = Set(line.split(separator: delimiter).compactMap {
            column(forHeader: $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")))
        })
        return known.count >= 2
    }

    /// The records of `text` as `CSV.parse` reads them (RFC 4180 quotes, cells trimmed), except that
    /// blank lines stay as empty records, so that counting records gives the file's row numbers. A
    /// quoted cell with line breaks is one record, as in a spreadsheet. `text` has `\n` line ends.
    static func records(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" && field.trimmingCharacters(in: .whitespaces).isEmpty {
                field = ""
                inQuotes = true
            } else if c == delimiter {
                row.append(field)
                field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces) } }
    }

    /// A UUID that is the same on every device for the same seed (FNV-1a based, RFC 4122 layout), so
    /// two devices importing one file create the same records and sync merges them.
    public static func stableUUID(_ seed: String) -> UUID {
        let a = ExchangeHash.fnv1a64("serena|a|" + seed)
        let b = ExchangeHash.fnv1a64("serena|b|" + seed)
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8((a >> UInt64(56 - 8 * i)) & 0xFF)
            bytes[8 + i] = UInt8((b >> UInt64(56 - 8 * i)) & 0xFF)
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// The routine a CSV key means: `routine-<uuid>` (Serena's own export) or a bare UUID as it is,
    /// any other key ("evening-journal") always to the same UUID.
    public static func routineID(forKey key: String) -> UUID {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("routine-"), let id = UUID(uuidString: String(trimmed.dropFirst(8))) {
            return id
        }
        if let id = UUID(uuidString: trimmed) { return id }
        return stableUUID("routine|" + normalizedKey(trimmed))
    }

    /// Keys compare without case and with dashes for spaces ("Evening Journal" = "evening-journal").
    public static func normalizedKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: "-")
    }

    /// A key from a title for rows that have none ("Why light matters" → "why-light-matters").
    public static func slug(_ title: String) -> String {
        var out = ""
        var lastDash = true
        for scalar in title.lowercased().folding(options: .diacriticInsensitive, locale: nil).unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
                out.unicodeScalars.append(scalar)
                lastDash = false
            } else if !lastDash {
                out.append("-")
                lastDash = true
            }
        }
        out = String(out.prefix(60))
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "item-" + String(ExchangeHash.hex(title).prefix(8)) : out
    }
}

/// One data row: canonical column → trimmed cell text.
struct SerenaCSVRow {
    let number: Int
    let values: [String: String]

    subscript(_ column: String) -> String { values[column] ?? "" }

    func has(_ column: String) -> Bool { !self[column].isEmpty }
}

/// A clock time or an exact moment, as night and habit times may be written.
enum SerenaTimeValue: Equatable {
    case clock(Int)
    case moment(Date)
}

/// Lenient value readers shared by the import (yes/ja/1, "7,5", "23.10", "22.11.2026" …).
enum SerenaValue {
    /// Lower-case, trimmed, spaces/dashes/dots → `_` ("Wake Day" → "wake_day").
    static func token(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out = ""
        var lastUnderscore = false
        for c in lowered {
            if c == " " || c == "-" || c == "_" || c == "/" {
                if !lastUnderscore && !out.isEmpty { out.append("_") }
                lastUnderscore = true
            } else {
                out.append(c)
                lastUnderscore = false
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        return out
    }

    static func bool(_ raw: String) -> Bool? {
        switch token(raw) {
        case "yes", "y", "true", "1", "on", "ja", "j", "x", "✓", "✔", "wahr", "an", "enabled", "active": return true
        case "no", "n", "false", "0", "off", "nein", "falsch", "aus", "disabled", "inactive": return false
        default: return nil
        }
    }

    /// "7.5", "7,5" (German decimal comma), "1.234,5", " 12 min" → 12; nil for anything else.
    static func number(_ raw: String) -> Double? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for unit in ["minutes", "minuten", "minute", "mins", "min", "m", "%"] where t.hasSuffix(unit) {
            t = String(t.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        t = t.replacingOccurrences(of: " ", with: "")
        if t.contains(",") && t.contains(".") {
            if let comma = t.lastIndex(of: ","), let dot = t.lastIndex(of: "."), comma > dot {
                t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                t = t.replacingOccurrences(of: ",", with: "")
            }
        } else {
            t = t.replacingOccurrences(of: ",", with: ".")
        }
        guard !t.isEmpty, let value = Double(t), value.isFinite else { return nil }
        return value
    }

    static func int(_ raw: String) -> Int? {
        number(raw).flatMap(whole)
    }

    /// `value` rounded to a whole number; nil when it is too large to count anything (`Int(1e30)`
    /// would crash).
    static func whole(_ value: Double) -> Int? {
        guard value.isFinite, abs(value) < 1e9 else { return nil }
        return Int(value.rounded())
    }

    /// "23:10", "6:50", "23.10", "2310", "11:10 pm", "23h10" → minutes after midnight.
    static func clock(_ raw: String) -> Int? {
        var t = raw.trimmingCharacters(in: .whitespaces).lowercased()
        var pm: Bool?
        if t.hasSuffix("am") || t.hasSuffix("pm") {
            pm = t.hasSuffix("pm")
            t = String(t.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        t = t.replacingOccurrences(of: ".", with: ":").replacingOccurrences(of: "h", with: ":")
        if t.hasSuffix(":") { t += "00" }
        var minutes: Int?
        if t.contains(":") {
            // Minutes always have two digits: "7.5" (hours of sleep) is no 07:05.
            let parts = t.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 2 || parts.count == 3, parts.dropFirst().allSatisfy({ $0.count == 2 }),
               let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) {
                minutes = h * 60 + m
            }
        } else if t.count == 4, let value = Int(t), (0..<2400).contains(value), value % 100 < 60 {
            minutes = value / 100 * 60 + value % 100
        } else if pm != nil, let h = Int(t), (1...12).contains(h) {
            minutes = h * 60
        }
        guard var result = minutes else { return nil }
        if let pm {
            let hour = result / 60
            guard (1...12).contains(hour) else { return nil }
            if pm && hour < 12 { result += 720 }
            if !pm && hour == 12 { result -= 720 }
        }
        return result
    }

    /// "2026-11-22", "2026-1-5", "2026/11/22", "22.11.2026", or the date part of a timestamp
    /// ("2026-11-22T06:50…", "2026-11-22 23:10") → "2026-11-22".
    static func day(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        let head = t.split(maxSplits: 1, whereSeparator: { $0 == "T" || $0 == "t" || $0 == " " }).first.map(String.init) ?? t
        let parts: (year: Substring, month: Substring, day: Substring)
        if let match = head.wholeMatch(of: #/(\d{4})[-/](\d{1,2})[-/](\d{1,2})/#) {
            parts = (match.output.1, match.output.2, match.output.3)
        } else if let match = head.wholeMatch(of: #/(\d{1,2})\.(\d{1,2})\.(\d{4})/#) {
            parts = (match.output.3, match.output.2, match.output.1)
        } else {
            return nil
        }
        guard let y = Int(parts.year), let m = Int(parts.month), let d = Int(parts.day) else { return nil }
        let text = String(format: "%04d-%02d-%02d", y, m, d)
        return BinisoftExchange.isDay(text) ? text : nil
    }

    /// A time cell: a clock time ("23:10"), an ISO 8601 moment with offset (also without seconds, and
    /// Apple Health's "2026-11-22 06:50:00 +0100"), or a local "2026-11-22 23:10" / "22.11.2026 23:10".
    static func time(_ raw: String, clock: DayClock) -> SerenaTimeValue? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        if let minutes = Self.clock(t) { return .clock(minutes) }
        if let date = ExchangeDate.parse(t) { return .moment(date) }
        let pattern = #/(?<date>\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}\.\d{1,2}\.\d{4})[Tt ]\s*(?<hour>\d{1,2}):(?<minute>\d{2})(?::(?<second>\d{2}(?:[.,]\d+)?))?\s*(?<zone>[Zz]|[+-]\d{2}(?::?\d{2})?)?/#
        guard let match = t.wholeMatch(of: pattern), let day = day(String(match.output.date)),
              let hour = Int(match.output.hour), let minute = Int(match.output.minute), hour < 24, minute < 60
        else { return nil }
        let second = match.output.second.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } ?? 0
        guard second < 61 else { return nil }
        guard let zone = match.output.zone else {
            // No offset: the local time here.
            return clock.date(day: day, minutes: hour * 60 + minute).map { .moment($0.addingTimeInterval(second)) }
        }
        var offset = 0
        if zone != "Z" && zone != "z" {
            // "+01:00", "+0100" or "+01".
            let digits = String(zone.dropFirst()).replacingOccurrences(of: ":", with: "")
            let minutesText = digits.count > 2 ? String(digits.dropFirst(2)) : "0"
            guard let hours = Int(digits.prefix(2)), let minutes = Int(minutesText), hours < 24, minutes < 60 else { return nil }
            offset = (zone.first == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)
        }
        guard let days = BinisoftExchange.civilDays(day) else { return nil }
        let seconds = Double(days) * 86_400 + Double(hour * 3600 + minute * 60) + second - Double(offset)
        return .moment(Date(timeIntervalSince1970: seconds))
    }

    /// `|`-separated list (line breaks also separate). Tags also accept `;` and `,` when there is no `|`.
    static func list(_ raw: String, loose: Bool = false) -> [String] {
        var separators: Set<Character> = ["|", "\n"]
        if loose && !raw.contains("|") { separators.formUnion([";", ","]) }
        return raw.split(whereSeparator: { separators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Minutes as written in exports: whole numbers without decimals, else one decimal.
    static func minutesText(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        guard let whole = whole(rounded) else { return "" }
        return Double(whole) == rounded ? String(whole) : String(format: "%.1f", rounded)
    }
}
