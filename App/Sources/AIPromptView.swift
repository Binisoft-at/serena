import SwiftUI
import BinisoftKit
import SerenaCore

/// "KI-Vorlage" (a sheet): one of SerenaCore's prompts for another AI – import my data, build me a
/// program, write me a guide – with the person's goals and wishes filled in, ready to copy or share.
/// The AI answers with Serena's CSV, which the import sheet previews. Serena itself sends nothing to an
/// AI in 1.0: no network here.
struct AIPromptView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var kind: AIPromptKind = .buildProgram
    @State private var answers = AIPromptAnswers()
    @State private var includesMyData = true
    /// The person's schedule, routines, programs and guides (read once when the sheet opens).
    @State private var library = AIPromptContext()
    @State private var copies = 0
    @State private var showsCopied = false
    @State private var didLoad = false

    var body: some View {
        let clock = app.analysis.clock
        let prompt = answers.prompt(for: kind, context: context(clock: clock), clock: clock)
        return NavigationStack {
            Form {
                Group {
                    kindSection
                    inputSections(clock: clock)
                    dataSection
                    previewSection(prompt: prompt, clock: clock)
                    actionSection(prompt: prompt)
                    stepsSection
                }
                .settingsRows()
            }
            .settingsForm()
            .navigationTitle("KI-Vorlage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { app.sheet = nil }
                }
            }
            .task { load() }
            .task(id: copies) {
                guard copies > 0 else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                showsCopied = false
            }
        }
        .sheetFrame(minWidth: 540, minHeight: 640)
    }

    // MARK: Kind

    private var kindSection: some View {
        Section {
            ForEach(AIPromptKind.allCases) { option in
                Button {
                    withAnimation(motion) { kind = option }
                } label: {
                    AIPromptKindRow(kind: option, isSelected: option == kind)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Was soll die KI tun?")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    // MARK: Inputs

    @ViewBuilder
    private func inputSections(clock: DayClock) -> some View {
        switch kind {
        case .importData:
            importInputs
        case .buildProgram:
            programInputs(clock: clock)
        case .writeGuide:
            guideInputs
        }
    }

    private var importInputs: some View {
        Section {
            Picker("Woher", selection: $answers.source) {
                ForEach(AIPromptSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            TextField("Notizen oder Tabelle einfügen (optional)", text: $answers.dataNotes, axis: .vertical)
                .lineLimit(3...8)
        } header: {
            Text("Deine Daten")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Du kannst deine Daten auch erst im Chat einfügen oder die Export-Datei dort anhängen.")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    @ViewBuilder
    private func programInputs(clock: DayClock) -> some View {
        Section {
            TextField("Was willst du ändern?", text: $answers.goals, axis: .vertical)
                .lineLimit(2...6)
            Stepper(value: $answers.programDays, in: 7...28) {
                SettingsValueRow(title: "Länge", value: SerenaFormat.plural(answers.programDays, "Tag", "Tage"))
            }
            Toggle("Startdatum festlegen", isOn: $answers.setsStart.animation(motion))
            if answers.setsStart {
                DatePicker("Start", selection: $answers.startDate, in: Calendar.current.startOfDay(for: Date())...,
                           displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "de_AT"))
            }
        } header: {
            Text("Dein Ziel")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(answers.setsStart ? "Das Programm beginnt an diesem Tag." : "Ohne Startdatum startest du das Programm in Serena, wann du willst.")
                .foregroundStyle(Palette.textSecondary)
        }
        Section {
            Toggle("Wunsch-Schlafenszeit", isOn: $answers.setsBedtime.animation(motion))
            if answers.setsBedtime {
                DatePicker("Schlafenszeit", selection: $answers.bedtime, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "de_AT"))
            }
            Toggle("Wunsch-Aufwachzeit", isOn: $answers.setsWake.animation(motion))
            if answers.setsWake {
                DatePicker("Aufwachzeit", selection: $answers.wake, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "de_AT"))
            }
        } header: {
            Text("Zeiten")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(includesMyData ? "Ohne Wunsch plant die KI von deinen üblichen Zeiten aus."
                                : "Ohne Wunsch und ohne deine Daten kennt die KI deine Zeiten nicht – schreib sie dann zu deinem Ziel.")
                .foregroundStyle(Palette.textSecondary)
        }
        Section {
            TextField("Was hält dich wach?", text: $answers.obstacles, axis: .vertical)
                .lineLimit(1...4)
            TextField("Arbeit, Schichten oder Reisen", text: $answers.lifestyle, axis: .vertical)
                .lineLimit(1...4)
        } header: {
            Text("Mehr über dich (optional)")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var guideInputs: some View {
        Section {
            TextField("Worum soll es gehen?", text: $answers.guideTopic, axis: .vertical)
                .lineLimit(2...5)
            Picker("Art", selection: $answers.guideKind) {
                ForEach(GuideKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            Stepper(value: $answers.guideMinutes, in: 2...45) {
                SettingsValueRow(title: "Länge", value: "\(answers.guideMinutes) min")
            }
            Picker("Hintergrund", selection: $answers.ambience) {
                ForEach(GuideAmbience.allCases, id: \.self) { ambience in
                    Text(ambience.title).tag(ambience)
                }
            }
            Picker("Stimme", selection: $answers.appleVoice) {
                Text("Deine Standardstimme").tag(false)
                Text("Apple-Stimme").tag(true)
            }
            TextField("Persönliches (optional)", text: $answers.guidePersonal, axis: .vertical)
                .lineLimit(1...4)
        } header: {
            Text("Deine Anleitung")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Serena liest die Anleitung mit Pausen, Atemrhythmus und Hintergrundklang vor.")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    /// Rows slide in and out – not with Reduce Motion.
    private var motion: Animation? { reduceMotion ? nil : .snappy }

    // MARK: Context

    private var dataSection: some View {
        Section {
            Toggle("Meine Daten mitschicken", isOn: $includesMyData)
            if kind != .importData {
                Picker("Sprache der Texte", selection: $answers.language) {
                    ForEach(AIPromptLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
            }
        } header: {
            Text("Im Prompt")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(includesMyData
                 ? "Dein Zeitplan, deine Routinen, Programme und Anleitungen kommen in den Prompt – so verwendet die KI deine Schlüssel wieder, und ein überarbeitetes Programm ersetzt das alte."
                 : "Der Prompt enthält nur das Format und die Regeln, keine Daten von dir.")
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private func context(clock: DayClock) -> AIPromptContext {
        let today = clock.day(Date())
        guard includesMyData else { return AIPromptContext(today: today) }
        var context = library
        context.today = today
        return context
    }

    /// Reads what the prompt may tell the AI and sets the time wishes to the usual schedule.
    private func load() {
        guard !didLoad else { return }
        didLoad = true
        let store = app.store
        let settings = app.settings.value
        let clock = app.analysis.clock
        library = AIPromptContext(today: clock.day(Date()), settings: settings,
                                  routines: store.routines().map(\.value),
                                  programs: store.programs().map { (key: $0.key, title: $0.title) },
                                  guides: store.guides().map { (key: $0.key, title: $0.title) })
        let tomorrow = clock.day(clock.day(Date()), adding: 1)
        let plan = settings.plan(wakeDay: tomorrow, clock: clock)
        let today = clock.day(Date())
        if let bedtime = clock.date(day: today, minutes: plan.bedtime) { answers.bedtime = bedtime }
        if let wake = clock.date(day: today, minutes: plan.wake) { answers.wake = wake }
    }

    // MARK: Preview and actions

    private func previewSection(prompt: String, clock: DayClock) -> some View {
        let extra = answers.appendix(for: kind, clock: clock)
        return Section {
            Text(prompt)
                .font(.caption.monospaced())
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(10)
                .textSelection(.enabled)
            if !extra.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Deine Angaben am Ende")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                    Text(extra)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            NavigationLink {
                AIPromptFullText(text: prompt)
            } label: {
                Label("Ganzen Prompt ansehen", systemImage: "doc.plaintext")
            }
        } header: {
            Text("Vorschau")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text(previewFooter)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    /// The language note (the language picker only shows when the AI writes titles and texts).
    private var previewFooter: String {
        let note = "Der Prompt ist auf Englisch – so halten sich KIs am genauesten an das Format."
        guard kind != .importData else { return note }
        return note + " Titel und Texte schreibt die KI in der Sprache, die du oben wählst."
    }

    private func actionSection(prompt: String) -> some View {
        Section {
            Button {
                Clipboard.copy(prompt)
                copies += 1
                showsCopied = true
                AppLog.info("AI prompt copied (\(kind.rawValue))", category: "import")
            } label: {
                Label(showsCopied ? "Kopiert" : "Prompt kopieren", systemImage: showsCopied ? "checkmark" : "doc.on.doc")
                    .font(.body.weight(.semibold))
            }
            .sensoryFeedback(.success, trigger: copies)
            ShareLink(item: prompt, subject: Text("Serena – KI-Vorlage")) {
                Label("Teilen", systemImage: "square.and.arrow.up")
            }
        }
    }

    private var stepsSection: some View {
        Section {
            AIPromptStep(number: 1, title: "Prompt kopieren", detail: nil)
            AIPromptStep(number: 2, title: "In deine KI einfügen", detail: kind.pasteHint)
            AIPromptStep(number: 3, title: "Die CSV-Antwort hier importieren",
                         detail: "Kopier die Antwort oder sichere sie als CSV-Datei. Die Vorschau zeigt dir, was sich ändert.")
            Button {
                app.sheet = .importData
            } label: {
                Label("CSV-Antwort importieren", systemImage: "square.and.arrow.down")
                    .font(.body.weight(.semibold))
            }
        } header: {
            Text("So geht’s")
                .foregroundStyle(Palette.textSecondary)
        } footer: {
            Text("Serena schickt selbst nichts an eine KI – was du in einen Chat einfügst, entscheidest du. Eine KI macht Fehler, und ein Programm ist ein Vorschlag, keine ärztliche Beratung.")
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

/// One of the three prompts, with Serena's own title and description.
private struct AIPromptKindRow: View {
    let kind: AIPromptKind
    let isSelected: Bool
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title3) private var symbolWidth: CGFloat = 30

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: kind.symbol)
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(kind.subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Spacing.tight)
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Palette.accent : Palette.controlBorder)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// "1  Prompt kopieren" with an optional line below.
private struct AIPromptStep: View {
    let number: Int
    let title: String
    let detail: String?
    /// The number's circle grows with Dynamic Type.
    @ScaledMetric(relativeTo: .subheadline) private var badge: CGFloat = 26

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.item) {
            Text("\(number)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.accent)
                .frame(width: badge, height: badge)
                .background(Palette.subtleSurface, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenText)
    }

    /// "Schritt 2: In deine KI einfügen. Füg nach dem Prompt …"
    private var spokenText: String {
        let step = "Schritt \(number): \(title)"
        guard let detail else { return step }
        return step + ". " + detail
    }
}

/// The whole prompt, selectable, with copy in the toolbar.
private struct AIPromptFullText: View {
    let text: String
    @State private var copies = 0

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.page)
        }
        .serenaScreen()
        .navigationTitle("Prompt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Clipboard.copy(text)
                    copies += 1
                } label: {
                    Label("Kopieren", systemImage: "doc.on.doc")
                }
                .sensoryFeedback(.success, trigger: copies)
            }
        }
    }
}

#Preview {
    // The tour's practice store: demo data in memory, nothing leaves the device.
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return AIPromptView()
        .environment(model)
}
