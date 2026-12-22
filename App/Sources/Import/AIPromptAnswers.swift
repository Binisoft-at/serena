import Foundation
import SerenaCore

/// Where the person's data for "Import my data" comes from (names the AI recognises).
enum AIPromptSource: String, CaseIterable, Identifiable {
    case notes
    case spreadsheet
    case sleepCycle
    case pillow
    case autoSleep
    case whoop
    case oura
    case appleHealth
    case other

    var id: String { rawValue }

    /// The picker's label.
    var title: String {
        switch self {
        case .notes: "Eigene Notizen"
        case .spreadsheet: "Tabelle"
        case .sleepCycle: "Sleep Cycle"
        case .pillow: "Pillow"
        case .autoSleep: "AutoSleep"
        case .whoop: "WHOOP"
        case .oura: "Oura"
        case .appleHealth: "Apple Health"
        case .other: "Andere Schlaf-App"
        }
    }

    /// The source as the prompt names it.
    var promptName: String {
        switch self {
        case .notes: "my own sleep notes"
        case .spreadsheet: "a spreadsheet I kept"
        case .sleepCycle: "a Sleep Cycle export"
        case .pillow: "a Pillow export"
        case .autoSleep: "an AutoSleep export"
        case .whoop: "a WHOOP export (sleeps.csv)"
        case .oura: "an Oura export"
        case .appleHealth: "Apple Health data or screenshots"
        case .other: "the export of another sleep app"
        }
    }
}

/// The language the AI writes titles, texts and scripts in (`AIPromptContext.language`).
enum AIPromptLanguage: String, CaseIterable, Identifiable {
    case german
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .german: "Deutsch"
        case .english: "Englisch"
        }
    }

    /// As the prompt names it.
    var promptName: String {
        switch self {
        case .german: "German"
        case .english: "English"
        }
    }
}

/// What the person adds to one of SerenaCore's prompts: goals, wishes and notes. Each prompt ends where
/// it asks for them ("Here is my data:", "## My goals", "## The guide I want"), so they are appended
/// there. The added lines are English like the prompt itself (AIs follow one language best); the
/// person's own words stay as typed.
struct AIPromptAnswers: Equatable {
    // Import my data
    var source: AIPromptSource = .notes
    var dataNotes = ""

    // Build me a program
    var goals = ""
    var programDays = 14
    var setsStart = false
    var startDate = Date()
    var setsBedtime = false
    var bedtime = Date()
    var setsWake = false
    var wake = Date()
    var obstacles = ""
    var lifestyle = ""

    // Write me a guide
    var guideTopic = ""
    var guideKind: GuideKind = .windDown
    var guideMinutes = 10
    var ambience: GuideAmbience = .rain
    var appleVoice = false
    var guidePersonal = ""

    var language: AIPromptLanguage = .german

    /// The lines that follow the prompt for `kind`.
    func appendix(for kind: AIPromptKind, clock: DayClock) -> String {
        var lines: [String] = []
        func add(_ label: String, _ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { lines.append("\(label): \(trimmed)") }
        }
        switch kind {
        case .importData:
            lines.append("Source: \(source.promptName)")
            let notes = dataNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !notes.isEmpty {
                lines.append("")
                lines.append(notes)
            }
        case .buildProgram:
            add("Goals", goals)
            lines.append("Program length: \(programDays) days")
            lines.append(setsStart ? "Start: \(clock.day(startDate))" : "Start: leave start_day empty, I start the program in Serena")
            if setsBedtime { lines.append("Target bedtime: \(SerenaFormat.clock(bedtime, clock: clock))") }
            if setsWake { lines.append("Target wake-up: \(SerenaFormat.clock(wake, clock: clock))") }
            add("What keeps me awake", obstacles)
            add("Work, shifts or travel", lifestyle)
        case .writeGuide:
            add("Topic", guideTopic)
            lines.append("Kind: \(guideKind.rawValue)")
            lines.append("Length: about \(guideMinutes) minutes")
            lines.append("Background sound: \(ambience.rawValue)")
            lines.append(appleVoice ? "Voice: apple" : "Voice: leave empty (my default voice)")
            add("Personal touches", guidePersonal)
        }
        return lines.joined(separator: "\n")
    }

    /// Core's prompt with the context, followed by the answers.
    func prompt(for kind: AIPromptKind, context: AIPromptContext, clock: DayClock) -> String {
        var context = context
        context.language = language.promptName
        let base = AIPrompts.text(kind, context: context)
        let extra = appendix(for: kind, clock: clock)
        guard !extra.isEmpty else { return base }
        return base + extra + "\n"
    }
}
