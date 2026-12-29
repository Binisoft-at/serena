import SwiftUI
import PhotosUI
import UIKit
import BinisoftKit

/// The test notes: write a note (the screen's picture is already attached, more can be added from Photos),
/// collect it in the list, and send everything as one PDF – or copy just the text. Opened by the floating button
/// or from Einstellungen → Hilfe (`FeedbackCenter`).
struct FeedbackView: View {
    let store: FeedbackStore
    let screen: String
    let onClose: () -> Void

    @State private var text = ""
    @State private var pictures: [UIImage]
    @State private var picked: [PhotosPickerItem] = []
    @State private var withLog = true
    @State private var confirmClear = false
    @State private var copied = false

    init(store: FeedbackStore, screen: String, firstPicture: UIImage?, onClose: @escaping () -> Void) {
        self.store = store
        self.screen = screen
        self.onClose = onClose
        _pictures = State(initialValue: firstPicture.map { [$0] } ?? [])
    }

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                newNote
                if !store.entries.isEmpty {
                    collected
                    sending
                }
            }
            .navigationTitle("Test-Notizen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        // A note that was written is kept; a screenshot alone isn't.
                        if hasText { store.add(text: text, images: pictures, screen: screen) }
                        onClose()
                    }
                }
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                load(items)
            }
            .confirmationDialog("Alle Test-Notizen löschen?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Alle löschen", role: .destructive) { store.clear() }
            } message: {
                Text("Lösche sie erst, wenn du das PDF gesendet hast.")
            }
        }
        .tint(Palette.accent)
        .interactiveDismissDisabled(hasText)
    }

    // MARK: Sections

    private var newNote: some View {
        Section {
            TextField("Was ist dir aufgefallen?", text: $text, axis: .vertical)
                .lineLimit(3...10)
            if !pictures.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(pictures.enumerated()), id: \.offset) { index, image in
                            thumbnail(image) {
                                if pictures.indices.contains(index) { pictures.remove(at: index) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            PhotosPicker(selection: $picked, maxSelectionCount: 5, matching: .images) {
                Label("Bild hinzufügen", systemImage: "photo.on.rectangle")
            }
            Button {
                if store.add(text: text, images: pictures, screen: screen) {
                    text = ""
                    pictures = []
                }
            } label: {
                Label("Zur Liste hinzufügen", systemImage: "plus.circle.fill")
            }
            .disabled(!hasText && pictures.isEmpty)
        } header: {
            Text("Neue Notiz")
        } footer: {
            Text(screen.isEmpty
                 ? "Tipp: Der schwebende Knopf macht vorher ein Bildschirmfoto der Seite, auf der du gerade bist."
                 : "Bildschirm: \(screen). Das Bildschirmfoto ist schon dabei – tippe auf das x, um es zu entfernen.")
        }
    }

    private var collected: some View {
        Section {
            ForEach(store.entries.reversed()) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.text.isEmpty ? "Nur Bilder" : entry.text)
                        .foregroundStyle(Palette.textPrimary)
                    if !entry.images.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(entry.images, id: \.self) { name in
                                    if let image = store.image(name) {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 40, height: 70)
                                            .clipShape(.rect(cornerRadius: 6))
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                        }
                    }
                    Text(FeedbackPDF.heading(entry))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .swipeActions {
                    Button(role: .destructive) {
                        store.delete(entry)
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                }
            }
        } header: {
            Text("Gesammelt (\(store.entries.count))")
        }
    }

    private var sending: some View {
        Section {
            Toggle(isOn: $withLog) {
                Label("Protokoll anhängen", systemImage: "doc.text.magnifyingglass")
            }
            ShareLink(item: export, preview: SharePreview("Serena – Test-Notizen")) {
                Label("Als PDF senden", systemImage: "square.and.arrow.up")
            }
            Button {
                UIPasteboard.general.string = FeedbackPDF.plainText(store.entries)
                copied = true
            } label: {
                Label(copied ? "Text kopiert" : "Nur den Text kopieren", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                confirmClear = true
            } label: {
                Label("Liste leeren", systemImage: "trash")
            }
        } header: {
            Text("Senden")
        } footer: {
            Text("Schick das PDF im Chat an Claude, zum Beispiel über „Als PDF senden“ → In Dateien sichern und dann im Chat anhängen. Die Notizen bleiben nur auf diesem Gerät, bis du sie teilst. Das Protokoll enthält keine Gesundheitswerte, nur was Serena wann getan hat.")
        }
    }

    // MARK: Helpers

    private var export: FeedbackExport {
        let info = AppVersion.main.display
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · \(PlatformInfo.model)"
        return FeedbackExport(entries: store.entries, folder: store.folder,
                              header: ["App: Serena \(info)", "Gerät: \(system)"], withLog: withLog)
    }

    private func thumbnail(_ image: UIImage, remove: @escaping () -> Void) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: 64, height: 112)
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .frame(width: 44, height: 44, alignment: .topTrailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bild entfernen")
            }
    }

    private func load(_ items: [PhotosPickerItem]) {
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    pictures.append(image)
                }
            }
            picked = []
        }
    }
}
