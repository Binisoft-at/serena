import Foundation
import Testing
@testable import SerenaCore

private let weAt = ExchangeDate.parse("2026-12-23T06:49:00+01:00")!

@Suite("Watch events")
struct WatchEventTests {
    @Test func everyKindRoundTripsAsAMessage() throws {
        let kinds: [WatchEvent.Kind] = [.alarmScheduled, .alarmFailed, .alarmFired, .alarmStopped, .alarmSnoozed, .smartWake,
                                        .wokeUp, .wentToBed]
        for kind in kinds {
            let event = WatchEvent(kind: kind, wakeDay: "2026-12-23", at: weAt, reason: kind == .wokeUp ? "button" : nil)
            #expect(WatchEvent(message: event.message) == event)
        }
        #expect(WatchEvent.Kind.wokeUp.rawValue == "wokeUp")
        #expect(WatchEvent.Kind.wentToBed.rawValue == "wentToBed")
        let smart = WatchEvent(kind: .smartWake, wakeDay: "2026-12-23", at: weAt, reason: SmartWakeReason.heartRate.rawValue,
                               minutesEarly: 7.5)
        #expect(WatchEvent(message: smart.message) == smart)
    }

    @Test func anUnknownKindIsDropped() throws {
        // What an older iPhone sees of a newer kind – and what this one sees of a kind from a newer watch.
        let seconds = weAt.timeIntervalSinceReferenceDate
        let unknown = Data(#"{"kind":"somethingNew","wakeDay":"2026-12-23","at":\#(seconds)}"#.utf8)
        #expect(WatchEvent(message: ["event": unknown]) == nil)
        let known = Data(#"{"kind":"wentToBed","wakeDay":"2026-12-23","at":\#(seconds),"future":1}"#.utf8)
        #expect(WatchEvent(message: ["event": known]) == WatchEvent(kind: .wentToBed, wakeDay: "2026-12-23", at: weAt))
        #expect(WatchEvent(message: [:]) == nil)
        #expect(WatchEvent(message: ["event": "nope"]) == nil)
    }

    @Test func wakeSignsFromTheWatch() {
        func sign(_ kind: WatchEvent.Kind, _ reason: String? = nil) -> WakeSign? {
            WatchEvent(kind: kind, wakeDay: "2026-12-23", at: weAt, reason: reason).wakeSign
        }
        #expect(sign(.alarmStopped) == WakeSign(kind: .alarmWatch, at: weAt, wakeDay: "2026-12-23"))
        #expect(sign(.wokeUp, "button") == WakeSign(kind: .button, at: weAt, wakeDay: "2026-12-23"))
        #expect(sign(.wokeUp, "checkIn") == WakeSign(kind: .checkIn, at: weAt, wakeDay: "2026-12-23"))
        #expect(sign(.wokeUp, "watchAnswer")?.kind == .watchAnswer)
        // The watch can't claim an iPhone stop or an opening, and a missing or unknown reason is no sign.
        for reason in ["alarmPhone", "alarmWatch", "opened", "später", nil] as [String?] {
            #expect(sign(.wokeUp, reason) == nil)
        }
        for kind in [WatchEvent.Kind.alarmScheduled, .alarmFailed, .alarmFired, .alarmSnoozed, .smartWake, .wentToBed] {
            #expect(sign(kind, "button") == nil)
        }
    }
}
