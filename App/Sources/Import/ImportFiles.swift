import Foundation
import BinisoftKit
import SerenaCore

/// Reads a picked or opened file as text, off the main actor.
enum ImportFileReader {
    /// The file's text in whatever encoding it has (UTF-8, UTF-16, Excel's 8-bit encodings). Files from
    /// Files or another app are security-scoped; iCloud files are downloaded first (file coordination).
    static func read(_ url: URL) async -> Result<String, Error> {
        await Task.detached(priority: .userInitiated) { () -> Result<String, Error> in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var coordinationError: NSError?
            var result: Result<String, Error> = .failure(CocoaError(.fileReadUnknown))
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
                do {
                    result = .success(CSV.decode(try Data(contentsOf: readURL)))
                } catch {
                    result = .failure(error)
                }
            }
            if let coordinationError { return .failure(coordinationError) }
            return result
        }.value
    }
}

/// The full export as a temporary file for the share sheet ("serena-export-2026-12-22.csv").
struct ImportExportFile: Equatable {
    let url: URL
    let name: String
    /// "48 Nächte · 2 Routinen · 1 Programm · deine Einstellungen"
    let summary: String

    /// Writes Serena's data in the import format (SerenaCore's export); nil when the file couldn't be written.
    /// The summary counts what the file holds: both come from the same records (`RoutineChecklist.exportRecords` –
    /// no step ticks, each routine's tick of its current night in line with its steps).
    static func write(_ records: SerenaRecords, clock: DayClock, now: Date = Date()) async -> ImportExportFile? {
        let name = "serena-export-\(clock.day(now)).csv"
        let records = RoutineChecklist.exportRecords(records, at: now, clock: clock)
        let summary = describe(records)
        return await Task.detached(priority: .utility) { () -> ImportExportFile? in
            let csv = SerenaCSV.export(records, clock: clock)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SerenaExport", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent(name)
                try Data(csv.utf8).write(to: url, options: .atomic)
                AppLog.info("Export written (\(records.nights.count) nights)", category: "import")
                return ImportExportFile(url: url, name: name, summary: summary)
            } catch {
                AppLog.error("Export not written: \(error.localizedDescription)", category: "import")
                return nil
            }
        }.value
    }

    /// What the export holds, in words. Step ticks are not counted: the export doesn't write them.
    static func describe(_ records: SerenaRecords) -> String {
        var parts: [String] = []
        func add(_ count: Int, _ one: String, _ many: String) {
            if count > 0 { parts.append(SerenaFormat.plural(count, one, many)) }
        }
        add(records.nights.count, "Nacht", "Nächte")
        add(records.habitChecks.filter { !HabitCatalog.isStepRef($0.habit) }.count,
            "abgehakte Gewohnheit", "abgehakte Gewohnheiten")
        add(records.routines.count, "Routine", "Routinen")
        add(records.programs.count, "Programm", "Programme")
        add(records.guides.count, "Anleitung", "Anleitungen")
        add(records.notes.count, "Notiz", "Notizen")
        parts.append("deine Einstellungen")
        return parts.joined(separator: " · ")
    }
}
