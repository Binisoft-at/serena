import Foundation
import UserNotifications
import BinisoftKit
import SerenaCore

/// Where a tap on one of Serena's notifications leads. The wind-down reminder (thread "serena.winddown",
/// `AlarmService`) opens the evening routine; the message about the night (thread "serena.night",
/// `NightMessenger`) opens that night's detail. Nothing else is routed: the alarm itself is AlarmKit's.
///
/// `SerenaApp.init` makes it the notification centre's delegate before launch finishes, so the tap that
/// launched the app is routed too; `AppModel.openEveningRoutine` and `openNightDetail` wait for the window if it
/// isn't up yet. The delegate calls arrive on any thread: the plain values (thread, wake day) are taken out
/// there, then the call hops to the main actor.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationRouter()

    /// The wind-down reminder's thread (`AlarmService`).
    static let windDownThread = "serena.winddown"
    /// The night message's thread (`NightMessenger`, `NightMessage.threadIdentifier`).
    static let nightThread = NightMessage.threadIdentifier

    /// The app the taps go to. Only touched on the main actor.
    @MainActor private weak var app: AppModel?

    /// Connects the app and becomes the notification centre's delegate. Called again when `SerenaApp` opens
    /// Serena's data after a launch before the first unlock: the taps then go to the new model.
    @MainActor
    func attach(_ app: AppModel) {
        self.app = app
        UNUserNotificationCenter.current().delegate = self
    }

    /// A tap on a notification (or one of its actions).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let request = response.notification.request
        let thread = request.content.threadIdentifier
        let isTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        // A String, not the userInfo dictionary: only Sendable values cross to the main actor.
        let day = thread == NotificationRouter.nightThread ? NightMessenger.wakeDay(of: request) : nil
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if isTap { self.route(thread: thread, day: day) }
            }
            completionHandler()
        }
    }

    /// A notification while Serena is open. The night message only goes into the list: Serena is already in
    /// front, a banner over the app would repeat what it shows. Everything else as a banner and in the list, as
    /// when Serena is closed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if notification.request.content.threadIdentifier == NotificationRouter.nightThread {
            completionHandler([.list])
        } else {
            completionHandler([.banner, .list])
        }
    }

    @MainActor
    private func route(thread: String, day: String?) {
        switch thread {
        case NotificationRouter.windDownThread:
            AppLog.info("Wind-down reminder tapped: opening the evening routine", category: "notifications")
            app?.openEveningRoutine()
        case NotificationRouter.nightThread:
            AppLog.info("Night message tapped (\(day ?? "no day")): opening the night", category: "notifications")
            app?.openNightDetail(day)
        default:
            break
        }
    }
}
