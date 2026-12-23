import BinisoftKitCore
import Foundation

// The prompts behind "Ask another AI": the person copies one, pastes their notes, an export of
// another sleep app or their goals after it, and brings the CSV answer back to Serena's import
// (preview first). The prompts stay in English (AIs follow them best); only the content language
// changes. Each prompt lists the exact columns per row type, the rules and a short example that the
// tests import, so prompt and importer can't drift apart.

/// The three things Serena asks another AI for.
public enum AIPromptKind: String, CaseIterable, Sendable, Identifiable {
    /// Notes or another app's export → night and habit_check rows.
    case importData = "import_data"
    /// Goals → program, program_day, guide, routine, setting and note rows.
    case buildProgram = "build_program"
    /// A wish → guide rows with markup.
    case writeGuide = "write_guide"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .importData: "Meine Daten importieren"
        case .buildProgram: "Ein Programm erstellen"
        case .writeGuide: "Eine Anleitung schreiben"
        }
    }

    public var subtitle: String {
        switch self {
        case .importData: "Notizen, eine Tabelle oder ein Export aus Sleep Cycle, Pillow, AutoSleep, Bevel und anderen Apps"
        case .buildProgram: "Ein Plan Tag für Tag nach deinen Zielen, mit Anleitungen, Routinen und Zeitplan"
        case .writeGuide: "Eine Abendroutine, ein Body-Scan, eine Atemübung oder eine Einschlafgeschichte für Serenas Stimme"
        }
    }

    public var symbol: String {
        switch self {
        case .importData: "square.and.arrow.down.on.square"
        case .buildProgram: "list.bullet.clipboard"
        case .writeGuide: "text.bubble"
        }
    }

    /// What the person pastes after the prompt.
    public var pasteHint: String {
        switch self {
        case .importData: "Füg nach dem Prompt deine Notizen ein oder häng den Export an."
        case .buildProgram: "Beschreib nach dem Prompt deine Ziele, deine üblichen Zeiten und Arbeits- oder Reisepläne."
        case .writeGuide: "Beschreib nach dem Prompt die Anleitung, die du möchtest – Thema, Länge, Stimme, Hintergrundgeräusch."
        }
    }

    /// The row types an answer to this prompt contains.
    public var rowTypes: [SerenaRowType] {
        switch self {
        case .importData: [.night, .habitCheck]
        case .buildProgram: [.program, .programDay, .guide, .routine, .setting, .note]
        case .writeGuide: [.guide]
        }
    }
}

/// What a prompt may tell the other AI about the person's Serena (all optional).
public struct AIPromptContext: Equatable, Sendable {
    /// "2026-12-22" – for start dates and years missing in an export.
    public var today: String?
    /// The current schedule and goal (so a program starts from the person's real times).
    public var settings: SerenaSettings?
    public var routines: [CustomRoutine]
    /// Keys and titles of programs and guides that already exist (to reuse or avoid).
    public var programs: [(key: String, title: String)]
    public var guides: [(key: String, title: String)]
    /// Language of titles, texts and scripts ("English", "German" …).
    public var language: String

    public init(today: String? = nil, settings: SerenaSettings? = nil, routines: [CustomRoutine] = [],
                programs: [(key: String, title: String)] = [], guides: [(key: String, title: String)] = [],
                language: String = "English") {
        self.today = today
        self.settings = settings
        self.routines = routines
        self.programs = programs
        self.guides = guides
        self.language = language
    }

    /// The context of what the app has.
    public init(records: SerenaRecords, today: String?, language: String = "English") {
        self.init(today: today, settings: records.settings, routines: records.routines,
                  programs: records.programs.map { ($0.key, $0.title) }, guides: records.guides.map { ($0.key, $0.title) },
                  language: language)
    }

    public static func == (lhs: AIPromptContext, rhs: AIPromptContext) -> Bool {
        lhs.today == rhs.today && lhs.settings == rhs.settings && lhs.routines == rhs.routines
            && lhs.programs.map { [$0.key, $0.title] } == rhs.programs.map { [$0.key, $0.title] }
            && lhs.guides.map { [$0.key, $0.title] } == rhs.guides.map { [$0.key, $0.title] }
            && lhs.language == rhs.language
    }
}

public enum AIPrompts {
    /// The prompt for `kind`, ready to copy.
    public static func text(_ kind: AIPromptKind, context: AIPromptContext = AIPromptContext()) -> String {
        switch kind {
        case .importData: importData(context: context)
        case .buildProgram: buildProgram(context: context)
        case .writeGuide: writeGuide(context: context)
        }
    }

    // MARK: 1. Import my data

    /// Built on BinisoftKit's `AIImportPrompt` (the same skeleton as the sibling apps).
    public static func importPrompt(context: AIPromptContext = AIPromptContext()) -> AIImportPrompt {
        let types: [SerenaRowType] = [.night, .habitCheck]
        let columns = SerenaCSV.header(for: types).map { name -> AIImportPrompt.Column in
            if name == "type" { return AIImportPrompt.Column("type", "night or habit_check", required: true) }
            let uses = types.compactMap { type in SerenaCSV.fields(type).first { $0.column == name }.map { (type, $0) } }
            // Every use names its row type; "|" is escaped for the Markdown table.
            let meaning = uses.map { "\($0.0.rawValue): \($0.1.meaning)" }.joined(separator: " – ")
                .replacingOccurrences(of: "|", with: "\\|")
            // "yes" = required for the row type(s) named in the meaning.
            return AIImportPrompt.Column(name, meaning, required: uses.contains { $0.1.required })
        }
        var rules = importRules
        if let today = context.today {
            rules.append("Today is \(today). If the source leaves out the year, use the most recent date that is not in the future.")
        }
        var names: [(String, [String])] = [
            ("Serena tag ids", NightTag.all.map(\.id)),
            ("Built-in habit ids", HabitCatalog.builtIn.map(\.id)),
        ]
        let routines = context.routines.map { "\($0.ref) (\($0.title))" }
        if !routines.isEmpty { names.append(("My routines (habit = the key before the title)", routines)) }
        return AIImportPrompt(
            appName: "Serena",
            task: "Turn my sleep notes, a spreadsheet or the export of another sleep app (Sleep Cycle, Pillow, AutoSleep, Bevel, WHOOP, Oura, Apple Health …) into Serena's sleep diary: one night row per night, and habit_check rows for habits I ticked.",
            columns: columns, rules: rules, existingNames: names, exampleRows: importExampleRows)
    }

    public static func importData(context: AIPromptContext = AIPromptContext()) -> String {
        importPrompt(context: context).text
    }

    static let importRules: [String] = [
        "One night row per night. wake_day is the date of the morning the night ended: a night from Monday to Tuesday has Tuesday's date.",
        "Times as 24-hour HH:MM in the local time they were recorded in. Serena puts in_bed and asleep from 12:00 on onto the evening before wake_day, everything earlier onto wake_day. With full timestamps in the source you may also write ISO 8601 with offset (2026-11-22T06:50:00+01:00).",
        "in_bed = went to bed, lights out or tracking started; asleep = fell asleep; woke = final wake-up; out_of_bed = got up. Leave a column empty when the source doesn't have it – never copy one time into another column.",
        "If the source gives durations instead of times (minutes to fall asleep, time in bed), compute the missing time from the known ones, e.g. asleep = in_bed + minutes to fall asleep. Don't guess times that can't be computed.",
        "awake_min = minutes awake during the night after first falling asleep, not the time it took to fall asleep.",
        "quality 1–5 (5 = very good). Convert other scales: percentages 0–20 → 1, 21–40 → 2, 41–60 → 3, 61–80 → 4, 81–100 → 5; a 1–10 rating → half of it, rounded; moods or emoji → 1 (very bad) to 5 (very good). energy 1–5 only if the source has morning energy, mood or alertness.",
        "tags separated by |: use Serena's tag ids listed below when they fit, otherwise short words from the source (late dinner).",
        "text = the night's note, in my words.",
        "Leave out naps (sleep ending between 12:00 and 18:00) and nights without any time or rating.",
        "habit_check rows only for habits the source records: habit = a built-in habit id or the key of one of my routines (listed below), wake_day = the night it counts for, time = when it was done (HH:MM, optional).",
        "Sleep Cycle (semicolon CSV): Went to bed → in_bed, Woke up → woke, Sleep Quality (%) → quality, Asleep after (seconds) → asleep = in_bed + that, Notes or Sleep Notes → tags or text. Pillow: bedtime → in_bed, wake-up → woke, time to sleep → asleep, mood → quality, notes → text.",
        "AutoSleep: the date of ISO8601 → wake_day, bedtime → asleep, waketime → woke, awake (h:mm:ss) → awake_min, tags → tags, notes → text. WHOOP sleeps.csv: Sleep onset → asleep, Wake onset → woke, Awake duration (min) → awake_min; leave out rows with Nap = true. Oura: bedtime start → in_bed, bedtime end → woke. Bevel, Apple Health or screenshots: use the times and ratings you can read.",
    ]

    static var importExampleRows: [[String]] {
        let header = SerenaCSV.header(for: AIPromptKind.importData.rowTypes)
        return importExample.map { row in header.map { row[$0] ?? "" } }
    }

    static let importExample: [[String: String]] = [
        ["type": "night", "wake_day": "2026-11-21", "in_bed": "23:05", "asleep": "23:20", "woke": "06:40",
         "out_of_bed": "06:55", "awake_min": "15", "quality": "4", "energy": "3", "tags": "alcohol|late dinner",
         "text": "Birthday dinner, slept well anyway"],
        ["type": "night", "wake_day": "2026-11-22", "in_bed": "22:40", "woke": "06:50", "quality": "5", "energy": "4"],
        ["type": "habit_check", "wake_day": "2026-11-22", "habit": "morning_light", "time": "07:30"],
    ]

    // MARK: 2. Build me a program

    public static func buildProgram(context: AIPromptContext = AIPromptContext()) -> String {
        let types = AIPromptKind.buildProgram.rowTypes
        var lines: [String] = []
        lines.append("You are a careful, evidence-based sleep coach. Build a personal sleep program for my app \"Serena\" (a sleep app for iPhone and Apple Watch) from my goals at the end of this message. Serena imports one CSV file and turns it into a program with a daily checklist, audio guides, routines, schedule settings and coach notes.")
        lines.append("")
        lines += outputRules(header: SerenaCSV.header(for: types))
        lines.append("")
        lines.append("## Row types and their columns")
        lines += columnsSection(types)
        lines.append("")
        lines.append("Setting keys (weekday keys name the MORNING of waking up: wake.mon is Monday's wake-up, bedtime.mon the bedtime on Sunday evening before it; instead of a weekday you can write weekdays, weekend or all):")
        lines += settingKeyHelp.map { "- \($0)" }
        lines.append("")
        lines.append("## Sleep-science rules (follow every one)")
        lines += sleepScienceRules.enumerated().map { "\($0.offset + 1). \($0.element)" }
        lines.append("")
        lines.append("## How to build the program")
        lines += programRules(language: context.language).map { "- \($0)" }
        lines.append("")
        lines.append("## Guide scripts (only if you write guide rows)")
        lines += markupHelp.map { "- \($0)" }
        lines.append("")
        lines += existingSection(context, includeSchedule: true)
        lines.append("")
        lines.append("## Example (shortened – a real program has a program_day row for every day)")
        lines.append("```csv")
        lines.append(programExample.trimmingCharacters(in: .newlines))
        lines.append("```")
        lines.append("")
        lines.append("## My goals")
        lines.append("(What I want to change, my usual bed and wake-up times, work or shift pattern, travel dates, what keeps me awake, how many days the program should have:)")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The sleep-science rules every AI-built program has to follow.
    public static let sleepScienceRules: [String] = [
        "Anchor the wake-up time: the same wake-up time every day, weekends at most one hour later. Move the bedtime before you move the wake-up time.",
        "Enough sleep opportunity: adults need 7–9 hours. Never plan less than 7 hours between target bedtime and wake-up, and never prescribe sleep restriction – that belongs to a clinician (CBT-I).",
        "Shift gradually: move bedtime or wake-up by at most 15–30 minutes per day (shift_min, or bedtime/wake on program_day rows) and hold a step for a few days when the total change is large.",
        "Morning light: 10–30 minutes of daylight within the first hour after waking, every day. Dim, warm light in the last 1–2 hours before bed.",
        "Caffeine: the last caffeine at least 8 hours before the target bedtime.",
        "Alcohol: none in the last 3 hours before bed (it breaks up the second half of the night); heavy meals end 2–3 hours before bed.",
        "Wind-down: a calm, repeated routine in the last 30–60 minutes; screens away; tomorrow's to-do list on paper; a guide or slow breathing.",
        "Bed is for sleep: go to bed when sleepy; after about 20 minutes awake, get up, do something calm in dim light, return when sleepy; no clock-watching.",
        "Naps at most 20–30 minutes and before 15:00.",
        "Regular daytime activity helps; hard workouts end at least an hour before bed. Bedroom cool (about 17–19 °C), dark and quiet.",
        "Jet lag and shift work: shift sleep toward the new times before they start where possible; morning light shifts the body clock earlier, evening light later; keep the sleep period dark. After flying east across many time zones, avoid very early morning light for the first days.",
        "No medical claims, no diagnoses, no medication or supplement doses, no promises of cures.",
        "Safety: if my goals mention loud snoring with breathing pauses or gasping, falling asleep while driving or in conversations, insomnia on most nights for three months or longer, restless legs, sleepwalking with injuries, or low mood with thoughts of self-harm, add a note with category health that advises seeing a doctor (these are common and treatable), and keep the program gentle.",
        "Small steps: one or two new things per day; repeat what matters most (the wake-up anchor, morning light, the wind-down) on many days. Every day's text says briefly why the step helps.",
    ]

    static func programRules(language: String) -> [String] {
        [
            "First exactly one program row, then its program_day rows in day order, then any guide, routine, setting and note rows.",
            "key: short, lowercase-with-dashes, unique (e.g. calm-evenings-21). When I ask you to revise a program, keep every key unchanged – Serena then updates it instead of adding a copy.",
            "days: 7 to 28 unless I ask otherwise, and one program_day row for every day from 1 to days.",
            "program_day text: 2–4 friendly sentences, second person, present tense. steps: 2–4 concrete, checkable tasks separated by |, each under 60 characters.",
            "bedtime and wake on a program_day override my schedule while the program runs: wake = this morning's wake-up, bedtime = tonight's. Fill them only on days where a target changes. To move my own times step by step, use shift_min instead (-15, -30, -45 …; negative = earlier).",
            "habit: the built-in habit ids or routine keys to focus on that day, separated by |.",
            "guide: a built-in guide key (listed below) or the key of a guide row in this file. Write new guide rows only when no built-in guide fits.",
            "start_day: only if I give a start date; otherwise leave it empty and I start the program in Serena.",
            "setting rows only for lasting changes (a new wake-up time on all days, the wind-down reminder, smart wake). Leave out settings that stay as they are.",
            "note rows: 3–6 coach notes (title + 2–4 sentences): why the plan works, what to expect in the first days, what to do after a bad night.",
            "Write titles, texts and scripts in \(language): warm, simple and encouraging; no emojis, no markdown inside cells. Keep the header, row types, keys, ids and markup in English exactly as listed.",
        ]
    }

    static let settingKeyHelp: [String] = [
        "sleep_goal_min – sleep goal in minutes (420–540 for adults)",
        "wake.<day>, bedtime.<day> – HH:MM; <day> = mon, tue, wed, thu, fri, sat, sun, weekdays, weekend or all",
        "alarm.<day> – yes/no: the alarm rings that morning",
        "smart_wake – yes/no; smart_window_min – 10–45 minutes before the wake-up time",
        "alarm_devices – watch, phone, watch_with_phone_backup or both",
        "wind_down_reminder – yes/no; wind_down_min – reminder this many minutes before bedtime (30–60)",
        "habits – the built-in habits that are on, ids separated by |",
        "also: snooze_min, backup_delay_min, bedtime_grace_min, smart_min_sleep_min, morning_check_in (yes/no), night_message (yes/no), workdays (mon|tue|…)",
    ]

    /// The example of the program prompt as CSV (the tests import it, so it always matches the importer).
    public static var programExample: String {
        exampleCSV(programExampleRows, types: AIPromptKind.buildProgram.rowTypes)
    }

    static let programExampleRows: [[String: String]] = [
        ["type": "program", "key": "earlier-nights-14", "title": "Earlier nights – 14 days", "category": "sleep",
         "goal": "Fall asleep by 23:00 on workdays without feeling wired", "days": "14", "symbol": "moon.zzz.fill",
         "text": "Two weeks to move your evening earlier in small steps, with light in the morning and a calm last hour."],
        ["type": "program_day", "program": "earlier-nights-14", "day": "1", "title": "Keep your wake-up",
         "steps": "Get up at 06:45 – also on the weekend|Spend 15 minutes outside before 09:00",
         "habit": "consistent_wake|morning_light",
         "text": "Your wake-up time is the anchor. Light in the first hour tells your body clock when the day starts, so you feel sleepy earlier at night."],
        ["type": "program_day", "program": "earlier-nights-14", "day": "2", "title": "Fifteen minutes earlier",
         "shift_min": "-15", "guide": "evening-unwind", "habit": "wind_down|no_late_caffeine",
         "steps": "Last coffee before 14:00|Start the evening guide in bed",
         "text": "Tonight, go to bed 15 minutes earlier than usual. Small steps let your body clock follow without a fight."],
        ["type": "guide", "key": "evening-unwind", "title": "Evening unwind", "kind": "wind_down", "ambience": "rain",
         "duration_min": "3",
         "text": "Let's close the day together. [pause 3s] Settle into a comfortable position, and let the bed hold you. [breathe in 4 out 6 x5] Let your shoulders soften. Let your hands rest. [pause 20s] Whatever is left for tomorrow can wait until tomorrow. [pause 30s] Good night. [fade out 20s]"],
        ["type": "routine", "key": "paper-to-do", "title": "Paper to-do list", "symbol": "list.clipboard",
         "timing": "evening", "steps": "Write tomorrow's three tasks|Put the list by the door", "active": "yes"],
        ["type": "setting", "key": "wake.all", "value": "06:45"],
        ["type": "setting", "key": "wind_down_min", "value": "45"],
        ["type": "note", "key": "why-wake-first", "title": "Why the wake-up comes first", "category": "plan",
         "text": "Your body clock sets its evening sleepiness by when you wake up and see light. Keep the mornings steady and the evenings follow."],
    ]

    // MARK: 3. Write me a guide

    public static func writeGuide(context: AIPromptContext = AIPromptContext()) -> String {
        var lines: [String] = []
        lines.append("You are writing an audio guide for my sleep app \"Serena\". Serena reads the script aloud with a calm text-to-speech voice (ElevenLabs or an Apple voice) over a background sound and follows the markup for pauses, paced breathing and bells. Write the guide I describe at the end of this message.")
        lines.append("")
        lines += outputRules(header: SerenaCSV.header(for: [.guide]))
        lines.append("")
        lines.append("## Columns")
        lines += columnsSection([.guide])
        lines.append("")
        lines.append("## Script markup")
        lines += markupHelp.map { "- \($0)" }
        lines.append("")
        lines.append("## Writing rules")
        lines += guideWritingRules(language: context.language).enumerated().map { "\($0.offset + 1). \($0.element)" }
        lines.append("")
        lines += existingSection(context, includeSchedule: false)
        lines.append("")
        lines.append("## Example")
        lines.append("```csv")
        lines.append(guideExample.trimmingCharacters(in: .newlines))
        lines.append("```")
        lines.append("")
        lines.append("## The guide I want")
        lines.append("(Topic, kind, length in minutes, voice, background sound, anything personal it should include:)")
        return lines.joined(separator: "\n") + "\n"
    }

    static let markupHelp: [String] = [
        "Plain sentences are spoken, at about 130 words per minute: a 10-minute guide has roughly 500–900 words plus its pauses.",
        "[pause 5s], [pause 30s], [pause 1m] – silence. Use pauses generously between ideas, longer towards the end of a sleep guide.",
        "[breathe in 4 hold 7 out 8 x4] – paced breathing: seconds per phase, x4 = four rounds. Phases: in, hold, out, hold (a hold after out makes box breathing: in 4 hold 4 out 4 hold 4 x6). Serena gives the cues and keeps the rhythm, so introduce the pattern in words and don't count it out in the text.",
        "[bell] – a soft bell, e.g. at the start or the end of a practice.",
        "[ambience rain] – switch the background sound: rain, ocean, brown_noise, pink_noise, forest, fire or none.",
        "[fade out] or [fade out 30s] – fade everything out at the end of a sleep guide.",
        "Nothing else goes in square brackets: no stage directions, no emojis, no markdown, no headings.",
    ]

    static func guideWritingRules(language: String) -> [String] {
        [
            "Second person, present tense, short sentences, simple words; warm and calm.",
            "Sleep guides (wind_down, body_scan, sleep_story, nap): slower and quieter towards the end, longer pauses, end with [fade out]; say that it's fine to fall asleep before the end.",
            "Morning guides: brighter and a little faster; end with [bell]. Mention daylight – it sets the body clock for the day.",
            "Breathing: to calm down, breathe out as long as or longer than in; holds at most 7 seconds; 4–8 rounds at a time; tell the listener to go back to normal breathing if they feel light-headed.",
            "Sleep stories: a gentle, uneventful journey full of sensory detail (sounds, warmth, textures) – no conflict, no suspense, no cliffhangers.",
            "No medical claims or promises; nothing that could be unsafe lying in bed or while driving.",
            "duration_min should match the script: about 130 words per minute plus all pauses and breathing.",
            "Write the title and script in \(language). Keep the header, the row type, keys, kind, ambience and markup in English exactly as listed.",
            "One guide per row; for several guides write several rows with different keys. voice: leave empty for my default voice, apple for an Apple voice, or the ElevenLabs voice id I give you.",
        ]
    }

    /// The example of the guide prompt as CSV (the tests import it).
    public static var guideExample: String {
        exampleCSV([[
            "type": "guide", "key": "three-minute-reset", "title": "Three-minute reset", "kind": "breathing",
            "ambience": "ocean", "duration_min": "3",
            "text": "Let's take three quiet minutes for you. [pause 3s] Sit or lie comfortably, and let your eyes close if you like. [pause 5s] We'll breathe in for four and out for six. Serena will guide the rhythm. [breathe in 4 out 6 x8] Let your breath find its own pace again. [pause 15s] Notice your shoulders, your jaw, your hands, and let them soften. [pause 20s] Take this calm with you into the next part of your day. [bell]",
        ]], types: [.guide])
    }

    // MARK: Shared parts

    /// Rows as CSV with the narrow header of `types`.
    static func exampleCSV(_ rows: [[String: String]], types: [SerenaRowType]) -> String {
        let header = SerenaCSV.header(for: types)
        return CSV.write([header] + rows.map { row in header.map { row[$0] ?? "" } })
    }

    static func outputRules(header: [String]) -> [String] {
        [
            "## Output",
            "- Answer with ONE ```csv code block and nothing else – no text before or after it.",
            "- The first line is exactly this header:",
            header.joined(separator: ","),
            "- Comma separated, UTF-8. Every row has a cell for every column; leave cells empty when they don't apply to the row type.",
            "- Put a cell in \"double quotes\" when it contains a comma, a quote or a line break, and write a quote inside it as two quotes (\"\").",
            "- Dates YYYY-MM-DD, times HH:MM (24 h), lists separated by |, switches yes or no, decimals with a dot.",
        ]
    }

    static func columnsSection(_ types: [SerenaRowType]) -> [String] {
        var lines: [String] = []
        for type in types {
            lines.append("### \(type.rawValue)")
            for field in SerenaCSV.fields(type) {
                lines.append("- \(field.column)\(field.required ? " (required)" : ""): \(field.meaning)")
            }
        }
        return lines
    }

    static func existingSection(_ context: AIPromptContext, includeSchedule: Bool) -> [String] {
        var lines = ["## What Serena already has (reuse these keys exactly)"]
        lines.append("- Built-in habits: " + HabitCatalog.builtIn.map { "\($0.id) (\($0.title))" }.joined(separator: ", "))
        lines.append("- Built-in guides: " + BuiltInGuides.all.map { "\($0.key) (\($0.title))" }.joined(separator: ", "))
        if !context.guides.isEmpty {
            lines.append("- My guides: " + context.guides.map { "\($0.key) (\($0.title))" }.joined(separator: ", "))
        }
        if includeSchedule {
            lines.append("- Built-in programs (don't copy their keys): " + BuiltInPrograms.all.map(\.key).joined(separator: ", "))
            if !context.programs.isEmpty {
                lines.append("- My programs: " + context.programs.map { "\($0.key) (\($0.title))" }.joined(separator: ", "))
            }
            if !context.routines.isEmpty {
                lines.append("- My routines (habit keys): " + context.routines.map { "\($0.ref) (\($0.title))" }.joined(separator: ", "))
            }
            if let settings = context.settings {
                // The CSV's own day keys ("mon"), not the German display names: the prompt is English and
                // the AI writes "wake.mon".
                let days = settings.schedule.sorted { $0.weekday < $1.weekday }.map { day in
                    "\(SettingsDays.names[max(0, min(6, day.weekday - 1))]) up \(ClockMinutes.text(day.wake)), bed \(ClockMinutes.text(day.bedtime))\(day.alarmOn ? "" : " (no alarm)")"
                }
                lines.append("- My schedule (weekday = the morning): " + days.joined(separator: "; "))
                let hours = Double(settings.sleepGoalMinutes) / 60
                lines.append("- My sleep goal: \(String(format: hours == hours.rounded() ? "%.0f" : "%.1f", hours)) hours")
            }
        }
        if let today = context.today { lines.append("- Today: \(today)") }
        return lines
    }
}
