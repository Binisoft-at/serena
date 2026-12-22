import Foundation

// program, program_day and guide rows.

extension SerenaImportBuilder {
    // MARK: program

    mutating func program(_ row: SerenaCSVRow) {
        let type = SerenaRowType.program
        let title = row["title"]
        guard row.has("key") || !title.isEmpty else {
            error(row.number, type, "a program needs a key")
            return
        }
        let key: String
        if row.has("key") {
            key = SerenaCSV.normalizedKey(row["key"])
        } else {
            key = SerenaCSV.slug(title)
            warn(row.number, type, "no key – using \"\(key)\" (program_day rows must use it)")
        }
        var program = programs.value(key) ?? existing.programs.first { SerenaCSV.normalizedKey($0.key) == key }
            ?? SleepProgram(key: key, title: title.isEmpty ? key : title, category: .custom)
        if !title.isEmpty { program.title = Self.sameText(program.title, title) }
        if row.has("text") { program.summary = Self.sameText(program.summary, row["text"]) }
        if row.has("goal") { program.goal = Self.sameText(program.goal, row["goal"]) }
        if row.has("symbol") { program.symbol = row["symbol"] }
        if row.has("category") {
            if let category = ProgramCategory.parse(row["category"]) {
                program.category = category
            } else {
                warn(row.number, type, "category \"\(row["category"])\" – use "
                    + ProgramCategory.allCases.map(\.rawValue).joined(separator: ", ") + "; kept \(program.category.rawValue)")
            }
        }
        if row.has("days") {
            if let days = SerenaValue.int(row["days"]), (1...365).contains(days) {
                program.length = days
                explicitLength.insert(key)
            } else {
                warn(row.number, type, "days \"\(row["days"])\" is not a number of days (1–365) – ignored")
            }
        }
        if row.has("start_day") {
            if let day = SerenaValue.day(row["start_day"]) {
                program.startDay = day
            } else {
                warn(row.number, type, "start_day \"\(row["start_day"])\" is not a date – left as it was")
            }
        }
        programs.set(key, program)
    }

    // MARK: program_day

    mutating func programDay(_ row: SerenaCSVRow) {
        let type = SerenaRowType.programDay
        let rawKey = row.has("program") ? row["program"] : row["key"]
        guard !rawKey.isEmpty else {
            error(row.number, type, "program is missing – the key of the program this day belongs to")
            return
        }
        guard let number = SerenaValue.int(row["day"]), (1...365).contains(number) else {
            error(row.number, type, row.has("day") ? "day \"\(row["day"])\" is not a day number (1–365)" : "day is missing (1 = the start day)")
            return
        }
        let key = SerenaCSV.normalizedKey(rawKey)
        var program: SleepProgram
        if let current = programs.value(key) ?? existing.programs.first(where: { SerenaCSV.normalizedKey($0.key) == key }) {
            program = current
        } else {
            warn(row.number, type, "no program row for \"\(key)\" – created it with the key as its title")
            program = SleepProgram(key: key, title: key, category: .custom)
        }
        var day = program.programDay(number) ?? ProgramDay(day: number)
        if row.has("title") { day.title = Self.sameText(day.title, row["title"]) }
        if row.has("text") { day.instructions = Self.sameText(day.instructions, row["text"]) }
        if row.has("steps") { day.tasks = SerenaValue.list(row["steps"]) }
        for column in ["bedtime", "wake"] where row.has(column) {
            guard let minutes = SerenaValue.clock(row[column]) else {
                warn(row.number, type, "\(column) \"\(row[column])\" is not a time (HH:MM) – ignored")
                continue
            }
            if column == "bedtime" { day.bedtime = minutes } else { day.wake = minutes }
        }
        if row.has("shift_min") {
            if let shift = SerenaValue.int(row["shift_min"]), (-240...240).contains(shift) {
                day.shiftMinutes = shift
            } else {
                warn(row.number, type, "shift_min \"\(row["shift_min"])\" must be minutes between -240 and 240 – ignored")
            }
        }
        if let shift = day.shiftMinutes, abs(shift) > 0, day.bedtime == nil, day.wake == nil {
            let previous = program.programDay(number - 1)?.shiftMinutes ?? 0
            if abs(shift - previous) > 60 {
                warn(row.number, type, "shift_min moves \(abs(shift - previous)) minutes in one day – the body clock follows about 30–60 minutes a day")
            }
        }
        if row.has("guide") {
            let guide = SerenaCSV.normalizedKey(row["guide"])
            // A reference that only differs in spelling ("Calm Night" = "calm-night") stays as it is.
            if day.guide.map(SerenaCSV.normalizedKey) != guide { day.guide = guide }
            guideReferences.append((row.number, guide))
        }
        if row.has("habit") {
            var habits: [String] = []
            for raw in SerenaValue.list(row["habit"], loose: true) {
                if let habit = habitID(raw) {
                    if !habits.contains(habit.id) { habits.append(habit.id) }
                } else {
                    warn(row.number, type, "unknown habit \"\(raw)\" – left out")
                }
            }
            day.habits = habits
        }
        dayRows[key + "|" + String(number)] = row.number
        program.days.removeAll { $0.day == number }
        program.days.append(day)
        program.days.sort { $0.day < $1.day }
        if number > program.length {
            if explicitLength.contains(key) {
                warn(row.number, type, "day \(number) is after the program's \(program.length) days – the program now has \(number) days")
            }
            program.length = number
        }
        programs.set(key, program)
    }

    /// A program the file created from program_day rows only gets the length of its last day; fixed
    /// targets that leave less than 7 hours in bed are pointed out.
    mutating func finishPrograms() {
        for key in programs.keys {
            guard var program = programs.value(key) else { continue }
            let last = program.days.last?.day ?? 1
            if program.length < last { program.length = last }
            programs.set(key, program)
            checkSleepOpportunity(program, key: key)
        }
    }

    /// Adults need 7–9 hours of sleep, so a program never plans less than 7 hours from one day's
    /// bedtime to the next day's wake-up (sleep restriction belongs to a clinician, CBT-I).
    mutating func checkSleepOpportunity(_ program: SleepProgram, key: String) {
        for evening in program.days {
            guard let bedtime = evening.bedtime, let morning = program.programDay(evening.day + 1),
                  let wake = morning.wake else { continue }
            guard let row = dayRows[key + "|" + String(evening.day)] ?? dayRows[key + "|" + String(morning.day)] else { continue }
            // As NightPlan reads a bedtime: from 12:00 on it is the evening before the wake-up.
            let minutes = wake - (bedtime >= 12 * 60 ? bedtime - 1440 : bedtime)
            let times = "day \(evening.day)'s bedtime \(ClockMinutes.text(bedtime)) and day \(morning.day)'s wake-up \(ClockMinutes.text(wake))"
            if minutes <= 0 {
                warn(row, .programDay, times + " don't leave any time in bed")
            } else if minutes < 7 * 60 {
                warn(row, .programDay, times + " leave \(minutes / 60) h \(String(format: "%02d", minutes % 60)) min in bed – plan at least 7 hours")
            }
        }
    }

    // MARK: guide

    mutating func guide(_ row: SerenaCSVRow) {
        let type = SerenaRowType.guide
        let title = row["title"]
        guard row.has("key") || !title.isEmpty else {
            error(row.number, type, "a guide needs a key")
            return
        }
        let key: String
        if row.has("key") {
            key = SerenaCSV.normalizedKey(row["key"])
        } else {
            key = SerenaCSV.slug(title)
            warn(row.number, type, "no key – using \"\(key)\"")
        }
        let current = guides.value(key) ?? existing.guides.first { SerenaCSV.normalizedKey($0.key) == key }
        if current == nil && (title.isEmpty || !row.has("text")) {
            error(row.number, type, "guide \(key) is new and needs a title and a script (text)")
            return
        }
        var guide = current ?? SleepGuide(key: key, title: title, script: row["text"])
        if !title.isEmpty { guide.title = Self.sameText(guide.title, title) }
        if row.has("text") { guide.script = Self.sameText(guide.script, row["text"]) }
        if row.has("kind") {
            if let kind = GuideKind.parse(row["kind"]) {
                guide.kind = kind
            } else {
                warn(row.number, type, "kind \"\(row["kind"])\" – use "
                    + GuideKind.allCases.map(\.rawValue).joined(separator: ", ") + "; kept \(guide.kind.rawValue)")
            }
        }
        if row.has("voice") { guide.voice = row["voice"] }
        if row.has("ambience") {
            if let ambience = GuideAmbience.parse(row["ambience"]) {
                guide.ambience = ambience
            } else {
                warn(row.number, type, "ambience \"\(row["ambience"])\" – use "
                    + GuideAmbience.allCases.map(\.rawValue).joined(separator: ", ") + "; kept \(guide.ambience.rawValue)")
            }
        }
        if row.has("duration_min") {
            if let minutes = SerenaValue.int(row["duration_min"]), (1...180).contains(minutes) {
                guide.durationMinutes = minutes
            } else {
                warn(row.number, type, "duration_min \"\(row["duration_min"])\" is not 1–180 minutes – ignored")
            }
        }
        let timeline = guide.timeline()
        for warning in timeline.warnings { warn(row.number, type, warning) }
        if timeline.chunks.isEmpty {
            warn(row.number, type, "the script has nothing to speak")
        }
        if let target = guide.durationMinutes, timeline.duration > 0 {
            let estimate = timeline.duration / 60
            if abs(estimate - Double(target)) > max(2, Double(target) * 0.3) {
                warn(row.number, type, "the script runs about \(timeline.minutes) min, duration_min says \(target) – add pauses or text, or change duration_min")
            }
        }
        guides.set(key, guide)
    }

    /// Guides a program day points to must exist in the file, in the app or among the built-in ones.
    mutating func checkGuideReferences() {
        let known = Set((guides.keys + existing.guides.map(\.key) + BuiltInGuides.all.map(\.key)).map(SerenaCSV.normalizedKey))
        for reference in guideReferences where !known.contains(reference.key) {
            warn(reference.row, .programDay, "guide \"\(reference.key)\" is not in this file or in Serena")
        }
    }
}
