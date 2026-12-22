import Foundation

// One function per row type: read the cells, report what's wrong, overlay the values onto the
// record with the same key. Empty cells keep the record's value.

extension SerenaImportBuilder {
    // MARK: night

    mutating func night(_ row: SerenaCSVRow) {
        let type = SerenaRowType.night
        var wakeDay: String?
        if row.has("wake_day") {
            guard let day = SerenaValue.day(row["wake_day"]) else {
                error(row.number, type, "wake_day „\(row["wake_day"])“ ist kein Datum – schreib JJJJ-MM-TT")
                return
            }
            wakeDay = day
        }
        guard case .success(let inBedValue) = timeCell(row, "in_bed", fallback: "bedtime", type: type),
              case .success(let asleepValue) = timeCell(row, "asleep", type: type),
              case .success(let wokeValue) = timeCell(row, "woke", fallback: "wake", type: type),
              case .success(let outValue) = timeCell(row, "out_of_bed", type: type) else { return }

        if case .moment(let end)? = wokeValue {
            let derived = clock.wakeDay(forNightEndingAt: end)
            let written = row.has("woke") ? row["woke"] : row["wake"]
            if let wakeDay, let derived, derived != wakeDay {
                warn(row.number, type, "woke \(written) beendet die Nacht auf \(derived), nicht auf wake_day \(wakeDay) – \(wakeDay) behalten")
            }
            if wakeDay == nil {
                guard let derived else {
                    error(row.number, type, "woke \(written) liegt zwischen 12:00 und 18:00 – das ist ein Nickerchen, keine Nacht")
                    return
                }
                wakeDay = derived
            }
        }
        guard let wakeDay else {
            error(row.number, type, "wake_day fehlt – das Datum des Morgens, an dem die Nacht endete (JJJJ-MM-TT)")
            return
        }

        var quality: Int?
        var energy: Int?
        for (column, target) in [("quality", 0), ("energy", 1)] where row.has(column) {
            guard let value = SerenaValue.number(row[column]) else {
                error(row.number, type, "\(column) „\(row[column])“ ist keine Zahl – erlaubt sind 1 bis 5")
                return
            }
            // Clamped first: "1e30" is far outside 1–5, not a crash.
            var rating = Int(min(100, max(-100, value)).rounded())
            if !(1...5).contains(rating) {
                let clamped = min(5, max(1, rating))
                warn(row.number, type, "\(column) \(row[column]) liegt außerhalb von 1–5 – auf \(clamped) gesetzt")
                rating = clamped
            }
            if target == 0 { quality = rating } else { energy = rating }
        }
        var awake: Double?
        if row.has("awake_min") {
            guard let value = SerenaValue.number(row["awake_min"]), value >= 0, value < 720 else {
                error(row.number, type, "awake_min „\(row["awake_min"])“ ist keine Minutenzahl (0–720)")
                return
            }
            awake = value
        }

        var night = nights.value(wakeDay) ?? existing.nights.first { $0.wakeDay == wakeDay }
            ?? NightLog(id: SerenaCSV.stableUUID("night|" + wakeDay), wakeDay: wakeDay, origin: .imported)
        night.inBedAt = Self.sameMinute(night.inBedAt, resolve(inBedValue, wakeDay: wakeDay, eveningFrom: 12 * 60))
        night.asleepAt = Self.sameMinute(night.asleepAt, resolve(asleepValue, wakeDay: wakeDay, eveningFrom: 12 * 60))
        night.wokeAt = Self.sameMinute(night.wokeAt, resolve(wokeValue, wakeDay: wakeDay, eveningFrom: DayClock.nightStartHour * 60))
        night.outOfBedAt = Self.sameMinute(night.outOfBedAt, resolve(outValue, wakeDay: wakeDay, eveningFrom: DayClock.nightStartHour * 60))
        if let awake, night.awakeMinutes.map({ abs($0 - awake) >= 0.05 }) ?? true { night.awakeMinutes = awake }
        if let quality { night.quality = quality }
        if let energy { night.energy = energy }
        if row.has("tags") {
            let tags = SerenaValue.list(row["tags"], loose: true).compactMap(NightTag.normalized)
            var seen = Set<String>()
            let unique = tags.filter { seen.insert($0).inserted }
            if Set(unique) != Set(night.tags) { night.tags = unique }
        }
        if row.has("text") { night.note = Self.sameText(night.note, row["text"]) }

        if let problem = Self.timeOrderProblem(night) {
            error(row.number, type, problem)
            return
        }
        guard night.hasContent || night.outOfBedAt != nil || night.awakeMinutes != nil else {
            error(row.number, type, "Die Nacht \(wakeDay) hat weder Zeiten noch Bewertungen, Tags oder Notiz")
            return
        }
        nights.set(wakeDay, night)
    }

    /// Why a night's times can't be right (nil when they can).
    static func timeOrderProblem(_ night: NightLog) -> String? {
        if let inBed = night.inBedAt, let asleep = night.asleepAt, asleep < inBed {
            return "asleep liegt vor in_bed"
        }
        if let start = night.sleepStart, let woke = night.wokeAt {
            if woke <= start { return "woke liegt nicht nach dem Beginn der Nacht" }
            if woke.timeIntervalSince(start) > 20 * 3600 { return "Die Nacht ist länger als 20 Stunden – prüf wake_day und die Zeiten" }
        }
        if let woke = night.wokeAt, let out = night.outOfBedAt, out < woke { return "out_of_bed liegt vor woke" }
        if let start = night.sleepStart, night.wokeAt == nil, let out = night.outOfBedAt, out <= start {
            return "out_of_bed liegt nicht nach dem Beginn der Nacht"
        }
        return nil
    }

    // MARK: routine

    mutating func routine(_ row: SerenaCSVRow) {
        let type = SerenaRowType.routine
        let title = row["title"]
        guard row.has("key") || !title.isEmpty else {
            error(row.number, type, "Eine Routine braucht key oder title")
            return
        }
        let id: UUID
        if row.has("key") {
            id = SerenaCSV.routineID(forKey: row["key"])
        } else if let match = existing.routines.first(where: { $0.title.lowercased() == title.lowercased() }) {
            id = match.id
        } else {
            id = SerenaCSV.stableUUID("routine|" + SerenaCSV.slug(title))
        }
        guard var routine = routines.value(id.uuidString) ?? existing.routines.first(where: { $0.id == id })
            ?? (title.isEmpty ? nil : CustomRoutine(id: id, title: title)) else {
            error(row.number, type, "Die Routine \(row["key"]) ist neu und braucht einen title")
            return
        }
        if !title.isEmpty { routine.title = Self.sameText(routine.title, title) }
        if row.has("symbol") { routine.symbol = row["symbol"] }
        if row.has("timing") {
            if let timing = Self.timing(row["timing"]) {
                routine.timing = timing
            } else {
                warn(row.number, type, "timing „\(row["timing"])“ – erlaubt sind evening oder morning; \(routine.timing.rawValue) behalten")
            }
        }
        if row.has("steps") { routine.steps = SerenaValue.list(row["steps"]) }
        if row.has("active") {
            if let active = SerenaValue.bool(row["active"]) {
                routine.isActive = active
            } else {
                warn(row.number, type, "active „\(row["active"])“ – erlaubt sind yes oder no; \(routine.isActive ? "yes" : "no") behalten")
            }
        }
        if row.has("key") { routineKeys[SerenaCSV.normalizedKey(row["key"])] = id }
        routineKeys[SerenaCSV.normalizedKey(routine.title)] = id
        routines.set(id.uuidString, routine)
    }

    static func timing(_ raw: String) -> HabitTiming? {
        switch SerenaValue.token(raw) {
        case "evening", "night", "before", "abend", "abends", "pm", "bedtime": return .evening
        case "morning", "after", "morgen", "morgens", "am", "wake": return .morning
        default: return nil
        }
    }

    // MARK: habit_check

    mutating func habitCheck(_ row: SerenaCSVRow) {
        let type = SerenaRowType.habitCheck
        guard row.has("habit") else {
            error(row.number, type, "habit fehlt – die ID einer eingebauten Gewohnheit oder der key einer Routine")
            return
        }
        guard let habit = habitID(row["habit"]) else {
            error(row.number, type, "Unbekannte Gewohnheit „\(row["habit"])“ – nimm eine eingebaute ID (\(HabitCatalog.builtIn.map(\.id).joined(separator: ", "))) oder den key einer Routine")
            return
        }
        guard case .success(let timeValue) = timeCell(row, "time", type: type) else { return }
        var wakeDay: String?
        if row.has("wake_day") {
            guard let day = SerenaValue.day(row["wake_day"]) else {
                error(row.number, type, "wake_day „\(row["wake_day"])“ ist kein Datum – schreib JJJJ-MM-TT")
                return
            }
            wakeDay = day
        }
        // As `HabitCatalog.wakeDay` counts a check-off: an evening habit from 12:00 on belongs to the
        // coming night, a morning habit until 18:00 to that morning (a walk at 12:30 is still today's).
        let eveningFrom = habit.timing == .evening ? DayClock.nightEndHour * 60 : DayClock.nightStartHour * 60
        if wakeDay == nil, case .moment(let date)? = timeValue {
            let day = clock.day(date)
            wakeDay = clock.minutesAfterMidnight(date) < eveningFrom ? day : clock.day(day, adding: 1)
        }
        guard let wakeDay else {
            error(row.number, type, "wake_day fehlt – die Nacht, für die die Gewohnheit zählt (JJJJ-MM-TT)")
            return
        }
        let doneAt = resolve(timeValue, wakeDay: wakeDay, eveningFrom: eveningFrom)
        let key = habit.id + "|" + wakeDay
        let fallback = habit.timing == .evening
            ? clock.date(day: wakeDay, minutes: 21 * 60 - 1440)
            : clock.date(day: wakeDay, minutes: 8 * 60)
        guard var check = checks.value(key) ?? existing.habitChecks.first(where: { Self.checkKey($0) == key })
            ?? (doneAt ?? fallback).map({ HabitCheck(id: SerenaCSV.stableUUID("check|" + key), habit: habit.id, wakeDay: wakeDay, doneAt: $0) })
        else { return }
        if let doneAt, let kept = Self.sameMinute(check.doneAt, doneAt) { check.doneAt = kept }
        checks.set(key, check)
    }

    // MARK: setting

    mutating func setting(_ row: SerenaCSVRow) {
        guard row.has("key") else {
            error(row.number, .setting, "key fehlt – z. B. sleep_goal_min oder wake.mon")
            return
        }
        settingEntries.append((row.number, SettingEntry(key: row["key"], value: row["value"])))
    }

    // MARK: note

    mutating func note(_ row: SerenaCSVRow) {
        let type = SerenaRowType.note
        let title = row["title"]
        guard row.has("key") || !title.isEmpty else {
            error(row.number, type, "Eine Notiz braucht einen title")
            return
        }
        let key = row.has("key") ? SerenaCSV.normalizedKey(row["key"]) : SerenaCSV.slug(title)
        let current = notes.value(key) ?? existing.notes.first { SerenaCSV.normalizedKey($0.key) == key }
        if current == nil && (title.isEmpty || !row.has("text")) {
            error(row.number, type, "Die Notiz \(key) ist neu und braucht title und text")
            return
        }
        var note = current ?? CoachNote(key: key, title: title, body: row["text"])
        if !title.isEmpty { note.title = Self.sameText(note.title, title) }
        if row.has("text") { note.body = Self.sameText(note.body, row["text"]) }
        if row.has("category") {
            if let category = CoachNoteCategory.parse(row["category"]) {
                note.category = category
            } else {
                warn(row.number, type, "category „\(row["category"])“ – erlaubt sind "
                    + CoachNoteCategory.allCases.map(\.rawValue).joined(separator: ", ") + "; \(note.category.rawValue) behalten")
            }
        }
        if row.has("wake_day") {
            if let day = SerenaValue.day(row["wake_day"]) {
                note.wakeDay = day
            } else {
                warn(row.number, type, "wake_day „\(row["wake_day"])“ ist kein Datum – weggelassen")
            }
        }
        notes.set(key, note)
    }
}
