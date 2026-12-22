import SwiftUI
import BinisoftKit
import SerenaCore

extension Notification.Name {
    /// Posted on the main actor right after a sleep note was confirmed saved; `object` is the wake day
    /// (String). For a quiet confirmation on the Heute card ("Ansehen", the Buddy's single save gesture by day);
    /// nothing else relies on it.
    static let serenaSleepNoteSaved = Notification.Name("at.binisoft.serena.sleepNoteSaved")
}

/// "Schlafnotiz hinzufügen": a note and, if you like, tags for one night – quick, without a rating and without
/// any Buddy conversation first. It starts from the diary night of the wake day (`SerenaStore.diaryNight`) and
/// saves into the record that holds its times (`SerenaStore.saveNote`), so the rating and energy stay; a day
/// without a diary record gets one without times (never Apple Health's times). "Deine Schlafnotiz ist
/// gespeichert." only after the store confirmed the save; otherwise the sheet stays with the input and
/// "Erneut speichern".
struct SleepNoteView: View {
    let wakeDay: String

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var note = ""
    @State private var tags: Set<String> = []
    @State private var customTags: [String] = []
    @State private var showsTags = false
    /// What the night had when the sheet opened, to tell whether there is anything to save.
    @State private var original = Snapshot(note: "", tags: [])
    @State private var loaded = false
    @State private var saveFailed = false
    /// „Abbrechen“ with a typed note or changed tags asks first.
    @State private var confirmsDiscard = false

    /// The note and the tags as they would be saved.
    private struct Snapshot: Equatable {
        var note: String
        var tags: [String]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    DiaryNightHeader(wakeDay: wakeDay, today: clock.day(app.now), clock: clock)
                    DiaryNoteField(text: $note, lines: 4...12)
                    tagSection
                }
                .padding(Spacing.page)
                .padding(.bottom, Spacing.item)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background)
            .foregroundStyle(Palette.textPrimary)
            .navigationTitle("Schlafnotiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        if hasChanges {
                            confirmsDiscard = true
                        } else {
                            app.sheet = nil
                        }
                    }
                    .confirmationDialog("Notiz verwerfen?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                        Button("Verwerfen", role: .destructive) {
                            app.sheet = nil
                        }
                        Button("Weiter bearbeiten", role: .cancel) {}
                    } message: {
                        Text("Was du geschrieben oder ausgewählt hast, wird nicht gespeichert.")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: save)
                        .fontWeight(.semibold)
                        .disabled(!hasChanges)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if saveFailed {
                    DiarySaveFailedNotice(retry: save)
                }
            }
            .onAppear(perform: load)
        }
        // Typed text never goes with a swipe down: „Abbrechen“ asks first.
        .interactiveDismissDisabled(hasChanges)
    }

    private var clock: DayClock { app.analysis.clock }

    /// Tags are optional: folded away unless the night already has some.
    private var tagSection: some View {
        DisclosureGroup(isExpanded: $showsTags) {
            CheckInTagPicker(selection: $tags, customTags: $customTags)
                .padding(.top, Spacing.item)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Was war los?")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Text(tags.isEmpty ? "Optional" : SerenaFormat.plural(tags.count, "Tag ausgewählt", "Tags ausgewählt"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
            .contentShape(.rect)
        }
        .tint(Palette.accent)
    }

    /// The tags in the catalog's order, then your own.
    private var selectedTags: [String] {
        NightTag.all.map(\.id).filter { tags.contains($0) } + customTags.filter { tags.contains($0) }
    }

    private var current: Snapshot {
        Snapshot(note: note.trimmingCharacters(in: .whitespacesAndNewlines), tags: selectedTags)
    }

    private var hasChanges: Bool { current != original }

    /// Fills the sheet from the diary night (all records of the wake day by the one rule).
    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let night = app.store.diaryNight(wakeDay: wakeDay) else { return }
        note = night.note
        tags = Set(night.tags)
        customTags = night.tags.filter { NightTag.named($0) == nil }
        showsTags = !night.tags.isEmpty
        original = current
    }

    private func save() {
        let value = current
        guard value != original || saveFailed else { return }
        guard app.store.saveNote(wakeDay: wakeDay, note: value.note, tags: value.tags) else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: Motion.standard)) { saveFailed = true }
            DiarySaveFailedNotice.announce()
            return
        }
        saveFailed = false
        app.sheet = nil
        app.toasts.show(BuddyCopy.noteSaved, symbol: "note.text")
        NotificationCenter.default.post(name: .serenaSleepNoteSaved, object: wakeDay)
    }
}
