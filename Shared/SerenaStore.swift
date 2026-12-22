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

    /// The diary as Core values, copies of one night merged.
    func logs() -> [NightLog] {
        Array(NightFlow.byWakeDay(nights().map(\.log)).values).sorted { $0.wakeDay > $1.wakeDay }
    }

    func night(wakeDay: String) -> Night? {
        nights().first { $0.wakeDay == wakeDay }
    }

    func night(id: UUID) -> Night? {
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.uuid == id })
        return try? context.fetch(descriptor).first
    }

    /// The night in progress ("Ins Bett" tapped, not up yet).
    func openNight(now: Date = Date()) -> Night? {
        guard let log = NightFlow.openNight(at: now, nights: nights().map(\.log)) else { return nil }
        return night(id: log.id)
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
    @discardableResult
    func wakeUp(at now: Date = Date(), origin: NightOrigin? = nil) -> Night? {
        guard let record = openNight(now: now) else { return nil }
        record.apply(NightFlow.wakeUp(record.log, at: now, origin: origin, clock: clock), now: now)
        save("Woke up")
        return record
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

    /// Saves a night edited as a Core value (check-in, editor, import). Creates the record if needed.
    @discardableResult
    func save(_ log: NightLog, importKey: String? = nil) -> Night {
        let record = night(id: log.id) ?? night(wakeDay: log.wakeDay) ?? {
            let created = Night(wakeDay: log.wakeDay, origin: log.origin)
            context.insert(created)
            return created
        }()
        record.apply(log)
        if let importKey { record.importKey = importKey }
        save("Saved night \(log.wakeDay)")
        return record
    }

    /// The morning check-in: quality, energy, tags and note for a night.
    func checkIn(wakeDay: String, quality: Int?, energy: Int?, tags: [String], note: String? = nil) {
        let record = night(wakeDay: wakeDay) ?? {
            let created = Night(wakeDay: wakeDay, origin: .manual)
            context.insert(created)
            return created
        }()
        if let quality { record.quality = max(0, min(5, quality)) }
        if let energy { record.energy = max(0, min(5, energy)) }
        record.tags = tags
        if let note { record.note = note }
        record.modifiedAt = Date()
        save("Check-in \(wakeDay)")
    }

    func updateExtras(wakeDay: String, _ change: (inout NightExtras) -> Void) {
        guard let record = night(wakeDay: wakeDay) else { return }
        var extras = record.extras
        change(&extras)
        record.extras = extras
        record.modifiedAt = Date()
        save("Night extras \(wakeDay)")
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

    /// Saves and tells the app (analysis, widgets, watch, Thalia) that Serena's data changed.
    func save(_ what: String) {
        do {
            try context.save()
            NotificationCenter.default.post(name: .serenaDataChanged, object: nil)
        } catch {
            AppLog.error("\(what) not saved: \(error.localizedDescription)", category: "store")
        }
    }
}
