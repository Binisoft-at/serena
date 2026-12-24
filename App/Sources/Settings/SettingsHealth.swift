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
            SettingsValueRow(title: "Status", value: status)
            if canUseHealth, analysis.healthAsked, let problem = analysis.lastRefreshError {
                // The last read failed: what happened, in a calm line (the Buddy's "Datenstand" leads here).
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Was Serena aus Apple Health liest, wird nur auf deinen eigenen Geräten ausgewertet – auf dem iPhone und auf der Apple Watch – und nie in iCloud gespeichert. Welche Daten Serena lesen darf, änderst du in der Health-App.")
                .foregroundStyle(Palette.textSecondary)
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
        return "Verbunden · gelesen \(Self.readAt(last, clock: analysis.clock))"
    }

    /// "heute, 07:05", "gestern, 22:40", "Mo., 21. Dez., 07:05" – the data status says how old it is.
    private static func readAt(_ date: Date, clock: DayClock) -> String {
        let time = SerenaFormat.clock(date, clock: clock)
        let today = clock.day(Date())
        let day = clock.day(date)
        if day == today { return "heute, \(time)" }
        if day == clock.day(today, adding: -1) { return "gestern, \(time)" }
        return "\(SerenaFormat.dayTitle(day, clock: clock)), \(time)"
    }
}

/// The sleep sources Serena has seen in Apple Health: drag to set which one a night is read from, switch
/// off the ones to ignore. Stored in `SerenaSettings.sourcePriority` / `ignoredSources` (bundle ids).
/// The order only chooses among the sources that recorded most of a night (`Hypnogram.coverageShare`):
/// a watch that ran out of battery doesn't hide a full night another app recorded.
struct SettingsHealthSourcesView: View {
    @Environment(AppModel.self) private var app
    @State private var changed = false

    var body: some View {
        let sources = ordered
        List {
            if sources.isEmpty {
                Section {
                    Text("Noch keine Quellen. Sobald Serena Schlaf aus Apple Health gelesen hat, stehen sie hier.")
                        .foregroundStyle(Palette.textSecondary)
                }
                .settingsRows()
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
                        .foregroundStyle(Palette.textSecondary)
                } footer: {
                    Text("Serena liest jede Nacht von der ersten Quelle dieser Reihenfolge, die die Nacht weitgehend aufgezeichnet hat (mindestens \(Self.coveragePercent) % der längsten Aufzeichnung). Halte eine Quelle gedrückt oder tippe auf „Bearbeiten“, um sie zu verschieben.")
                        .foregroundStyle(Palette.textSecondary)
                }
                .settingsRows()
                Section {
                    ForEach(sources) { source in
                        Toggle(source.displayName, isOn: ignoreBinding(source.id))
                    }
                } header: {
                    Text("Ignorieren")
                        .foregroundStyle(Palette.textSecondary)
                } footer: {
                    Text("Ignorierte Quellen zählen für keine Nacht.")
                        .foregroundStyle(Palette.textSecondary)
                }
                .settingsRows()
                if !app.settings.value.sourcePriority.isEmpty {
                    Section {
                        Button("Automatische Reihenfolge") {
                            app.settings.update { $0.sourcePriority = [] }
                            changed = true
                        }
                    } footer: {
                        Text("Automatisch: Apple Watch zuerst, dann Ringe und Armbänder, dann Apps, das iPhone zuletzt – jeweils unter den Quellen, die die Nacht weitgehend aufgezeichnet haben.")
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .settingsRows()
                }
            }
        }
        .settingsForm()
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

    /// "70" – the share of the longest recording a source needs to be chosen for a night.
    private static var coveragePercent: Int { Int((Hypnogram.coverageShare * 100).rounded()) }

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
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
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

/// A source by its shown name ("Apple Watch", "Sleep Cycle") with its kind ("Ring", "App" …); ignored ones
/// say so in text (no dimming, so the contrast stays).
private struct SettingsSourceRow: View {
    let source: SleepSource
    let isIgnored: Bool
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 24

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: symbol)
                .foregroundStyle(isIgnored ? Palette.textSecondary : Palette.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.displayName)
                    .foregroundStyle(isIgnored ? Palette.textSecondary : Palette.textPrimary)
                Text(isIgnored ? "\(source.kind.title) · ignoriert" : source.kind.title)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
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
