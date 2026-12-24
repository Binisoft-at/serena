import Foundation
import SwiftData
import SerenaCore

/// Sample data. It lives only in separate in-memory stores (`-Demo` launches for screenshots, the tour's
/// practice store, previews) and never syncs. The nights are made up (SerenaCore `DemoSleep`).
@MainActor
enum DemoData {
    /// `-Demo` launches: six weeks of nights with Health data, diary taps, ratings and habits.
    static func seed(_ context: ModelContext) {
        seedNights(context, endingOn: DayClock.current.day(Date()))
    }

    /// The tour's practice store: the same nights, so every tour step has something to point at.
    static func seedPractice(_ context: ModelContext) {
        seedNights(context, endingOn: DayClock.current.day(Date()))
    }

    static func seedNights(_ context: ModelContext, endingOn today: String) {
        let clock = DayClock.current
        for record in DemoSleep.records(endingOn: today, clock: clock) {
            let day = HealthDay(wakeDay: record.wakeDay)
            day.payload = record.encoded()
            day.updatedAt = record.updatedAt
            context.insert(day)
        }
        let logs = DemoSleep.logs(endingOn: today, clock: clock)
        for (index, demo) in logs.enumerated() {
            var log = demo
            // A few short notes on earlier nights (the latest stays without one, so Heute offers
            // „Schlafnotiz hinzufügen“).
            if let note = Self.notes[logs.count - 1 - index], log.note.isEmpty {
                log.note = note
            }
            let night = Night(wakeDay: log.wakeDay, origin: log.origin)
            night.apply(log, now: log.modifiedAt)
            context.insert(night)
            // Habits of that evening.
            if let inBed = log.inBedAt {
                context.insert(HabitLog(habit: HabitCatalog.windDown, wakeDay: log.wakeDay, doneAt: inBed.addingTimeInterval(-30 * 60)))
            }
        }
        let routine = Routine(title: "Handy raus aus dem Schlafzimmer")
        routine.symbol = "iphone.slash"
        routine.timing = .evening
        routine.steps = ["Handy außerhalb des Schlafzimmers laden", "Die Apple Watch als Wecker nutzen"]
        context.insert(routine)
        // Its first step is ticked for the coming night (the demo evening lies before the wind-down of the
        // latest day), so the „Abendroutine“ sheet shows „1 von 2“.
        if let step = routine.value.checklist.first {
            let tonight = clock.day(today, adding: 1)
            let doneAt = clock.date(day: tonight, minutes: -(3 * 60 + 30)) ?? Date()
            context.insert(HabitLog(habit: step.id, wakeDay: tonight, doneAt: doneAt))
        }
        let reading = Routine(title: "Zehn Seiten auf Papier lesen")
        reading.symbol = "book"
        reading.timing = .evening
        reading.sortOrder = 1
        reading.steps = ["Leselampe statt Deckenlicht", "Danach gleich Licht aus"]
        context.insert(reading)
    }

    /// Notes by age (1: the night before the latest), made up and generic.
    private static let notes: [Int: String] = [
        1: "Abendspaziergang, danach gut eingeschlafen.",
        3: "Spät gegessen, etwas unruhig.",
        6: "Lange gelesen, Licht erst spät aus.",
    ]
}
