#if os(iOS)
import SwiftUI
import UIKit
import SerenaCore

/// Settings → Hera: the switch "An Hera liefern" (`SerenaSettings.heraDeliver`, synced, on by default) and
/// this device's status line (`HeraDelivery.statusText` – also the calm note while Hera isn't set up on this
/// device yet, `HeraDelivery.heraMissing`). Same shape as the Thalia section; docs/HERA.md. The footer names what
/// the files hold; on the iPhone that includes the morning's wake-up and the next alarm (wake.json).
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
            Text(UIDevice.current.userInterfaceIdiom == .phone ? Self.phoneFooter : Self.footer)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private static let footer = "Ist Hera auf diesem Gerät eingerichtet, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein Schlafkonto der letzten zwei Monate in einer Datei auf diesem Gerät ab. Hera kann diese Werte für deine Erholung verwenden. Die Datei verlässt dieses Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie."
    /// The iPhone also writes wake.json (`HeraDelivery`, `WakeService`): times and what told Serena (`by`), never
    /// an Apple Health value.
    private static let phoneFooter = "Ist Hera auf diesem Gerät eingerichtet, legt Serena deinen Schlafwert, deinen Schlafbedarf und dein Schlafkonto der letzten zwei Monate sowie, wann du heute aufgewacht bist, woran Serena das bemerkt hat und wann dein nächster Wecker klingelt (keine Werte aus Apple Health), in Dateien auf diesem Gerät ab. Hera kann diese Werte für deine Erholung und ihre Morgen-Mitteilung verwenden. Die Dateien verlassen dieses Gerät nicht – kein iCloud, kein Backup. Ausschalten löscht sie."
}
#endif
