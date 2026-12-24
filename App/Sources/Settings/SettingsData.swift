import SwiftUI
import BinisoftKit
import SerenaCore

// Settings → Darstellung and iCloud und Daten. BinisoftKit's `AppearancePicker`, `SyncStatusSection`,
// `DataLocationView` and `DataSection.standard` show the kit's generic texts (plain `String` titles the app
// can't change), so Settings uses the same state – `Appearance.storageKey`, `SyncMonitor.state` – with
// Serena's own words and facts.

/// System / Hell / Dunkel – the same stored value as BinisoftKit's `AppearancePicker`, so
/// `appearanceFromSettings()` follows it.
struct SettingsAppearancePicker: View {
    @AppStorage(Appearance.storageKey) private var raw = Appearance.system.rawValue

    var body: some View {
        Picker("Erscheinungsbild", selection: $raw) {
            ForEach(Appearance.allCases) { appearance in
                Text(Self.title(appearance)).tag(appearance.rawValue)
            }
        }
    }

    static func title(_ appearance: Appearance) -> String {
        switch appearance {
        case .system: "Wie das System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }
}

/// iCloud sync status, account, the last error and "Wo deine Daten liegen".
struct SettingsSyncSection: View {
    let monitor: SyncMonitor

    var body: some View {
        Section {
            LabeledContent("iCloud-Sync") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(monitor.state.isHealthy ? Palette.successText : Palette.warningText)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(SettingsSyncText.summary(monitor.state))
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            if monitor.state.mode.isSynced {
                SettingsValueRow(title: "iCloud-Account", value: SettingsSyncText.account(monitor.state.account))
            }
            if let error = monitor.state.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Palette.errorText)
            }
            NavigationLink {
                SettingsDataPage(monitor: monitor)
            } label: {
                Label("Wo deine Daten liegen", systemImage: "lock.icloud")
            }
        } header: {
            Text("iCloud und Daten")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Serena hat keinen Server und kein Konto. Deine Nächte, Gewohnheiten und Routinen werden über dein privates iCloud zwischen iPhone, iPad und Apple Watch synchronisiert. Daten aus Apple Health bleiben auf deinen Geräten.")
                .foregroundStyle(Palette.textSecondary)
        }
        .task { await monitor.refreshAccount() }
    }
}

/// Plain answers to "where is my data, is there a server, what does it cost?".
struct SettingsDataPage: View {
    let monitor: SyncMonitor

    var body: some View {
        Form {
            ForEach(SettingsDataFacts.groups) { group in
                Section {
                    ForEach(group.facts) { fact in
                        SettingsDataFactRow(fact: fact)
                    }
                } header: {
                    Text(group.title)
                        .foregroundStyle(Palette.textSecondary)
                }
                .settingsRows()
            }
            Section {
                SettingsValueRow(title: "Sync", value: SettingsSyncText.summary(monitor.state))
                SettingsValueRow(title: "Speicher", value: SettingsSyncText.storage(monitor.state.mode))
                if let container = monitor.state.mode.containerID {
                    SettingsValueRow(title: "iCloud-Container", value: container)
                }
                if let error = monitor.state.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Palette.errorText)
                }
            } header: {
                Text("Status auf diesem Gerät")
                    .foregroundStyle(Palette.textSecondary)
            }
            .settingsRows()
        }
        .settingsForm()
        .navigationTitle("Wo deine Daten liegen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SettingsDataFactRow: View {
    let fact: SettingsDataFact
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title3) private var symbolWidth: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            Image(systemName: fact.symbol)
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(fact.title).font(.headline)
                Text(fact.text)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct SettingsDataFact: Identifiable, Sendable {
    var id: String { title }
    let symbol: String
    let title: String
    let text: String
}

struct SettingsDataFactGroup: Identifiable, Sendable {
    var id: String { title }
    let title: String
    let facts: [SettingsDataFact]
}

enum SettingsDataFacts {
    static let groups: [SettingsDataFactGroup] = [
        SettingsDataFactGroup(title: "Dein Schlaftagebuch", facts: [
            SettingsDataFact(symbol: "iphone", title: "Auf deinen Geräten",
                             text: "Serena speichert deine Nächte, Gewohnheiten, Routinen und Programme in einer Datenbank auf jedem Gerät. Darum geht alles auch offline."),
            SettingsDataFact(symbol: "icloud.fill", title: "Über dein iCloud",
                             text: "Änderungen gehen über deine private iCloud-Datenbank (Apple CloudKit). Nur dein Apple Account kann sie lesen – nicht Binisoft und sonst niemand."),
            SettingsDataFact(symbol: "server.rack", title: "Kein Serena-Server",
                             text: "Es gibt keinen Serena-Server, kein Konto und keine Analyse-Dienste. Der Sync kostet nichts und braucht nur etwas iCloud-Speicher."),
        ]),
        SettingsDataFactGroup(title: "Apple Health und Geräusche", facts: [
            SettingsDataFact(symbol: "heart.text.square", title: "Health bleibt auf deinen Geräten",
                             text: "Was Serena aus Apple Health liest, wird nur auf deinen eigenen Geräten ausgewertet – auf dem iPhone und auf der Apple Watch – und nie nach iCloud geladen."),
            SettingsDataFact(symbol: "waveform", title: "Nachtgeräusche",
                             text: "Aufnahmen und kurze Ausschnitte bleiben auf diesem iPhone und sind vom Backup ausgenommen."),
        ]),
        SettingsDataFactGroup(title: "Schlüssel und andere Apps", facts: [
            SettingsDataFact(symbol: "key.fill", title: "ElevenLabs-Schlüssel",
                             text: "Liegt nur in deinem iCloud-Schlüsselbund, nicht in Serenas Daten."),
            SettingsDataFact(symbol: "square.stack.3d.up", title: "Thalia",
                             text: "Wenn „An Thalia liefern“ an ist, legt Serena deine Nächte, Gewohnheiten und Programmtage im gemeinsamen App-Ordner auf diesem Gerät ab. Nichts aus Apple Health."),
            SettingsDataFact(symbol: "heart.circle", title: "Hera",
                             text: "Wenn „An Hera liefern“ an ist und Hera auf diesem Gerät eingerichtet ist, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein Schlafkonto der letzten zwei Monate in einer Datei auf diesem Gerät ab. Hera kann diese Werte für deine Erholung verwenden. Weil sie auch aus Apple Health stammen, verlässt die Datei dieses Gerät nicht – kein iCloud, kein Backup – und Thalia bekommt sie nicht. Ausschalten löscht die Datei."),
            SettingsDataFact(symbol: "graduationcap", title: "Tour und Demo",
                             text: "Die Übungsseite der Tour und die Demodaten liegen in einem eigenen Speicher, der nie synchronisiert wird."),
        ]),
        SettingsDataFactGroup(title: "Löschen", facts: [
            SettingsDataFact(symbol: "trash", title: "Alles löschen",
                             text: "Lösche Serena auf allen Geräten. Danach entfernst du Serenas Daten in den iOS-Einstellungen unter deinem Namen → iCloud → Speicher verwalten."),
        ]),
    ]
}

/// Serena's words for the sync state (BinisoftKit's `SyncState.summary` has its own, more generic ones).
enum SettingsSyncText {
    static func summary(_ state: SyncState) -> String {
        switch state.mode {
        case .memory: return "Aus – Daten werden nicht gespeichert"
        case .demo: return "Aus – Demodaten"
        case .local: return "Aus – nur auf diesem Gerät"
        case .iCloud:
            switch state.account {
            case .noAccount: return "Aus – melde dich bei iCloud an"
            case .restricted: return "Aus – iCloud ist eingeschränkt"
            case .temporarilyUnavailable: return "iCloud braucht deine Aufmerksamkeit"
            default: break
            }
            if let exportError = state.exportError {
                return SyncErrorText.isStorageFull(exportError) ? "Lädt nicht hoch – iCloud-Speicher voll" : "Lädt nicht hoch"
            }
            if state.lastError != nil { return "Synchronisiert nicht" }
            if state.isSyncing { return "Synchronisiert …" }
            if let lastSync = state.lastSync { return "An · zuletzt \(relative(lastSync))" }
            return "An"
        }
    }

    static func account(_ account: ICloudAccount) -> String {
        switch account {
        case .unknown: "Wird geprüft …"
        case .available: "Angemeldet"
        case .noAccount: "Nicht angemeldet"
        case .restricted: "Eingeschränkt"
        case .temporarilyUnavailable: "Vorübergehend nicht verfügbar"
        case .couldNotDetermine: "Unbekannt"
        }
    }

    static func storage(_ mode: StorageMode) -> String {
        switch mode {
        case .iCloud: "Auf diesem Gerät und in iCloud"
        case .local: "Nur auf diesem Gerät"
        case .memory: "Vorübergehend (nicht gespeichert)"
        case .demo: "Demodaten (nicht gespeichert)"
        }
    }

    /// "vor 5 Minuten".
    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
