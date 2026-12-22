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
        _app = State(initialValue: AppModel(container: opened.container, mode: opened.mode))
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

/// Keyboard shortcuts (iPad with a keyboard). While the tour is open they act on its practice page.
struct SerenaCommands: Commands {
    let app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neu …") { app.commandTarget.sheet = .create }
                .keyboardShortcut("n")
            Button("Nacht eintragen …") { app.commandTarget.sheet = .editNight(nil) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Importieren …") { app.commandTarget.sheet = .importData }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("Gehe zu") {
            Button("Heute Nacht") { app.tab = .tonight }.keyboardShortcut("1")
            Button("Schlaf") { app.tab = .sleep }.keyboardShortcut("2")
            Button("Erholung") { app.tab = .recovery }.keyboardShortcut("3")
            Button("Bibliothek") { app.tab = .library }.keyboardShortcut("4")
            Divider()
            Button("Wecker") { app.commandTarget.sheet = .alarms }.keyboardShortcut("a", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("\(AppInfo.name)-Tour") { app.startTour() }
        }
    }
}
