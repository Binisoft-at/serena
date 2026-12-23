import Foundation

/// What the watch tells the iPhone (WatchConnectivity): the alarm rang, was stopped or snoozed, or the
/// smart alarm woke you early; "Ich bin wach", a check-in or "Ins Bett" on the watch. The iPhone cancels its
/// backup alarm when the watch alarm was stopped, and takes the morning's wake-up signs from these events
/// (`wakeSign`).
public struct WatchEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The watch scheduled its smart-alarm session for `at`.
        case alarmScheduled
        /// The watch could not schedule it (Background App Refresh off, session refused) – `detail` says why.
        case alarmFailed
        /// The alarm started ringing on the watch.
        case alarmFired
        case alarmStopped
        case alarmSnoozed
        /// The smart alarm woke you before the latest time (`minutesEarly`, `reason`).
        case smartWake
        /// A sign of being up on the watch without a ringing alarm: "Ich bin wach" (`reason` "button") or a saved
        /// check-in ("checkIn"); "watchAnswer" is reserved. `at` is the tap. An iPhone that doesn't know the kind
        /// can't decode the event and drops it.
        case wokeUp
        /// "Ins Bett" on the watch; `at` is the tap. The iPhone may clear the morning's wake-up with it.
        case wentToBed
    }

    public var kind: Kind
    public var wakeDay: String
    public var at: Date
    /// Why: for `smartWake` a `SmartWakeReason` ("movement", "heartRate", "alreadyAwake", "latest"); for
    /// `wokeUp` a `WakeSignalKind` ("button", "checkIn", "watchAnswer"); the error for `alarmFailed`.
    public var reason: String?
    public var minutesEarly: Double?
    public var detail: String?

    public init(kind: Kind, wakeDay: String, at: Date, reason: String? = nil, minutesEarly: Double? = nil,
                detail: String? = nil) {
        self.kind = kind
        self.wakeDay = wakeDay
        self.at = at
        self.reason = reason
        self.minutesEarly = minutesEarly
        self.detail = detail
    }

    /// The wake-up sign the event carries: the watch alarm stopped, or "Ich bin wach" / a check-in on the watch
    /// (`wokeUp` with a `WakeSignalKind` that isn't an alarm as `reason`); nil for every other event.
    public var wakeSign: WakeSign? {
        switch kind {
        case .alarmStopped:
            return WakeSign(kind: .alarmWatch, at: at, wakeDay: wakeDay)
        case .wokeUp:
            guard let raw = reason, let sign = WakeSignalKind(rawValue: raw), !sign.isAlarm, sign != .opened else {
                return nil
            }
            return WakeSign(kind: sign, at: at, wakeDay: wakeDay)
        case .alarmScheduled, .alarmFailed, .alarmFired, .alarmSnoozed, .smartWake, .wentToBed:
            return nil
        }
    }

    /// As a WatchConnectivity message (`["event": Data]`).
    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["event": data]
    }

    public init?(message: [String: Any]) {
        guard let data = message["event"] as? Data,
              let event = try? JSONDecoder().decode(WatchEvent.self, from: data) else { return nil }
        self = event
    }
}
