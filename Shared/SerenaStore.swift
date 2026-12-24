import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

/// Every change to Serena's own records goes through here (iPhone and watch), so saving, soft delete and
/// the "data changed" signal (analysis, widgets, watch, Thalia) work the same everywhere.
@MainActor
struct SerenaStore {
    let context: ModelContext
    var clock: DayClock = .current

    // MARK: Reading

    /// Nights not in the trash, newest wake day first.
    func nights() -> [Night] {
        let descriptor = FetchDescriptor<Night>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.wakeDay, order: .reverse), SortDescriptor(\.modifiedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The diary as Core values: one night per wake day by the diary rule (`NightFlow.nights`) – a nap is no
    /// night, separate sleeps of one wake day add up, copies of one night merge. Newest wake day first. The
    /// same nights the analysis, the CSV export and Thalia see.
    func logs() -> [NightLog] {
        Array(NightFlow.nights(nights().map(\.log), clock: clock).values).sorted { $0.wakeDay > $1.wakeDay }
    }

    /// The newest record of a wake day as it is stored (one of maybe several: a nap, a second device's copy).
    /// The diary's night of that day: `diaryNight(wakeDay:)`; where an edit goes: `diaryRecord(wakeDay:)`.
    func night(wakeDay: String) -> Night? {
        nights(wakeDay: wakeDay).first
    }

    /// The records of one wake day not in the trash, newest first – fetched by day, so a long synced diary costs
    /// nothing here (the watch asks for this morning's night on every home render).
    func nights(wakeDay: String) -> [Night] {
        let descriptor = FetchDescriptor<Night>(
            predicate: #Predicate { $0.deletedAt == nil && $0.wakeDay == wakeDay },
            sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The diary night of a wake day: all its records by the one rule (`NightFlow.night(of:)`). It carries the
    /// id of the record that holds the night's times. nil when the day has no record.
    func diaryNight(wakeDay: String) -> NightLog? {
        NightFlow.night(of: nights(wakeDay: wakeDay).map(\.log), clock: clock)
    }

    /// The record an edit of that night goes into: the one that holds its times (not a nap or a rating-only
    /// record of the same day), else the newest record of the day. nil when the day has no record.
    func diaryRecord(wakeDay: String) -> Night? {
        let records = nights(wakeDay: wakeDay)
        guard let diary = NightFlow.night(of: records.map(\.log), clock: clock) else { return records.first }
        return records.first { $0.uuid == diary.id } ?? records.first
    }

    func night(id: UUID) -> Night? {
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.uuid == id })
        return try? context.fetch(descriptor).first
    }

    /// The night in progress ("Ins Bett" tapped, not up yet). Fetches only the records without a wake-up (the
    /// only ones `NightFlow.openNight` considers), in the order `nights()` gives them.
    func openNight(now: Date = Date()) -> Night? {
        let descriptor = FetchDescriptor<Night>(
            predicate: #Predicate { $0.deletedAt == nil && $0.wokeAt == nil },
            sortBy: [SortDescriptor(\.wakeDay, order: .reverse), SortDescriptor(\.modifiedAt, order: .reverse)]
        )
        let open = (try? context.fetch(descriptor)) ?? []
        guard let log = NightFlow.openNight(at: now, nights: open.map(\.log)) else { return nil }
        return open.first { $0.uuid == log.id }
    }

    func routines() -> [Routine] {
        let descriptor = FetchDescriptor<Routine>(predicate: #Predicate { $0.deletedAt == nil },
                                                  sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func habitLogs(since day: String? = nil) -> [HabitLog] {
        let descriptor = FetchDescriptor<HabitLog>(predicate: #Predicate { $0.deletedAt == nil },
                                                   sortBy: [SortDescriptor(\.doneAt, order: .reverse)])
        let all = (try? context.fetch(descriptor)) ?? []
        guard let day else { return all }
        return all.filter { $0.wakeDay >= day }
    }

    func programs() -> [Program] {
        let descriptor = FetchDescriptor<Program>(predicate: #Predicate { $0.deletedAt == nil },
                                                  sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func guides() -> [Guide] {
        let descriptor = FetchDescriptor<Guide>(predicate: #Predicate { $0.deletedAt == nil },
                                                sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func coachNotes() -> [CoachNote] {
        let descriptor = FetchDescriptor<CoachNote>(predicate: #Predicate { $0.deletedAt == nil },
                                                    sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    // MARK: The night flow

    /// "Ins Bett" (going to bed): starts tonight's night, or continues the one you just got up from.
    @discardableResult
    func goingToBed(at now: Date = Date()) -> Night {
        let logs = nights().map(\.log)
        let wakeDay: String
        switch NightFlow.bedAction(at: now, nights: logs, clock: clock) {
        case .continueNight(let id):
            if let record = night(id: id), let log = logs.first(where: { $0.id == id }) {
                record.apply(NightFlow.continueNight(log, at: now), now: now)
                save("Back to bed")
                return record
            }
            wakeDay = clock.nightDay(for: now)
        case .start(let day):
            wakeDay = day
        }
        if let existing = night(wakeDay: wakeDay), existing.inBedAt == nil, existing.wokeAt == nil {
            existing.inBedAt = now
            existing.modifiedAt = now
            save("Going to bed")
            return existing
        }
        let record = Night(wakeDay: wakeDay, origin: .tapped)
        record.apply(NightFlow.startNight(at: now, wakeDay: wakeDay), now: now)
        context.insert(record)
        save("Going to bed")
        return record
    }

    /// "Ich bin wach" (I'm up) or the alarm was stopped: ends the open night. Returns nil when no night is open.
    ///
    /// `now` may lie in the past: a watch stop or tap that arrives late (by `transferUserInfo`, or from the stop
    /// intent's inbox). It never ends a piece of the night that started after it – the watch's "Ins Bett" again
    /// at 07:10 may have come in through iCloud before its "Ich bin wach" at 06:50 – and returns nil then: the
    /// later state stays. The save is stamped with the save time, so iCloud keeps the close over the open copy.
    @discardableResult
    func wakeUp(at now: Date = Date(), origin: NightOrigin? = nil) -> Night? {
        guard let record = openNight(now: now) else { return nil }
        let log = record.log
        if let last = log.parts.last, now <= last.start { return nil }
        record.apply(NightFlow.wakeUp(log, at: now, origin: origin, clock: clock), now: max(now, Date()))
        save("Woke up")
        return record
    }

    /// Ends the open record `id` at `time`: a night of the morning's wake day that is still open since before the
    /// wake-up, such as the watch's "Ins Bett" that arrived through iCloud after the alarm was stopped
    /// (`WakeService`, iPhone). Origin `.alarm` after an alarm stop, nil keeps the record's origin (as "Ich bin
    /// wach"). Stamped with the save time, not the wake-up, so iCloud keeps the close over the older open copy.
    /// False when the record is gone, in the trash or has ended already – then nothing is saved.
    @discardableResult
    func closeNight(id: UUID, at time: Date, origin: NightOrigin?) -> Bool {
        guard let record = night(id: id), record.deletedAt == nil, record.wokeAt == nil else { return false }
        record.apply(NightFlow.wakeUp(record.log, at: time, origin: origin, clock: clock), now: Date())
        return save("Night closed at the wake-up")
    }

    /// Undo for a night Serena ended by herself (opened in the morning, `AppModel`): the night's times and origin
    /// go back to `previous`, the record as it was before the close. Rating, energy, tags and note stay as they are
    /// now, so a check-in saved in between isn't lost. Only while the record still ends at `closedAt`: a later edit
    /// or another device's close wins. False when nothing was undone.
    @discardableResult
    func undoWakeUp(_ record: Night, to previous: NightLog, closedAt: Date) -> Bool {
        guard record.deletedAt == nil, record.uuid == previous.id, record.wokeAt == closedAt else { return false }
        let current = record.log
        var reopened = previous
        reopened.quality = current.quality
        reopened.energy = current.energy
        reopened.tags = current.tags
        reopened.note = current.note
        record.apply(reopened, now: Date())
        return save("Wake-up undone")
    }

    /// Undo for "Ins Bett" tapped by mistake.
    func cancelOpenNight(_ record: Night) {
        if record.wokeAt == nil, record.quality == 0, record.tags.isEmpty, record.note.isEmpty, record.parts.isEmpty {
            record.moveToTrash()
        } else {
            record.inBedAt = nil
        }
        record.modifiedAt = Date()
        save("Cancelled night")
    }

    // MARK: Editing
    //
    // Every edit of a night goes into `diaryRecord(wakeDay:)`, so it lands in the record that holds the night's
    // times. Nothing here ever takes a time from Apple Health: those stay on this device (no iCloud, no Thalia).
    // A failed save keeps the change in the context (no rollback: that would drop unrelated pending edits) and
    // returns false; the caller keeps its input and offers to save again, which finds the same record.
    //
    // The sheets show the diary night, merged from every record of the wake day (`NightFlow.night(of:)`: each
    // field from the newest copy that has it). So the rating, energy, tags and note go into the day's other
    // records too (`mirrorCheckIn`): otherwise a cleared note, tag or rating would come back from an older copy.
    // Their times and `modifiedAt` stay.

    /// Saves a night edited as a Core value (the night editor). Writes into the record with the night's id, else
    /// into the day's diary record, else a new one. nil when saving failed.
    ///
    /// The edited night is the whole diary night of the day, so that record then holds it alone: the day's
    /// other records that ended (a copy from another device, a separate earlier sleep) lose their times and keep
    /// their rating, tags and note – otherwise a sleep cut off in the editor would come back as a part of the
    /// night. A nap keeps its times (they never count for the night), a night still open is never touched.
    @discardableResult
    func save(_ log: NightLog, importKey: String? = nil) -> Night? {
        let byID = night(id: log.id).flatMap { $0.deletedAt == nil ? $0 : nil }
        let record = byID ?? diaryRecord(wakeDay: log.wakeDay) ?? insertNight(wakeDay: log.wakeDay, origin: log.origin)
        record.apply(log)
        if let importKey { record.importKey = importKey }
        for other in otherRecords(wakeDay: record.wakeDay, besides: record) where hasEnded(other) && !isNap(other) {
            other.inBedAt = nil
            other.asleepAt = nil
            other.wokeAt = nil
            other.outOfBedAt = nil
            other.awakeMinutes = nil
            other.parts = []
        }
        mirrorCheckIn(from: record, quality: true, energy: true, note: true)
        return save("Saved night \(log.wakeDay)") ? record : nil
    }

    /// The morning check-in: quality, energy, tags and note for a night. nil quality or energy keeps the value,
    /// 0 clears it; the tags replace the night's tags; a nil note keeps it. Creates a record without times only
    /// when the wake day has none. False when saving failed.
    @discardableResult
    func checkIn(wakeDay: String, quality: Int?, energy: Int?, tags: [String], note: String? = nil) -> Bool {
        let record = diaryRecord(wakeDay: wakeDay) ?? insertNight(wakeDay: wakeDay, origin: .manual)
        if let quality { record.quality = max(0, min(5, quality)) }
        if let energy { record.energy = max(0, min(5, energy)) }
        record.tags = tags
        if let note { record.note = note }
        record.modifiedAt = Date()
        mirrorCheckIn(from: record, quality: quality != nil, energy: energy != nil, note: note != nil)
        return save("Check-in \(wakeDay)")
    }

    /// A sleep note ("Schlafnotiz"): the note and the tags of a night, its rating and energy stay as they are.
    /// The tags replace the night's tags; a nil note keeps it. Creates a record without times only when the
    /// wake day has none. False when saving failed.
    func saveNote(wakeDay: String, note: String?, tags: [String]) -> Bool {
        let record = diaryRecord(wakeDay: wakeDay) ?? insertNight(wakeDay: wakeDay, origin: .manual)
        if let note { record.note = note }
        record.tags = tags
        record.modifiedAt = Date()
        mirrorCheckIn(from: record, quality: false, energy: false, note: note != nil)
        return save("Sleep note \(wakeDay)")
    }

    /// Small extras of a night (smart wake, snoring), in the record that holds its times.
    func updateExtras(wakeDay: String, _ change: (inout NightExtras) -> Void) {
        guard let record = diaryRecord(wakeDay: wakeDay) else { return }
        var extras = record.extras
        change(&extras)
        record.extras = extras
        record.modifiedAt = Date()
        save("Night extras \(wakeDay)")
    }

    /// A new record without times for a wake day (inserted, not saved yet).
    private func insertNight(wakeDay: String, origin: NightOrigin) -> Night {
        let created = Night(wakeDay: wakeDay, origin: origin)
        context.insert(created)
        return created
    }

    /// The other records of `record`'s wake day that are not in the trash.
    private func otherRecords(wakeDay: String, besides record: Night) -> [Night] {
        nights().filter { $0.wakeDay == wakeDay && $0 !== record }
    }

    /// Copies the check-in values just written into `record` (always its tags; its rating, energy and note when
    /// they were set) into the day's other records, so the merged diary night shows what was saved – a cleared
    /// note, tag or rating included. Their times and `modifiedAt` stay as they are. Not saved yet.
    private func mirrorCheckIn(from record: Night, quality: Bool, energy: Bool, note: Bool) {
        for other in otherRecords(wakeDay: record.wakeDay, besides: record) {
            if quality { other.quality = record.quality }
            if energy { other.energy = record.energy }
            other.tags = record.tags
            if note { other.note = record.note }
        }
    }

    /// The record's sleep has ended: it has a wake-up, or its last part has an end.
    private func hasEnded(_ record: Night) -> Bool {
        if record.wokeAt != nil { return true }
        guard let last = record.parts.last else { return false }
        return last.end > last.start
    }

    /// A nap: a sleep that ended between 12:00 and 18:00. Its times never count for a night.
    private func isNap(_ record: Night) -> Bool {
        guard let end = record.log.sleepEnd else { return false }
        return clock.wakeDay(forNightEndingAt: end) == nil
    }

    func trash(_ records: [Night]) {
        for record in records { record.moveToTrash() }
        save("Deleted \(records.count) nights")
    }

    func restore(_ records: [Night]) {
        for record in records { record.restoreFromTrash() }
        save("Restored \(records.count) nights")
    }

    // MARK: Habits

    func isDone(habit: String, wakeDay: String) -> Bool {
        habitLogs(since: wakeDay).contains { $0.habit == habit && $0.wakeDay == wakeDay }
    }

    /// Ticks or unticks a habit for a night.
    func toggle(habit: String, wakeDay: String, at now: Date = Date()) {
        let existing = habitLogs(since: wakeDay).filter { $0.habit == habit && $0.wakeDay == wakeDay }
        if existing.isEmpty {
            context.insert(HabitLog(habit: habit, wakeDay: wakeDay, doneAt: now))
        } else {
            for log in existing { log.moveToTrash() }
        }
        save("Habit \(habit) \(wakeDay)")
    }

    @discardableResult
    func addRoutine(title: String, symbol: String = "sparkles", timing: HabitTiming = .evening, steps: [String] = []) -> Routine {
        let routine = Routine(title: title)
        routine.symbol = symbol
        routine.timing = timing
        routine.steps = steps
        routine.sortOrder = ListOrder.after(routines().map(\.sortOrder))
        context.insert(routine)
        save("Added routine")
        return routine
    }

    func touch(_ routine: Routine) {
        routine.modifiedAt = Date()
        save("Edited routine")
    }

    func trash(_ routine: Routine) {
        routine.moveToTrash()
        save("Deleted routine")
    }

    // MARK: Library

    func touch(_ program: Program) {
        program.modifiedAt = Date()
        save("Edited program")
    }

    func touch(_ guide: Guide) {
        guide.modifiedAt = Date()
        save("Edited guide")
    }

    func trash(_ program: Program) {
        program.moveToTrash()
        save("Deleted program")
    }

    func trash(_ guide: Guide) {
        guide.moveToTrash()
        save("Deleted guide")
    }

    // MARK: Housekeeping

    /// Deletes records that have been in the trash longer than the policy allows.
    func purgeExpired(policy: TrashPolicy = TrashPolicy(), now: Date = Date()) {
        var removed = 0
        func purge<T: PersistentModel & SoftDeletable>(_ type: T.Type) {
            let descriptor = FetchDescriptor<T>()
            for record in (try? context.fetch(descriptor)) ?? [] where policy.isExpired(deletedAt: record.deletedAt, now: now) {
                context.delete(record)
                removed += 1
            }
        }
        purge(Night.self)
        purge(Routine.self)
        purge(HabitLog.self)
        purge(Program.self)
        purge(Guide.self)
        purge(CoachNote.self)
        if removed > 0 { save("Purged \(removed) old deleted records") }
    }

    /// Saves and tells the app (analysis, widgets, watch, Thalia) that Serena's data changed. False when saving
    /// failed (logged); the change stays in the context, so saving again can still keep it.
    @discardableResult
    func save(_ what: String) -> Bool {
        do {
            try context.save()
            NotificationCenter.default.post(name: .serenaDataChanged, object: nil)
            return true
        } catch {
            AppLog.error("\(what) not saved: \(error.localizedDescription)", category: "store")
            return false
        }
    }
}
