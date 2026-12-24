import Foundation

/// What the watch tells the iPhone (WatchConnectivity): the alarm rang, was stopped or snoozed, or the
/// smart alarm woke you early; "Ich bin wach", a check-in, "Ins Bett" or a Buddy answer on the watch. The
/// iPhone cancels its backup alarm when the watch alarm was stopped, and takes the morning's wake-up signs from
/// these events (`wakeSign`).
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
        /// A Buddy question answered on the watch (`BuddyQuestions`): `reason` = the question id (a `NightTag` id),
        /// `detail` = the `QuestionAnswer` raw value ("yes", "no", "unsure", "mute"), `wakeDay` = the question's
        /// wake day, `at` = the tap. The watch has already written a "Ja" tag into its own diary (the single
        /// writer); the iPhone only notes the answer in its `QuestionLog`. Never a wake-up sign.
        case answered
    }

    public var kind: Kind
    public var wakeDay: String
    public var at: Date
    /// Why: for `smartWake` a `SmartWakeReason` ("movement", "heartRate", "alreadyAwake", "latest"); for
    /// `wokeUp` a `WakeSignalKind` ("button", "checkIn", "watchAnswer"); the error for `alarmFailed`; the
    /// question id for `answered`.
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
        case .alarmScheduled, .alarmFailed, .alarmFired, .alarmSnoozed, .smartWake, .wentToBed, .answered:
            return nil
        }
    }

    /// A Buddy answer from the watch for the question `questionID` of `wakeDay`.
    public static func answered(_ answer: QuestionAnswer, questionID: String, wakeDay: String, at: Date) -> WatchEvent {
        WatchEvent(kind: .answered, wakeDay: wakeDay, at: at, reason: questionID, detail: answer.rawValue)
    }

    /// The question id and answer of an `answered` event; nil for other kinds, a blank id or an answer this
    /// build doesn't know.
    public var answer: (questionID: String, answer: QuestionAnswer)? {
        guard kind == .answered, let id = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
              let raw = detail, let answer = QuestionAnswer(rawValue: raw) else { return nil }
        return (id, answer)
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
