import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// The Routine tab ("Routine"): your evening routine on top, then your own routines, programs, guides, sounds
/// and short articles – plus making new ones with an AI of your choice and importing them.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Program> { $0.deletedAt == nil }, sort: \Program.sortOrder) private var programRecords: [Program]
    @Query(filter: #Predicate<Guide> { $0.deletedAt == nil }, sort: \Guide.sortOrder) private var guideRecords: [Guide]
    @Query(filter: #Predicate<Routine> { $0.deletedAt == nil }, sort: \Routine.sortOrder) private var routineRecords: [Routine]
    @State private var filter: LibraryFilter = .all
    @State private var search = ""
    @State private var showPlayer = false
    @State private var pendingGuideDelete: Guide? = nil

    init() {}

    var body: some View {
        let programs = LibraryPrograms.items(programRecords)
        let active = LibraryPrograms.active(programs)
        let shownPrograms = programs.filter { matches($0.program.title, $0.program.summary, $0.program.category.title) }
        let guides = LibraryGuides.items(guideRecords)
            .filter { matches($0.guide.title, $0.guide.kind.title, $0.guide.ambience.title) }
        let sounds = GuideAmbience.playable.filter { matches($0.title) }
        let routines = routineRecords.filter { matches($0.title, $0.steps.joined(separator: " ")) }
        let articles = LibraryLearn.all.filter { matches(([$0.title, $0.summary] + $0.paragraphs).joined(separator: " ")) }
        let isSearching = !search.trimmingCharacters(in: .whitespaces).isEmpty
        let nothingFound = isSearching && shownPrograms.isEmpty && guides.isEmpty && sounds.isEmpty
            && routines.isEmpty && articles.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                Group {
                    if !isSearching {
                        EveningRoutineSummaryCard()
                    }
                    if app.player.isPlaying {
                        LibraryNowPlayingBar { showPlayer = true }
                            .transition(reduceMotion ? AnyTransition.opacity
                                    : AnyTransition.move(edge: .top).combined(with: .opacity))
                    }
                    LibraryFilterChips(selection: $filter)
                    if nothingFound {
                        ContentUnavailableView("Nichts gefunden", systemImage: "magnifyingglass",
                                               description: Text("Versuch es mit einem anderen Wort."))
                            .padding(.top, Spacing.section)
                    }
                }
                Group {
                    if shows(.routines), !isSearching || !routines.isEmpty {
                        LibraryRoutinesSection(routines: isSearching ? routines : routineRecords)
                    }
                    if shows(.programs), !shownPrograms.isEmpty {
                        programsSection(shownPrograms, active: isSearching ? nil : active)
                    }
                    if shows(.guides), !guides.isEmpty {
                        guidesSection(guides)
                    }
                    if shows(.sounds), !sounds.isEmpty {
                        LibrarySoundsSection(sounds: sounds)
                    }
                    if shows(.learn), !articles.isEmpty {
                        LibraryLearnSection(articles: articles)
                    }
                    if !isSearching, filter == .all || filter == .programs || filter == .guides {
                        createSection
                    }
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.tight)
            .padding(.bottom, Spacing.section + Spacing.tight)
            .animation(reduceMotion ? nil : Animation.snappy(duration: Motion.standard), value: filter)
            .animation(reduceMotion ? nil : Animation.snappy(duration: Motion.standard), value: app.player.isPlaying)
        }
        .scrollDismissesKeyboard(.interactively)
        .serenaScreen()
        .navigationTitle("Routine")
        .searchable(text: $search, prompt: "Routinen, Programme, Anleitungen, Wissen")
        .toolbar { toolbarItems }
        .navigationDestination(for: LibraryRoute.self) { route in
            switch route {
            case .program(let key):
                LibraryProgramDetailView(key: key)
            case .article(let id):
                LibraryArticleView(id: id)
            }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            LibraryPlayerView()
                .environment(app)
                .appearanceFromSettings()
        }
        .confirmationDialog("Anleitung löschen?", isPresented: confirmsGuideDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { deletePendingGuide() }
            Button("Abbrechen", role: .cancel) { pendingGuideDelete = nil }
        }
    }

    private var confirmsGuideDelete: Binding<Bool> {
        Binding(get: { pendingGuideDelete != nil },
                set: { shown in if !shown { pendingGuideDelete = nil } })
    }

    private func deletePendingGuide() {
        if let record = pendingGuideDelete {
            if app.player.guideKey == record.key { app.player.stop() }
            app.store.trash(record)
            app.toasts.show("Anleitung gelöscht", symbol: "trash")
        }
        pendingGuideDelete = nil
    }

    // MARK: Sections

    private func programsSection(_ items: [LibraryProgramItem], active: LibraryProgramItem?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Programme", subtitle: "Ein paar Wochen, ein Ziel, jeden Tag ein kleiner Schritt")
            if let active {
                LibraryActiveProgramCard(item: active) { guide in
                    play(guide)
                }
            }
            let others = items.filter { $0.id != active?.id }
            if !others.isEmpty {
                VStack(spacing: 0) {
                    ForEach(others) { item in
                        LibraryProgramRow(item: item)
                        if item.id != others.last?.id {
                            Divider().overlay(Palette.divider)
                        }
                    }
                }
                .serenaCard(padding: Spacing.item + 4)
            }
        }
        .librarySection()
    }

    private func guidesSection(_ items: [LibraryGuideItem]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Anleitungen", subtitle: "Zum Zuhören – mit Atemübungen, Pausen und ruhigem Hintergrund")
            VStack(spacing: 0) {
                ForEach(items) { item in
                    LibraryGuideRow(item: item, isPlaying: isPlaying(item),
                                    onPlay: { play(item.guide) },
                                    onFavorite: { toggleFavorite(item) },
                                    onDelete: { pendingGuideDelete = item.record })
                    if item.id != items.last?.id {
                        Divider().overlay(Palette.divider)
                    }
                }
            }
            .serenaCard(padding: Spacing.item + 4)
        }
        .librarySection()
    }

    private var createSection: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Eigene Inhalte", subtitle: "Lass dir ein Programm oder eine Anleitung schreiben und importiere sie")
            LibraryCreateCards(
                onPrompt: { app.sheet = .aiPrompt },
                onImport: { app.sheet = .importData }
            )
        }
        .librarySection()
    }

    /// Settings on the leading side, as on every tab. Creating lives in the sections ("Neue Routine",
    /// "Eigene Inhalte"); the "+" is only on "Heute".
    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                app.sheet = .settings
            } label: {
                Label("Einstellungen", systemImage: "gearshape")
            }
        }
    }

    // MARK: Helpers

    private func shows(_ section: LibraryFilter) -> Bool {
        filter == .all || filter == section
    }

    private func matches(_ fields: String...) -> Bool {
        LibrarySearch.matches(search, fields)
    }

    private func isPlaying(_ item: LibraryGuideItem) -> Bool {
        app.player.isPlaying && app.player.guideKey == item.id
    }

    private func toggleFavorite(_ item: LibraryGuideItem) {
        guard let record = item.record else { return }
        record.isFavorite.toggle()
        app.store.touch(record)
    }

    private func play(_ guide: SleepGuide) {
        app.player.play(guide: guide, allowNetwork: app.libraryAllowsNetwork)
        showPlayer = true
    }
}

/// "Mit KI erstellen" and "Importieren" side by side; stacked at accessibility text sizes.
struct LibraryCreateCards: View {
    let onPrompt: () -> Void
    let onImport: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.item))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.item))
        layout {
            LibraryCreateCard(symbol: "sparkles", title: "Mit KI erstellen",
                              subtitle: "Prompt kopieren und in einer KI deiner Wahl verwenden", tint: Palette.accent,
                              action: onPrompt)
            LibraryCreateCard(symbol: "square.and.arrow.down", title: "Importieren",
                              subtitle: "Eine CSV-Datei aus der Antwort übernehmen", tint: Palette.accent,
                              action: onImport)
        }
    }
}

/// A card that starts something new ("Mit KI erstellen", "Importieren").
struct LibraryCreateCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                LibrarySymbolTile(symbol: symbol, tint: tint, size: 40)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.item + 4)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.divider, lineWidth: 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
