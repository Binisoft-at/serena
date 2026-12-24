import SwiftUI
import BinisoftKit
import SerenaCore

/// Explains what Serena reads from Apple Health and why, that it stays on the person's devices, then asks for
/// access (`AnalysisStore.connectHealth()`: the permission sheet, then up to 90 days of history).
/// Demo launches and the tour's practice page never touch Health: there the button only explains that
/// the demo runs on sample nights.
struct ConnectHealthView: View {
    @Environment(AppModel.self) private var app
    @State private var isConnecting = false
    /// The header symbol grows with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 44

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    header
                    readList
                    privacy
                    if isDemo {
                        ConnectHealthNote(symbol: "sparkles",
                                          text: "Das ist die Demo: Serena zeigt Beispielnächte und liest Apple Health nicht.")
                    } else if !isAvailable {
                        ConnectHealthNote(symbol: "exclamationmark.circle",
                                          text: "Auf diesem Gerät gibt es Apple Health nicht. Serena arbeitet hier mit deinem Schlaftagebuch.")
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.tight)
                .padding(.bottom, Spacing.section)
            }
            .serenaScreen()
            .safeAreaInset(edge: .bottom) {
                connectButton
                    .padding(.horizontal, Spacing.page)
                    .padding(.vertical, Spacing.item)
                    .background(Palette.background)
            }
            .navigationTitle("Apple Health")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { app.sheet = nil }
                }
            }
        }
        .sheetFrame()
    }

    // MARK: Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: symbolSize))
                .foregroundStyle(Palette.heart)
                .accessibilityHidden(true)
            Text("Serena und Apple Health")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Deine Apple Watch misst in der Nacht, wie du schläfst, wie dein Herz schlägt und wie du atmest. Serena liest diese Werte, um deine Nächte zu bewerten, deinen Schlafbedarf zu berechnen und deine Schlafenszeit zu planen.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Spacing.tight)
    }

    private var readList: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            Text("Was Serena liest")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(ConnectHealthItem.all) { item in
                ConnectHealthItemRow(item: item)
            }
        }
        .serenaCard()
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Label {
                Text("Bleibt auf deinen Geräten")
                    .font(.headline)
            } icon: {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(Palette.successText)
                    .accessibilityHidden(true)
            }
            .accessibilityAddTraits(.isHeader)
            Text("Was Serena aus Apple Health liest, bleibt auf deinen Geräten und wird nie mit iCloud synchronisiert. Mit iCloud synchronisiert Serena nur deine eigenen Einträge, etwa Schlaftagebuch, Routinen und Programme.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Serena schreibt derzeit nichts in Apple Health. Welche Werte Serena lesen darf, wählst du gleich selbst und kannst es jederzeit in der Health-App ändern. Serena nutzt, was da ist – dein Schlaftagebuch funktioniert auch ohne Apple Health.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard()
    }

    @ViewBuilder
    private var connectButton: some View {
        if isConnecting {
            HStack(spacing: Spacing.tight) {
                ProgressView()
                Text("Serena liest deine Nächte …")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: Spacing.touch)
            .accessibilityElement(children: .combine)
        } else {
            Button(action: connect) {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .serenaPrimaryAction()
            .disabled(!isDemo && !isAvailable)
        }
    }

    // MARK: State

    /// Demo launches and the tour's practice page: no Health at all.
    private var isDemo: Bool { app.launch.isDemo || app.isSandbox || app.analysis.isDemo }

    private var isAvailable: Bool { app.analysis.health?.isAvailable ?? false }

    private var buttonTitle: String {
        if !isDemo && app.analysis.healthAsked { return "Nächte neu lesen" }
        return "Apple Health verbinden"
    }

    // MARK: Actions

    private func connect() {
        guard !isDemo else {
            app.sheet = nil
            app.toasts.show("In der Demo nutzt Serena Beispielnächte", symbol: "sparkles")
            return
        }
        isConnecting = true
        Task {
            await app.analysis.connectHealth()
            isConnecting = false
            // Only close this sheet – another one may have been opened meanwhile.
            if case .connectHealth? = app.sheet { app.sheet = nil }
            if app.analysis.hasNights {
                app.toasts.show("Apple Health ist verbunden", symbol: "heart.fill")
            } else {
                app.toasts.show("Noch keine Nächte in Apple Health", symbol: "moon.zzz")
            }
        }
    }
}

/// One line of "Was Serena liest".
private struct ConnectHealthItem: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let title: String
    let reason: String

    static let all: [ConnectHealthItem] = [
        ConnectHealthItem(id: "sleep", symbol: "bed.double.fill", color: Palette.accent, title: "Schlaf",
                          reason: "Wann du schläfst und deine Schlafphasen, von jeder Quelle – für Schlafwert, Schlafbedarf und Schlafschuld."),
        ConnectHealthItem(id: "heart", symbol: "heart.fill", color: Palette.heart, title: "Herzfrequenz und Ruhepuls",
                          reason: "Dein Puls im Schlaf und wie weit er unter deinen Tageswert sinkt (Herzfrequenz-Absenkung)."),
        ConnectHealthItem(id: "hrv", symbol: "waveform.path.ecg", color: Palette.hrv, title: "Herzfrequenzvariabilität (HRV)",
                          reason: "Wie fein dein Herzschlag im Schlaf schwankt – Serena vergleicht sie nur mit deinen eigenen Werten."),
        ConnectHealthItem(id: "breathing", symbol: "lungs.fill", color: Palette.breath, title: "Atemfrequenz und Atemstörungen",
                          reason: "Deine Atemfrequenz ist meist sehr stabil – Abweichungen von deinem Normalwert zeigt Serena an."),
        ConnectHealthItem(id: "oxygen", symbol: "drop.fill", color: Palette.oxygen, title: "Blutsauerstoff",
                          reason: "Für die Werte der Nacht im Detail."),
        ConnectHealthItem(id: "activity", symbol: "figure.run", color: Palette.awake, title: "Training, Schritte und aktive Energie",
                          reason: "Nach einem anstrengenden Tag braucht dein Körper mehr Schlaf."),
        ConnectHealthItem(id: "daylight", symbol: "sun.max.fill", color: Palette.temperature, title: "Zeit im Tageslicht",
                          reason: "Licht am Tag stellt deine innere Uhr."),
        ConnectHealthItem(id: "mindful", symbol: "brain.head.profile", color: Palette.rem, title: "Achtsamkeitsminuten",
                          reason: "Damit Serena zeigt, ob Entspannung am Abend deinen Schlaf verändert."),
        ConnectHealthItem(id: "intake", symbol: "cup.and.saucer.fill", color: Palette.core, title: "Koffein und Alkohol",
                          reason: "Wenn du sie in Apple Health einträgst, zeigt Serena, wie sie deinen Schlaf beeinflussen."),
    ]
}

/// A line of "Was Serena liest": the kind's symbol, what it is and what Serena uses it for.
private struct ConnectHealthItemRow: View {
    let item: ConnectHealthItem
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 26

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            Image(systemName: item.symbol)
                .font(.body)
                .foregroundStyle(item.color)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                Text(item.reason)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ConnectHealthNote: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard(raised: true)
        .accessibilityElement(children: .combine)
    }
}
