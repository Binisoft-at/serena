import SwiftUI
import BinisoftKit
import SerenaCore

/// Settings → Apple Health: whether Serena reads Health on this iPhone, connect or read again, and the
/// sources (which device's night wins, which to ignore).
struct SettingsHealthSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let analysis = app.analysis
        Section {
            LabeledContent("Status", value: status)
            if canUseHealth {
                if analysis.healthAsked {
                    Button("Jetzt neu lesen") {
                        Task { await analysis.refresh() }
                    }
                    .disabled(analysis.isRefreshing)
                } else {
                    Button("Verbinden") { app.sheet = .connectHealth }
                }
            }
            NavigationLink {
                SettingsHealthSourcesView()
            } label: {
                Text("Quellen")
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Was Serena aus Apple Health liest, wird nur auf diesem iPhone ausgewertet und nie in iCloud gespeichert. Welche Daten Serena lesen darf, änderst du in der Health-App.")
        }
    }

    private var isDemo: Bool { app.isSandbox || app.launch.isDemo }

    private var canUseHealth: Bool {
        !isDemo && (app.analysis.health?.isAvailable ?? false)
    }

    private var status: String {
        let analysis = app.analysis
        if isDemo { return "Demo – liest nichts aus Health" }
        guard canUseHealth else { return "Auf diesem Gerät nicht verfügbar" }
        guard analysis.healthAsked else { return "Nicht verbunden" }
        if analysis.isRefreshing { return "Liest gerade …" }
        guard !analysis.records.isEmpty else { return "Noch keine Schlafdaten gelesen" }
        guard let last = analysis.lastRefresh else { return "Verbunden" }
        return "Verbunden · gelesen um \(SerenaFormat.clock(last, clock: .current))"
    }
}

/// The sleep sources Serena has seen in Apple Health: drag to set which one a night is read from, switch
/// off the ones to ignore. Stored in `SerenaSettings.sourcePriority` / `ignoredSources` (bundle ids).
struct SettingsHealthSourcesView: View {
    @Environment(AppModel.self) private var app
    @State private var changed = false

    var body: some View {
        let sources = ordered
        List {
            if sources.isEmpty {
                Section {
                    Text("Noch keine Quellen. Sobald Serena Schlaf aus Apple Health gelesen hat, stehen sie hier.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(sources) { source in
                        SettingsSourceRow(source: source,
                                          isIgnored: app.settings.value.ignoredSources.contains(source.id))
                    }
                    .onMove { from, to in
                        move(sources, from: from, to: to)
                    }
                } header: {
                    Text("Reihenfolge")
                } footer: {
                    Text("Serena liest jede Nacht von der ersten Quelle, die in dieser Nacht Schlaf aufgezeichnet hat. Halte eine Quelle gedrückt oder tippe auf „Bearbeiten“, um sie zu verschieben.")
                }
                Section {
                    ForEach(sources) { source in
                        Toggle(source.name, isOn: ignoreBinding(source.id))
                    }
                } header: {
                    Text("Ignorieren")
                } footer: {
                    Text("Ignorierte Quellen zählen für keine Nacht.")
                }
                if !app.settings.value.sourcePriority.isEmpty {
                    Section {
                        Button("Automatische Reihenfolge") {
                            app.settings.update { $0.sourcePriority = [] }
                            changed = true
                        }
                    } footer: {
                        Text("Automatisch: Apple Watch zuerst, dann Ringe und Armbänder, dann Apps, das iPhone zuletzt.")
                    }
                }
            }
        }
        .tint(Palette.moon)
        .navigationTitle("Quellen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        .onDisappear {
            guard changed, !app.isSandbox, !app.launch.isDemo else { return }
            changed = false
            // The nights are built from Health with the order and the ignored sources: read them again.
            let analysis = app.analysis
            Task { await analysis.refresh(days: AnalysisStore.historyDays) }
        }
    }

    /// Every source of the cached nights (main and "also recorded by"), one per id.
    private var seen: [SleepSource] {
        var byID: [String: SleepSource] = [:]
        for record in app.analysis.records.values {
            guard let night = record.night else { continue }
            for source in [night.source] + night.otherSources where byID[source.id] == nil {
                byID[source.id] = source
            }
        }
        return Array(byID.values)
    }

    /// The chosen order first, then the automatic one (Apple Watch, ring, band, app, Serena, iPhone).
    private var ordered: [SleepSource] {
        let priority = app.settings.value.sourcePriority
        return seen.sorted { a, b in
            let first = priority.firstIndex(of: a.id) ?? Int.max
            let second = priority.firstIndex(of: b.id) ?? Int.max
            if first != second { return first < second }
            if a.kind.defaultRank != b.kind.defaultRank { return a.kind.defaultRank < b.kind.defaultRank }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private func move(_ sources: [SleepSource], from: IndexSet, to: Int) {
        var ids = sources.map(\.id)
        ids.move(fromOffsets: from, toOffset: to)
        let shown = Set(ids)
        app.settings.update { settings in
            // Sources not seen on this device keep their place after the ones shown.
            settings.sourcePriority = ids + settings.sourcePriority.filter { !shown.contains($0) }
        }
        changed = true
    }

    private func ignoreBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { app.settings.value.ignoredSources.contains(id) },
            set: { isIgnored in
                app.settings.update { settings in
                    settings.ignoredSources.removeAll { $0 == id }
                    if isIgnored { settings.ignoredSources.append(id) }
                }
                changed = true
            }
        )
    }
}

/// A source with its kind ("Apple Watch", "Ring", "App" …); ignored ones greyed.
private struct SettingsSourceRow: View {
    let source: SleepSource
    let isIgnored: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(isIgnored ? Palette.inkSoft : Palette.moon)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                Text(isIgnored ? "\(source.kind.title) · ignoriert" : source.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(isIgnored ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch source.kind {
        case .appleWatch: "applewatch"
        case .iPhone: "iphone"
        case .ring: "circle.circle"
        case .band: "waveform.path.ecg"
        case .app: "app"
        case .serena: "moon.stars"
        }
    }
}
