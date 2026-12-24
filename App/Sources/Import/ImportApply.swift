import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

/// What an import saved, and how to take it back.
struct ImportApplyResult {
    var created = 0
    var updated = 0
    var settingsChanged = 0
    /// Puts every record and the settings back as they were before the import (the toast's undo).
    var undo: () -> Void = {}

    var changed: Int { created + updated + settingsChanged }

    /// "Importiert: 3 neu, 1 aktualisiert, 2 Einstellungen"
    var message: String {
        var parts: [String] = []
        if created > 0 { parts.append("\(created) neu") }
        if updated > 0 { parts.append("\(updated) aktualisiert") }
        if settingsChanged > 0 { parts.append(SerenaFormat.plural(settingsChanged, "Einstellung", "Einstellungen")) }
        return parts.isEmpty ? "Nichts geändert" : "Importiert: " + parts.joined(separator: ", ")
    }
}

extension SerenaStore {
    /// Saves an import preview (`SerenaImport`) in one go: new and changed nights, routines, habit
    /// ticks, programs, guides and coach notes by their stable key, then the settings it changes.
    ///
    /// Records an import brings back from "Recently Deleted" (same stable id or key) are restored
    /// instead of duplicated, so a deleted night that is imported again is one night again. Everything
    /// is saved once; the result's `undo` puts the old values back.
    ///
    /// The routines' ticks follow their steps in the same save (`importRoutineTicks`): an imported tick of a whole
    /// routine with steps ticks its steps too (the file has no step ticks), and the routines the file touches are
    /// brought in line with their steps on their current night (also under an old timing) and the file's nights.
    @discardableResult
    func applyImport(_ preview: SerenaImport, settings: SettingsStore, now: Date = Date()) -> ImportApplyResult {
        let context = self.context
        var result = ImportApplyResult()
        var undoSteps: [() -> Void] = []

        // MARK: Nights (by id, else by wake day)
        let allNights = importFetchAll(Night.self)
        let nightsByID = importIndex(allNights) { $0.uuid }
        let liveNightsByDay = importIndex(allNights.filter { $0.deletedAt == nil }) { $0.wakeDay }
        for log in preview.nightsToSave(modifiedAt: now) {
            if let record = nightsByID[log.id] ?? liveNightsByDay[log.wakeDay] {
                let before = (log: record.log, importKey: record.importKey, deletedAt: record.deletedAt)
                record.apply(log, now: now)
                record.deletedAt = nil
                if record.importKey.isEmpty { record.importKey = log.wakeDay }
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.apply(before.log, now: Date())
                    record.importKey = before.importKey
                    record.deletedAt = before.deletedAt
                }
            } else {
                let record = Night(wakeDay: log.wakeDay, origin: log.origin)
                record.uuid = log.id
                record.importKey = log.wakeDay
                record.apply(log, now: now)
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        // MARK: Routines (by id – the import makes it from the key)
        let allRoutines = importFetchAll(Routine.self)
        let routinesByID = importIndex(allRoutines) { $0.uuid }
        var routineOrder = ListOrder.after(allRoutines.filter { $0.deletedAt == nil }.map(\.sortOrder))
        // The timing each changed routine had before, for its routine ticks (`importRoutineTicks`).
        var timingsBefore: [String: HabitTiming] = [:]
        for routine in preview.routines.changedRecords {
            if let record = routinesByID[routine.id] {
                let before = (title: record.title, symbol: record.symbol, timing: record.timingRaw,
                              steps: record.stepsData, active: record.isActive, deletedAt: record.deletedAt)
                if before.deletedAt == nil { timingsBefore[record.ref] = record.timing }
                importWrite(routine, to: record, now: now)
                record.deletedAt = nil
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.title = before.title
                    record.symbol = before.symbol
                    record.timingRaw = before.timing
                    record.stepsData = before.steps
                    record.isActive = before.active
                    record.deletedAt = before.deletedAt
                    record.modifiedAt = Date()
                }
            } else {
                let record = Routine(title: routine.title)
                record.uuid = routine.id
                record.sortOrder = routineOrder
                routineOrder += 1
                importWrite(routine, to: record, now: now)
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        // MARK: Habit ticks (by habit + wake day, else by the stable id)
        let allChecks = importFetchAll(HabitLog.self)
        let checksByID = importIndex(allChecks) { $0.uuid }
        let liveChecksByKey = importIndex(allChecks.filter { $0.deletedAt == nil }) { $0.habit + "|" + $0.wakeDay }
        for check in preview.habitChecks.changedRecords {
            if let record = liveChecksByKey[check.habit + "|" + check.wakeDay] ?? checksByID[check.id] {
                let before = (doneAt: record.doneAt, deletedAt: record.deletedAt)
                record.doneAt = check.doneAt
                record.deletedAt = nil
                record.modifiedAt = now
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.doneAt = before.doneAt
                    record.deletedAt = before.deletedAt
                    record.modifiedAt = Date()
                }
            } else {
                let record = HabitLog(habit: check.habit, wakeDay: check.wakeDay, doneAt: check.doneAt)
                record.uuid = check.id
                record.modifiedAt = now
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        // MARK: Routine ticks (a routine with steps is done exactly when all its steps are)
        if !preview.routines.changedRecords.isEmpty || !preview.habitChecks.changedRecords.isEmpty {
            undoSteps += importRoutineTicks(preview.habitChecks.changedRecords,
                                            routines: Set(preview.routines.changedRecords.map(\.ref)),
                                            timingsBefore: timingsBefore, now: now)
        }

        // MARK: Programs (by key; keys compare as the import writes them)
        let allPrograms = importFetchAll(Program.self)
        let livePrograms = importIndex(allPrograms.filter { $0.deletedAt == nil }) { SerenaCSV.normalizedKey($0.key) }
        let trashedPrograms = importIndex(allPrograms.filter { $0.deletedAt != nil }) { SerenaCSV.normalizedKey($0.key) }
        var programOrder = ListOrder.after(allPrograms.filter { $0.deletedAt == nil }.map(\.sortOrder))
        for program in preview.programs.changedRecords {
            let key = SerenaCSV.normalizedKey(program.key)
            if let record = livePrograms[key] ?? trashedPrograms[key] {
                let before = (key: record.key, title: record.title, summary: record.summary, category: record.category,
                              startDay: record.startDay, isActive: record.isActive, content: record.contentData,
                              deletedAt: record.deletedAt)
                ImportRecordMapper.writeProgram(program, to: record, now: now)
                record.deletedAt = nil
                // A file that sets a start day starts the program.
                if before.startDay.isEmpty, program.startDay != nil { record.isActive = true }
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.key = before.key
                    record.title = before.title
                    record.summary = before.summary
                    record.category = before.category
                    record.startDay = before.startDay
                    record.isActive = before.isActive
                    record.contentData = before.content
                    record.deletedAt = before.deletedAt
                    record.modifiedAt = Date()
                }
            } else {
                let record = Program(key: program.key, title: program.title)
                record.sortOrder = programOrder
                programOrder += 1
                ImportRecordMapper.writeProgram(program, to: record, now: now)
                record.isActive = program.startDay != nil
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        // MARK: Guides (by key)
        let allGuides = importFetchAll(Guide.self)
        let liveGuides = importIndex(allGuides.filter { $0.deletedAt == nil }) { SerenaCSV.normalizedKey($0.key) }
        let trashedGuides = importIndex(allGuides.filter { $0.deletedAt != nil }) { SerenaCSV.normalizedKey($0.key) }
        var guideOrder = ListOrder.after(allGuides.filter { $0.deletedAt == nil }.map(\.sortOrder))
        for guide in preview.guides.changedRecords {
            let key = SerenaCSV.normalizedKey(guide.key)
            if let record = liveGuides[key] ?? trashedGuides[key] {
                let before = (key: record.key, title: record.title, kind: record.kind, voice: record.voice,
                              ambience: record.ambience, minutes: record.durationMinutes, script: record.script,
                              deletedAt: record.deletedAt)
                ImportRecordMapper.writeGuide(guide, to: record, now: now)
                record.deletedAt = nil
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.key = before.key
                    record.title = before.title
                    record.kind = before.kind
                    record.voice = before.voice
                    record.ambience = before.ambience
                    record.durationMinutes = before.minutes
                    record.script = before.script
                    record.deletedAt = before.deletedAt
                    record.modifiedAt = Date()
                }
            } else {
                let record = Guide(key: guide.key, title: guide.title)
                record.sortOrder = guideOrder
                guideOrder += 1
                ImportRecordMapper.writeGuide(guide, to: record, now: now)
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        // MARK: Coach notes (by key)
        let allNotes = importFetchAll(CoachNote.self)
        let liveNotes = importIndex(allNotes.filter { $0.deletedAt == nil }) { SerenaCSV.normalizedKey($0.key) }
        let trashedNotes = importIndex(allNotes.filter { $0.deletedAt != nil }) { SerenaCSV.normalizedKey($0.key) }
        for note in preview.notes.changedRecords {
            let key = SerenaCSV.normalizedKey(note.key)
            if let record = liveNotes[key] ?? trashedNotes[key] {
                let before = (key: record.key, title: record.title, body: record.body, category: record.category,
                              wakeDay: record.wakeDay, isRead: record.isRead, deletedAt: record.deletedAt)
                ImportRecordMapper.writeNote(note, to: record, now: now)
                record.deletedAt = nil
                if before.deletedAt != nil { result.created += 1 } else { result.updated += 1 }
                undoSteps.append {
                    record.key = before.key
                    record.title = before.title
                    record.body = before.body
                    record.category = before.category
                    record.wakeDay = before.wakeDay
                    record.isRead = before.isRead
                    record.deletedAt = before.deletedAt
                    record.modifiedAt = Date()
                }
            } else {
                let record = CoachNote(key: note.key, title: note.title, body: note.body)
                ImportRecordMapper.writeNote(note, to: record, now: now)
                record.isRead = false
                context.insert(record)
                result.created += 1
                undoSteps.append { context.delete(record) }
            }
        }

        if result.created + result.updated > 0 {
            save("Imported \(result.created) new and \(result.updated) changed records")
        }

        // MARK: Settings (only the keys the file changes, applied to the current settings)
        var settingsBefore: SerenaSettings?
        if !preview.settingChanges.isEmpty {
            settingsBefore = settings.value
            let entries = preview.settingChanges.map { SettingEntry(key: $0.key, value: $0.new) }
            settings.update { value in
                for entry in entries {
                    if let problem = value.apply(entry) {
                        AppLog.warning("Imported setting \(entry.key) not applied: \(problem)", category: "import")
                    }
                }
            }
            result.settingsChanged = preview.settingChanges.count
        }

        AppLog.info("Import saved: \(result.created) new, \(result.updated) changed, \(result.settingsChanged) settings",
                    category: "import")

        let steps = undoSteps
        let store = self
        let restoredSettings = settingsBefore
        result.undo = {
            for step in steps.reversed() { step() }
            if !steps.isEmpty { store.save("Undid import") }
            if let restoredSettings {
                settings.update { $0 = restoredSettings }
            }
            AppLog.info("Import undone (\(steps.count) records)", category: "import")
        }
        return result
    }

    // MARK: Helpers

    /// The import's routine ticks in line with the routines' steps, written into the context (the import saves once):
    /// first each imported tick of a whole routine with steps ticks the steps it lacks (with the tick's time), then
    /// `RoutineChecklist.repair` over the routines the file changed or ticked – their current night as it is, the
    /// night under a changed routine's old timing, the file's nights where they were ticked step by step. Nothing on
    /// an in-memory store (the demo, the tour). Returns the undo steps.
    private func importRoutineTicks(_ checks: [HabitCheck], routines changed: Set<String>,
                                    timingsBefore: [String: HabitTiming], now: Date) -> [() -> Void] {
        guard isPersistentStore else { return [] }
        let context = self.context
        // Fetched again with the import's own changes, filtered here (not by a predicate).
        let records = importFetchAll(Routine.self).filter { $0.deletedAt == nil }
        let values = records.map(\.value)
        var live = importFetchAll(HabitLog.self).filter { $0.deletedAt == nil }
        var undo: [() -> Void] = []
        var refs = changed
        for check in checks {
            guard RoutineChecklist.routineWithSteps(check.habit, in: values) != nil else { continue }
            refs.insert(check.habit)
            let ticked = Set(live.lazy.filter { $0.wakeDay == check.wakeDay }.map(\.habit))
            let missing = RoutineChecklist.stepsToTick(withRoutineTick: check.habit, ticked: ticked, routines: values)
            for id in missing.sorted() {
                let log = HabitLog(habit: id, wakeDay: check.wakeDay, doneAt: check.doneAt)
                log.modifiedAt = now
                context.insert(log)
                live.append(log)
                undo.append { context.delete(log) }
            }
        }
        let chosen = records.filter { refs.contains($0.ref) }
        guard !chosen.isEmpty else { return undo }
        var fully: Set<RoutineTick> = []
        for record in chosen {
            guard let timing = timingsBefore[record.ref], timing != record.timing else { continue }
            var before = record.value
            before.timing = timing
            let day = RoutineChecklist.currentDay(of: before, at: now, clock: clock)
            fully.insert(RoutineTick(routine: record.ref, wakeDay: day))
        }
        let edited = Dictionary(chosen.map { ($0.ref, $0.modifiedAt) }, uniquingKeysWith: { max($0, $1) })
        let repair = RoutineChecklist.repair(chosen.map(\.value), checks: live.map(\.value),
                                             days: Set(checks.map(\.wakeDay)), at: now, clock: clock,
                                             editedAt: edited, fully: fully)
        guard !repair.isEmpty else { return undo }
        let written = writeRepair(repair, over: live)
        for log in written.inserted {
            undo.append { context.delete(log) }
        }
        for log in written.trashed {
            undo.append {
                log.deletedAt = nil
                log.modifiedAt = Date()
            }
        }
        AppLog.info("Import: routine ticks in line with their steps (\(repair.add.count) added, "
                    + "\(repair.remove.count) removed)", category: "import")
        return undo
    }

    private func importWrite(_ routine: CustomRoutine, to record: Routine, now: Date) {
        record.title = routine.title
        record.symbol = routine.symbol
        record.timing = routine.timing
        record.steps = routine.steps
        record.isActive = routine.isActive
        if record.importKey.isEmpty { record.importKey = routine.ref }
        record.modifiedAt = now
    }

    /// Every record of a type, also those in "Recently Deleted" (an import restores them).
    private func importFetchAll<Model: PersistentModel>(_ type: Model.Type) -> [Model] {
        (try? context.fetch(FetchDescriptor<Model>())) ?? []
    }

    /// Records by a key; when two share it, one that isn't in the trash wins.
    private func importIndex<Model: SoftDeletable, Key: Hashable>(_ records: [Model], by key: (Model) -> Key) -> [Key: Model] {
        var index: [Key: Model] = [:]
        for record in records {
            let value = key(record)
            if let current = index[value], current.deletedAt == nil { continue }
            index[value] = record
        }
        return index
    }
}
