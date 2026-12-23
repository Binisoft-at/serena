import SwiftUI
import SwiftData
import BinisoftKit

@main
struct SerenaApp: App {
    @State private var holder: AppModelHolder

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        BinisoftTips.configure()
        _holder = State(initialValue: AppModelHolder())
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(holder.model)
                .modelContainer(holder.model.container)
                .appearanceFromSettings()
                // A new model is a new window tree: its `startServices` runs again.
                .id(ObjectIdentifier(holder.model))
        }
        .commands {
            SerenaCommands(app: holder.model)
        }
    }
}

/// Owns the app's model, so it can be replaced outside any view: a launch before the first unlock (the alarm's
/// stop intent can launch Serena then) gets a model on an empty in-memory store that starts nothing. Once the
/// iPhone has been unlocked (`AppModel.onUnlocked`: the first unlock, an activation, a later stop intent) the
/// holder opens Serena's real store and settings in a fresh model, whose services start as in a normal launch –
/// also in a background launch that never shows a window. The wake-up detection then drains the stop intent's
/// inbox. The locked model held nothing but a notification tapped meanwhile.
@MainActor
@Observable
final class AppModelHolder {
    private(set) var model: AppModel

    init() {
        let model = AppModelHolder.makeModel(isLocked: !LaunchOptions.current.isDemo && !ProtectedData.isAvailable())
        self.model = model
        // Before launch finishes, so a tap on a notification that launched the app is routed too.
        NotificationRouter.shared.attach(model)
        watchUnlock(model)
    }

    private func watchUnlock(_ model: AppModel) {
        guard model.isLockedLaunch else { return }
        model.onUnlocked = { [weak self] in self?.reopen() }
    }

    private func reopen() {
        let locked = model
        let fresh = AppModelHolder.makeModel(isLocked: false)
        fresh.takeOver(from: locked)
        NotificationRouter.shared.attach(fresh)
        model = fresh
    }

    /// The app's model on Serena's store. Before the first unlock after a restart the store can't open: the model
    /// gets an empty in-memory one and starts nothing – trying the real store would only cost time before the stop
    /// intent runs.
    private static func makeModel(isLocked: Bool) -> AppModel {
        guard isLocked else {
            let opened = Persistence.open()
            return AppModel(container: opened.container, mode: opened.mode)
        }
        let container = ModelStore.inMemory(name: "\(AppInfo.name)Locked",
                                            models: Persistence.models + Persistence.deviceOnlyModels, seed: nil)
        return AppModel(container: container,
                        mode: .memory(reason: "Serena wurde vor dem ersten Entsperren gestartet."),
                        isLockedLaunch: true)
    }
}

/// Keyboard shortcuts (iPad with a keyboard). While the tour is open they act on its practice page. They never
/// close a sheet with input that isn't saved yet (`AppSheet.holdsInput`): a tab changes behind it, a sheet waits.
struct SerenaCommands: Commands {
    let app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neu …") { app.commandTarget.present(.create) }
                .keyboardShortcut("n")
            Button("Nacht eintragen …") { app.commandTarget.present(.editNight(nil)) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Schlafnotiz hinzufügen …") { app.commandTarget.addSleepNote() }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Importieren …") { app.commandTarget.present(.importData) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("Gehe zu") {
            Button("Heute") { app.commandTarget.show(.tonight) }.keyboardShortcut("1")
            Button("Nächte") { app.commandTarget.show(.sleep) }.keyboardShortcut("2")
            Button("Routine") { app.commandTarget.show(.library) }.keyboardShortcut("3")
            Button("Wecker") { app.commandTarget.showAlarms() }.keyboardShortcut("4")
            Divider()
            Button("Abendroutine öffnen") { app.commandTarget.openEveningRoutine() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Wecker stellen") { app.commandTarget.showAlarms() }
                .keyboardShortcut("a", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("\(AppInfo.name)-Tour") { app.startTour() }
        }
    }
}
