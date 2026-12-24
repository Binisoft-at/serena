import SwiftUI
import BinisoftKit
import SerenaCore

/// The morning check-in ("Morgen-Check-in"): how you slept (moon phases), how fit you feel, what happened
/// (tags) and a note. Quick and thumb-friendly; "Überspringen" closes without saving. It starts from the
/// diary night of the wake day (`SerenaStore.diaryNight`) and saves into the record that holds its times.
/// "Check-in gespeichert" only after the store confirmed the save; otherwise the input stays with
/// "Erneut speichern".
///
/// When the Buddy's morning question for this night is about one of the check-in's quick tags
/// (`NightTag.quickCheckInIDs`, all of them in the picker here), the check-in asks it itself: one highlighted tag
/// row „Heute fragt Serena“ above the others, never a second card (`BuddyQuestionService.checkInOffer`). The tag
/// chosen is the answer „Ja“; left off, a check-in with a rating or the energy settles the question without an
/// answer, as Core's rule for a check-in has it (`QuestionDrop.checkIn`) – it is never logged as „Nein“, and
/// Heute doesn't ask it again.
struct CheckInView: View {
    let wakeDay: String

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var quality: Int? = nil
    @State private var energy: Int? = nil
    @State private var tags: Set<String> = []
    @State private var customTags: [String] = []
    @State private var note = ""
    @State private var loaded = false
    @State private var saveFailed = false
    /// The Buddy's question asked here. Fixed once it shows, so the row never goes away while you fill it in.
    @State private var question: QuestionOffer? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    header
                    CheckInScalePicker(title: "Wie hast du geschlafen?", options: CheckInScaleOption.quality,
                                       value: $quality)
                    CheckInScalePicker(title: "Wie fit fühlst du dich?", options: CheckInScaleOption.energy,
                                       value: $energy)
                    VStack(alignment: .leading, spacing: Spacing.item) {
                        Text("Was war los?")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        if let question, let tag = NightTag.named(question.questionID) {
                            CheckInQuestionRow(offer: question, tag: tag, isOn: binding(for: tag.id))
                        }
                        // The question's tag stands only in its highlighted row.
                        CheckInTagPicker(selection: $tags, customTags: $customTags, hiddenTags: questionTags)
                    }
                    DiaryNoteField(text: $note)
                }
                .padding(Spacing.page)
                .padding(.bottom, Spacing.item)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background)
            .foregroundStyle(Palette.textPrimary)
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
                if saveFailed {
                    DiarySaveFailedNotice(retry: save)
                } else {
                    Button(action: save) {
                        Text("Speichern")
                            .frame(maxWidth: .infinity)
                    }
                    .serenaPrimaryAction()
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.tight)
                }
            }
            .onAppear(perform: load)
            // Opened before the first analysis was there (a launch into the check-in): the question can follow
            // once, as soon as the analysis is in.
            .onChange(of: app.analysis.revision) { _, _ in
                if loaded, question == nil { question = foldedQuestion() }
            }
        }
    }

    private var header: some View {
        let clock = app.analysis.clock
        let night = app.analysis.night(wakeDay)
        var detail = "Wie war deine Nacht?"
        if let night, let asleep = night.asleepMinutes {
            detail = Self.summary(score: night.score?.score, asleep: asleep)
        }
        return DiaryNightHeader(wakeDay: wakeDay, today: clock.day(app.now), clock: clock, detail: detail)
    }

    /// "Schlafwert 82 · 7 h 40 min geschlafen".
    private static func summary(score: Int?, asleep: Double) -> String {
        let slept = "\(SerenaFormat.duration(asleep)) geschlafen"
        guard let score else { return slept }
        return "Schlafwert \(score) · " + slept
    }

    /// Fills the form from the diary night (all records of the wake day by the one rule), and fixes the Buddy's
    /// question for it.
    private func load() {
        guard !loaded else { return }
        loaded = true
        if let night = app.store.diaryNight(wakeDay: wakeDay) {
            quality = night.qualityValue
            energy = (night.energy ?? 0) > 0 ? min(5, night.energy ?? 0) : nil
            tags = Set(night.tags)
            customTags = night.tags.filter { NightTag.named($0) == nil }
            note = night.note
        }
        question = foldedQuestion()
    }

    /// The Buddy's open morning question for this night when it is one of the quick tags and its tag isn't on the
    /// night yet (`BuddyQuestionService.checkInOffer`: today's night, morning and daytime only, never at night).
    /// nil otherwise – a question about something else stays the Heute card's.
    private func foldedQuestion() -> QuestionOffer? {
        let now = app.now
        guard let offer = app.buddyQuestions.checkInOffer(wakeDay: wakeDay, phase: app.sleepPhase(at: now), now: now),
              NightTag.named(offer.questionID) != nil, !tags.contains(offer.questionID) else { return nil }
        return offer
    }

    /// The question's tag, kept out of the picker's groups while its highlighted row shows it.
    private var questionTags: Set<String> {
        guard let question else { return [] }
        return [question.questionID]
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { tags.contains(id) }, set: { isOn in
            if isOn { tags.insert(id) } else { tags.remove(id) }
        })
    }

    private func save() {
        let known = NightTag.all.map(\.id).filter { tags.contains($0) }
        let custom = customTags.filter { tags.contains($0) }
        let saved = app.store.checkIn(wakeDay: wakeDay, quality: quality ?? 0, energy: energy ?? 0,
                                      tags: known + custom,
                                      note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        guard saved else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: Motion.standard)) { saveFailed = true }
            DiarySaveFailedNotice.announce()
            return
        }
        saveFailed = false
        recordAnswer()
        // A check-in saved in the morning is a sign of being up (iPhone; the rules drop one for an older night
        // or outside the morning). Only after the confirmed save, like the toast.
        app.wake.record(WakeSign(kind: .checkIn, at: Date(), wakeDay: wakeDay))
        app.sheet = nil
        app.toasts.show("Check-in gespeichert", symbol: "sun.max.fill")
    }

    /// After the confirmed save: the question's tag chosen is the answer „Ja“, through the Buddy's one answer path
    /// (`BuddyQuestionService.answer`; the tag is saved with the check-in already, so only the log learns of it).
    /// Left off, nothing is logged: a check-in with a rating or the energy settles the question (Core's drop rule),
    /// never as „Nein“; without either it stays open for the next check-in. Never a notification and never a
    /// wake-up sign of its own.
    private func recordAnswer() {
        guard let question, tags.contains(question.questionID) else { return }
        let phase = app.sleepPhase(at: app.now)
        // The answer's time is the tap; `app.now` may be a demo's pretend time, which only decides the phase.
        app.buddyQuestions.answer(.yes, to: question, phase: phase, now: Date())
    }
}

// MARK: - Shared parts of the diary sheets (check-in, night editor, sleep note)

/// How the diary sheets name a night.
enum DiaryDay {
    /// "Nacht auf Mittwoch, 23. Dezember" – SerenaFormat's fixed de_AT names, never a DateFormatter.
    /// Long ago: "Nacht auf den 23. Dezember 2025".
    static func nightTitle(_ wakeDay: String, today: String, clock: DayClock) -> String {
        if clock.daysBetween(wakeDay, today) > 300 {
            return "Nacht auf den " + SerenaFormat.relativeDay(wakeDay, today: today, clock: clock)
        }
        // Against a day two days later, relativeDay always writes the weekday form (never "Heute" or "Gestern").
        return "Nacht auf " + SerenaFormat.relativeDay(wakeDay, today: clock.day(wakeDay, adding: 2), clock: clock)
    }

    /// "Letzte Nacht" or "Vorletzte Nacht" for the two latest wake days, else nil.
    static func recency(_ wakeDay: String, today: String, clock: DayClock) -> String? {
        if wakeDay == today { return "Letzte Nacht" }
        if wakeDay == clock.day(today, adding: -1) { return "Vorletzte Nacht" }
        return nil
    }
}

/// The night a diary sheet is about: "Letzte Nacht" above "Nacht auf Mittwoch, 23. Dezember", and an optional
/// line below. One element for VoiceOver.
struct DiaryNightHeader: View {
    let wakeDay: String
    let today: String
    let clock: DayClock
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let recency = DiaryDay.recency(wakeDay, today: today, clock: clock) {
                Text(recency)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
            Text(DiaryDay.nightTitle(wakeDay, today: today, clock: clock))
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The night's note: a multi-line field that grows with its text, with a visible focus ring.
struct DiaryNoteField: View {
    @Binding var text: String
    var lines: ClosedRange<Int> = 2...6
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("Notiz")
                .font(.headline)
                .accessibilityHidden(true)
            TextField("Was dir zu dieser Nacht einfällt", text: $text, axis: .vertical)
                .lineLimit(lines)
                .focused($focused)
                .padding(Spacing.item)
                .frame(minHeight: Spacing.touch, alignment: .topLeading)
                .background(Palette.surface, in: shape)
                .overlay(shape.strokeBorder(focused ? Palette.focus : Palette.controlBorder, lineWidth: focused ? 2 : 1))
                .accessibilityLabel("Notiz")
        }
    }
}

/// A diary save that didn't go through: the input stays, one tap saves again. Shown at the bottom of the
/// sheet, so it is in view wherever the form is scrolled; VoiceOver hears it via `announce()`.
struct DiarySaveFailedNotice: View {
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            Label(BuddyCopy.saveFailed, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.errorText)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: retry) {
                Text(BuddyCopy.saveRetry)
                    .frame(maxWidth: .infinity)
            }
            .serenaPrimaryAction()
        }
        .padding(Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.tight)
    }

    /// Tells VoiceOver that saving failed and the input is still there.
    static func announce() {
        UIAccessibility.post(notification: .announcement, argument: BuddyCopy.saveFailed)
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

/// Five big buttons in a row (a list with titles at accessibility text sizes); tapping the chosen one again
/// clears it. Chosen: accent tint and a 2 pt accent outline (a check mark in the list), not colour alone.
struct CheckInScalePicker: View {
    let title: String
    let options: [CheckInScaleOption]
    @Binding var value: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(spacing: Spacing.tight))
            : AnyLayout(HStackLayout(spacing: Spacing.tight))
        VStack(alignment: .leading, spacing: Spacing.item) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                Spacer(minLength: Spacing.tight)
                if let chosen = options.first(where: { $0.value == value }), !isLarge {
                    Text(chosen.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            layout {
                ForEach(options) { option in
                    button(option, isLarge: isLarge)
                }
            }
            .sensoryFeedback(.selection, trigger: value)
        }
    }

    private func button(_ option: CheckInScaleOption, isLarge: Bool) -> some View {
        let selected = option.value == value
        let shape = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        return Button {
            value = selected ? nil : option.value
        } label: {
            Group {
                if isLarge {
                    HStack(spacing: Spacing.item) {
                        Image(systemName: option.symbol)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(selected ? Palette.accent : Palette.textSecondary)
                        Text("\(option.value) – \(option.title)")
                            .font(.body.weight(selected ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.accent)
                        }
                    }
                    .padding(.horizontal, Spacing.item)
                    .padding(.vertical, Spacing.tight)
                    .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: option.symbol)
                            .font(.title2.weight(.medium))
                            .foregroundStyle(selected ? Palette.accent : Palette.textSecondary)
                        Text("\(option.value)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(selected ? Palette.textPrimary : Palette.textSecondary)
                    }
                    .padding(.vertical, Spacing.tight)
                    .frame(maxWidth: .infinity, minHeight: 64)
                }
            }
            .background(selected ? Palette.accent.opacity(0.18) : Palette.surface, in: shape)
            .overlay(shape.strokeBorder(selected ? Palette.accent : Palette.controlBorder, lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.value) – \(option.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Tags

/// The night's tags as chips, grouped like the catalog ("Konsum", "Körper", …), plus your own. Used by the
/// check-in, the night editor and the sleep note.
struct CheckInTagPicker: View {
    @Binding var selection: Set<String>
    /// Ids of your own tags ("custom:…") and older ids the catalog doesn't know.
    @Binding var customTags: [String]
    /// Catalog tags shown elsewhere on the sheet (the check-in's question row), left out of their group here.
    var hiddenTags: Set<String> = []
    @State private var newTag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            ForEach(Self.groups, id: \.self) { group in
                let tags = NightTag.all.filter { $0.group == group && !hiddenTags.contains($0.id) }
                if !tags.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(group)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                        CheckInChips {
                            ForEach(tags) { tag in
                                chip(id: tag.id, title: tag.title, symbol: tag.symbol)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("Eigene")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                if !customTags.isEmpty {
                    CheckInChips {
                        ForEach(customTags, id: \.self) { id in
                            chip(id: id, title: NightTag.title(of: id), symbol: "tag.fill")
                        }
                    }
                }
                HStack(spacing: Spacing.tight) {
                    TextField("Eigener Tag", text: $newTag)
                        .submitLabel(.done)
                        .onSubmit(addTag)
                        .padding(.horizontal, Spacing.item)
                        .padding(.vertical, Spacing.tight)
                        .frame(minHeight: Spacing.touch)
                        .background(Palette.surface, in: .capsule)
                        .overlay(Capsule().strokeBorder(Palette.controlBorder, lineWidth: 1))
                    Button(action: addTag) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(canAdd ? Palette.accent : Palette.textSecondary)
                            .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAdd)
                    .accessibilityLabel("Tag hinzufügen")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var canAdd: Bool {
        !newTag.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func chip(id: String, title: String, symbol: String) -> some View {
        let selected = selection.contains(id)
        return CheckInTagChip(title: title, symbol: symbol, isSelected: selected) {
            if selected { selection.remove(id) } else { selection.insert(id) }
        }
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

/// A tag chip: tinted with a check mark when chosen (not by colour alone), at least 44 pt high.
private struct CheckInTagChip: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    var hint: String? = nil
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Label(title, systemImage: isSelected ? "checkmark" : symbol)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(Palette.textPrimary)
                .padding(.horizontal, Spacing.item)
                .padding(.vertical, Spacing.tight)
                .frame(minHeight: Spacing.touch)
                .background(isSelected ? Palette.accent.opacity(0.18) : Palette.surface, in: .capsule)
                .overlay(Capsule().strokeBorder(isSelected ? Palette.accent : Palette.controlBorder,
                                                lineWidth: isSelected ? 2 : 1))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The Buddy's morning question inside the check-in (`CheckInView`): „Heute fragt Serena“, the question, its tag
/// as the one highlighted chip and „Warum diese Frage?“ with the why-line. The chip chosen means „Ja“. A quiet
/// tinted box with an accent outline: no Buddy figure, no animation, no points.
private struct CheckInQuestionRow: View {
    let offer: QuestionOffer
    let tag: NightTag
    @Binding var isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        VStack(alignment: .leading, spacing: Spacing.tight) {
            VStack(alignment: .leading, spacing: 4) {
                CaptionLabel(title: QuestionCopy.checkInCaption, symbol: "questionmark.bubble", color: Palette.accent)
                Text(offer.text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.onSubtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(QuestionCopy.checkInCaption + ": " + offer.text)
            .accessibilityAddTraits(.isHeader)
            CheckInTagChip(title: tag.title, symbol: tag.symbol, isSelected: isOn,
                           hint: "Ausgewählt heißt die Antwort „Ja“.") {
                isOn.toggle()
            }
            DisclosureGroup {
                Text(offer.why)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } label: {
                Text(QuestionCopy.whyTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.accent)
            }
            .tint(Palette.accent)
        }
        .padding(Spacing.item)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.subtleSurface, in: shape)
        .overlay(shape.strokeBorder(Palette.accent, lineWidth: 1))
    }
}

/// Chips in wrapping rows.
struct CheckInChips<Content: View>: View {
    var spacing: CGFloat = Spacing.tight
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
