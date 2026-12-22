import SwiftUI
import SwiftData
import WatchKit
import BinisoftKit
import SerenaCore

/// Serena on the wrist: the smart alarm, the night button, the morning check-in and tonight's habits. It opens the
/// same store as the iPhone (synced on its own through the app's iCloud container), gets the brief and the settings
/// from the iPhone (WatchConnectivity) and arms the alarm whenever it comes to the front.
@main
struct SerenaWatchApp: App {
    @WKApplicationDelegateAdaptor(SerenaWatchDelegate.self) private var delegate
    @State private var model: WatchModel

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        let opened = Persistence.open()
        let model = WatchModel(container: opened.container)
        // Before the system can hand over an alarm session (`SerenaWatchDelegate.handle(_:)`).
        model.start()
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .modelContainer(model.container)
        }
    }
}

/// The navigation stack with the ring screen and the morning check-in on top of it (presented from the stack, so
/// they also appear while a page is pushed); plans the alarm each time the app comes to the front.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        @Bindable var alarm = model.alarm
        NavigationStack(path: $model.path) {
            WatchHomeView()
        }
        .tint(Palette.accent)
        .fullScreenCover(isPresented: $alarm.isRingScreenShown) {
            WatchRingView()
                .environment(model)
        }
        .sheet(item: $model.checkIn) { request in
            NavigationStack {
                WatchCheckInView(wakeDay: request.wakeDay, isSheet: true)
            }
            .environment(model)
            .modelContainer(model.container)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.becameActive() }
        }
    }
}

/// WatchKit's app delegate: the system relaunches Serena for a scheduled alarm session and hands it over here.
@MainActor
final class SerenaWatchDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // The delegate must be set right here, or the system ends the session.
        WatchAlarmSession.shared.adopt(extendedRuntimeSession)
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard task is WKWatchConnectivityRefreshBackgroundTask, !LaunchOptions.current.isDemo else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            // WatchConnectivity delivers on its own queue once the session is active; give it a moment.
            WatchLink.shared.activate()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
