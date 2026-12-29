import Foundation
import Testing
@testable import SerenaCore

private let vkClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)
private let vkWatch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)

/// One core block from `start` to `end` (HH:MM, the night ending on `day`; a start after noon is the evening before).
private func vkNight(_ day: String, start: String, end: String) -> HealthNight {
    let startMinutes = ClockMinutes.parse(start)!
    let startDay = startMinutes >= 12 * 60 ? vkClock.day(day, adding: -1) : day
    let from = vkClock.date(day: startDay, minutes: startMinutes)!
    let to = vkClock.date(day: day, minutes: ClockMinutes.parse(end)!)!
    return HealthNight(wakeDay: day, source: vkWatch, segments: [StageSegment(start: from, end: to, stage: .core)])
}

@Suite("A night's overnight values survive a read without them")
struct VitalsKeepTests {
    let day = "2026-11-14"

    @Test func aReadWithoutVitalsKeepsThoseOfTheSameNight() {
        let cached = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:30"),
                                     vitals: NightVitals(heartRate: 55, hrv: 50, respiratoryRate: 15))
        let fresh = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:30"))
        let kept = fresh.keepingVitals(of: cached)
        #expect(kept.vitals == cached.vitals)
        #expect(kept.night == fresh.night)
    }

    @Test func aValueOfTheNewReadWinsAndAMissingOneIsFilledIn() {
        let cached = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:30"),
                                     vitals: NightVitals(heartRate: 55, hrv: 50, respiratoryRate: 15))
        let fresh = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:34"),
                                    vitals: NightVitals(heartRate: 57))
        let kept = fresh.keepingVitals(of: cached)
        #expect(kept.vitals?.heartRate == 57)
        #expect(kept.vitals?.hrv == 50)
        #expect(kept.vitals?.respiratoryRate == 15)
    }

    @Test func anotherNightOfTheDayDoesntInherit() {
        // The cache held a night that ended before the new one began (another source, a split night).
        let cached = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "22:00", end: "01:00"),
                                     vitals: NightVitals(heartRate: 70))
        let fresh = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "02:00", end: "07:00"))
        #expect(fresh.keepingVitals(of: cached).vitals == nil)
    }

    @Test func noNightOrNoCacheChangesNothing() {
        let fresh = HealthDayRecord(wakeDay: day)
        let cached = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:30"),
                                     vitals: NightVitals(heartRate: 55))
        #expect(fresh.keepingVitals(of: cached) == fresh)
        let withNight = HealthDayRecord(wakeDay: day, night: vkNight(day, start: "23:40", end: "06:30"))
        #expect(withNight.keepingVitals(of: nil) == withNight)
    }
}

@Suite("The typical line says when a night is outside your usual range")
struct TypicalComparisonTests {
    @Test func belowAndAboveAreNamed() {
        let range = 100.0...120.0
        #expect(NightRatings.comparison(80, range) == " · heute weniger")
        #expect(NightRatings.comparison(140, range) == " · heute mehr")
        #expect(NightRatings.comparison(110, range) == "")
        // Within a tenth of the width outside still reads as usual, like the trend cards.
        #expect(NightRatings.comparison(99, range) == "")
        #expect(NightRatings.comparison(nil, range) == "")
    }

    @Test func remBelowYourUsualMinutesSaysSoNextToItsRating() {
        // A healthy REM share, but fewer minutes than the usual nights.
        let text = NightRatings.typical([90, 95, 100, 105, 110, 115], value: 70, format: SerenaFormat.duration)
        #expect(text?.hasSuffix(" · heute weniger") == true)
        #expect(text?.hasPrefix("Sonst ") == true)
    }
}
