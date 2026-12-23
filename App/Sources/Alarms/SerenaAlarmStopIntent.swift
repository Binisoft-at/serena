#if os(iOS)
import Foundation
import AlarmKit
import AppIntents
import UIKit
import SerenaCore

/// The Stop button of every iPhone alarm Serena schedules (`AlarmService.configuration(for:)`): main, backup,
/// fallback and snooze rings. AlarmKit runs it in Serena's own process when the person stops the alarm, also when
/// Serena isn't running. Without it a stop on the lock screen went unnoticed: AlarmKit's updates only reach a
/// running app.
///
/// It may run in a launch before the iPhone was unlocked once after a restart. Then no service runs and nothing
/// protected can be read. So it does as little as it can:
/// 1. Stop the alert first, as Apple's AlarmKit sample does, so a slow or failing launch never leaves it ringing.
///    `perform()` isn't bound to the main actor, so the stop doesn't wait behind the launch's startup work there.
/// 2. Put the sign into the unprotected inbox file (`WakeInbox`): kind, time and wake day, nothing else.
/// 3. Hand it to the WakeService if one runs (`WakeService.current`). Otherwise a model from a launch before the
///    first unlock checks whether the iPhone is unlocked now (`.serenaCheckUnlocked`), and the next start takes it.
/// The diary, the Health read, wake.json and the night message follow from there.
struct SerenaAlarmStopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Wecker stoppen"
    /// Only for the alarm's Stop button: not offered in Shortcuts or Spotlight.
    static let isDiscoverable = false

    /// The AlarmKit id of the ring (`AlarmRing.uuid`).
    @Parameter(title: "Wecker")
    var alarmID: String

    /// The morning the ring belongs to (`SerenaAlarmMetadata.wakeDay`, "2026-12-23").
    @Parameter(title: "Morgen")
    var wakeDay: String

    init() {
        alarmID = ""
        wakeDay = ""
    }

    init(alarmID: UUID, wakeDay: String) {
        self.alarmID = alarmID.uuidString
        self.wakeDay = wakeDay
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try? AlarmManager.shared.stop(id: id) }
        let at = Date()
        let day: String? = BinisoftExchange.isDay(wakeDay) ? wakeDay : nil
        await MainActor.run {
            // Wake signs are the iPhone's (the contract with Hera); an iPad only stops its alarm.
            guard UIDevice.current.userInterfaceIdiom == .phone else { return }
            WakeInbox.add(WakeSign(kind: .alarmPhone, at: at, wakeDay: day))
            if let service = WakeService.current {
                service.drainInbox()
            } else {
                NotificationCenter.default.post(name: .serenaCheckUnlocked, object: nil)
            }
        }
        return .result()
    }
}
#endif
