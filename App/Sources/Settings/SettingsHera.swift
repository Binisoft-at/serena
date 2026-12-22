#if os(iOS)
import SwiftUI
import SerenaCore

/// Settings → Hera: the switch "An Hera liefern" (`SerenaSettings.heraDeliver`, synced, on by default) and
/// this device's status line (`HeraDelivery.statusText`). Same shape as the Thalia section; docs/HERA.md.
struct SettingsHeraSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let hera = app.hera
        Section {
            Toggle("An Hera liefern", isOn: app.settings.settingsFormBinding(\.heraDeliver))
            if hera.isOn || !hera.canWrite {
                Text(hera.statusText)
                    .foregroundStyle(Palette.textSecondary)
            }
        } header: {
            Text("Hera")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Serena legt deinen Schlafwert, deinen Schlafbedarf und dein Schlafkonto der letzten zwei Monate in einer Datei auf diesem Gerät ab. Hera kann diese Werte für deine Erholung verwenden. Die Datei verlässt dieses Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}
#endif
