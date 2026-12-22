import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

/// The synced library records as SerenaCore values and back – what the CSV import compares with and
/// what the export writes.
///
/// A program's content is the JSON of `SleepProgram` in `Program.contentData`; the record's own
/// columns are copies for lists, except `startDay`, which the library changes on the record when a
/// program starts – so the record's start day wins, and its title and summary win when they are set.
enum ImportRecordMapper {
    // MARK: Programs

    static func program(_ record: Program) -> SleepProgram {
        let startDay = record.startDay.isEmpty ? nil : record.startDay
        guard let data = record.contentData,
              var value = try? JSONDecoder().decode(SleepProgram.self, from: data) else {
            return SleepProgram(key: record.key, title: record.title, summary: record.summary,
                                category: ProgramCategory.parse(record.category) ?? .custom, startDay: startDay)
        }
        value.key = record.key
        if !record.title.isEmpty { value.title = record.title }
        if !record.summary.isEmpty { value.summary = record.summary }
        value.startDay = startDay
        return value
    }

    static func writeProgram(_ value: SleepProgram, to record: Program, now: Date) {
        record.key = value.key
        record.title = value.title
        record.summary = value.summary
        record.category = value.category.rawValue
        record.startDay = value.startDay ?? ""
        record.contentData = try? JSONEncoder().encode(value)
        record.modifiedAt = now
    }

    // MARK: Guides

    static func guide(_ record: Guide) -> SleepGuide {
        // Clamped first: a stray value from a synced record must not crash the conversion.
        let minutes = min(max(record.durationMinutes, 0), 10_000)
        return SleepGuide(key: record.key, title: record.title, kind: GuideKind.parse(record.kind) ?? .windDown,
                          voice: record.voice, ambience: GuideAmbience.parse(record.ambience) ?? GuideAmbience.none,
                          durationMinutes: minutes > 0 ? Int(minutes.rounded()) : nil, script: record.script)
    }

    static func writeGuide(_ value: SleepGuide, to record: Guide, now: Date) {
        record.key = value.key
        record.title = value.title
        record.kind = value.kind.rawValue
        record.voice = value.voice
        record.ambience = value.ambience.rawValue
        record.durationMinutes = Double(value.durationMinutes ?? 0)
        record.script = value.script
        record.modifiedAt = now
    }

    // MARK: Coach notes

    static func note(_ record: CoachNote) -> SerenaCore.CoachNote {
        SerenaCore.CoachNote(key: record.key, title: record.title, body: record.body,
                             category: CoachNoteCategory.parse(record.category) ?? .tip,
                             wakeDay: record.wakeDay.isEmpty ? nil : record.wakeDay)
    }

    static func writeNote(_ value: SerenaCore.CoachNote, to record: CoachNote, now: Date) {
        if record.body != value.body || record.title != value.title { record.isRead = false }
        record.key = value.key
        record.title = value.title
        record.body = value.body
        record.category = value.category.rawValue
        record.wakeDay = value.wakeDay ?? ""
        record.modifiedAt = now
    }
}

extension SerenaStore {
    /// Everything the CSV format covers, as SerenaCore values: what an import is compared with and
    /// what the export writes. Nights are the diary's (never Apple Health's).
    func importSnapshot(settings: SerenaSettings) -> SerenaRecords {
        var seenChecks = Set<String>()
        let checks = habitLogs().map(\.value).filter { seenChecks.insert($0.habit + "|" + $0.wakeDay).inserted }
        return SerenaRecords(nights: logs(),
                             routines: routines().map(\.value),
                             habitChecks: checks,
                             programs: programs().map { ImportRecordMapper.program($0) },
                             guides: guides().map { ImportRecordMapper.guide($0) },
                             notes: coachNotes().map { ImportRecordMapper.note($0) },
                             settings: settings)
    }
}
