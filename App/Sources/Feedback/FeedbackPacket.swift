import Foundation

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
    /// When „An Claude senden“ delivered it; nil until then (older lists have no such field).
    var sentAt: Date? = nil
}

/// What one „An Claude senden“ delivers (`FeedbackGitHub`): a folder `serena/<time>/` on the inbox branch with
/// `notes.md` (every note, its screen, build and pictures), the pictures (`<note>-<picture>.jpg`) and, if wanted,
/// `log.txt`; and the comment on the inbox pull request, which carries the notes' text so it reaches Claude's chat
/// at once. Its first line marks it for the Binisoft test-notes convention (`marker`). Foundation only.
struct FeedbackPacket: Sendable, Equatable {
    struct File: Sendable, Equatable {
        var path: String
        var data: Data
    }

    /// "serena/2026-12-29-180512".
    var folder: String
    var files: [File]
    var comment: String
    var commitMessage: String
    var noteCount: Int
    var pictureCount: Int

    /// GitHub takes at most 65 536 characters in a comment; the rest is in `notes.md`.
    static let commentLimit = 60_000
    /// The app's folder in the shared repository.
    static let app = "serena"
    /// The comment's first line.
    static let marker = "<!-- binisoft-test-notes v1 app=\(app) -->"

    /// - Parameters:
    ///   - image: the JPEG of a stored picture name, nil when it is gone.
    ///   - header: "App: Serena 1.0.0 (27)", "Gerät: iOS 26.2 · iPhone17,1".
    ///   - log: the log's last lines, or nil.
    static func make(entries: [FeedbackEntry], image: (String) -> Data?, header: [String], log: String?,
                     now: Date, timeZone: TimeZone) -> FeedbackPacket {
        let folder = "\(app)/" + format(now, "yyyy-MM-dd-HHmmss", timeZone: timeZone)
        var files: [File] = []
        var markdown = ["# Serena – Test-Notizen", ""] + header.map { $0 + "  " }
            + ["Gesendet: \(stamp(now, timeZone: timeZone))", ""]
        var comment = [marker, "**Test-Notizen aus Serena** · \(notes(entries.count)) · Ordner `\(folder)/`",
                       header.joined(separator: " · "), ""]
        var pictureCount = 0
        for (index, entry) in entries.enumerated() {
            let number = index + 1
            var names: [String] = []
            for name in entry.images {
                guard let data = image(name) else { continue }
                let file = "\(number)-\(names.count + 1).jpg"
                files.append(File(path: "\(folder)/\(file)", data: data))
                names.append(file)
            }
            pictureCount += names.count
            let title = heading(entry, timeZone: timeZone)
            markdown.append("## \(number). \(title)")
            markdown.append("")
            if !entry.text.isEmpty { markdown += [entry.text, ""] }
            for file in names { markdown += ["![\(file)](\(file))", ""] }

            comment.append("**\(number).** \(title)")
            if !entry.text.isEmpty { comment.append(quiet(entry.text)) }
            if !names.isEmpty { comment.append("Bilder: " + names.map { "`\($0)`" }.joined(separator: ", ")) }
            comment.append("")
        }
        if let log {
            files.append(File(path: "\(folder)/log.txt", data: Data(log.utf8)))
            comment.append("Protokoll: `log.txt`")
        }
        files.insert(File(path: "\(folder)/notes.md", data: Data(markdown.joined(separator: "\n").utf8)), at: 0)
        comment[1] += pictureCount > 0 ? " · \(pictures(pictureCount))" : ""
        var body = comment.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if body.count > commentLimit {
            body = String(body.prefix(commentLimit)) + "\n\n… (gekürzt – alles steht in `notes.md`)"
        }
        return FeedbackPacket(folder: folder, files: files, comment: body,
                              commitMessage: "Test-Notizen \(stamp(now, timeZone: timeZone)): \(notes(entries.count))",
                              noteCount: entries.count, pictureCount: pictureCount)
    }

    /// "29.12.2026, 18:05 · Nächte · night · 1.0.0 (25)".
    static func heading(_ entry: FeedbackEntry, timeZone: TimeZone = .current) -> String {
        ([stamp(entry.createdAt, timeZone: timeZone)] + (entry.screen.isEmpty ? [] : [entry.screen]) + [entry.build])
            .joined(separator: " · ")
    }

    /// "29.12.2026, 18:05".
    static func stamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        format(date, "dd.MM.yyyy, HH:mm", timeZone: timeZone)
    }

    static func notes(_ count: Int) -> String { "\(count) \(count == 1 ? "Notiz" : "Notizen")" }
    static func pictures(_ count: Int) -> String { "\(count) \(count == 1 ? "Bild" : "Bilder")" }

    /// The note's text for the comment: an „@“ followed by a word would notify that GitHub user, so a word joiner
    /// goes between them.
    static func quiet(_ text: String) -> String {
        text.replacingOccurrences(of: "@", with: "@\u{2060}")
    }

    private static func format(_ date: Date, _ pattern: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
