import SwiftUI
import SerenaCore

// Small helpers shared by the Settings screens (names start with "Settings" so they can't clash with
// other areas).

extension View {
    /// A grouped form on Serena's background with the accent for switches, pickers and buttons (Settings and
    /// its pages, the alarm details, the AI template). Rows get the card colour with `settingsRows()`.
    func settingsForm() -> some View {
        self
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .tint(Palette.accent)
    }

    /// The rows of a form section on the card colour. On a `Group` of sections it reaches every section.
    func settingsRows() -> some View {
        listRowBackground(Palette.surface)
    }
}

extension SettingsStore {
    /// A binding to one field of `SerenaSettings` that saves and syncs through `update(_:)`.
    func settingsFormBinding<Value>(_ keyPath: WritableKeyPath<SerenaSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.value[keyPath: keyPath] },
            set: { newValue in self.update { $0[keyPath: keyPath] = newValue } }
        )
    }
}

/// German texts for values in Settings ("9 min", "14 Tage"). The alarm values live with the Wecker tab
/// (`AlarmsText`).
enum SettingsText {
    /// 1 → "1 Tag", 14 → "14 Tage".
    static func days(_ days: Int) -> String {
        days == 1 ? "1 Tag" : "\(days) Tage"
    }

    /// 9 → "9 min".
    static func minutes(_ minutes: Int) -> String {
        "\(minutes) min"
    }
}

/// "Schlafziel ··· 8 h" – a title with its value on the right (stepper labels, read-only values). The value is
/// in `Palette.textSecondary` (4.5:1 on the row; the system's grey is lighter). At the accessibility text
/// sizes the value moves under the title.
struct SettingsValueRow: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    valueText
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                    Spacer(minLength: Spacing.tight)
                    valueText
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var valueText: some View {
        Text(value)
            .foregroundStyle(Palette.textSecondary)
            .monospacedDigit()
    }
}
