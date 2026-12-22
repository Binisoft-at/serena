import SwiftUI
import SwiftData
import BinisoftKit

@main
struct SerenaApp: App {
    @State private var app: AppModel

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        BinisoftTips.configure()
        let opened = Persistence.open()
        let model = AppModel(container: opened.container, mode: opened.mode)
        _app = State(initialValue: model)
        // Before launch finishes, so a tap on a notification that launched the app is routed too.
        NotificationRouter.shared.attach(model)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(app)
                .modelContainer(app.container)
                .appearanceFromSettings()
        }
        .commands {
            SerenaCommands(app: app)
        }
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
