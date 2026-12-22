import BinisoftKitCore
import Foundation
import Testing
@testable import SerenaCore

// Guides, programs and the AI prompts (the CSV import itself is in ImportTests.swift).

@Suite("Guides: markup, timing and chunks")
struct ImportGuideScriptTests {
    @Test func markupBecomesTimedSteps() throws {
        let script = "Settle in and close your eyes. [pause 5s] [pause 1m] [breathe in 4 hold 7 out 8 x4] [bell] [ambience ocean] Rest now. [fade out]"
        let timeline = GuideScript.timeline(script, wordsPerMinute: 120, ambience: .rain)
        #expect(timeline.warnings.isEmpty)
        #expect(timeline.startAmbience == .rain)
        #expect(timeline.steps.count == 18)
        #expect(abs(timeline.duration - 169) < 0.001)
        #expect(timeline.minutes == 3)
        let pause = timeline.steps[1]
        #expect(pause.action == .pause)
        #expect(abs(pause.start - 3) < 0.001)
        #expect(abs(pause.duration - 65) < 0.001)
        let firstBreath = timeline.steps[2]
        #expect(firstBreath.action == .breathe(.inhale, cycle: 1, cycles: 4))
        #expect(abs(firstBreath.start - 68) < 0.001)
        #expect(timeline.steps[3].action == .breathe(.holdIn, cycle: 1, cycles: 4))
        #expect(abs(timeline.steps[3].duration - 7) < 0.001)
        #expect(timeline.steps[13].action == .breathe(.exhale, cycle: 4, cycles: 4))
        #expect(timeline.steps[14].action == .bell)
        #expect(timeline.steps[15].action == .ambience(.ocean))
        #expect(timeline.steps.last?.action == .fadeOut)
        #expect(abs((timeline.steps.last?.duration ?? 0) - GuideScript.fadeOutSeconds) < 0.001)
        let playing = try #require(timeline.step(at: 70))
        #expect(playing.action == .breathe(.inhale, cycle: 1, cycles: 4))
        #expect(timeline.chunks.map(\.text) == ["Settle in and close your eyes.", "Rest now."])
        #expect(timeline.wordCount == 8)
        #expect(GuideScript.plainText(script) == "Settle in and close your eyes. Rest now.")
    }

    @Test func pauseAndBreathingForms() throws {
        #expect(GuideScript.seconds("1m30s") == 90)
        #expect(GuideScript.seconds("1:30") == 90)
        #expect(GuideScript.seconds("90") == 90)
        #expect(GuideScript.seconds("1.5 min") == 90)
        #expect(GuideScript.seconds("2,5s") == 2.5)
        #expect(GuideScript.seconds("soon") == nil)
        let forTime = try #require(GuideScript.breathPattern("in 4 out 6 for 2m"))
        #expect(forTime.cycles == 12)
        #expect(abs(forTime.breathsPerMinute - 6) < 0.001)
        let box = try #require(GuideScript.breathPattern("breathe in 4 hold 4 out 4 hold 4 x6"))
        #expect(box == BreathPattern(inhale: 4, holdIn: 4, exhale: 4, holdOut: 4, cycles: 6))
        #expect(box.phases.map(\.phase) == [.inhale, .holdIn, .exhale, .holdOut])
        #expect(GuideScript.breathPattern("in 4 hold 7 out 8 4 times")?.cycles == 4)
        #expect(GuideScript.breathPattern("slowly please") == nil)
        let odd = GuideScript.timeline("[pause] Hello [laugh] there. [ambience jungle]")
        #expect(odd.warnings == ["Unbekannte Markierung [laugh] – weggelassen", "Unbekannte Markierung [ambience jungle] – weggelassen"])
        #expect(odd.steps.first?.action == .pause)
        #expect(abs((odd.steps.first?.duration ?? 0) - GuideScript.defaultPauseSeconds) < 0.001)
        let long = GuideScript.timeline("[pause 20m]")
        #expect(abs(long.duration - GuideScript.maxPauseSeconds) < 0.001)
        #expect(long.warnings.count == 1)
    }

    @Test func longSpeechSplitsAtSentenceEnds() {
        let sentence = "This is a calm sentence about the quiet evening light. "
        let text = String(repeating: sentence, count: 120)
        let chunks = GuideScript.chunks(text)
        #expect(chunks.count == 3)
        #expect(chunks.allSatisfy { $0.count <= GuideScript.maxChunkCharacters && $0.hasSuffix("light.") })
        #expect(chunks.joined(separator: " ") == GuideScript.collapse(text))
        let timeline = GuideScript.timeline(text)
        #expect(timeline.chunks.map(\.index) == [0, 1, 2])
        // A run-on text without sentence ends still splits, at commas and between words.
        let runOn = String(repeating: "and then the waves, ", count: 200)
        let pieces = GuideScript.chunks(runOn)
        #expect(pieces.count == 2)
        #expect(pieces.allSatisfy { $0.count <= GuideScript.maxChunkCharacters })
        #expect(pieces[0].hasSuffix(","))
        #expect(pieces.joined(separator: " ") == GuideScript.collapse(runOn))
    }

    @Test func chunkHashesAreStable() {
        let chunk = GuideSpeechChunk(index: 0, text: "Rest now.")
        #expect(chunk.hash == "96e917fde6f93b6b")
        #expect(chunk.hash == ExchangeHash.hex("Rest now."))
        #expect(GuideScript.timeline("  Rest\n   now.  ").chunks.first?.hash == chunk.hash)
        #expect(chunk.cacheKey(voice: "apple") == "47e12cdca0b5b6b4")
        #expect(chunk.cacheKey(voice: "apple") != chunk.cacheKey(voice: "voice-a"))
        #expect(chunk.cacheKey(voice: "voice-a", model: "m1") != chunk.cacheKey(voice: "voice-a", model: "m2"))
        #expect(chunk.audioFileName(voice: "apple") == "47e12cdca0b5b6b4.mp3")
        // Editing one part changes only that part's hash: the other audio file is reused.
        let before = GuideScript.timeline("Breathe with me. [pause 2s] Let go of the day.").chunks
        let after = GuideScript.timeline("Breathe with me. [pause 2s] Let go of today.").chunks
        #expect(before[0].hash == after[0].hash)
        #expect(before[1].hash != after[1].hash)
    }

    @Test func builtInGuidesParseCleanly() throws {
        #expect(Set(BuiltInGuides.all.map(\.key)).count == 4)
        for guide in BuiltInGuides.all {
            let timeline = guide.timeline()
            #expect(timeline.warnings.isEmpty, "\(guide.key): \(timeline.warnings)")
            #expect(abs(timeline.minutes - (guide.durationMinutes ?? 0)) <= 1, "\(guide.key): \(timeline.minutes) min")
            #expect(timeline.chunks.allSatisfy { $0.characters <= GuideScript.maxChunkCharacters })
            let last = try #require(timeline.steps.last)
            #expect(last.action == .fadeOut || last.action == .bell, "\(guide.key)")
        }
        let breathing = try #require(BuiltInGuides.guide(BuiltInGuides.breathing478Key))
        let breaths = breathing.timeline().steps.filter {
            if case .breathe = $0.action { return true }
            return false
        }
        #expect(breaths.count == 24)
    }

    @Test func voiceChoice() {
        var guide = SleepGuide(key: "g", title: "G", voice: "Apple", script: "Hello.")
        #expect(guide.usesAppleVoice)
        #expect(guide.elevenLabsVoiceID == nil)
        guide.voice = "  voice123 "
        #expect(guide.elevenLabsVoiceID == "voice123")
        guide.voice = ""
        #expect(guide.elevenLabsVoiceID == nil)
        #expect(!guide.usesAppleVoice)
    }

    @Test func guidesDecodeLeniently() throws {
        let data = Data(#"{"key":"x","title":"X","kind":"Body Scan","ambience":"waves","script":"Hi."}"#.utf8)
        let guide = try JSONDecoder().decode(SleepGuide.self, from: data)
        #expect(guide.kind == .bodyScan)
        #expect(guide.ambience == .ocean)
        #expect(guide.voice == "")
        #expect(guide.durationMinutes == nil)
    }
}

@Suite("Programs: days, tasks and the plan")
struct ImportProgramTests {
    let kit = ImportTestKit()

    func sample() throws -> (program: SleepProgram, settings: SerenaSettings) {
        let plan = kit.importing(try kit.sampleCSV())
        return (try #require(plan.records.programs.first), plan.settings)
    }

    @Test func dayNumbersAndStatus() throws {
        let program = try sample().program
        #expect(program.startDay == "2026-11-23")
        #expect(program.length == 7)
        #expect(program.dayNumber(on: "2026-11-23", clock: kit.clock) == 1)
        #expect(program.dayNumber(on: "2026-11-29", clock: kit.clock) == 7)
        #expect(program.dayNumber(on: "2026-11-30", clock: kit.clock) == nil)
        #expect(program.dayNumber(on: "2026-11-22", clock: kit.clock) == nil)
        #expect(program.status(on: "2026-11-21", clock: kit.clock) == .upcoming(inDays: 2))
        #expect(program.status(on: "2026-11-25", clock: kit.clock) == .running(day: 3))
        #expect(program.status(on: "2026-12-01", clock: kit.clock) == .finished)
        #expect(BuiltInPrograms.resetRhythm.status(on: "2026-11-25", clock: kit.clock) == .notStarted)
        #expect(program.endDay(clock: kit.clock) == "2026-11-29")
        #expect(abs(program.dayProgress(on: "2026-11-25", clock: kit.clock) - 3.0 / 7.0) < 0.0001)
    }

    @Test func tasksHaveStableIDsAndProgress() throws {
        let program = try sample().program
        #expect(program.tasks(day: 2).map(\.id) == ["steady-mornings-7-d2-t1", "steady-mornings-7-d2-t2"])
        #expect(program.tasks(day: 2).first?.title == "Outside for 15 minutes before 09:00")
        #expect(program.todayTasks(on: "2026-11-24", clock: kit.clock) == program.tasks(day: 2))
        #expect(program.todayTasks(on: "2026-12-05", clock: kit.clock).isEmpty)
        #expect(program.allTasks.count == 6)
        let done: Set<String> = ["steady-mornings-7-d1-t1", "steady-mornings-7-d1-t2", "steady-mornings-7-d2-t1"]
        #expect(abs(program.progress(completed: done) - 0.5) < 0.0001)
        #expect(program.progressPercent(completed: done) == 50)
        #expect(program.isDayComplete(1, completed: done))
        #expect(!program.isDayComplete(2, completed: done))
        #expect(program.isDayComplete(4, completed: done))
        #expect(program.progressPercent(completed: []) == 0)
    }

    @Test func programTargetsOverrideTheSchedule() throws {
        let (program, settings) = try sample()
        // Day 2 sets this morning's wake-up (06:30); the evening before is day 1, which keeps the schedule.
        let tuesday = program.plan(wakeDay: "2026-11-24", settings: settings, clock: kit.clock)
        #expect(tuesday.wake == 6 * 60 + 30)
        #expect(tuesday.bedtime == 22 * 60 + 45)
        // Day 3 moves this morning 15 minutes earlier; last night's bedtime came from day 2 (22:30).
        let wednesday = program.plan(wakeDay: "2026-11-25", settings: settings, clock: kit.clock)
        #expect(wednesday.wake == 6 * 60 + 30)
        #expect(wednesday.bedtime == 22 * 60 + 30)
        // Day 4 has no content; the bedtime before it is day 3's shift.
        let thursday = program.plan(wakeDay: "2026-11-26", settings: settings, clock: kit.clock)
        #expect(thursday.wake == 6 * 60 + 45)
        #expect(thursday.bedtime == 22 * 60 + 30)
        #expect(thursday.alarmOn)
        // A one-off change in Settings still wins.
        var changed = settings
        changed.overrides = [AlarmOverride(wakeDay: "2026-11-24", wake: 5 * 60 + 50)]
        #expect(program.plan(wakeDay: "2026-11-24", settings: changed, clock: kit.clock).wake == 5 * 60 + 50)
        // The effective plan uses the running program and ignores programs that haven't started.
        let programs = [BuiltInPrograms.windDownBetter, program]
        #expect(SleepProgram.effectivePlan(wakeDay: "2026-11-24", settings: settings, programs: programs, clock: kit.clock) == tuesday)
        #expect(SleepProgram.effectivePlan(wakeDay: "2026-12-10", settings: settings, programs: programs, clock: kit.clock)
            == settings.plan(wakeDay: "2026-12-10", clock: kit.clock))
        #expect(SleepProgram.active(programs, wakeDay: "2026-11-30", clock: kit.clock)?.key == program.key)
        #expect(SleepProgram.active(programs, wakeDay: "2026-12-01", clock: kit.clock) == nil)
    }

    @Test func jetLagShiftsStepByStep() {
        let program = BuiltInPrograms.jetLagEast.started(on: "2026-11-23")
        let settings = SerenaSettings()
        func plan(_ day: String) -> (Int, Int) {
            let p = program.plan(wakeDay: day, settings: settings, clock: kit.clock)
            return (p.wake, p.bedtime)
        }
        #expect(plan("2026-11-23") == (6 * 60 + 15, 22 * 60 + 30))
        #expect(plan("2026-11-24") == (5 * 60 + 45, 22 * 60))
        #expect(plan("2026-11-25") == (5 * 60 + 15, 21 * 60 + 30))
        #expect(plan("2026-11-26") == (6 * 60 + 45, 21 * 60))
        #expect(plan("2026-11-27") == (6 * 60 + 45, 22 * 60 + 30))
    }

    @Test func builtInProgramsAreConsistent() {
        let guides = Set(BuiltInGuides.all.map(\.key))
        let habits = Set(HabitCatalog.builtIn.map(\.id))
        #expect(Set(BuiltInPrograms.all.map(\.key)).count == 3)
        for program in BuiltInPrograms.all {
            #expect(program.days.map(\.day) == Array(1...program.length), "\(program.key)")
            #expect(!program.title.isEmpty && !program.summary.isEmpty && !program.goal.isEmpty)
            let ids = program.allTasks.map(\.id)
            #expect(Set(ids).count == ids.count)
            for day in program.days {
                #expect(!day.title.isEmpty && !day.instructions.isEmpty && !day.tasks.isEmpty, "\(program.key) day \(day.day)")
                #expect(day.guide.map(guides.contains) ?? true, "\(program.key) day \(day.day)")
                #expect(day.habits.allSatisfy(habits.contains), "\(program.key) day \(day.day)")
                #expect(day.tasks.allSatisfy { $0.count <= 70 }, "\(program.key) day \(day.day)")
            }
        }
        #expect(BuiltInPrograms.jetLagEast.days.compactMap(\.shiftMinutes) == [-30, -60, -90])
    }

    @Test func builtInContentRoundTripsThroughCSV() {
        let records = SerenaRecords(programs: BuiltInPrograms.all, guides: BuiltInGuides.all)
        let csv = SerenaCSV.export(records, clock: kit.clock, types: [.program, .programDay, .guide])
        let fresh = kit.importing(csv)
        #expect(fresh.issues.isEmpty, "\(kit.messages(fresh))")
        #expect(kit.importSorted(fresh.records).programs == kit.importSorted(records).programs)
        #expect(kit.importSorted(fresh.records).guides == kit.importSorted(records).guides)
    }

    @Test func dayRowsMergeIntoAnExistingProgram() throws {
        let existing = BuiltInPrograms.windDownBetter.started(on: "2026-11-20")
        let csv = """
        type,key,title,program,day,days,steps
        program_day,,,wind-down-better,3,,Breathe slowly in bed|Notice your shoulders
        program,short-one,Short one,,,2,
        program_day,,Extra,short-one,3,,Rest
        program_day,,,brand-new,1,,Walk outside
        """
        let plan = kit.importing(csv, into: SerenaRecords(programs: [existing]))
        #expect(plan.programs.updates == 1)
        #expect(plan.programs.creates == 2)
        let updated = try #require(plan.programs.entries.first { $0.key == "wind-down-better" }?.record)
        #expect(updated.startDay == "2026-11-20")
        #expect(updated.length == 7)
        #expect(updated.programDay(3)?.tasks == ["Breathe slowly in bed", "Notice your shoulders"])
        #expect(updated.programDay(3)?.guide == BuiltInGuides.breathing478Key)
        #expect(updated.programDay(4) == existing.programDay(4))
        let short = try #require(plan.programs.entries.first { $0.key == "short-one" }?.record)
        #expect(short.length == 3)
        #expect(plan.warnings.map(\.message) == [
            "Tag 3 liegt nach dem Ende des Programms (2 Tage) – das Programm hat jetzt 3 Tage",
            "Keine program-Zeile für „brand-new“ – mit dem key als Titel angelegt",
        ])
    }

    @Test func programsDecodeLeniently() throws {
        let data = Data(#"{"key":"x","title":"X","category":"martian","days":[{"day":2,"title":"Two"}]}"#.utf8)
        let program = try JSONDecoder().decode(SleepProgram.self, from: data)
        #expect(program.category == .custom)
        #expect(program.length == 2)
        #expect(program.startDay == nil)
        let encoded = try JSONEncoder().encode(BuiltInPrograms.resetRhythm)
        #expect(try JSONDecoder().decode(SleepProgram.self, from: encoded) == BuiltInPrograms.resetRhythm)
    }
}

@Suite("AI prompts")
struct ImportPromptTests {
    let kit = ImportTestKit()

    @Test func everyPromptsExampleImportsCleanly() {
        let program = kit.importing(AIPrompts.buildProgram())
        #expect(program.issues.isEmpty, "\(kit.messages(program))")
        #expect(program.programs.creates == 1)
        #expect(program.guides.creates == 1)
        #expect(program.routines.creates == 1)
        #expect(program.notes.creates == 1)
        #expect(program.settings.scheduleDay(weekday: 6).wake == 6 * 60 + 45)
        #expect(program.records.programs.first?.programDay(2)?.shiftMinutes == -15)

        let guide = kit.importing(AIPrompts.writeGuide())
        #expect(guide.issues.isEmpty, "\(kit.messages(guide))")
        #expect(guide.guides.creates == 1)

        let data = kit.importing(AIPrompts.importData())
        #expect(data.issues.isEmpty, "\(kit.messages(data))")
        #expect(data.nights.creates == 2)
        #expect(data.habitChecks.creates == 1)
    }

    @Test func promptsListTheColumnsAndRules() {
        let importText = AIPrompts.text(.importData)
        #expect(importText.contains("type,wake_day,in_bed,asleep,woke,out_of_bed,awake_min,quality,energy,tags,habit,time,text"))
        #expect(importText.contains("caffeine_late"))
        #expect(importText.contains("Sleep Cycle"))
        #expect(importText.hasSuffix("Here is my data:\n"))

        let programText = AIPrompts.text(.buildProgram)
        #expect(programText.contains(SerenaCSV.header(for: AIPromptKind.buildProgram.rowTypes).joined(separator: ",")))
        #expect(programText.contains("at most 15–30 minutes per day"))
        #expect(programText.contains("category health"))
        #expect(programText.contains("### program_day"))
        #expect(programText.contains("body-scan-sleep (Body-Scan zum Einschlafen)"))
        #expect(programText.hasSuffix("how many days the program should have:)\n"))

        let guideText = AIPrompts.text(.writeGuide, context: AIPromptContext(language: "German"))
        #expect(guideText.contains("type,key,title,kind,voice,ambience,duration_min,text"))
        #expect(guideText.contains("[breathe in 4 hold 7 out 8 x4]"))
        #expect(guideText.contains("Write the title and script in German"))
        #expect(Set(AIPromptKind.allCases.map { AIPrompts.text($0) }).count == 3)
    }

    @Test func contextAddsScheduleAndExistingKeys() {
        let routine = CustomRoutine(id: SerenaCSV.routineID(forKey: "evening-journal"), title: "Evening journal")
        let records = SerenaRecords(routines: [routine], programs: [BuiltInPrograms.windDownBetter])
        let context = AIPromptContext(records: records, today: "2026-11-22")
        let text = AIPrompts.buildProgram(context: context)
        #expect(text.contains("My schedule (weekday = the morning): mon up 06:45, bed 22:30;"))
        #expect(text.contains("sat up 08:00, bed 23:30 (no alarm)"))
        #expect(text.contains("My sleep goal: 8 hours"))
        #expect(text.contains("\(routine.ref) (Evening journal)"))
        #expect(text.contains("- Today: 2026-11-22"))
        let importText = AIPrompts.importData(context: context)
        #expect(importText.contains("Today is 2026-11-22."))
        #expect(importText.contains("\(routine.ref) (Evening journal)"))
    }
}
