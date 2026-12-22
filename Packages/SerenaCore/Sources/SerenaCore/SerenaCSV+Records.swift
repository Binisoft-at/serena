import BinisoftKitCore
import Foundation

/// What a coach note is about.
public enum CoachNoteCategory: String, Codable, CaseIterable, Sendable {
    case tip
    case science
    case plan
    case habit
    case recovery
    /// "Talk to a doctor" hints (snoring with breathing pauses, long insomnia …).
    case health
    case encouragement

    public var title: String {
        switch self {
        case .tip: "Tipp"
        case .science: "Warum es wirkt"
        case .plan: "Dein Plan"
        case .habit: "Gewohnheit"
        case .recovery: "Erholung"
        case .health: "Gesundheit"
        case .encouragement: "Weiter so"
        }
    }

    public var symbol: String {
        switch self {
        case .tip: "lightbulb.fill"
        case .science: "brain.head.profile"
        case .plan: "list.bullet.clipboard.fill"
        case .habit: "checkmark.circle.fill"
        case .recovery: "heart.circle.fill"
        case .health: "stethoscope"
        case .encouragement: "hands.clap.fill"
        }
    }

    public static func parse(_ raw: String) -> CoachNoteCategory? {
        let key = SerenaValue.token(raw)
        if let category = CoachNoteCategory(rawValue: key) { return category }
        switch key {
        case "tips", "advice", "hint", "idea": return .tip
        case "why", "research", "evidence", "learn", "fact": return .science
        case "schedule", "program", "goal", "goals": return .plan
        case "habits", "routine": return .habit
        case "readiness", "rest": return .recovery
        case "doctor", "medical", "warning", "safety": return .health
        case "motivation", "praise", "cheer": return .encouragement
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CoachNoteCategory.parse(raw) ?? .tip
    }
}

/// A coach note or tip, usually written by another AI from the person's goals (value of the synced
/// `CoachNote` record).
public struct CoachNote: Codable, Equatable, Sendable, Identifiable {
    public var key: String
    public var title: String
    public var body: String
    public var category: CoachNoteCategory
    /// The day it is about, if any ("2026-11-22").
    public var wakeDay: String?

    public var id: String { key }

    public init(key: String, title: String, body: String, category: CoachNoteCategory = .tip, wakeDay: String? = nil) {
        self.key = key
        self.title = title
        self.body = body
        self.category = category
        self.wakeDay = wakeDay
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, body, category, wakeDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        category = (try? c.decodeIfPresent(CoachNoteCategory.self, forKey: .category)) ?? .tip
        wakeDay = (try? c.decodeIfPresent(String.self, forKey: .wakeDay)) ?? nil
    }
}

/// Everything the CSV format covers, as plain values: what the app has (the import compares
/// against it, the export writes it) or what an import brings.
public struct SerenaRecords: Equatable, Sendable {
    public var nights: [NightLog]
    public var routines: [CustomRoutine]
    public var habitChecks: [HabitCheck]
    public var programs: [SleepProgram]
    public var guides: [SleepGuide]
    public var notes: [CoachNote]
    public var settings: SerenaSettings

    public init(nights: [NightLog] = [], routines: [CustomRoutine] = [], habitChecks: [HabitCheck] = [],
                programs: [SleepProgram] = [], guides: [SleepGuide] = [], notes: [CoachNote] = [],
                settings: SerenaSettings = SerenaSettings()) {
        self.nights = nights
        self.routines = routines
        self.habitChecks = habitChecks
        self.programs = programs
        self.guides = guides
        self.notes = notes
        self.settings = settings
    }

    public var isEmpty: Bool {
        nights.isEmpty && routines.isEmpty && habitChecks.isEmpty && programs.isEmpty && guides.isEmpty && notes.isEmpty
    }
}

/// A problem with one row of an import. Errors skip the row; warnings import it with the noted change.
public struct SerenaImportIssue: Equatable, Sendable, Identifiable {
    public enum Severity: String, Sendable {
        case error
        case warning
    }

    /// Row in the file as a spreadsheet counts it: the header is row 1, blank rows count, a cell with
    /// line breaks stays in one row (0 = the file as a whole).
    public var row: Int
    public var type: SerenaRowType?
    public var severity: Severity
    public var message: String

    public init(row: Int, type: SerenaRowType? = nil, severity: Severity, message: String) {
        self.row = row
        self.type = type
        self.severity = severity
        self.message = message
    }

    public var id: String { "\(row)-\(severity.rawValue)-\(message)" }
    public var isError: Bool { severity == .error }

    /// "Zeile 4: quality 7 liegt außerhalb von 1–5 – auf 5 gesetzt" (or just the message for the whole file).
    public var text: String { row > 0 ? "Zeile \(row): \(message)" : message }
}

/// One `setting` row: a key such as `wake.mon` and its value as written.
public struct SettingEntry: Equatable, Sendable {
    public var key: String
    public var value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// A setting an import changes, for the preview ("Wake-up Monday: 06:45 → 06:30").
public struct SettingChange: Equatable, Sendable, Identifiable {
    public var key: String
    public var title: String
    public var old: String
    public var new: String

    public init(key: String, title: String, old: String, new: String) {
        self.key = key
        self.title = title
        self.old = old
        self.new = new
    }

    public var id: String { key }
    public var text: String { "\(title): \(old) → \(new)" }
}

public extension ImportPlan {
    /// The records to save: new and changed ones, in file order.
    var changedRecords: [Record] {
        entries.filter { $0.action != .unchanged }.map(\.record)
    }
}
