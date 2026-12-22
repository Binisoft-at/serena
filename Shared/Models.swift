import Foundation
import SwiftData
import BinisoftKit
import SerenaCore

// Serena's synced records (iCloud.at.binisoft.serena, private database). Only Serena's own data lives
// here – never anything read from Apple Health (guideline 5.1.3(ii)); Health-derived values are in the
// device-only models below.
//
// CloudKit rules: every attribute has a default, relationships are optional with an inverse (there are
// none), nothing is unique. New fields are optional or have a default, older builds keep working, and
// cloudkit/schema.ckdb gets the same field before the next TestFlight build. Small structured extras go
// into the JSON `extrasData` blobs instead of new fields – no schema deploy needed for those.

/// A night in Serena's diary: bedtime/wake taps, the alarm, typed times, the morning rating, tags, notes.
@Model
final class Night {
    var uuid: UUID = UUID()
    /// The wake-up day ("2026-11-22"); everything of the night counts for it.
    var wakeDay: String = ""
    var inBedAt: Date?
    var asleepAt: Date?
    var wokeAt: Date?
    var outOfBedAt: Date?
    /// JSON `[NightPart]` – only for nights in several parts.
    var partsData: Data?
    /// Known minutes awake inside the night; nil = unknown.
    var awakeMinutes: Double?
    /// 1…5, 0 = not rated.
    var quality: Int = 0
    /// Morning energy 1…5, 0 = not rated.
    var energy: Int = 0
    /// NightTag ids, "|" separated.
    var tagsRaw: String = ""
    var note: String = ""
    /// `NightOrigin` raw value.
    var originRaw: String = NightOrigin.manual.rawValue
    /// Key of the imported row – re-importing updates instead of duplicating.
    var importKey: String = ""
    /// JSON `NightExtras` (smart-wake summary, snoring summary …).
    var extrasData: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(wakeDay: String, origin: NightOrigin = .manual) {
        let now = Date()
        self.uuid = UUID()
        self.wakeDay = wakeDay
        self.originRaw = origin.rawValue
        self.createdAt = now
        self.modifiedAt = now
    }
}

extension Night: SoftDeletable {}

/// A custom routine (a habit of your own, with steps).
@Model
final class Routine {
    var uuid: UUID = UUID()
    var title: String = ""
    var symbol: String = "sparkles"
    /// `HabitTiming` raw value.
    var timingRaw: String = HabitTiming.evening.rawValue
    /// JSON `[String]`.
    var stepsData: Data?
    var isActive: Bool = true
    var sortOrder: Double = 0
    var importKey: String = ""
    var extrasData: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(title: String) {
        let now = Date()
        self.uuid = UUID()
        self.title = title
        self.createdAt = now
        self.modifiedAt = now
    }
}

extension Routine: SoftDeletable {}

/// A habit ticked for a night (`wind_down`, `routine-<uuid>`, …).
@Model
final class HabitLog {
    var uuid: UUID = UUID()
    var habit: String = ""
    var wakeDay: String = ""
    var doneAt: Date = Date()
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(habit: String, wakeDay: String, doneAt: Date) {
        self.uuid = UUID()
        self.habit = habit
        self.wakeDay = wakeDay
        self.doneAt = doneAt
        self.createdAt = doneAt
        self.modifiedAt = doneAt
    }
}

extension HabitLog: SoftDeletable {}

/// A sleep or performance program (built in, imported from an AI-made CSV, or your own).
@Model
final class Program {
    var uuid: UUID = UUID()
    /// Stable key (CSV `key`), the same on every device.
    var key: String = ""
    var title: String = ""
    var summary: String = ""
    var category: String = "sleep"
    /// The day the program started ("2026-11-22"); "" = not started.
    var startDay: String = ""
    var isActive: Bool = false
    /// JSON of the program with its days (SerenaCore `SleepProgram`).
    var contentData: Data?
    /// JSON `[String]` – ids of the tasks ticked off.
    var progressData: Data?
    var sortOrder: Double = 0
    var extrasData: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(key: String, title: String) {
        let now = Date()
        self.uuid = UUID()
        self.key = key
        self.title = title
        self.createdAt = now
        self.modifiedAt = now
    }
}

extension Program: SoftDeletable {}

/// An audio guide: a script read by an ElevenLabs or Apple voice, with ambience and pauses.
@Model
final class Guide {
    var uuid: UUID = UUID()
    var key: String = ""
    var title: String = ""
    /// wind_down, sleep_story, breathing, body_scan, morning, nap, custom
    var kind: String = "wind_down"
    /// ElevenLabs voice id, or "apple".
    var voice: String = "apple"
    /// Ambience id (rain, ocean, brown_noise …, none).
    var ambience: String = "none"
    var durationMinutes: Double = 0
    var script: String = ""
    var isFavorite: Bool = false
    var sortOrder: Double = 0
    var extrasData: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(key: String, title: String) {
        let now = Date()
        self.uuid = UUID()
        self.key = key
        self.title = title
        self.createdAt = now
        self.modifiedAt = now
    }
}

extension Guide: SoftDeletable {}

/// A note or tip (from an AI-made import, or Serena's own coaching).
@Model
final class CoachNote {
    var uuid: UUID = UUID()
    var key: String = ""
    var title: String = ""
    var body: String = ""
    var category: String = ""
    /// The night it belongs to, "" = general.
    var wakeDay: String = ""
    var isRead: Bool = false
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(key: String, title: String, body: String) {
        let now = Date()
        self.uuid = UUID()
        self.key = key
        self.title = title
        self.body = body
        self.createdAt = now
        self.modifiedAt = now
    }
}

extension CoachNote: SoftDeletable {}

// MARK: - Device only (Apple Health and microphone – never synced)

/// One wake-up day's analysis from Apple Health on this device (cached; re-read from HealthKit).
@Model
final class HealthDay {
    var wakeDay: String = ""
    /// JSON `HealthDayPayload`.
    var payload: Data?
    var updatedAt: Date = Date()

    init(wakeDay: String) {
        self.wakeDay = wakeDay
        self.updatedAt = Date()
    }
}

/// A night recorded with the iPhone's microphone (snoring, talking, coughing, noise). Clips are files in
/// Application Support/NightAudio; nothing of it leaves the device.
@Model
final class NightRecording {
    var uuid: UUID = UUID()
    var wakeDay: String = ""
    var startedAt: Date = Date()
    var endedAt: Date?
    /// JSON `NightSoundReport` (SerenaCore).
    var summaryData: Data?
    /// JSON `[NightSoundClip]` (SerenaCore).
    var clipsData: Data?
    var createdAt: Date = Date()

    init(wakeDay: String, startedAt: Date) {
        self.uuid = UUID()
        self.wakeDay = wakeDay
        self.startedAt = startedAt
        self.createdAt = startedAt
    }
}

// MARK: - Values

/// Small extras of a night, stored as JSON in `Night.extrasData` (no schema change needed).
struct NightExtras: Codable, Equatable {
    /// When the smart alarm woke you and why (`SmartWakeReason.rawValue`: "movement", "heartRate", "alreadyAwake", "latest").
    var smartWakeAt: Date?
    var smartWakeReason: String?
    /// Minutes before the latest wake time.
    var smartWakeMinutesEarly: Double?
    /// Snoring minutes from Serena's own night recording.
    var snoreMinutes: Double?
    var snoreScore: Int?
    var snoozes: Int?

    init() {}
}

extension Night {
    var origin: NightOrigin {
        get { NightOrigin(rawValue: originRaw) ?? .manual }
        set { originRaw = newValue.rawValue }
    }

    var tags: [String] {
        get { tagsRaw.split(separator: "|").map { String($0) }.filter { !$0.isEmpty } }
        set { tagsRaw = newValue.joined(separator: "|") }
    }

    var parts: [NightPart] {
        get { partsData.flatMap { try? JSONDecoder().decode([NightPart].self, from: $0) } ?? [] }
        set { partsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var extras: NightExtras {
        get { extrasData.flatMap { try? JSONDecoder().decode(NightExtras.self, from: $0) } ?? NightExtras() }
        set { extrasData = try? JSONEncoder().encode(newValue) }
    }

    /// The Core value of this record.
    var log: NightLog {
        NightLog(id: uuid, wakeDay: wakeDay, inBedAt: inBedAt, asleepAt: asleepAt, wokeAt: wokeAt, outOfBedAt: outOfBedAt,
                 parts: parts, awakeMinutes: awakeMinutes, quality: quality > 0 ? quality : nil,
                 energy: energy > 0 ? energy : nil, tags: tags, note: note, origin: origin, modifiedAt: modifiedAt)
    }

    /// Writes a Core value back (keeps uuid, created date and import key).
    func apply(_ log: NightLog, now: Date = Date()) {
        wakeDay = log.wakeDay
        inBedAt = log.inBedAt
        asleepAt = log.asleepAt
        wokeAt = log.wokeAt
        outOfBedAt = log.outOfBedAt
        parts = log.parts
        awakeMinutes = log.awakeMinutes
        quality = log.qualityValue ?? 0
        energy = log.energy ?? 0
        tags = log.tags
        note = log.note
        origin = log.origin
        modifiedAt = now
    }
}

extension Routine {
    var timing: HabitTiming {
        get { HabitTiming(rawValue: timingRaw) ?? .evening }
        set { timingRaw = newValue.rawValue }
    }

    var steps: [String] {
        get { stepsData.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
        set { stepsData = try? JSONEncoder().encode(newValue) }
    }

    var value: CustomRoutine {
        CustomRoutine(id: uuid, title: title, symbol: symbol, timing: timing, steps: steps, isActive: isActive)
    }

    var ref: String { HabitCatalog.routineRef(uuid) }
}

extension HabitLog {
    var value: HabitCheck { HabitCheck(id: uuid, habit: habit, wakeDay: wakeDay, doneAt: doneAt) }
}

extension Program {
    var doneTasks: Set<String> {
        get { Set(progressData.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []) }
        set { progressData = try? JSONEncoder().encode(newValue.sorted()) }
    }
}
