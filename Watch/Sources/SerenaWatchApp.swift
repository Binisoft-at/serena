import SwiftUI
import SwiftData
import WatchKit
import BinisoftKit
import SerenaCore

/// Serena on the wrist: last night's Schlafwert, the smart alarm, the night button, the morning check-in and
/// tonight's habits. It opens the same store as the iPhone (synced on its own through the app's iCloud container),
/// gets the brief and the settings from the iPhone (WatchConnectivity), scores this morning's night itself from the
/// watch's Apple Health (`WatchScoreEngine`) and arms the alarm whenever it comes to the front.
@main
struct SerenaWatchApp: App {
    @WKApplicationDelegateAdaptor(SerenaWatchDelegate.self) private var delegate
    @State private var model: WatchModel

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        let opened = Persistence.open()
        let model = WatchModel(container: opened.container)
        // Before the system can hand over an alarm session (`SerenaWatchDelegate.handle(_:)`). Nothing in it
        // waits: the score engine reads Apple Health in a task of its own.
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

/// The navigation stack with the ring screen on top of it (presented from the stack, so it also appears while a
/// page is pushed); plans the alarm and reads the night each time the app comes to the front. After the alarm no
/// sheet covers the home: the score is its first row, the check-in a row below it.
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: model.wentToBackground()
            default: break
            }
        }
    }
}

/// WatchKit's app delegate: the system relaunches Serena for a scheduled alarm session and hands it over here, and
/// wakes it in the background for the score's refresh and for content from the iPhone.
@MainActor
final class SerenaWatchDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // The delegate must be set right here, or the system ends the session. Nothing runs before it.
        WatchAlarmSession.shared.adopt(extendedRuntimeSession)
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard !LaunchOptions.current.isDemo else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            switch task {
            case let refresh as WKApplicationRefreshBackgroundTask:
                // `WatchScoreSchedule`: read this morning's night, publish it, ask for the next refresh.
                WatchScoreEngine.shared.handleBackgroundRefresh(refresh)
            case let snapshot as WKSnapshotRefreshBackgroundTask:
                // The system's picture of the app (the Dock, the first frame on a wrist raise): drawn for this
                // moment, not for the last time the app was in front; after a long pause the home is in front.
                let completion = WatchTaskCompletion(snapshot)
                snapshot.expirationHandler = { completion.complete(snapshot: false) }
                let prepared = WatchModel.running?.prepareSnapshot(
                    returnToHome: snapshot.reasonForSnapshot == .returnToDefaultState)
                Task { @MainActor in
                    // One turn of the main actor, so SwiftUI has drawn the new state before the picture is taken.
                    await Task.yield()
                    completion.completeSnapshot(restoredDefaultState: prepared?.atHome ?? false,
                                                expiration: prepared?.expires)
                }
            case let connectivity as WKWatchConnectivityRefreshBackgroundTask:
                // WatchConnectivity delivers on its own queue once the session is active: done once nothing is
                // pending any more and the new brief is published (`WatchModel.start`'s `onBrief`).
                let completion = WatchTaskCompletion(connectivity)
                connectivity.expirationHandler = { completion.complete(snapshot: false) }
                WatchLink.shared.activate()
                Task { @MainActor in
                    await WatchLink.shared.waitUntilDelivered()
                    await WatchScoreEngine.shared.settle(within: .seconds(4))
                    completion.complete(snapshot: false)
                }
            default:
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
