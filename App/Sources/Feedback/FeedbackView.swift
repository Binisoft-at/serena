import SwiftUI
import PhotosUI
import ImageIO
import UIKit
import BinisoftKit

/// The test notes: write a note (the screen's picture is already attached, more can be added from Photos),
/// collect it in the list, and send everything as one PDF – or copy just the text. Opened by the floating button
/// or from Einstellungen → Hilfe (`FeedbackCenter`). A note that was started is kept however the sheet closes
/// (Fertig or swiped down): written text, or pictures picked from Photos; the screenshot alone is not a note.
struct FeedbackView: View {
    let store: FeedbackStore
    let screen: String
    let onClose: () -> Void

    @State private var text = ""
    @State private var pictures: [UIImage]
    /// Pictures picked from Photos (the screenshot isn't counted).
    @State private var pickedCount = 0
    /// The first picture is the screen's, taken when the notes opened.
    @State private var hasScreenshot: Bool
    @State private var picked: [PhotosPickerItem] = []
    @State private var withLog = true
    @State private var confirmClear = false
    @State private var copied = false

    init(store: FeedbackStore, screen: String, firstPicture: UIImage?, onClose: @escaping () -> Void) {
        self.store = store
        self.screen = screen
        self.onClose = onClose
        _pictures = State(initialValue: firstPicture.map { [$0] } ?? [])
        _hasScreenshot = State(initialValue: firstPicture != nil)
    }

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                newNote
                if !store.entries.isEmpty { collected }
                if !store.entries.isEmpty || hasDraft { sending }
            }
            .navigationTitle("Test-Notizen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        keepDraft()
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
                Text("Lösche sie erst, wenn du sie an Claude gesendet oder das PDF geteilt hast.")
            }
        }
        .tint(Palette.accent)
        .onAppear { FeedbackCenter.shared.sender.reload() }
        .onDisappear(perform: keepDraft)
    }

    private var sender: FeedbackSender { FeedbackCenter.shared.sender }

    /// A started note: written text, or pictures picked from Photos.
    private var hasDraft: Bool { hasText || pickedCount > 0 }

    /// Adds the started note to the list, if there is one.
    private func keepDraft() {
        guard hasDraft else { return }
        if store.add(text: text, images: pictures, screen: screen) { clearDraft() }
    }

    private func clearDraft() {
        text = ""
        pictures = []
        pickedCount = 0
        hasScreenshot = false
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
                                guard pictures.indices.contains(index) else { return }
                                pictures.remove(at: index)
                                // Without a screenshot every picture came from Photos; with one it is first.
                                if !hasScreenshot || index > 0 { pickedCount = max(0, pickedCount - 1) }
                                if hasScreenshot, index == 0 { hasScreenshot = false }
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
                if store.add(text: text, images: pictures, screen: screen) { clearDraft() }
            } label: {
                Label("Zur Liste hinzufügen", systemImage: "plus.circle.fill")
            }
            .disabled(!hasText && pictures.isEmpty)
        } header: {
            Text("Neue Notiz")
        } footer: {
            Text(screen.isEmpty
                 ? "Tipp: Der schwebende Knopf macht vorher ein Bildschirmfoto der Seite, auf der du gerade bist."
                 : "Bildschirm: \(screen). Das Bildschirmfoto ist schon dabei – tippe auf das x, um es zu entfernen. Beim Schließen wird eine angefangene Notiz gesichert.")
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
                                    if let image = store.thumbnail(name) {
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
                    Text(FeedbackPDF.heading(entry) + (entry.sentAt != nil ? " · an Claude gesendet" : ""))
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
            if sender.isSetUp {
                Button {
                    // A started note goes along.
                    keepDraft()
                    Task { await sender.send(store: store, withLog: withLog) }
                } label: {
                    HStack {
                        Label(sendTitle, systemImage: "paperplane.fill")
                        Spacer()
                        if sender.isSending { ProgressView() }
                    }
                }
                .disabled(sender.isSending || (store.unsent.isEmpty && !hasDraft))
            } else {
                NavigationLink {
                    FeedbackSetupView(sender: sender)
                } label: {
                    Label("„An Claude senden“ einrichten", systemImage: "paperplane")
                }
            }
            if let status = sender.status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(sender.failed ? Palette.errorText : Palette.successText)
            }
            Toggle(isOn: $withLog) {
                Label("Protokoll anhängen", systemImage: "doc.text.magnifyingglass")
            }
            if !store.entries.isEmpty {
                ShareLink(item: export, preview: SharePreview("Serena – Test-Notizen")) {
                    Label("Als PDF teilen", systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = FeedbackPDF.plainText(store.entries)
                    copied = true
                } label: {
                    Label(copied ? "Text kopiert" : "Nur den Text kopieren", systemImage: "doc.on.doc")
                }
            }
            if store.entries.contains(where: { $0.sentAt != nil }) {
                Button {
                    store.clearSent()
                } label: {
                    Label("Gesendete aus der Liste löschen", systemImage: "checkmark.circle")
                }
            }
            if !store.entries.isEmpty {
                Button(role: .destructive) {
                    confirmClear = true
                } label: {
                    Label("Liste leeren", systemImage: "trash")
                }
            }
        } header: {
            Text("Senden")
        } footer: {
            Text(sender.isSetUp
                 ? "„An Claude senden“ lädt die noch nicht gesendeten Notizen mit ihren Bildern und – wenn eingeschaltet – dem Protokoll in dein privates GitHub-Repository \(sender.repository); Claude bekommt sie von dort automatisch in den Chat. Das Protokoll enthält keine Gesundheitswerte, nur was Serena wann getan hat; Bildschirmfotos können Schlafdaten zeigen."
                 : "Mit „An Claude senden“ kommen die Notizen auf Knopfdruck direkt in den Chat mit Claude (einmal einrichten). Bis dahin: als PDF teilen und im Chat anhängen. Die Notizen bleiben nur auf diesem Gerät, bis du sie sendest. Das Protokoll enthält keine Gesundheitswerte, nur was Serena wann getan hat.")
        }
    }

    /// „An Claude senden (3)“.
    private var sendTitle: String {
        let count = store.unsent.count + (hasDraft ? 1 : 0)
        return count > 0 ? "An Claude senden (\(count))" : "An Claude senden"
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
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                // Photos are scaled to at most 2000 pixels away from the main thread: a 48-megapixel photo would
                // otherwise take hundreds of megabytes for a thumbnail.
                let small = await Task.detached(priority: .userInitiated) { FeedbackImage.downsampled(data) }.value
                if let small, let image = UIImage(data: small) {
                    pictures.append(image)
                    pickedCount += 1
                }
            }
            picked = []
        }
    }
}

/// Pictures from Photos made small enough for a note and its PDF.
enum FeedbackImage {
    /// The image scaled to at most `maxPixels` on its longer side, upright, as JPEG.
    static func downsampled(_ data: Data, maxPixels: Int = 2000) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
    }
}

/// „An Claude senden“ einrichten: the private repository with the inbox and the person's token (`FeedbackSender`).
struct FeedbackSetupView: View {
    let sender: FeedbackSender
    @Environment(\.dismiss) private var dismiss
    @State private var repository = ""
    @State private var token = ""
    @State private var checking = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                TextField("Name/Repository", text: $repository)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                SecureField(sender.hasToken ? "Schlüssel (gespeichert)" : "Schlüssel (Token)", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("GitHub")
            } footer: {
                Text("Einmal für alle Binisoft-Apps einrichten:\n1. Das private GitHub-Repository für die Test-Notizen, zum Beispiel „Binisoft-at/test-notes“. Claude legt darin Serenas Eingang an.\n2. Auf github.com: Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token. Bei „Repository access“ nur dieses Repository wählen, bei „Permissions“ „Contents“ und „Pull requests“ auf „Read and write“.\n3. Namen und Schlüssel hier eintragen. Sie liegen im gemeinsamen Schlüsselbund deiner Binisoft-Apps, gehen nur an GitHub, und jede App kann sie dann nutzen.")
            }
            Section {
                Button {
                    Task {
                        checking = true
                        message = await sender.setUp(repository: repository, token: token)
                        checking = false
                        if message == nil {
                            token = ""
                            dismiss()
                        }
                    }
                } label: {
                    HStack {
                        Text("Prüfen und sichern")
                        Spacer()
                        if checking { ProgressView() }
                    }
                }
                .disabled(checking || repository.trimmingCharacters(in: .whitespaces).isEmpty
                          || (token.isEmpty && !sender.hasToken))
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Palette.errorText)
                }
            }
            if sender.isSetUp {
                Section {
                    Button("Verbindung entfernen", role: .destructive) {
                        sender.removeSetup()
                        repository = ""
                        token = ""
                    }
                } footer: {
                    Text("Die Verbindung gilt für alle deine Binisoft-Apps; entfernst du sie hier, ist sie überall weg.")
                }
            }
        }
        .navigationTitle("An Claude senden")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            sender.reload()
            if repository.isEmpty { repository = sender.repository }
        }
    }
}
