import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import SerenaCore

/// Import and export (a sheet): a CSV file from Files, text pasted from an AI's answer, or a file opened
/// in Serena from another app (`AppModel.pendingImport`). SerenaCore computes the preview – what is
/// new, changed or unchanged by stable key, the settings that change and every row problem – and
/// nothing is saved until "Importieren". The export writes the same format, so a file can travel
/// Serena → spreadsheet or AI → Serena. Everything happens on this device.
struct ImportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var pasted = ""
    @State private var source: Source?
    @State private var preview: SerenaImport?
    @State private var isReading = false
    @State private var problem: String?
    @State private var showsFilePicker = false
    @State private var export: ImportExportFile?
    @State private var exportFailed = false

    private enum Source: Equatable {
        case file(String)
        case text
    }

    private static let fileTypes: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .text]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    sourceCard
                    if isReading {
                        HStack(spacing: Spacing.tight) {
                            ProgressView()
                            Text("Serena erstellt die Vorschau …")
                                .foregroundStyle(Palette.textSecondary)
                        }
                        .serenaCard()
                        .accessibilityElement(children: .combine)
                    }
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Palette.errorText)
                            .fixedSize(horizontal: false, vertical: true)
                            .serenaCard()
                    }
                    if let preview, !isReading {
                        ImportPreviewCard(preview: preview, sourceName: sourceName)
                        importButton(preview)
                    }
                    exportCard
                    formatCard
                }
                .padding(.horizontal, Spacing.page)
                .padding(.vertical, Spacing.item)
            }
            .scrollDismissesKeyboard(.interactively)
            .serenaScreen()
            .navigationTitle("Import und Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarItems }
            .fileImporter(isPresented: $showsFilePicker, allowedContentTypes: Self.fileTypes) { result in
                switch result {
                case .success(let url):
                    Task { await read(url) }
                case .failure(let error):
                    problem = "Die Datei lässt sich nicht öffnen. \(error.localizedDescription)"
                    AppLog.warning("Import file not picked: \(error.localizedDescription)", category: "import")
                }
            }
            .task {
                takePendingImport()
                await prepareExport()
            }
            .task(id: pasted) {
                await previewPasted()
            }
            .onChange(of: app.pendingImport) { _, _ in
                takePendingImport()
            }
        }
        .tint(Palette.accent)
        .sheetFrame(minWidth: 540, minHeight: 640)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        if let preview, preview.hasChanges, !isReading {
            ToolbarItem(placement: .cancellationAction) {
                Button("Abbrechen") { app.sheet = nil }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Importieren") { apply(preview) }
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button("Fertig") { app.sheet = nil }
            }
        }
    }

    // MARK: Source

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            Label("Datei oder Text", systemImage: "doc.text")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Wähle eine CSV-Datei oder füge Text ein – zum Beispiel die Antwort deiner KI. Bevor sich etwas ändert, siehst du eine Vorschau.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            sourceButtons
            if case .file(let name)? = source {
                HStack(spacing: Spacing.tight) {
                    Label(name, systemImage: "doc.fill")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button {
                        clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.textSecondary)
                            .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Datei entfernen")
                }
                .padding(.leading, Spacing.item)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
            }
            TextEditor(text: $pasted)
                .font(.footnote.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110, maxHeight: 220)
                .padding(6)
                .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if pasted.isEmpty {
                        Text("CSV hier einfügen …")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("CSV-Text")
        }
        .serenaCard()
    }

    /// "Datei wählen …" and "Einsetzen" side by side; stacked at the accessibility text sizes.
    private var sourceButtons: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
            : AnyLayout(HStackLayout(spacing: Spacing.tight))
        return layout {
            Button {
                showsFilePicker = true
            } label: {
                Label("Datei wählen …", systemImage: "folder")
            }
            .serenaSecondaryAction()
            PasteButton(payloadType: String.self) { strings in
                let text = strings.joined(separator: "\n")
                Task { @MainActor in pasted = text }
            }
            .buttonBorderShape(.roundedRectangle(radius: Radius.button))
            .controlSize(.large)
            .tint(Palette.accent)
            .labelStyle(.titleAndIcon)
        }
    }

    private var sourceName: String {
        if case .file(let name)? = source { return name }
        return "Eingefügter Text"
    }

    // MARK: Import

    private func importButton(_ preview: SerenaImport) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Button {
                apply(preview)
            } label: {
                Label("Importieren", systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .serenaPrimaryAction()
            .disabled(!preview.hasChanges)
            Text(importNote(preview))
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func importNote(_ preview: SerenaImport) -> String {
        if preview.hasChanges {
            return "Erst jetzt ändert sich etwas. Importierst du dieselbe Datei später noch einmal, wird nichts doppelt angelegt."
        }
        if !preview.errors.isEmpty {
            return "Nichts zu importieren – sieh dir die Fehler oben an."
        }
        return "Nichts Neues – alles aus dieser Datei ist schon in Serena."
    }

    private func apply(_ preview: SerenaImport) {
        let result = app.store.applyImport(preview, settings: app.settings)
        app.sheet = nil
        guard result.changed > 0 else { return }
        let toasts = app.toasts
        let undo = result.undo
        toasts.show(result.message, symbol: "square.and.arrow.down.fill") {
            undo()
            toasts.show("Import rückgängig gemacht", symbol: "arrow.uturn.backward")
        }
    }

    // MARK: Reading

    /// A file opened in Serena from Files or another app – taken once, then cleared.
    private func takePendingImport() {
        guard let url = app.pendingImport else { return }
        app.pendingImport = nil
        Task { await read(url) }
    }

    private func read(_ url: URL) async {
        let name = url.lastPathComponent
        problem = nil
        isReading = true
        let result = await ImportFileReader.read(url)
        switch result {
        case .success(let csv):
            AppLog.info("Import file read (\(csv.count) characters)", category: "import")
            pasted = ""
            source = .file(name)
            await buildPreview(csv)
        case .failure(let error):
            isReading = false
            preview = nil
            problem = "„\(name)“ lässt sich nicht lesen. \(error.localizedDescription)"
            AppLog.warning("Import file not read: \(error.localizedDescription)", category: "import")
        }
    }

    /// Pasted or typed text: previewed once the typing pauses.
    private func previewPasted() async {
        let text = pasted
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if source == .text {
                source = nil
                preview = nil
            }
            return
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        source = .text
        problem = nil
        await buildPreview(text)
    }

    /// SerenaCore compares the file with what Serena has (off the main actor – files can be long).
    private func buildPreview(_ csv: String) async {
        let existing = app.store.importSnapshot(settings: app.settings.value)
        let clock = app.analysis.clock
        isReading = true
        let built = await Task.detached(priority: .userInitiated) {
            SerenaImport(csv: csv, existing: existing, clock: clock)
        }.value
        isReading = false
        guard !Task.isCancelled else { return }
        preview = built
        AppLog.info("Import preview: \(built.rowCount) rows, \(built.creates) new, \(built.updates) changed, "
                    + "\(built.settingChanges.count) settings, \(built.errors.count) errors, \(built.warnings.count) warnings",
                    category: "import")
    }

    private func clear() {
        source = nil
        preview = nil
        problem = nil
        pasted = ""
    }

    // MARK: Export

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            Label("Exportieren", systemImage: "square.and.arrow.up")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Alles, was du in Serena einträgst, in einer CSV-Datei – zum Sichern, zum Bearbeiten in Numbers oder Excel oder für deine KI. Werte aus Apple Health sind nicht dabei.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let export {
                Text(export.summary)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ShareLink(item: export.url, subject: Text("Serena-Export")) {
                    Label(export.name, systemImage: "square.and.arrow.up")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .serenaSecondaryAction()
            } else if exportFailed {
                Text("Der Export hat nicht geklappt. Versuch es später noch einmal.")
                    .font(.footnote)
                    .foregroundStyle(Palette.errorText)
            } else {
                HStack(spacing: Spacing.tight) {
                    ProgressView()
                    Text("Export wird vorbereitet …")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .serenaCard()
    }

    private func prepareExport() async {
        let records = app.store.importSnapshot(settings: app.settings.value)
        let file = await ImportExportFile.write(records, clock: app.analysis.clock)
        export = file
        exportFailed = file == nil
    }

    // MARK: Format

    private var formatCard: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            Label("So ist die Datei aufgebaut", systemImage: "tablecells")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Eine Zeile pro Eintrag. Die Spalte „type“ sagt, was die Zeile ist:")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(SerenaRowType.allCases.map(\.rawValue).joined(separator: ", "))
                .font(.footnote.monospaced())
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Jeder Eintrag hat einen festen Schlüssel: Importierst du eine Datei noch einmal, aktualisiert Serena die Einträge, statt sie doppelt anzulegen. Leere Zellen lassen den Wert, wie er ist – ein Import löscht nie etwas.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
                .overlay(Palette.divider)
            Button {
                app.sheet = .aiPrompt
            } label: {
                ImportLinkRow(title: "KI-Vorlage", subtitle: "Lass eine KI die CSV schreiben – aus Notizen, Zielen oder Wünschen",
                              symbol: "sparkles")
            }
            .buttonStyle(.plain)
        }
        .serenaCard()
    }
}

#Preview {
    // The tour's practice store: demo data in memory, nothing leaves the device.
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return ImportView()
        .environment(model)
}
