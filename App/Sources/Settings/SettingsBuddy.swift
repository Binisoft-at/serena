import SwiftUI
import BinisoftKit
import SerenaCore

/// Settings › Buddy: „Buddy-Hinweise“ (Ausführlich, Kompakt by default, Leise – `SerenaSettings.buddyPresence`),
/// „Kurze Fragen“ (on by default, at most one a day; "Leise" doesn't turn them off, this switch does), the way to
/// allow muted questions again, and the weekday of the weekly report. All synced settings, ids and switches only –
/// no Health value.
struct SettingsBuddySection: View {
    @Environment(AppModel.self) private var app
    /// „Stummgeschaltete Fragen wieder erlauben“ was tapped: the confirmation shows in its place.
    @State private var unmuted = false

    var body: some View {
        let settings = app.settings
        Section {
            Picker("Buddy-Hinweise", selection: settings.settingsFormBinding(\.buddyPresence)) {
                ForEach(BuddyPresence.allCases, id: \.self) { presence in
                    Text(presence.title).tag(presence)
                }
            }
        } header: {
            Text("Buddy")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(BuddyCopy.presenceFooter)
                .foregroundStyle(Palette.textSecondary)
        }

        Section {
            Toggle(QuestionCopy.settingTitle, isOn: settings.settingsFormBinding(\.buddyQuestions))
            if unmuted {
                Label(QuestionCopy.unmuted, systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.textSecondary)
            } else if !settings.value.mutedQuestions.isEmpty {
                Button {
                    settings.update { $0.unmuteQuestions() }
                    unmuted = true
                } label: {
                    Text(QuestionCopy.unmuteAll)
                        .foregroundStyle(Palette.accent)
                }
            }
        } footer: {
            Text(QuestionCopy.settingFooter)
                .foregroundStyle(Palette.textSecondary)
        }

        Section {
            Picker("Wochenbericht am", selection: settings.settingsFormBinding(\.reportWeekday)) {
                ForEach(1...7, id: \.self) { weekday in
                    Text(ScheduleDay.weekdayNames[weekday - 1]).tag(weekday)
                }
            }
        } footer: {
            Text("An diesem Tag sagt dir der Buddy, dass dein Wochenbericht da ist. Den Bericht findest du jederzeit im Tab „Nächte“.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}
