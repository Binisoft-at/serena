import SwiftUI
import BinisoftKit
import SerenaCore

/// The morning check-in ("Morgen-Check-in"): how you slept (moon phases), how fit you feel, what happened
/// (tags) and a note. Quick and thumb-friendly; "Überspringen" closes without saving.
struct CheckInView: View {
    let wakeDay: String

    @Environment(AppModel.self) private var app
    @State private var quality: Int? = nil
    @State private var energy: Int? = nil
    @State private var tags: Set<String> = []
    @State private var customTags: [String] = []
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    CheckInScalePicker(title: "Wie hast du geschlafen?", options: CheckInScaleOption.quality,
                                       value: $quality)
                    CheckInScalePicker(title: "Wie fit fühlst du dich?", options: CheckInScaleOption.energy,
                                       value: $energy)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Was war los?")
                            .font(.headline)
                        CheckInTagPicker(selection: $tags, customTags: $customTags)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notiz")
                            .font(.headline)
                        TextField("Was dir zu dieser Nacht einfällt", text: $note, axis: .vertical)
                            .lineLimit(2...6)
                            .padding(12)
                            .background(Palette.card, in: .rect(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(16)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(SerenaBackground())
            .foregroundStyle(Palette.ink)
            .navigationTitle("Morgen-Check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Überspringen") {
                        app.sheet = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: save)
                        .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text("Speichern")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Palette.moon)
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .onAppear(perform: load)
        }
    }

    private var header: some View {
        let clock = app.analysis.clock
        let today = clock.day(Date())
        let night = app.analysis.night(wakeDay)
        return VStack(alignment: .leading, spacing: 4) {
            Text(SerenaFormat.relativeDay(wakeDay, today: today, clock: clock))
                .font(.title2.weight(.bold))
            if let night, let asleep = night.asleepMinutes {
                Text(summary(score: night.score?.score, asleep: asleep))
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .monospacedDigit()
            } else {
                Text("Wie war deine Nacht?")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(score: Int?, asleep: Double) -> String {
        let slept = "\(SerenaFormat.duration(asleep)) geschlafen"
        guard let score else { return slept }
        return "Schlafwert \(score) · " + slept
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let night = app.store.night(wakeDay: wakeDay) else { return }
        quality = night.quality > 0 ? min(5, night.quality) : nil
        energy = night.energy > 0 ? min(5, night.energy) : nil
        tags = Set(night.tags)
        customTags = night.tags.filter { NightTag.named($0) == nil }
        note = night.note
    }

    private func save() {
        let known = NightTag.all.map(\.id).filter { tags.contains($0) }
        let custom = customTags.filter { tags.contains($0) }
        app.store.checkIn(wakeDay: wakeDay, quality: quality ?? 0, energy: energy ?? 0, tags: known + custom,
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        app.sheet = nil
        app.toasts.show("Check-in gespeichert", symbol: "sun.max.fill")
    }
}

// MARK: - Rating scale

/// One step of a 1–5 scale.
struct CheckInScaleOption: Identifiable, Hashable {
    let value: Int
    let symbol: String
    let title: String

    var id: Int { value }

    /// Sleep quality as moon phases, from new to full moon.
    static let quality: [CheckInScaleOption] = [
        CheckInScaleOption(value: 1, symbol: "moonphase.new.moon", title: "Sehr schlecht"),
        CheckInScaleOption(value: 2, symbol: "moonphase.waxing.crescent", title: "Schlecht"),
        CheckInScaleOption(value: 3, symbol: "moonphase.first.quarter", title: "Okay"),
        CheckInScaleOption(value: 4, symbol: "moonphase.waxing.gibbous", title: "Gut"),
        CheckInScaleOption(value: 5, symbol: "moonphase.full.moon", title: "Sehr gut"),
    ]

    /// Morning energy as a filling battery.
    static let energy: [CheckInScaleOption] = [
        CheckInScaleOption(value: 1, symbol: "battery.0percent", title: "Erschöpft"),
        CheckInScaleOption(value: 2, symbol: "battery.25percent", title: "Müde"),
        CheckInScaleOption(value: 3, symbol: "battery.50percent", title: "Okay"),
        CheckInScaleOption(value: 4, symbol: "battery.75percent", title: "Wach"),
        CheckInScaleOption(value: 5, symbol: "battery.100percent", title: "Voller Energie"),
    ]
}

/// Five big buttons in a row; tapping the chosen one again clears it.
struct CheckInScalePicker: View {
    let title: String
    let options: [CheckInScaleOption]
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                Spacer()
                if let chosen = options.first(where: { $0.value == value }) {
                    Text(chosen.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.moon)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                ForEach(options) { option in
                    let selected = option.value == value
                    Button {
                        value = selected ? nil : option.value
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: option.symbol)
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(selected ? Palette.moon : Palette.inkSoft)
                                .frame(height: 32)
                            Text("\(option.value)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(selected ? Palette.ink : Palette.inkSoft)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(selected ? Palette.moon.opacity(0.18) : Palette.card,
                                    in: .rect(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(selected ? Palette.moon : Color.clear, lineWidth: 1.5)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(option.value) – \(option.title)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: value)
        }
    }
}

// MARK: - Tags

/// The night's tags as chips, grouped like the catalog ("Konsum", "Körper", …), plus your own.
struct CheckInTagPicker: View {
    @Binding var selection: Set<String>
    /// Ids of your own tags ("custom:…") and older ids the catalog doesn't know.
    @Binding var customTags: [String]
    @State private var newTag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Self.groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkSoft)
                        .accessibilityAddTraits(.isHeader)
                    CheckInChips {
                        ForEach(NightTag.all.filter { $0.group == group }) { tag in
                            chip(id: tag.id, title: tag.title, symbol: tag.symbol)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Eigene")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityAddTraits(.isHeader)
                if !customTags.isEmpty {
                    CheckInChips {
                        ForEach(customTags, id: \.self) { id in
                            chip(id: id, title: NightTag.title(of: id), symbol: "tag.fill")
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Eigener Tag", text: $newTag)
                        .submitLabel(.done)
                        .onSubmit(addTag)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Palette.card, in: .capsule)
                    Button(action: addTag) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Palette.moon)
                    }
                    .buttonStyle(.plain)
                    .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Tag hinzufügen")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(id: String, title: String, symbol: String) -> some View {
        let selected = selection.contains(id)
        return Button {
            if selected { selection.remove(id) } else { selection.insert(id) }
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .foregroundStyle(selected ? Palette.ink : Palette.inkSoft)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? Palette.moon.opacity(0.22) : Palette.card, in: .capsule)
                .overlay(Capsule().strokeBorder(selected ? Palette.moon : Palette.hairline, lineWidth: 1))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func addTag() {
        guard let id = NightTag.normalized(newTag) else { return }
        if NightTag.named(id) == nil, !customTags.contains(id) {
            customTags.append(id)
        }
        selection.insert(id)
        newTag = ""
    }

    /// The catalog's groups in their order.
    static var groups: [String] {
        var seen = Set<String>()
        return NightTag.all.map(\.group).filter { seen.insert($0).inserted }
    }
}

/// Chips in wrapping rows.
struct CheckInChips<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        let layout = CheckInFlowLayout(spacing: spacing)
        layout {
            content
        }
    }
}

/// Lays chips out in rows, wrapping to the next line when a row is full.
struct CheckInFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil))
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
