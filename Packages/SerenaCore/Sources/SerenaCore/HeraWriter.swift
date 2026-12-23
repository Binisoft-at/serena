import Foundation

/// Writes and removes Serena's Hera file `<appFolder>/hera/sleep.json` (`appFolder` = `<Group>/Serena`).
/// Foundation only, so the file logic is tested on Linux with a temporary folder. The app passes its
/// Darwin-only write options (file protection) in; backup exclusion and the Darwin notification stay in the
/// app as well. Whether to write at all is the app's call: the switch, and the gate `HeraSleep.isHeraSetUp`
/// (`<group>/Hera/` exists) – without Hera the app calls `remove` instead.
public enum HeraWriter {
    /// `<appFolder>/hera/sleep.json`
    public static func fileURL(appFolder: URL) -> URL {
        HeraSleep.fileURL(appFolder: appFolder)
    }

    /// Writes `file` (atomically, creating the folders) unless the file on disk already says the same: same
    /// content apart from `generatedAt`, written the same local day. So an unchanged analysis leaves the file
    /// alone, and Hera still sees a fresh `generatedAt` once a day (heartbeat). Returns true when written.
    /// - Parameter options: `.atomic` at least; the app adds its file protection class.
    @discardableResult
    public static func write(_ file: HeraSleepFile, appFolder: URL, options: Data.WritingOptions = [.atomic]) throws -> Bool {
        let url = fileURL(appFolder: appFolder)
        if let old = try? Data(contentsOf: url), case .success(let read) = HeraSleepReader.read(old),
           sameDay(read.file.generatedAt, file.generatedAt) {
            var same = file
            same.generatedAt = read.file.generatedAt
            if let bytes = try? HeraSleep.encode(same), bytes == old { return false }
        }
        let data = try HeraSleep.encode(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: options.union(.atomic))
        return true
    }

    /// Removes the file and the then empty `hera/` folder (the switch went off). Returns true when a file was
    /// removed.
    @discardableResult
    public static func remove(appFolder: URL) throws -> Bool {
        let manager = FileManager.default
        let url = fileURL(appFolder: appFolder)
        var removed = false
        if manager.fileExists(atPath: url.path) {
            try manager.removeItem(at: url)
            removed = true
        }
        let folder = HeraSleep.folder(appFolder: appFolder)
        if let rest = try? manager.contentsOfDirectory(atPath: folder.path), rest.isEmpty {
            try? manager.removeItem(at: folder)
        }
        return removed
    }

    /// Two stamps of the same local day: "2026-12-22T07:05:00+01:00" and "2026-12-22T23:10:00+01:00". The
    /// stamps carry the writer's local date, so their first ten characters are that day.
    static func sameDay(_ a: String, _ b: String) -> Bool {
        let dayA = String(a.prefix(10)), dayB = String(b.prefix(10))
        return HeraSleep.isDay(dayA) && dayA == dayB
    }
}
