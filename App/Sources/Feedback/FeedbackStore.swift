import Foundation
import Observation
import UIKit
import BinisoftKit

/// The test notes: a list kept on this device only (Application Support/Feedback, never synced and left out of
/// backups – the screenshots can show sleep data), sent on request as one PDF (`FeedbackPDF`). The person
/// collects notes while testing and sends them to Claude in one go.
@MainActor
@Observable
final class FeedbackStore {
    private(set) var entries: [FeedbackEntry] = []
    @ObservationIgnored let folder: URL
    /// Small copies of the stored pictures for the list, so typing doesn't read them from disk again.
    @ObservationIgnored private let thumbnails = NSCache<NSString, UIImage>()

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

    /// Removes every note and picture, and the PDFs made from them.
    func clear() {
        try? FileManager.default.removeItem(at: folder)
        FeedbackPDF.removeExports()
        thumbnails.removeAllObjects()
        entries = []
        AppLog.info("Test notes cleared", category: "feedback")
    }

    func image(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
    }

    /// The stored JPEG itself, for sending.
    func imageData(_ name: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    /// Notes not sent to Claude yet.
    var unsent: [FeedbackEntry] { entries.filter { $0.sentAt == nil } }

    /// Marks notes as delivered by „An Claude senden“.
    func markSent(_ ids: Set<UUID>, at date: Date) {
        for index in entries.indices where ids.contains(entries[index].id) { entries[index].sentAt = date }
        save()
    }

    /// Removes the notes that were sent, with their pictures.
    func clearSent() {
        for entry in entries where entry.sentAt != nil { delete(entry) }
    }

    /// The picture at most 160 points on its longer side, for the list.
    func thumbnail(_ name: String) -> UIImage? {
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        guard let image = image(name), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 160 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        thumbnails.setObject(small, forKey: name as NSString)
        return small
    }

    // MARK: File

    /// Reads the list. A list that can't be read is moved aside, never overwritten by the next note.
    private func load() {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return }
        do {
            entries = try JSONDecoder().decode([FeedbackEntry].self, from: Data(contentsOf: indexURL))
        } catch {
            let aside = folder.appendingPathComponent("entries-\(Int(Date().timeIntervalSince1970)).unread.json")
            try? FileManager.default.moveItem(at: indexURL, to: aside)
            AppLog.warning("Test notes not read, kept aside: \(error.localizedDescription)", category: "feedback")
        }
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
