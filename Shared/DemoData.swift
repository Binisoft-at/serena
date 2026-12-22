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
        for log in DemoSleep.logs(endingOn: today, clock: clock) {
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
        let reading = Routine(title: "Zehn Seiten auf Papier lesen")
        reading.symbol = "book"
        reading.timing = .evening
        reading.sortOrder = 1
        context.insert(reading)
    }
}
