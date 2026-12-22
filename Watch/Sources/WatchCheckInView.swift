import SwiftUI
import SwiftData
import SerenaCore

/// The quick morning check-in on the wrist: how you slept, how fit you feel, and a few tags (Core's titles).
/// Opened from the home list or, as a sheet, after the alarm was stopped.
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

    /// The tags worth a tap in the morning; everything else stays on the iPhone.
    static let quickTagIDs = ["caffeine_late", "alcohol", "late_meal", "late_workout", "stress", "worry", "screens_late",
                              "noise"]
    static let qualityWords = ["Sehr schlecht", "Schlecht", "Okay", "Gut", "Sehr gut"]
    static let energyWords = ["Erschöpft", "Müde", "Okay", "Wach", "Voller Energie"]

    var body: some View {
        List {
            Section {
                Text(dayTitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .listRowBackground(Color.clear)
            }
            Section("Wie hast du geschlafen?") {
                WatchRatingRow(value: $quality, symbol: "moon.fill", color: Palette.moon, words: Self.qualityWords)
            }
            Section("Wie fit fühlst du dich?") {
                WatchRatingRow(value: $energy, symbol: "bolt.fill", color: Palette.temperature, words: Self.energyWords)
            }
            Section("Am Abend davor") {
                ForEach(quickTags, id: \.id) { tag in
                    Toggle(isOn: binding(for: tag.id)) {
                        Label(tag.title, systemImage: tag.symbol)
                    }
                    .tint(Palette.moon)
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    Label("Fertig", systemImage: "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.moon)
                .foregroundStyle(Color.black.opacity(0.85))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Check-in")
        .containerBackground(Palette.skyTop.gradient, for: .navigation)
        .modifier(WatchCancelToolbar(isShown: isSheet) { dismiss() })
        .sensoryFeedback(.success, trigger: saves)
        .onAppear(perform: load)
    }

    private var quickTags: [NightTag] { Self.quickTagIDs.compactMap { NightTag.named($0) } }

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

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let night = model.store.night(wakeDay: wakeDay) else { return }
        quality = night.quality
        energy = night.energy
        tags = Set(night.tags)
    }

    private func save() {
        // Tags that aren't offered here stay as they are.
        let existing = model.store.night(wakeDay: wakeDay)?.tags ?? []
        let kept = existing.filter { !Self.quickTagIDs.contains($0) }
        let chosen = Self.quickTagIDs.filter { tags.contains($0) }
        model.store.checkIn(wakeDay: wakeDay, quality: quality > 0 ? quality : nil, energy: energy > 0 ? energy : nil,
                            tags: kept + chosen)
        saves += 1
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
                            .foregroundStyle(level <= value ? color : Palette.inkSoft.opacity(0.45))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words[level - 1])
                    .accessibilityAddTraits(level == value ? .isSelected : [])
                }
            }
            Text(value > 0 ? words[value - 1] : "Tippe zum Bewerten")
                .font(.footnote)
                .foregroundStyle(value > 0 ? Palette.ink : Palette.inkSoft)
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
