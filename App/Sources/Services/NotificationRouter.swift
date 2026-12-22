import Foundation
import UserNotifications
import BinisoftKit

/// Where a tap on one of Serena's notifications leads. The wind-down reminder (thread "serena.winddown",
/// `AlarmService`) opens the evening routine. Nothing else is routed: the alarm itself is AlarmKit's.
///
/// `SerenaApp.init` makes it the notification centre's delegate before launch finishes, so the tap that
/// launched the app is routed too; `AppModel.openEveningRoutine` waits for the window if it isn't up yet.
/// The delegate calls arrive on any thread and hop to the main actor.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationRouter()

    /// The wind-down reminder's thread (`AlarmService`).
    static let windDownThread = "serena.winddown"

    /// The app the taps go to. Only touched on the main actor.
    @MainActor private weak var app: AppModel?

    /// Connects the app and becomes the notification centre's delegate.
    @MainActor
    func attach(_ app: AppModel) {
        self.app = app
        UNUserNotificationCenter.current().delegate = self
    }

    /// A tap on a notification (or one of its actions).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let thread = response.notification.request.content.threadIdentifier
        let isTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if isTap { self.route(thread: thread) }
            }
            completionHandler()
        }
    }

    /// A notification while Serena is open: shown as a banner and kept in the list, as when it is closed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    @MainActor
    private func route(thread: String) {
        switch thread {
        case NotificationRouter.windDownThread:
            AppLog.info("Wind-down reminder tapped: opening the evening routine", category: "notifications")
            app?.openEveningRoutine()
        default:
            break
        }
    }
}
