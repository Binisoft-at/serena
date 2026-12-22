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
            Button("Add…") { app.commandTarget.sheet = .create }
                .keyboardShortcut("n")
            Button("Log a Night…") { app.commandTarget.sheet = .editNight(nil) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Import…") { app.commandTarget.sheet = .importData }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("Go") {
            Button("Tonight") { app.tab = .tonight }.keyboardShortcut("1")
            Button("Sleep") { app.tab = .sleep }.keyboardShortcut("2")
            Button("Recovery") { app.tab = .recovery }.keyboardShortcut("3")
            Button("Library") { app.tab = .library }.keyboardShortcut("4")
            Divider()
            Button("Alarms") { app.commandTarget.sheet = .alarms }.keyboardShortcut("a", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("\(AppInfo.name) Tour") { app.startTour() }
        }
    }
}
