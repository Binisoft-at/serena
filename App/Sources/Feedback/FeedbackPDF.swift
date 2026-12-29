import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BinisoftKit

/// What the share sheet sends: one PDF made when it is shared, with every note, its screen, build and
/// pictures, and – if wanted – the end of the app's log (`AppLog`, which never holds Health values).
struct FeedbackExport: Transferable, Sendable {
    let entries: [FeedbackEntry]
    let folder: URL
    /// The lines above the notes: app, system, device.
    let header: [String]
    let withLog: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { export in
            SentTransferredFile(try FeedbackPDF.write(export))
        }
    }
}

/// The PDF of the test notes (A4, text and pictures, the log's last lines at the end) and the plain text of
/// the notes for pasting.
enum FeedbackPDF {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    static let margin: CGFloat = 40
    /// Lines of the log at the end of the PDF.
    static let logLines = 400

    /// "29.12.2026, 18:05".
    static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.dateFormat = "dd.MM.yyyy, HH:mm"
        return formatter.string(from: date)
    }

    /// "Serena-Testnotizen-2026-12-29-1805.pdf" in the temporary folder.
    static func write(_ export: FeedbackExport) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        removeExports()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(exportPrefix)\(formatter.string(from: Date())).pdf")
        try make(export).write(to: url, options: .atomic)
        return url
    }

    static let exportPrefix = "Serena-Testnotizen-"

    /// Removes the PDFs made before (they hold screenshots), when the next one is made and when the list is cleared.
    static func removeExports() {
        let folder = FileManager.default.temporaryDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(exportPrefix) && name.hasSuffix(".pdf") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    static func make(_ export: FeedbackExport) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: UIGraphicsPDFRendererFormat())
        return renderer.pdfData { context in
            var writer = PageWriter(context: context)
            writer.newPage()
            writer.text("Serena – Test-Notizen", font: .boldSystemFont(ofSize: 20))
            writer.text((export.header + ["Exportiert: \(stamp(Date()))", notesText(export.entries.count)])
                            .joined(separator: "\n"),
                        font: .systemFont(ofSize: 10), color: .darkGray)
            for (index, entry) in export.entries.enumerated() {
                writer.space(16)
                writer.text("\(index + 1). \(heading(entry))", font: .boldSystemFont(ofSize: 12))
                if !entry.text.isEmpty {
                    writer.text(entry.text, font: .systemFont(ofSize: 12))
                }
                for name in entry.images {
                    if let image = UIImage(contentsOfFile: export.folder.appendingPathComponent(name).path) {
                        writer.image(image)
                    }
                }
            }
            if export.withLog {
                let lines = AppLog.shared.export(minimum: .debug).components(separatedBy: "\n")
                writer.newPage()
                writer.text("Protokoll (die letzten \(logLines) Zeilen, Zeiten in UTC)", font: .boldSystemFont(ofSize: 12))
                writer.text(lines.suffix(logLines).joined(separator: "\n"),
                            font: .monospacedSystemFont(ofSize: 7, weight: .regular))
            }
        }
    }

    /// The notes as plain text: for pasting into a chat when no pictures are needed.
    static func plainText(_ entries: [FeedbackEntry]) -> String {
        entries.enumerated().map { index, entry in
            var lines = ["\(index + 1). \(heading(entry))"]
            if !entry.text.isEmpty { lines.append(entry.text) }
            if !entry.images.isEmpty { lines.append("(\(pictures(entry.images.count)) im PDF)") }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// "29.12.2026, 18:05 · Nächte · night · 1.0.0 (25)".
    static func heading(_ entry: FeedbackEntry) -> String {
        ([stamp(entry.createdAt)] + (entry.screen.isEmpty ? [] : [entry.screen]) + [entry.build])
            .joined(separator: " · ")
    }

    /// `line` cut at spaces into pieces of at most `limit` characters (a longer word is cut where it must).
    static func pieces(_ line: String, limit: Int) -> [String] {
        guard line.count > limit else { return [line] }
        var result: [String] = []
        var current = ""
        for word in line.split(separator: " ", omittingEmptySubsequences: false) {
            var rest = Substring(word)
            if !current.isEmpty, current.count + 1 + rest.count > limit {
                result.append(current)
                current = ""
            }
            while rest.count > limit {
                if !current.isEmpty { result.append(current); current = "" }
                result.append(String(rest.prefix(limit)))
                rest = rest.dropFirst(limit)
            }
            current = current.isEmpty ? String(rest) : current + " " + rest
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func pictures(_ count: Int) -> String { "\(count) \(count == 1 ? "Bild" : "Bilder")" }

    private static func notesText(_ notes: Int) -> String { "\(notes) \(notes == 1 ? "Notiz" : "Notizen")" }

    /// Writes text and pictures top to bottom and starts a new page when the next piece doesn't fit.
    struct PageWriter {
        let context: UIGraphicsPDFRendererContext
        var y: CGFloat = 0
        var width: CGFloat { FeedbackPDF.page.width - 2 * FeedbackPDF.margin }
        var bottom: CGFloat { FeedbackPDF.page.height - FeedbackPDF.margin }

        init(context: UIGraphicsPDFRendererContext) {
            self.context = context
        }

        mutating func newPage() {
            context.beginPage()
            y = FeedbackPDF.margin
        }

        mutating func space(_ height: CGFloat) {
            y += height
        }

        /// Line by line, so a long text (the log) runs on over pages; a very long paragraph in pieces, so no piece
        /// is taller than a page.
        mutating func text(_ string: String, font: UIFont, color: UIColor = .black) {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
            for line in string.components(separatedBy: "\n").flatMap({ FeedbackPDF.pieces($0, limit: 1000) }) {
                let piece = (line.isEmpty ? " " : line) as NSString
                let bounds = piece.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                options: options, attributes: attributes, context: nil)
                let height = ceil(bounds.height)
                if y + height > bottom { newPage() }
                piece.draw(with: CGRect(x: FeedbackPDF.margin, y: y, width: width, height: height), options: options,
                           attributes: attributes, context: nil)
                y += height + 2
            }
        }

        /// A picture at most the page's width and three quarters of its height, never enlarged.
        mutating func image(_ image: UIImage) {
            guard image.size.width > 0, image.size.height > 0 else { return }
            let maxHeight = (FeedbackPDF.page.height - 2 * FeedbackPDF.margin) * 0.75
            let scale = min(width / image.size.width, maxHeight / image.size.height, 1)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            if y + size.height + 6 > bottom { newPage() }
            y += 6
            image.draw(in: CGRect(x: FeedbackPDF.margin, y: y, width: size.width, height: size.height))
            y += size.height + 6
        }
    }
}
