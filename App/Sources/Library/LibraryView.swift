import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// The Library tab ("Bibliothek"): programs, guides, sounds, routines and short articles – plus making new
/// ones with an AI of your choice and importing them.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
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
            VStack(alignment: .leading, spacing: 18) {
                LibraryFilterChips(selection: $filter)
                if app.player.isPlaying {
                    LibraryNowPlayingBar { showPlayer = true }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if nothingFound {
                    ContentUnavailableView("Nichts gefunden", systemImage: "magnifyingglass",
                                           description: Text("Versuch es mit einem anderen Wort."))
                        .padding(.top, 40)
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
                if shows(.routines), !isSearching || !routines.isEmpty {
                    LibraryRoutinesSection(routines: isSearching ? routines : routineRecords)
                }
                if shows(.learn), !articles.isEmpty {
                    LibraryLearnSection(articles: articles)
                }
                if !isSearching, filter == .all || filter == .programs || filter == .guides {
                    createSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
            .animation(.snappy, value: filter)
            .animation(.snappy, value: app.player.isPlaying)
        }
        .scrollDismissesKeyboard(.interactively)
        .serenaScreen()
        .navigationTitle("Bibliothek")
        .searchable(text: $search, prompt: "Programme, Anleitungen, Wissen")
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
        VStack(alignment: .leading, spacing: 12) {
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
                            Divider().overlay(Palette.hairline)
                        }
                    }
                }
                .serenaCard(padding: 14)
            }
        }
        .librarySection()
    }

    private func guidesSection(_ items: [LibraryGuideItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Anleitungen", subtitle: "Zum Zuhören – mit Atemübungen, Pausen und ruhigem Hintergrund")
            VStack(spacing: 0) {
                ForEach(items) { item in
                    LibraryGuideRow(item: item, isPlaying: isPlaying(item),
                                    onPlay: { play(item.guide) },
                                    onFavorite: { toggleFavorite(item) },
                                    onDelete: { pendingGuideDelete = item.record })
                    if item.id != items.last?.id {
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
            .serenaCard(padding: 14)
        }
        .librarySection()
    }

    private var createSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Eigene Inhalte", subtitle: "Lass dir ein Programm oder eine Anleitung schreiben und importiere sie")
            HStack(spacing: 12) {
                LibraryCreateCard(symbol: "sparkles", title: "Mit KI erstellen",
                                  subtitle: "Prompt kopieren und in einer KI deiner Wahl verwenden", tint: Palette.rem) {
                    app.sheet = .aiPrompt
                }
                LibraryCreateCard(symbol: "square.and.arrow.down", title: "Importieren",
                                  subtitle: "Eine CSV-Datei aus der Antwort übernehmen", tint: Palette.moon) {
                    app.sheet = .importData
                }
            }
        }
        .librarySection()
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Neue Routine", systemImage: "checklist") { app.sheet = .routineEditor(nil) }
                Button("Mit KI erstellen", systemImage: "sparkles") { app.sheet = .aiPrompt }
                Button("Importieren", systemImage: "square.and.arrow.down") { app.sheet = .importData }
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Hinzufügen")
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

/// A card that starts something new ("Mit KI erstellen", "Importieren").
struct LibraryCreateCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                LibrarySymbolTile(symbol: symbol, tint: tint, size: 38)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Palette.card, in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
