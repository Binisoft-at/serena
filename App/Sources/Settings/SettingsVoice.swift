import SwiftUI
import BinisoftKit
import SerenaCore

/// Settings → Audio-Anleitungen: the optional ElevenLabs API key. It is stored only through `SecureStore`
/// (iCloud Keychain) – never in `SerenaSettings`, the store or the app log. Demo launches and the tour
/// never read or write the Keychain.
struct SettingsVoiceSection: View {
    @Environment(AppModel.self) private var app
    @State private var draft = ""
    @State private var hasKey = false
    @State private var failed = false
    @State private var confirmRemove = false
    /// Optional ElevenLabs voice for guides that name no voice of their own (read by `SoundPlayer`).
    @AppStorage(SoundPlayer.defaultVoiceKey) private var voiceID = ""

    private static let keysPage = URL(string: "https://elevenlabs.io/app/settings/api-keys")

    var body: some View {
        Section {
            if isDemo {
                Text("In der Demo nicht verfügbar.")
                    .foregroundStyle(Palette.textSecondary)
            } else if hasKey {
                SettingsValueRow(title: "ElevenLabs-Schlüssel", value: "Gesichert")
                TextField("Stimmen-ID (leer: Apple-Stimme)", text: $voiceID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout.monospaced())
                Button("Schlüssel entfernen", role: .destructive) {
                    confirmRemove = true
                }
                .confirmationDialog("Schlüssel entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
                    Button("Entfernen", role: .destructive) { remove() }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Er wird aus deinem iCloud-Schlüsselbund gelöscht. Danach lesen Apple-Stimmen vor.")
                }
            } else {
                SecureField("ElevenLabs-API-Schlüssel", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { save() }
                Button("Schlüssel sichern") { save() }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if failed {
                    Text("Der Schlüssel konnte nicht gesichert werden. Versuch es bitte noch einmal.")
                        .font(.caption)
                        .foregroundStyle(Palette.errorText)
                }
                if let page = Self.keysPage {
                    Link(destination: page) {
                        Label("Schlüssel bei ElevenLabs holen", systemImage: "arrow.up.right.square")
                    }
                }
            }
        } header: {
            Text("Audio-Anleitungen")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Freiwillig. Ohne Schlüssel lesen Apple-Stimmen deine Anleitungen vor; mit deinem eigenen ElevenLabs-Schlüssel und einer Stimmen-ID aus deiner ElevenLabs-Stimmenbibliothek klingen sie natürlicher. Der Schlüssel liegt nur in deinem iCloud-Schlüsselbund – nicht in Serenas Daten, nicht in den Einstellungen und nicht im Protokoll.")
                .foregroundStyle(Palette.textSecondary)
        }
        .onAppear {
            guard !isDemo else { return }
            hasKey = SecureStore.elevenLabsKey != nil
        }
    }

    private var isDemo: Bool { app.isSandbox || app.launch.isDemo }

    private func save() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isDemo, !key.isEmpty else { return }
        if SecureStore.setElevenLabsKey(key) {
            draft = ""
            failed = false
            hasKey = true
            AppLog.info("ElevenLabs key saved in the Keychain", category: "settings")
        } else {
            failed = true
            AppLog.warning("ElevenLabs key not saved in the Keychain", category: "settings")
        }
    }

    private func remove() {
        guard !isDemo else { return }
        SecureStore.setElevenLabsKey(nil)
        hasKey = false
        AppLog.info("ElevenLabs key removed from the Keychain", category: "settings")
    }
}
