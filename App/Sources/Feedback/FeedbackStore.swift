import Foundation
import Observation
import UIKit
import BinisoftKit

/// One test note: what the person noticed, on which screen, and the pictures that go with it.
struct FeedbackEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var createdAt: Date
    var text: String
    /// The screen it was written on ("Nächte · night"); empty when the notes were opened from the settings.
    var screen: String
    /// "1.0.0 (25)".
    var build: String
    /// Picture file names in the store's folder.
    var images: [String]
}

/// The test notes: a list kept on this device only (Application Support/Feedback, never synced and left out of
/// backups – the screenshots can show sleep data), sent on request as one PDF (`FeedbackPDF`). The person
/// collects notes while testing and sends them to Claude in one go.
@MainActor
@Observable
final class FeedbackStore {
    private(set) var entries: [FeedbackEntry] = []
    @ObservationIgnored let folder: URL

    init(folder: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.folder = folder ?? support.appendingPathComponent("Feedback", isDirectory: true)
        load()
    }

    private var indexURL: URL { folder.appendingPathComponent("entries.json") }

    /// Adds a note with its pictures (saved as JPEG). False when there was nothing to add or saving failed.
    @discardableResult
    func add(text: String, images: [UIImage], screen: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !images.isEmpty else { return false }
        do {
            try prepareFolder()
            var names: [String] = []
            for image in images {
                guard let data = image.jpegData(compressionQuality: 0.8) else { continue }
                let name = UUID().uuidString + ".jpg"
                try data.write(to: folder.appendingPathComponent(name), options: .atomic)
                names.append(name)
            }
            entries.append(FeedbackEntry(id: UUID(), createdAt: Date(), text: trimmed, screen: screen,
                                         build: AppVersion.main.display, images: names))
            save()
            AppLog.info("Test note added (\(names.count) pictures)", category: "feedback")
            return true
        } catch {
            AppLog.warning("Test note not saved: \(error.localizedDescription)", category: "feedback")
            return false
        }
    }

    func delete(_ entry: FeedbackEntry) {
        for name in entry.images {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        entries.removeAll { $0.id == entry.id }
        save()
    }

    /// Removes every note and picture.
    func clear() {
        try? FileManager.default.removeItem(at: folder)
        entries = []
        AppLog.info("Test notes cleared", category: "feedback")
    }

    func image(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
    }

    // MARK: File

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([FeedbackEntry].self, from: data) else { return }
        entries = decoded
    }

    private func save() {
        do {
            try prepareFolder()
            let data = try JSONEncoder().encode(entries)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            AppLog.warning("Test notes not saved: \(error.localizedDescription)", category: "feedback")
        }
    }

    private func prepareFolder() throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
