import SwiftUI
import BinisoftKit
import SerenaCore

/// Explains what Serena reads from Apple Health and why, that it stays on this iPhone, then asks for
/// access (`AnalysisStore.connectHealth()`: the permission sheet, then up to 90 days of history).
/// Demo launches and the tour's practice page never touch Health: there the button only explains that
/// the demo runs on sample nights.
struct ConnectHealthView: View {
    @Environment(AppModel.self) private var app
    @State private var isConnecting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .serenaScreen()
            .safeAreaInset(edge: .bottom) {
                connectButton
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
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
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 44))
                .foregroundStyle(Palette.heart)
                .accessibilityHidden(true)
            Text("Serena und Apple Health")
                .font(.title2.weight(.semibold))
            Text("Deine Apple Watch misst in der Nacht, wie du schläfst und wie sich dein Körper erholt. Serena liest diese Werte, um deine Nächte zu bewerten, deine Erholung zu berechnen und deine Schlafenszeit zu planen.")
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var readList: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Was Serena liest")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(ConnectHealthItem.all) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol)
                        .font(.body)
                        .foregroundStyle(item.color)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                        Text(item.reason)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .serenaCard()
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Bleibt auf diesem iPhone")
                    .font(.headline)
            } icon: {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(Palette.good)
            }
            Text("Was Serena aus Apple Health liest, bleibt auf diesem iPhone und wird nie mit iCloud synchronisiert. Mit iCloud synchronisiert Serena nur deine eigenen Einträge, etwa Schlaftagebuch, Routinen und Programme.")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Text("Serena schreibt derzeit nichts in Apple Health. Welche Werte Serena lesen darf, wählst du gleich selbst und kannst es jederzeit in der Health-App ändern. Serena nutzt, was da ist.")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard()
    }

    @ViewBuilder
    private var connectButton: some View {
        if isConnecting {
            HStack(spacing: 10) {
                ProgressView()
                Text("Serena liest deine Nächte …")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .accessibilityElement(children: .combine)
        } else {
            Button(action: connect) {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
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
        ConnectHealthItem(id: "sleep", symbol: "bed.double.fill", color: Palette.moon, title: "Schlaf",
                          reason: "Wann du schläfst und deine Schlafphasen, von jeder Quelle – für Schlafwert, Schlafbedarf und Schlafschuld."),
        ConnectHealthItem(id: "heart", symbol: "heart.fill", color: Palette.heart, title: "Herzfrequenz und Ruhepuls",
                          reason: "Wie weit dein Puls in der Nacht sinkt – für die Herzfrequenz-Absenkung und deinen Erholungswert."),
        ConnectHealthItem(id: "hrv", symbol: "waveform.path.ecg", color: Palette.hrv, title: "Herzfrequenzvariabilität (HRV)",
                          reason: "Das feinste Zeichen dafür, wie gut sich dein Körper über Nacht erholt hat."),
        ConnectHealthItem(id: "breathing", symbol: "lungs.fill", color: Palette.breath, title: "Atemfrequenz und Atemstörungen",
                          reason: "Deine Atemfrequenz ist meist sehr stabil – Abweichungen von deinem Normalwert zeigt Serena an."),
        ConnectHealthItem(id: "oxygen", symbol: "drop.fill", color: Palette.oxygen, title: "Blutsauerstoff",
                          reason: "Für die Werte der Nacht im Detail."),
        ConnectHealthItem(id: "temperature", symbol: "thermometer.medium", color: Palette.temperature,
                          title: "Handgelenkstemperatur",
                          reason: "Abweichungen von deinem Normalwert fließen in deinen Erholungswert ein."),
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

private struct ConnectHealthNote: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.moon)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .serenaCard(raised: true)
        .accessibilityElement(children: .combine)
    }
}
