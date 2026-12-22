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

/// German texts for values in Settings ("9 min", "1 min 30 s", "14 Tage").
enum SettingsText {
    /// 0 → "Aus", 45 → "45 s", 90 → "1 min 30 s", 120 → "2 min".
    static func seconds(_ seconds: Int) -> String {
        guard seconds > 0 else { return "Aus" }
        if seconds < 60 { return "\(seconds) s" }
        let minutes = seconds / 60
        let rest = seconds % 60
        return rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) s"
    }

    /// 1 → "1 Tag", 14 → "14 Tage".
    static func days(_ days: Int) -> String {
        days == 1 ? "1 Tag" : "\(days) Tage"
    }

    /// 9 → "9 min".
    static func minutes(_ minutes: Int) -> String {
        "\(minutes) min"
    }
}

/// Minutes after midnight ↔ a Date today, for time pickers.
enum SettingsTime {
    static func date(minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let value = ((minutes % 1440) + 1440) % 1440
        return calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: start)
            ?? start.addingTimeInterval(Double(value) * 60)
    }

    static func minutes(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// The alarm sounds to choose from (`SerenaSettings.alarmSound` holds the id).
struct SettingsAlarmSound: Identifiable, Hashable {
    let id: String
    let title: String

    static let all: [SettingsAlarmSound] = [
        SettingsAlarmSound(id: "dawn", title: "Morgendämmerung"),
        SettingsAlarmSound(id: "birds", title: "Vogelstimmen"),
        SettingsAlarmSound(id: "chimes", title: "Glockenspiel"),
        SettingsAlarmSound(id: "waves", title: "Meereswellen"),
        SettingsAlarmSound(id: "bowl", title: "Klangschale"),
    ]

    /// The list, plus the stored sound when it isn't one of them (set by a newer version).
    static func choices(current: String) -> [SettingsAlarmSound] {
        guard !current.isEmpty, !all.contains(where: { $0.id == current }) else { return all }
        return all + [SettingsAlarmSound(id: current, title: "Eigener Ton")]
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
