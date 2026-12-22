#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKitCore

/// Settings → "iCloud & Data": sync status dot, account, readable error, and the
/// "Where your data lives" page. From George.
public struct SyncStatusSection<DataPage: View>: View {
    let monitor: SyncMonitor
    let footer: String
    let dataPage: DataPage

    public init(monitor: SyncMonitor, footer: String, @ViewBuilder dataPage: () -> DataPage) {
        self.monitor = monitor
        self.footer = footer
        self.dataPage = dataPage()
    }

    public var body: some View {
        Section {
            LabeledContent("iCloud-Sync") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(monitor.state.isHealthy ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(monitor.summary)
                }
            }
            if monitor.state.mode.isSynced {
                LabeledContent("iCloud-Account", value: monitor.state.account.title)
            }
            if let error = monitor.state.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            NavigationLink {
                dataPage
            } label: {
                Label("Wo deine Daten liegen", systemImage: "lock.icloud")
            }
        } header: {
            Text("iCloud & Daten")
        } footer: {
            Text(footer)
        }
        .task { await monitor.refreshAccount() }
    }
}

/// One plain-language fact on the "Where your data lives" page.
public struct DataFact: Identifiable, Sendable {
    public var id: String { title }
    public let symbol: String
    public let title: String
    public let text: String

    public init(_ symbol: String, _ title: String, _ text: String) {
        self.symbol = symbol
        self.title = title
        self.text = text
    }
}

public struct DataSection: Identifiable, Sendable {
    public var id: String { title }
    public let title: String
    public let facts: [DataFact]

    public init(_ title: String, _ facts: [DataFact]) {
        self.title = title
        self.facts = facts
    }

    /// The facts that are true for every Binisoft app (SwiftData + private iCloud database).
    /// - Parameter dataNoun: what the app stores, e.g. "workouts", "tasks".
    public static func standard(appName: String, dataNoun: String) -> [DataSection] {
        [
            DataSection("Deine \(dataNoun)", [
                DataFact("iphone", "Auf deinen Geräten", "\(appName) speichert deine \(dataNoun) in einer Datenbank in der App auf jedem Gerät – so funktioniert alles auch offline."),
                DataFact("icloud.fill", "Über dein iCloud abgeglichen", "Änderungen laufen über deine private iCloud-Datenbank (Apple CloudKit). Nur dein Apple Account kann sie lesen – nicht Binisoft und sonst niemand."),
                DataFact("server.rack", "Kein \(appName)-Server", "Es gibt keinen \(appName)-Server, kein Login und keine Analyse. Apples iCloud ist das einzige \u{201E}Backend\u{201C}."),
                DataFact("eurosign.circle", "Kostenlos", "Der Abgleich kostet nichts. Er braucht ein wenig von deinem iCloud-Speicher."),
            ]),
            DataSection("Importe und Übungsdaten", [
                DataFact("doc.text.magnifyingglass", "Auf diesem Gerät gelesen", "Dateien, die du importierst, werden auf diesem Gerät gelesen. Nichts wird irgendwohin hochgeladen – außer in dein eigenes iCloud."),
                DataFact("graduationcap", "Tour und Demodaten", "Die Übungsseite der Tour und die Demodaten liegen in einem eigenen Speicher, der nie abgeglichen wird."),
            ]),
            DataSection("Sichern und Löschen", [
                DataFact("square.and.arrow.up", "Export", "Unter Einstellungen → Import & Export bekommst du alles als CSV-Datei."),
                DataFact("trash", "Löschen", "Lösche die App auf jedem Gerät und entferne dann die Daten von \(appName) unter Einstellungen → dein Name → iCloud → Speicher verwalten (am Mac: Systemeinstellungen → Apple Account → iCloud)."),
            ]),
        ]
    }
}

/// Plain-language answer to "where is my data, what's the backend, what does it cost?".
public struct DataLocationView: View {
    let sections: [DataSection]
    let monitor: SyncMonitor

    public init(sections: [DataSection], monitor: SyncMonitor) {
        self.sections = sections
        self.monitor = monitor
    }

    public var body: some View {
        Form {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.facts) { fact in
                        FactRow(fact: fact)
                    }
                }
            }
            Section("Status auf diesem Gerät") {
                LabeledContent("Sync", value: monitor.summary)
                LabeledContent("Speicher", value: monitor.state.mode.title)
                if let container = monitor.state.mode.containerID {
                    LabeledContent("iCloud-Container", value: container)
                }
                switch monitor.state.mode {
                case .local(let reason?), .memory(let reason?):
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                default:
                    EmptyView()
                }
                if let error = monitor.state.lastError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Wo deine Daten liegen")
        .inlineNavigationTitle()
    }
}

private struct FactRow: View {
    let fact: DataFact

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: fact.symbol)
                .font(.title3)
                .foregroundStyle(Brand.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(fact.title).font(.headline)
                Text(fact.text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
#endif
