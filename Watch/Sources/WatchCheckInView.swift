import SwiftUI
import SwiftData
import SerenaCore

/// The quick morning check-in on the wrist: how you slept, how fit you feel, and a few tags (Core's titles and
/// Core's list of quick tags, `NightTag.quickCheckInIDs`). Opened from the home list – the "Wie hast du
/// geschlafen?" row right under the score while the night isn't rated, or the "Morgen-Check-in" link; no sheet
/// covers the score after the alarm any more (`isSheet` stays for a caller that presents it). Reads and writes the
/// diary night of the wake day (`SerenaStore.diaryNight` / `checkIn`, the record that holds the night's times), so a
/// nap or a second copy of the night never takes the answers.
///
/// When the Buddy's morning question for this night is about one of the quick tags (`WatchModel.checkInQuestion`),
/// the check-in asks it itself, the same rule as on the iPhone: its tag comes first in "Am Abend davor",
/// highlighted with „Heute fragt Serena“ – one row, not a card of its own. On "Fertig" the tag chosen is the answer
/// „Ja“ (saved with the check-in); left off, a check-in with a rating or the energy settles the question without an
/// answer, never as „Nein“ (`WatchModel.checkInSaved`).
struct WatchCheckInView: View {
    let wakeDay: String
    var isSheet = false

    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var quality = 0
    @State private var energy = 0
    @State private var tags: Set<String> = []
    @State private var loaded = false
    @State private var saves = 0
    /// The last save failed: the input stays, the button offers to save again.
    @State private var saveFailed = false
    /// The Buddy's question asked here. Fixed when the check-in opens, so its row never goes away while you fill
    /// it in.
    @State private var question: BuddyBrief.Question?

    static let qualityWords = ["Sehr schlecht", "Schlecht", "Okay", "Gut", "Sehr gut"]
    static let energyWords = ["Erschöpft", "Müde", "Okay", "Wach", "Voller Energie"]

    var body: some View {
        List {
            Section {
                Text(dayTitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .listRowBackground(Color.clear)
            }
            Section("Wie hast du geschlafen?") {
                WatchRatingRow(value: $quality, symbol: "moon.fill", color: Palette.accent, words: Self.qualityWords)
            }
            Section("Wie fit fühlst du dich?") {
                WatchRatingRow(value: $energy, symbol: "bolt.fill", color: Palette.accent, words: Self.energyWords)
            }
            Section("Am Abend davor") {
                if let question, let tag = NightTag.named(question.id) {
                    WatchQuestionTagRow(question: question, tag: tag, isOn: binding(for: tag.id))
                }
                ForEach(otherQuickTags, id: \.id) { tag in
                    Toggle(isOn: binding(for: tag.id)) {
                        Label(tag.title, systemImage: tag.symbol)
                    }
                    .tint(Palette.accent)
                }
            }
            Section {
                if saveFailed {
                    Text(BuddyCopy.saveFailed)
                        .font(.footnote)
                        .foregroundStyle(Palette.warningText)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
                Button {
                    save()
                } label: {
                    Label(saveFailed ? BuddyCopy.saveRetry : "Fertig",
                          systemImage: saveFailed ? "arrow.clockwise" : "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.actionFill)
                .foregroundStyle(Palette.actionForeground)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Check-in")
        // No container background: the system black stays (calm at night, OLED).
        .modifier(WatchCancelToolbar(isShown: isSheet) { dismiss() })
        .sensoryFeedback(.success, trigger: saves)
        .onAppear(perform: load)
    }

    /// The tags worth a tap in the morning (`NightTag.quickCheckInIDs`); everything else stays on the iPhone.
    private static var quickTagIDs: [String] { NightTag.quickCheckInIDs }

    /// The quick tags but the question's, which has its own highlighted row first.
    private var otherQuickTags: [NightTag] {
        Self.quickTagIDs.filter { $0 != question?.id }.compactMap { NightTag.named($0) }
    }

    /// "Letzte Nacht" or "Nacht auf Mo., 21. Dez.".
    private var dayTitle: String {
        wakeDay == model.clock.day(model.now)
            ? "Letzte Nacht"
            : "Nacht auf " + SerenaFormat.dayTitle(wakeDay, clock: model.clock)
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { tags.contains(id) }, set: { isOn in
            if isOn { tags.insert(id) } else { tags.remove(id) }
        })
    }

    /// The answers already given for the diary night of the wake day (all its records by the diary rule), and the
    /// Buddy's question for it, if it is one of the quick tags.
    private func load() {
        guard !loaded else { return }
        loaded = true
        if let night = model.store.diaryNight(wakeDay: wakeDay) {
            quality = night.quality ?? 0
            energy = night.energy ?? 0
            tags = Set(night.tags)
        }
        question = model.checkInQuestion(wakeDay: wakeDay)
    }

    /// Saves into the record that holds the night's times. The success haptic, the sign for the iPhone and closing
    /// only follow a confirmed save; a failed one keeps the input and offers to save again.
    private func save() {
        // Tags that aren't offered here stay as they are.
        let existing = model.store.diaryNight(wakeDay: wakeDay)?.tags ?? []
        let kept = existing.filter { !Self.quickTagIDs.contains($0) }
        let chosen = Self.quickTagIDs.filter { tags.contains($0) }
        let saved = model.store.checkIn(wakeDay: wakeDay, quality: quality > 0 ? quality : nil,
                                        energy: energy > 0 ? energy : nil, tags: kept + chosen)
        guard saved else {
            saveFailed = true
            return
        }
        saveFailed = false
        saves += 1
        if let question {
            // Only after the confirmed save: the tag chosen is „Ja“, a rated check-in without it settles the question.
            model.checkInSaved(asking: question, tagged: tags.contains(question.id), rated: quality > 0 || energy > 0)
        }
        model.checkedIn(wakeDay)
        dismiss()
    }
}

/// Five large taps (1–5) with the chosen word below.
struct WatchRatingRow: View {
    @Binding var value: Int
    let symbol: String
    let color: Color
    let words: [String]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { level in
                    Button {
                        value = value == level ? 0 : level
                    } label: {
                        Image(systemName: symbol)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(level <= value ? color : Palette.controlBorder)
                            .frame(maxWidth: .infinity, minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words[level - 1])
                    .accessibilityAddTraits(level == value ? .isSelected : [])
                }
            }
            Text(value > 0 ? words[value - 1] : "Tippe zum Bewerten")
                .font(.footnote)
                .foregroundStyle(value > 0 ? Palette.textPrimary : Palette.textSecondary)
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// "Abbrechen" in the toolbar, only when the check-in was opened as a sheet (pushed, it has the back button).
struct WatchCancelToolbar: ViewModifier {
    let isShown: Bool
    let cancel: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isShown {
            content.toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark", action: cancel)
                }
            }
        } else {
            content
        }
    }
}
