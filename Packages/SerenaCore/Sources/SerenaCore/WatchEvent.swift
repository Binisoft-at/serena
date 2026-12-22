import Foundation

/// What the watch tells the iPhone (WatchConnectivity): the alarm rang, was stopped or snoozed, or the
/// smart alarm woke you early. The iPhone cancels its backup alarm when the watch alarm was stopped.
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
    }

    public var kind: Kind
    public var wakeDay: String
    public var at: Date
    /// "movement", "awake", "latest" … for smart wakes; the error for `alarmFailed`.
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
